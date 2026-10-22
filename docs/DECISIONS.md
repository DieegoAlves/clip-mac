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

---

# F2 — painel, colar, busca, pinboards, ajustes

## D-13 — UI em AppKit puro (SwiftUI descartado)

O plano (3.5) previa `NSHostingView` + SwiftUI. **Não compila só com as Command Line Tools**: no SDK atual `@State`
(e `@Environment`) são *macros* e o plugin `SwiftUIMacros` só existe dentro do `Xcode.app` (`error: plugin for module
'SwiftUIMacros' not found`), cuja licença não está aceita (D-12). Em vez de apontar o compilador para um plugin do Xcode
(frágil e quebra a promessa "só CLT"), o painel é **AppKit puro**:

- `NSCollectionView` horizontal (`NSCollectionViewFlowLayout`) = virtualização e reciclagem de itens nativas; cada card é
  **uma única `NSView` desenhada à mão** (`CardView.draw`), sem subviews — custo mínimo de RAM/CPU por card.
- Ganhos medidos: painel aberto = **+8,7 MB** de footprint (13,5 → 22,2 MB), muito abaixo do orçamento 3.14.1 (< 120 MB).
- `PanelModel` deixou de ser `@Observable` (macro de Observation funciona nas CLT, mas a view é AppKit): notifica por
  callback `onChange`, que só existe enquanto o painel está aberto.
- Liquid Glass (`glassEffect`) não usado: material `NSVisualEffectView .hudWindow` (o plano já prevê o fallback).

## D-14 — Painel não-ativante (3.5) e liberação ao fechar (3.14.2)

- `ClipPanel: NSPanel` `[.borderless, .nonactivatingPanel, .fullSizeContentView]`, `level = .popUpMenu`,
  `[.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]`, `canBecomeKey = true`, `canBecomeMain = false`: recebe teclado
  (busca) **sem ativar o app**; o app anterior segue ativo e o ⌘V sintético cai nele.
- Monitor da tela do mouse (`NSEvent.mouseLocation`), largura = `visibleFrame`, 300 pt, ancorado embaixo; entrada: subida
  de 20 pt em 0,14 s (`easeOut`, `animator()`), **sem animação** com Reduce Motion.
- **Fechado = só o `NSPanel` vazio**: `contentView = nil` (a `PanelContentView` com a `NSCollectionView` morre), `PanelModel.release()`
  (lista, pinboards, busca), `ThumbnailLoader.releaseMemory()` (NSCache + temporários). Os monitores de teclado/mouse e o
  observer de troca de app **só existem com o painel visível** (instalados no `show`, removidos no `hide`). Residentes:
  hotkey Carbon, timer do pasteboard, fonte de pressão de memória (dormente) e as duas fontes de sinal de dev (D-19).
- Esc / clique fora / troca de app (⌘Tab) fecham. 1ª página (40) carregada **síncrona** na abertura (um SELECT paginado
  ≈ 0,1 ms) para o primeiro frame já ter cards; thumbnails chegam depois, assíncronos.

## D-15 — Teclado: tudo num monitor local, busca é um `NSSearchField` real

- O campo de busca é um `NSSearchField` (acentos/IME/dead keys corretos — "coração"). Um único monitor local de `keyDown`
  trata ←/→ (cards), ⌘←/⌘→ (pinboards), Return/⇧Return (colar/texto puro), Esc, ⌫ (exclui o card **só se o campo está
  vazio**; ⌘⌫ sempre), ⌘Z (desfaz exclusão), ⌘F (foca/seleciona a busca). Com texto em composição (`hasMarkedText`) nada é
  interceptado. Qualquer tecla imprimível devolve o foco ao campo → "digitar já busca".
- Busca: `ClipRepository.list(query:pinboard:limit:offset:)` — FTS5 com prefixo por termo (termos em AND), `remove_diacritics`,
  filtro de pinboard combinável. Texto por **conteúdo**; imagem/PDF/documentos por **nome de arquivo e app de origem**
  (colunas já indexadas no F1). Debounce 35 ms, cancelamento da consulta anterior (`Task` + geração), consulta fora da main.

## D-16 — Colar (3.7)

- `PastePlanner` (puro, em ClipCore): `.original` = todas as UTIs, agrupadas por item e na ordem original; `.plainText` = só
  `public.utf8-plain-text` (texto exato, sem trim); sem texto, arquivos viram a lista de caminhos; sem nenhum dos dois
  (imagem/PDF/proprietário) **cai para o original** em vez de não colar nada.
