# Decisões e adaptações (F0 + F1)

Registro das decisões técnicas e das adaptações do plano (`paste-clone-plano/paste-clone-plan.md`)
ao ambiente real: **Mac M2 Pro, macOS 26.6.2, Swift 6.4, só Command Line Tools** (sem Xcode utilizável
durante o desenvolvimento — ver D-12). Custo: R$ 0, uso pessoal, 100 % local, sem rede.

## D-01 — Testes: swift-testing, não XCTest

- `XCTest` **não existe** nas CLT (`unable to resolve module dependency: 'XCTest'`). O
  `Testing.framework` (swift-testing 2084) existe em `/Library/Developer/CommandLineTools/Library/Developer/Frameworks`
  e o plugin de macros em `…/usr/lib/swift/host/plugins/testing`, mas o SwiftPM **não** os põe no
  caminho sozinho (`macro 'Test' … plugin for module 'TestingMacros' not found`).
- Solução: `Package.swift` passa `-plugin-path`/`-F` e `-rpath` aos *test targets* via `unsafeFlags`
  (permitido em pacote raiz). Com isso `swift test` puro funciona. Em máquina com Xcode os caminhos
  não existem e as flags são inofensivas.
- Consequência: a suíte `ClipPerformanceTests` com `XCTMetric` do plano (3.14.5) vira, por ora,
  medições com `ContinuousClock`/scripts (D-05); `XCTest` só voltaria com Xcode.

## D-02 — Projeto SPM em vez de `.xcodeproj`

- Estrutura do plano (seção 4) mapeada para um único `Package.swift`:
  `ClipCore` (domínio puro), `ClipStorage` (SQLite+blobs), `ClipCapture` (monitor, filtro, writer),
  executável `Clip` (menu bar). Regra de dependência mantida: Core ← Storage/Capture ← App.
  `ClipPaste/ClipPanel/ClipUI/ClipSearch` entram nas fases seguintes.
- O `.app` é montado por `Scripts/build-app.sh` (Info.plist com `LSUIElement=YES`, bundle id
  `app.clip.mac`, versão do arquivo `VERSION`, build = nº de commits).
- Swift 6 language mode (concorrência estrita) ligado; compila limpo.

## D-03 — Persistência: SQLite direto (libsqlite3 do sistema), não Core Data

Decisão do plano ("avaliar Core Data vs SQLite direto") resolvida a favor de **SQLite direto**:

| Critério | Core Data | SQLite direto (escolhido) |
|---|---|---|
| Precisa de Xcode (`momc` compila o `.xcdatamodeld`) | sim (ou modelo programático) | não |
| FTS5 | não suporta; teria de abrir o mesmo arquivo com SQLite à parte | nativo (`items_fts`, índice externo `content='items'`) |
| Controle de RAM (cache, mmap, faulting) | caro de afinar | `PRAGMA cache_size=-4000` (≈4 MB), `mmap_size=8 MB`, consultas só dos campos do card |
| Dependências | framework + modelo | zero (`import SQLite3`; FTS5 confirmado `ENABLE_FTS5=1` no SQLite 3.51 do sistema) |
| Migração | lightweight/heavy mapping | `PRAGMA user_version` + passos SQL versionados |

GRDB descartado: o plano só o admite "se justificado" e aqui o wrapper próprio (`SQLiteDatabase`,
~100 linhas) basta. Esquema v1: `items`, `representations` (FK `ON DELETE CASCADE`), `items_fts`
(`title, preview_text, file_name, source_name`; `unicode61 remove_diacritics 2`; `prefix='2 3'`) e
três triggers de sincronia. WAL + `synchronous=NORMAL`.

## D-04 — Blobs e limites

- UTI ≤ 64 KB → bytes inline na linha (`inline_data`); maior → arquivo `Blobs/<2 chars>/<sha256>` (nome =
  hash dos bytes, escrita atômica tmp+rename, dedup natural). Blob só é apagado quando nenhuma
  representação o referencia mais (refcount por consulta).