- `PasteService`: lê as representações **só agora** (lazy) → escreve (`PasteboardWriter`) → `markOwnWrite` (o monitor não
  recaptura) → fecha o painel → se `AXIsProcessTrusted()`: 70 ms e **⌘V por CGEvent** (`CGEventSource(.privateState)` + flags
  explícitas: o ⇧ ainda pressionado do ⇧Return **não** vira ⇧⌘V "Colar e Ajustar Estilo"; tecla virtual 9 = V em ABNT2/QWERTY).
  Senão: o item fica copiado e há **aviso guiado** (1ª vez por execução: alerta com "Conceder permissão…" →
  `AXIsProcessTrustedWithOptions(prompt)` + deep link para Privacidade › Acessibilidade + `AccessibilityWatcher` com polling
  de 1 s **só enquanto espera** a concessão; depois disso, só um `Toast` "Copiado — aperte ⌘V").
- Exclusão com desfazer: **soft delete** (`items.deleted_at`, esquema v2) — o ⌘Z guarda só o `id` (nenhum byte em RAM, mesmo para
  itens de 200 MB); a janela de desfazer é de 30 exclusões; ao estourar, `purge` (linhas + blobs órfãos); `purgeSoftDeleted()`
  roda 30 s depois do lançamento. Copiar de novo um item "excluído" o ressuscita (dedup).

## D-17 — Thumbnails (3.14.2) e cards virtualizados

- `ThumbnailLoader`: NSCache (teto 28 MB / 120 itens, custo = bytes do bitmap) → **cache em disco** `Thumbs/<contentHash>.jpg`
  (512 px, JPEG 0,7, LRU por data de modificação, teto 200 MB, `trim` a cada 32 gravações e 30 s após o lançamento) → geração:
  - **imagem**: ImageIO `CGImageSourceCreateThumbnailAtIndex` (downsample sem decodificar o original; blobs lidos por **URL**,
    nunca materializados) + dimensões originais (arquivo `.meta` ao lado do JPEG);
  - **PDF**: arquivo `.pdf` do Finder → `QLThumbnailGenerator`; página/seleção (`com.adobe.pdf`) → hard link do blob com
    extensão `.pdf` em tmp (QuickLook precisa da extensão) → QuickLook → fallback PDFKit (1ª página);
  - **documentos** (`.docx/.pages/.xlsx/.key/.numbers`): QuickLook sobre o arquivo; sem arquivo (conteúdo de dentro do app) ou
    sem miniatura → **card genérico** (ícone do app de origem + nome/UTI + tamanho);
  - máx. 2 gerações simultâneas (`ConcurrencyGate`); falha é lembrada na sessão (não retenta a cada exibição).
- Virtualização: itens reciclados pelo `NSCollectionView`; `prepareForReuse` cancela a `Task` e solta o bitmap → só os visíveis
  (+ a margem do próprio collection view) têm imagem.
- Texto: `previewText` (≤ 2 KB) com fonte monoespaçada quando `TextHeuristics.looksLikeCode`; rich sem texto puro lê **só** o RTF
  inline (≤ 256 KB) / HTML. Card de **rich text não renderiza atributos** (negrito etc.) — mostra o texto; a formatação é
  preservada no recolar (UTIs originais). Links e cores têm card próprio (URL / swatch).

## D-18 — Pinboards, Ajustes, atalho

- Pinboards (esquema v2: `pinboards`, `pins` com `ON DELETE CASCADE`): criar (botão ＋, menu de contexto "Novo pinboard…" ou menu
  bar), fixar/desafixar pelo menu de contexto do card, chips no topo filtram o painel (combinam com a busca; ⌘←/⌘→ percorrem).
  Selo de pino nos cards. **Desvio do plano 3.9**: apagar um pinboard (confirmação) apaga só as referências — os itens
  **continuam no histórico** (a alternativa do plano apagava o conteúdo; esta é menos destrutiva). Reordenar/cor = v1.
- Atalho global: Carbon `RegisterEventHotKey` (zero dependência, sem Input Monitoring), ⇧⌘V padrão, gravador nos Ajustes
  (exige ⌘/⌃/⌥), recusa do sistema devolve o atalho anterior. `KeyboardShortcuts` não foi usado.