- **Limite por item** (`CapturePolicy.maxItemBytes`, padrão 200 MB, configurável por
  `defaults write app.clip.mac maxItemMB -int N`): representações que não cabem são **deixadas de
  fora** e o item vai com `isTruncated = true`; se nada couber, fica só o metadado (política "guardar
  parcial" do plano 3.2). Nunca se perde o item em silêncio.
- Recolar (`PasteboardWriter`) reescreve todas as UTIs, agrupadas por `itemIndex` e na ordem
  `typeOrder`, sem depender de `kind` (regra de fidelidade 3.3). Teste de round-trip contra
  `NSPasteboard` real **privado** (nunca o `.general` do usuário).

## D-05 — Xcode/Instruments → ferramentas que existem sem Xcode

| Plano | Sem Xcode (usado aqui) |
|---|---|
| `xcodebuild build/test` | `swift build`, `swift build -c release`, `swift test` |
| `xcodebuild archive` + copiar `.app` | `Scripts/build-app.sh` (release → bundle → `codesign` → `ditto`) |
| Instruments: Time Profiler / Allocations / Energy Log | `top -stats cpu,idlew,power`, `ps -o cputime`, `footprint`, `vmmap --summary`, `sample <pid>`; `powermetrics --samplers tasks` exige sudo |
| Instruments: Leaks | `leaks <pid>` (CLT) — a rodar no F2 com painel |
| `XCTMetric` (clock/CPU/memória) | `Scripts/perf-soak.sh` (CSV de footprint/CPU/wakeups) + testes de tempo com `ContinuousClock` quando necessário |
| `os_signpost` | `OSSignposter` continua disponível; sem Instruments para visualizar (usar `log stream --signpost`) |
| `.xcbaseline` | CSVs versionados em `docs/perf/` como baseline manual (desvio > 10 % reprova) |

## D-06 — Assinatura de código sem Apple Developer Program

- `Scripts/make-signing-cert.sh` gera o certificado autoassinado "Clip Local Signing" (OpenSSL, EKU
  `codeSigning`, 10 anos) num **chaveiro dedicado** (`~/Library/Keychains/clip-signing.keychain-db`,
  senha fixa e não secreta, partition list liberada para o `codesign`). Motivo do chaveiro dedicado:
  importar no chaveiro de login faz o `codesign` travar esperando um diálogo "permitir acesso".
- **Achado**: o `codesign` só aceita identidade *válida*, e uma autoassinada só é válida depois de
  "Confiar sempre" (`security add-trusted-cert`), que abre diálogo de senha/Touch ID do macOS — **não
  automatizável**. Sem a confiança: `no identity found`. Portanto `make-signing-cert.sh --trust`
  precisa ser rodado **uma vez, interativamente** pelo dono.
- **Fallback (o que está em uso agora)**: `build-app.sh` assina **ad-hoc com requisito designado fixo**:
  `codesign -s - -r='designated => identifier "app.clip.mac"'`. O requisito designado deixa de ser o
  `cdhash` (que muda a cada build) e passa a ser constante entre rebuilds (verificado com
  `codesign -dr -`). **Não verificado**: se o TCC aceita essa DR para manter a permissão de
  Acessibilidade entre rebuilds — isso é testado na F2 (colar via `CGEvent`). Se não aceitar, a saída
  é rodar `--trust` e usar a identidade real.
- Sem Hardened Runtime/notarização (V1), sem entitlements, sem sandbox.

## D-07 — Monitor: desvios deliberados do plano 3.14.2

- **Low Power Mode não suspende o timer**: usa o degrau mais lento (2 s). O plano manda suspender,
  mas um gerenciador de clipboard que perde cópias em Low Power viola a prioridade nº 1 (histórico
  universal). Tela apagada / sessão inativa / sleep **suspendem** o timer (zero custo) e, ao voltar,
  um tick imediato recupera qualquer mudança.
- Degraus de inatividade: base 0,4 s → 0,8 s após 2 min → 1,5 s após 5 min → 2,0 s após 10 min;
  qualquer cópia ou troca de app frontal volta ao base. `leeway` = 25 % do intervalo, um único
  `DispatchSourceTimer` em fila `.utility`.
- Pausa **cancela o timer** (custo zero) e, ao retomar, descarta o que foi copiado durante a pausa.
- Escrita própria (recolar) é ignorada pelo `changeCount` resultante (`markOwnWrite`), inclusive
  se chegar durante o debounce de 50 ms (em vez de um tipo marcador extra, que alteraria as UTIs).
- App de origem = `NSWorkspace.frontmostApplication` no instante da detecção (aproximação; documentada).

## D-08 — Privacidade

- O filtro roda sobre a **lista de tipos** ANTES de qualquer leitura de bytes: conteúdo
  `ConcealedType`/`TransientType`/`AutoGeneratedType`/1Password/`de.petermaurer.TransientPasteboardType`
  ou de app excluído **nunca é lido**. Teste: `pb.readCount == 0` no pasteboard falso.
- Padrões de apps excluídos: Senhas, Acesso às Chaves, 1Password (3 ids), Bitwarden, KeePassXC,
  Dashlane, LastPass; somam-se `defaults write app.clip.mac excludedApps -array id1 id2`.
- Nenhum conteúdo em logs (o app não loga nada); sem rede.

## D-09 — Hash de dedup (`ContentHasher.dedupHash`)

- Arquivo(s): URLs ordenadas. Texto puro: NFC + trim. Texto+rich: texto normalizado **+ bytes das UTIs
  rich** (não funde cópias com formatação diferente). Resto: `(itemIndex, uti, bytes)` ordenado por UTI,
  ignorando tipos voláteis (`com.apple.WebKit.custom-pasteboard-data`, `org.nspasteboard.source`).
- Duplicado sobe o existente: `last_used_at = agora`, `use_count + 1`, `created_at` preservado.

## D-10 — Fora do F1 (adiado conscientemente)

- Thumbnails (`QuickLookThumbnailing`/ImageIO) e `previewText` para RTF/HTML sem texto puro: entram com os
  cards na F2 (o scope desta etapa não tem painel; os metadados `fileName`/`sourceName`/`previewText`
  já estão indexados no FTS5).
- Leitura de *promises* (`NSFilePromiseProvider`) com timeout e streaming de hash em blocos de 64 KB:
  hoje `NSPasteboardItem.data(forType:)` materializa o dado inteiro (teto de 200 MB por item via política) e o AppKit retém ~2× o tamanho do item em cache (medido: item de 50 MB → footprint 13→113 MB, ver SPIKE seção 2) — o critério 5d NÃO passa para itens grandes.
  Revisitar antes da F2 com o teste de 50 MB (critério 5d).
- Interruptores por tipo existem na política (`CapturePolicy`) e em `defaults`
  (`disabledKinds`, `captureUniversal`), ainda sem UI de Configurações.
- Retenção/GC/VACUUM periódico, Erase History na UI, pinboards: F2+.

## D-11 — Privacidade de leitura do pasteboard (macOS 15.4+/26) — risco R1

Leitura em segundo plano funcionou sem bloqueio no macOS 26.6.2, mas só foi verificada com a sessão **bloqueada** — reverificar desbloqueada. Detalhes em `docs/SPIKE-F0-polling.md` (seção 3).

## D-12 — Ambiente: Xcode.app apareceu no meio da sessão

Durante o desenvolvimento surgiu `/Applications/Xcode.app` com `xcode-select` apontando para ele, mas
**licença não aceita**: `swift`, `git`(shim), `python3` e `xcrun` do sistema passam a falhar com
`You have not agreed to the Xcode license agreements` (exit 69). Para não depender disso,
`Scripts/build-app.sh` detecta a falha e exporta `DEVELOPER_DIR=/Library/Developer/CommandLineTools`.
Para os comandos manuais: `export DEVELOPER_DIR=/Library/Developer/CommandLineTools` ou
`sudo xcodebuild -license accept`. O projeto continua construível só com CLT.