- Ajustes (`SettingsStore` em UserDefaults, mesmas chaves do F1): atalho, abrir no login (`SMAppService.mainApp`), pausar,
  captura universal + um interruptor por tipo (ligados por padrão), "ignorar confidencial" e "ignorar transitório/gerado",
  limite por item (10–500 MB), apps ignorados (padrões somente-leitura + os do usuário; escolhe entre os apps abertos ou um
  `.app`), **Apagar histórico** com confirmação (apaga itens, blobs, thumbnails e pins; pinboards ficam vazios).
  Mudanças valem na hora (`pipeline.settings`). Janela AppKit criada ao abrir e **liberada ao fechar**.

## D-19 — Ganhos de verificação embutidos (sem custo em repouso)

`kill -USR1 <pid>` alterna o painel pelo MESMO caminho do atalho e `kill -USR2 <pid>` roda `CLIP_BENCH_N` aberturas/fechamentos
gravando `first_frame_ms` em `CLIP_BENCH_OUT`. São **fontes de sinal do SO** (nenhum timer/polling). Existem porque, com a sessão
bloqueada (`CGSSessionScreenIsLocked`), eventos HID sintéticos não chegam a lugar nenhum e o macOS bloqueia o Apple Events
para o TextEdit — ver `docs/MANUAL-TEST-F2.md` para o que só o dono consegue exercitar.
`clip-seed` (executável de dev, fora do .app) gera 10k/50k itens mistos e mede o FTS5; `Scripts/verify-panel.sh` mede RAM e
tempo de abertura com o app instalado.

## D-20 — Assinatura estável: estado e o que falta

Nada mudou na limitação de D-06: a identidade "Clip Local Signing" existe no chaveiro dedicado mas **só vira válida depois do
"Confiar sempre"**, que exige senha/Touch ID do dono (não automatizável). O build segue **ad-hoc com requisito designado
fixo** (`designated => identifier "app.clip.mac"`). Se o TCC mantém a Acessibilidade entre rebuilds com essa assinatura
**não pôde ser verificado** (exige conceder a permissão manualmente). Comando para o dono, uma vez, num Terminal:

```sh
cd ~/overclock/clip-mac && Scripts/make-signing-cert.sh --trust && Scripts/build-app.sh
Scripts/make-signing-cert.sh --status      # confirma "existe e é VÁLIDA"
```
Depois: conceder Acessibilidade ao Clip uma vez; rebuilds seguintes usam a mesma identidade (`certificate leaf = H"…"` fixo).

## D-21 — Pendências conscientes do F2

- Snapshot de **arquivos** copiados no Finder (cópia idêntica se o original foi movido): só a URL é guardada (F1); o card de
  PDF/documento depende do arquivo ainda existir para o thumbnail. Entra com a retenção/snapshot na F3.
- Teste de 24 h ocioso, 7 dias de dogfooding, Leaks com 50k itens e itens grandes (50 MB; D-10): não rodados aqui.
- Apps de terminal/VM/RDP que remapeiam ⌘V, campos protegidos e o Slack/Electron: só o dono testa (roteiro em MANUAL-TEST-F2).

## D-22 — Assinatura estável em uso (corrige D-20)

A identidade já era válida (`make-signing-cert.sh --status`, exit 0), mas o `build-app.sh` ainda falhava com
`Clip Local Signing: no identity found` — e o app instalado continuava ad-hoc de um build antigo. **Causa:** o `codesign` só
enxerga a identidade (e a confiança dela) se o chaveiro `clip-signing.keychain-db` estiver na lista de busca do usuário;
`--keychain` sozinho não basta (`security find-identity -v` passa o chaveiro como argumento e por isso mentia). **Correção:**
o `build-app.sh` acrescenta o chaveiro à lista de busca (idempotente) antes de assinar.

Resultado verificado: `Authority=Clip Local Signing`, `codesign --verify --deep --strict` exit 0, e o requisito designado é
idêntico em dois builds seguidos:
`designated => identifier "app.clip.mac" and certificate leaf = H"b1a87f126f338883aa7c4202536d2a4f508a9b87"`.
Pendente (só o dono): conceder Acessibilidade ao Clip **uma última vez** (a assinatura mudou de ad-hoc para estável), depois
rebuildar e confirmar que ela não é pedida de novo.
