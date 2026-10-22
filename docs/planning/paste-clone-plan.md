# Plano — Clone nativo do Paste para macOS (codinome: "Clip")

Base: `paste-research.md` (out/2026). Escopo: **exclusivamente macOS (14+), 100 % local**. Sem iCloud/CloudKit/sync, sem iOS/iPad, sem Teams (decisão do dono, ajuste de escopo). **Decisão do dono (mais recente): o MVP é um programa SÓ DELE, para uso pessoal no próprio Mac, com CUSTO ZERO** — sem Apple Developer Program (US$ 99/ano), sem Developer ID, sem notarização, sem GitHub Releases/Actions/Sparkle/Homebrew/DMG; build e instalação local pelo Xcode gratuito (seção 5.2.1). **A V1 continua sendo open-source, gratuita e publicada no GitHub** (distribuição, notarização, CI e publicação ficam nas fases F4/F5). Este documento é um plano; nenhum código é escrito aqui e nenhum repositório foi criado ou publicado.

---

## 0. Premissas e decisões já tomadas

- **Prioridade nº 1 do MVP (decisão do dono): captura e histórico UNIVERSAL** — "o mais importante para o MVP é que exista a opção de ter o histórico do que foi copiado independente do tipo do dado". Qualquer tipo de pasteboard (texto, rich text/RTF/HTML, imagens, arquivos/URLs de arquivo, links, cores, PDF e tipos desconhecidos/proprietários) entra no histórico, com **todas** as representações (UTIs) de cada `NSPasteboardItem` guardadas como blob bruto para recolar com fidelidade, mesmo sem preview específico (card genérico de fallback). Continua sujeito às exceções de privacidade (concealed/transient, apps excluídos) e ao limite de tamanho configurável; é uma opção ativável/configurável por tipo nas Configurações, **ligada por padrão**.
- **Tipos de primeira classe do MVP (decisão do dono): TEXTO, IMAGEM, PDF e DOCUMENTOS** (arquivos `.docx/.pages/.xlsx/.key/.numbers` copiados no Finder **e** conteúdo copiado de dentro desses apps) têm prioridade máxima de garantia: captura sem perda, **preview próprio** (texto renderizado; thumbnail de imagem; PDF e documentos via `QuickLookThumbnailing`), **busca** e **recolar fiel no app de destino**, cada um com teste de aceite explícito (seção 7, bloco "Tipos de primeira classe"). Os demais tipos (cores, links, tipos proprietários etc.) seguem preservados de forma genérica (blob bruto + card de fallback) e **não são sacrificados** — mas não têm a mesma garantia de preview/busca no MVP. A captura universal (item nº 1) continua valendo para tudo.
  - **Confirmação do dono — o MVP é a SOMA:** os 4 tipos prioritários **+ todos os itens já mapeados no MVP** (captura universal, filtro de privacidade, painel + atalho, colar normal/texto puro, busca, pinboards básicos, menu bar/pausa/Settings mínimos). Nenhum item foi removido nem rebaixado; os 4 tipos apenas acrescentam prioridade/testes.
  - **Onde fica cada capacidade de busca:** MVP = texto pelo **conteúdo** (FTS5); imagem, PDF e documentos por **nome de arquivo + app de origem** (e título/rótulo). **v1 (explicitamente fora do MVP, se pesar):** OCR de imagem (Vision) e **texto indexado do conteúdo** de PDF (PDFKit `PDFDocument.string`) e documentos (extração via Spotlight `mdimporter`/`NSAttributedString` por formato). Se o orçamento do MVP estourar, essas indexações de conteúdo ficam na v1 sem afetar os critérios de aceite do MVP.
- **Requisito de primeira linha (decisão do dono): desempenho e eficiência — uso MÍNIMO de processador e de memória RAM.** O app roda o dia inteiro em segundo plano; precisa ser imperceptível: CPU ~0 % em repouso, RAM residente enxuta e com teto, sem wakeups desnecessários. Vale desde o MVP, com metas numéricas, técnicas, orçamento por fase e critérios de aceite mensuráveis na **seção 3.14** (e itens 5, 5b–5f da seção 7). Não muda nenhuma outra decisão (MVP pessoal R$ 0, macOS-only, 100 % local, histórico universal nº 1, 4 tipos de primeira classe, V1 open-source).
- Alvo: macOS 14 (Sonoma) como piso de deployment, com visual Liquid Glass opcional em macOS 26 (`#available`). **O MVP é testado apenas no macOS instalado no Mac do dono** (não se exige validar em 14/15/26); a matriz 14/15/26 passa a ser requisito da V1.
- **MVP pessoal, custo R$ 0 (decisão do dono)**: uso exclusivo do dono no próprio Mac; compilado e instalado via Xcode gratuito; repositório = **git local** (ou repo **privado gratuito** no GitHub, opcional). Nada de conta paga, certificado pago, CI, release ou servidor no MVP.
- **V1 open-source, gratuita e sem cobrança** (não faz parte do MVP): código público no GitHub, binários gratuitos em GitHub Releases. Sem licença paga, paywall, trial, assinatura, conta ou ativação de qualquer tipo; nenhum código de licenciamento no app. Monetização (doações/GitHub Sponsors) é opcional e não afeta o app.
- **MVP (pessoal): sem distribuição** — build local pelo Xcode, assinatura "Sign to Run Locally"/ad-hoc, Apple ID gratuito (Personal Team) ou certificado autoassinado estável, `.app` copiado para `/Applications` (seção 5.2.1). **V1: Developer ID + notarização** (sem sandbox) via GitHub Releases (DMG) com atualizações Sparkle; App Store como trilha secundária (v2, opcional) com variante sandboxed. Justificativa na seção 5.
- Paridade de **UX**, não de código/identidade: nome, ícone, textos e assets próprios (não copiar marca do Paste). Num repositório público isso importa mais: nenhum trecho de código, asset ou texto do Paste entra no repo.
- Privacidade first: armazenamento 100 % local (sem iCloud, sem servidor próprio, sem rede no núcleo do app). Por ser open-source, a promessa é **auditável**: o código de captura/armazenamento é público e o único tráfego de rede aceito é o de atualização Sparkle (appcast no GitHub; **só na V1** — o MVP não tem rede alguma) e, opcionalmente, o de preview de link (v1), ambos desativáveis.
- Licença OSS recomendada: **MIT** (justificativa na seção 5.4); decisão final do dono no anexo.
- **Custo: MVP = R$ 0** (Xcode gratuito, sem Apple Developer Program). O Apple Developer Program (US$ 99/ano) só entra na **V1**, quando houver distribuição pública assinada/notarizada; é o único custo fixo previsto e só se o dono decidir publicar.

---

## 1. Escopo e paridade de funcionalidades

Legenda: **MVP** = primeira versão utilizável por você no dia a dia · **v1** = lançamento público · **v2** = pós-lançamento.

| # | Feature do Paste | Como implementar | Prioridade |
|---|---|---|---|
| 1 | **Captura e histórico UNIVERSAL, independente do tipo** (texto, rich text/RTF/HTML, imagens, arquivos/URLs de arquivo, links, cores, PDF e qualquer tipo desconhecido/proprietário de apps — Figma, Excel, Keynote, Xcode etc.) — **item nº 1 do MVP** | `ClipboardMonitor`: timer de polling em `NSPasteboard.general.changeCount` (~0,4 s, tolerância 0,1 s); para **cada** `NSPasteboardItem` lê **todos** os `types` e guarda cada UTI como `ClipRepresentation` (bytes brutos, inline ≤ 64 KB ou blob em disco), sem descartar tipos que o app não entende; `ContentExtractor` só **deriva** preview/`kind`/`previewText` (best effort) e, sem preview específico, cai no `kind = other` com card genérico (ícone do app de origem + UTI principal + tamanho). Recolar escreve de volta todas as UTIs originais. Captura universal configurável por tipo nas Configurações (ligada por padrão); respeita `PrivacyFilter` e limite de tamanho | **MVP (nº 1)** |
| 1a | **Texto — tipo de primeira classe** (copiado de Safari, Notes, Xcode, Slack etc.; plain + rich) | Captura de `public.utf8-plain-text` + `public.rtf`/`public.html` juntos; card renderiza o texto (atributos preservados para rich, monoespaçado para código); `previewText` ≤ 2 KB indexado no FTS5 (busca pelo **conteúdo**); recolar reescreve todas as UTIs (rich fiel) ou só `.string` (⇧Return) | **MVP (garantia máxima)** |
| 1b | **Imagem — tipo de primeira classe** (copiada do Preview, Safari, screenshot ⌃⇧⌘4, Figma) | `public.png/tiff/jpeg/heic` brutos em blob + thumbnail 512 px (ImageIO) no card; busca por **nome de arquivo (quando existir) e app de origem**; recolar reescreve as UTIs originais (TIFF+PNG etc., mesma ordem) | **MVP (garantia máxima)**; OCR do conteúdo = **v1** |
| 1c | **PDF — tipo de primeira classe** (página/seleção copiada do Preview/Safari **e** arquivo `.pdf` copiado no Finder) | Dois caminhos: (i) `com.adobe.pdf` bruto em blob; (ii) `public.file-url` de `.pdf` guardando URL + bookmark + metadados (nome, tamanho). Card com thumbnail da 1ª página via **`QuickLookThumbnailing`** (`QLThumbnailGenerator`), com fallback PDFKit; busca por **nome de arquivo e app de origem**; recolar reescreve as UTIs/URLs originais | **MVP (garantia máxima)**; texto indexado do PDF = **v1** |
| 1d | **Documentos — tipo de primeira classe** (`.docx/.pages/.xlsx/.key/.numbers` copiados no Finder **e** trechos/objetos copiados de dentro de Pages, Word, Excel, Keynote, Numbers) | Arquivo: `public.file-url` (URL + bookmark + nome + UTI do documento + tamanho; **opção "guardar snapshot do arquivo" ligada por padrão para ≤ limite configurável** para sobreviver a arquivo movido/apagado). Conteúdo de dentro dos apps: **todas as UTIs proprietárias** (`com.apple.iWork.*`, `com.microsoft.Word.*`, `com.microsoft.Excel.*`, RTFD, HTML, TSV) como blob bruto. Card com thumbnail via `QuickLookThumbnailing` (arquivo) ou ícone do app + `previewText` (trecho); busca por **nome de arquivo e app de origem**; recolar fiel no app de destino | **MVP (garantia máxima)**; texto indexado de documentos = **v1** |
| 2 | Histórico ilimitado | Persistência em SwiftData/SQLite + blobs em disco; sem teto de contagem, só de espaço opcional | MVP |
| 3 | Retenção configurável (1 dia/1 sem/1 mês/1 ano/sempre; pinados isentos) | `RetentionService` agendado (launch + a cada hora); confirmação ao reduzir; "Erase History" | v1 (MVP: só "sempre" + apagar tudo) |
| 4 | Pausar captura (⌘T, menu bar, duração) | Flag em `CaptureController`; menu bar `NSStatusItem`; timer de retomada | MVP (duração: v1) |
| 5 | Painel carrossel na base da tela, abre no display ativo | `NSPanel` não-ativante, `.nonactivatingPanel`, nível `.statusBar`/`.popUpMenu`, frame calculado por `NSScreen` sob o cursor; conteúdo SwiftUI via `NSHostingView` | MVP |
| 6 | Cards com preview, app de origem (ícone/cor), hora | `ClipCardView` por tipo — **MVP, primeira classe: `TextCardView` (texto renderizado), `ImageCardView` (thumbnail), `PDFCardView` e `DocumentCardView` (thumbnail `QuickLookThumbnailing` + nome do arquivo)**; link e cor são v1 (no MVP caem no card genérico/texto) **+ `GenericClipCardView` de fallback para qualquer tipo sem preview** (ícone do app de origem + tipo/UTI legível + tamanho); ícone via `NSWorkspace`/bundle id; cor dominante do ícone | MVP |
| 7 | Altura ajustável + Compact Mode | Handle de resize na borda superior; abaixo de limiar → layout compacto; persiste em `UserDefaults` | v1 |
| 8 | Atalho global mostrar/ocultar (⇧⌘V, configurável) | Biblioteca `KeyboardShortcuts` (sindresorhus) ou Carbon `RegisterEventHotKey` (não exige permissão) | MVP |
| 9 | Colar no app ativo (Return, Direct Paste) | Escrever representações no `NSPasteboard`, fechar painel, devolver foco ao app anterior, `CGEvent` ⌘V (exige Acessibilidade); fallback: só copiar e avisar | MVP |
| 10 | Colar como texto puro (⇧Return, ⇧⌘1–9) | Escrever só `.string` no pasteboard (sem RTF/HTML) | MVP |
| 11 | Quick Paste ⌘1–9 | Mapear teclas aos 9 primeiros cards visíveis; badge numérico | v1 |
| 12 | Navegação por teclado (←/→, ⌘↑/↓, ⇧← →, ⌘A, Esc, Delete, ⌘Z) | `onKeyPress`/`NSEvent` local monitor no painel; `UndoManager` para exclusões | MVP (básico) / v1 (completo) |
| 13 | Busca (⌘F) | Campo de busca no painel; FTS5 (SQLite) sobre texto/rótulo/app/URL **e nome de arquivo** (`fileName`); debounce 120 ms. **MVP:** texto pelo conteúdo; imagem/PDF/documentos por nome de arquivo + app de origem | MVP |
| 14 | Power Search: filtros por tipo, app, data; OCR em imagens | Tokens de filtro (chips) → predicados; OCR com **Vision** (`VNRecognizeTextRequest`) em background, resultado indexado no FTS | v1 (filtros) / v1 (OCR de imagem **e texto indexado de PDF/documentos** — fora do MVP; ver seção 0 e 3.10) |
| 15 | Filtro por pinboard + Jump to History | Predicado `pinboardID`; ação "Mostrar no histórico" rola até o item (índice por `createdAt`) | v1 |
| 16 | Pinboards (nomeados, coloridos, reordenáveis, ⇧⌘N, ⌘←/→) | Entidade `Pinboard` + relação com `ClipItem` (N:N); abas no topo do painel; drag-and-drop de reorder | MVP (criar/fixar) / v1 (cor, reorder, atalhos) |
| 17 | Fixar via menu de contexto, multi-seleção | Menu de contexto SwiftUI; seleção múltipla com Shift/⌘ | MVP |
| 18 | Paste Stack (⇧⌘C, colar sequencial, inverter) | `PasteStackController`: modo ativo → itens copiados vão a uma fila (não ao histórico normal, ou ambos); ⌘V global interceptado via `CGEventTap` (Acessibilidade/Input Monitoring) cola o próximo | v1 |
| 19 | Quick Look (Espaço; o **thumbnail** de PDF/documentos via `QuickLookThumbnailing` já é MVP, só o painel `QLPreviewPanel` é v1) | `QLPreviewPanel` para arquivos/imagens/PDF; texto/links → arquivo temporário; ⌘O abre | v1 |
| 20 | Cores (hex → swatch) | Detector por regex (`#RRGGBB`, 6 dígitos com letra A–F; **não** numéricos puros); `ColorCardView` | v1 |
| 21 | Preview de link (título, favicon, thumbnail) + navegador embutido | `LinkPresentation` (`LPMetadataProvider`); `WKWebView` no preview | v1 |
| 22 | Edição (⌘E), renomear/rótulo (⌘R), novo item (⌘N) | Editor de texto em sheet/popover; rótulo vira campo `title` indexado | v1 |
| 23 | Edição de imagem: rotação, seletor de cor | `CGImage` transforms; `NSColorSampler` | v2 |
| 24 | Exclusão de apps + conteúdo transitório/confidencial | `PrivacyFilter` lê `NSWorkspace.frontmostApplication` + types `org.nspasteboard.ConcealedType/TransientType/AutoGeneratedType`; lista de bundle ids ignorados (1Password, Senhas, Keychain pré-carregados) | **MVP** |
| 25 | Esconder durante compartilhamento de tela | `NSWindow.sharingType = .none` (opção "Show during screen sharing") | v1 |
| 26 | Sync iCloud (Mac/iPhone/iPad) | — | **Fora de escopo** (app 100 % local) |
| 27 | Share extension / Action extension | Extensão macOS "Enviar para Clip" | v2 |
| 28 | Shortcuts / App Intents (buscar, criar, fixar) | `AppIntents`: `SearchClipsIntent`, `AddClipIntent`, `PinClipIntent`, `AppEntity` para ClipItem/Pinboard | v1 |
| 29 | Menu bar com Pause e ajustes | `NSStatusItem` + menu; `MenuBarExtra` | MVP |
| 30 | Ajustes (⌘,) incl. atalhos configuráveis, retenção, privacidade, login item | `Settings` scene; `SMAppService.mainApp` para abrir no login | MVP (mínimo) / v1 |
| 31 | Paste MCP (servidor MCP local) | Binário helper `clipmcp` (stdio) que consulta o banco via XPC/socket local; ferramentas: `search_history`, `get_item`, `save_item`, `list/create_pinboard`; permissão por ferramenta + revogação | v2 |
| 32 | Intelligent Clipboard (próximo item sugerido por modelo local) | Apple Foundation Models (macOS 26) com fallback heurístico (app destino + recência); opt-in | v2 |
| 33 | Apple Intelligence: reescrever texto | Writing Tools nativo no editor (`NSTextView` com `writingToolsBehavior`) | v2 |
| 34 | Pinboards compartilhados / Teams | — (dependia de CloudKit) | **Fora de escopo** |
| 35 | iPhone/iPad/Vision, Paste Keyboard, widgets iOS | — | **Fora de escopo** (somente macOS) |

---

## 2. Stack recomendada

| Camada | Escolha | Por quê |
|---|---|---|
| Linguagem | **Swift 6** (modo de concorrência estrita gradual) | Nativo, `async/await`, actors para isolar captura e banco |
| UI principal | **SwiftUI** (macOS 14 target) | Cards, listas, animações, Settings; velocidade de iteração |
| UI de baixo nível | **AppKit** onde SwiftUI não alcança | `NSPanel` não-ativante, `NSStatusItem`, `NSEvent` monitors, `QLPreviewPanel`, foco/ativação, `NSPasteboard`, `NSScreen` |
| Persistência | **Core Data** (`NSPersistentContainer`, store SQLite local) ou SwiftData | Veredito: **Core Data** — sem CloudKit, o ganho de SwiftData é só ergonomia; Core Data é mais maduro em coleções muito grandes, migrações e convivência com FTS5. Se a equipe preferir SwiftData, isolar atrás do protocolo `ClipRepository` para poder trocar |
| Busca | **SQLite FTS5** em tabela espelho (via GRDB.swift **ou** `sqlite3` direto no mesmo arquivo) | `NSPredicate CONTAINS` não escala para centenas de milhares de itens; FTS5 dá prefix/ranking |
| Blobs | Arquivos em `Application Support/Clip/Blobs/<sha256[0:2]>/<sha256>` | Mantém o banco pequeno; dedup por hash; backup simples (copiar a pasta) |
| Atalho global | `KeyboardShortcuts` (SPM) | UI de gravação de atalhos pronta, usa Carbon (sem permissão) |
| Injeção de ⌘V | `CGEvent` + `AXIsProcessTrusted` | Padrão de mercado para clipboard managers |
| OCR | **Vision** | Local, rápido, offline |
| Links | **LinkPresentation** | Metadados oficiais |
| Atualizações (**V1 — fora do MVP**; no MVP reinstala-se o `.app` compilado) | **Sparkle 2**, apontando para um `appcast.xml` servido pelo GitHub (GitHub Pages ou asset do Release) e DMGs em **GitHub Releases**; assinatura EdDSA do update com chave privada em GitHub Secrets | Padrão para apps fora da App Store; sem servidor próprio |
| Licenciamento/pagamento | **Nenhum** (removido: app gratuito, sem paywall, sem chave de licença, sem StoreKit/Paddle) | Decisão do dono: V1 open-source e gratuita |
| Dependências | Somente libs com licença permissiva compatível (MIT/BSD/Apache-2.0: Sparkle, KeyboardShortcuts, GRDB); versões fixadas em `Package.resolved` | Compatibilidade com a licença do projeto e supply chain |
| IA local (v2) | Foundation Models (macOS 26) / MLX opcional | Offline e privado |
| MCP (v2) | SDK MCP Swift (`modelcontextprotocol/swift-sdk`) ou helper mínimo JSON-RPC stdio | |
| Testes | XCTest + Swift Testing; `XCUITest` para painel; snapshot tests (opcional) | |
| Desempenho (ver 3.14) | **Instruments** (Time Profiler, Allocations, Leaks, Energy Log, System Trace), **XCTest `XCTMetric`** (`XCTClockMetric`, `XCTCPUMetric`, `XCTMemoryMetric`, `XCTStorageMetric`) via `measure(metrics:)`, Activity Monitor, `footprint`/`vmmap`/`leaks` | Tudo gratuito e local (custo R$ 0); sem frameworks de terceiros pesados — dependências limitadas a KeyboardShortcuts (e GRDB, só se justificado) |
| CI/CD (**V1 — fora do MVP**; no MVP: `xcodebuild test` local) | GitHub Actions macOS runner: build + testes em todo PR; em tag `v*`: archive, assinar, notarizar (`notarytool`), gerar DMG, publicar em GitHub Releases e atualizar appcast | Segredos de assinatura em GitHub Secrets (ver 5.2) |
| Distribuição extra (**V1**) | Homebrew cask (`brew install --cask clip`) em tap próprio ou PR ao `homebrew-cask` | Opcional; o cask apenas aponta para o DMG notarizado do Release |

---

## 3. Arquitetura

### 3.1 Visão geral

```
┌────────────────────────────────────────────────────────────────┐
│ App (LSUIElement = YES — agente, sem Dock; menu bar + painel)  │
│                                                                │
│  ClipboardMonitor ──► PrivacyFilter ──► ContentExtractor       │
│        (actor)           (apps/types)     (tipos → ClipItem)   │
│                                              │                 │
│                                              ▼                 │
│                                    Deduplicator ──► Repository │
│                                                     (Core Data │
│                                                      + FTS5    │
│                                                      + Blobs)  │
│                                                         │      │
│  HotkeyManager ─► PanelController ◄── ViewModels ◄──────┘      │
│                    (NSPanel + SwiftUI)                         │
│                         │                                      │
│  PasteService ◄─────────┘   PasteStackController             │
│  (pasteboard + CGEvent)                                        │
└────────────────────────────────────────────────────────────────┘
        ▲ XPC/socket local                 ▲ App Intents
   clipmcp (helper v2)                  Shortcuts / Spotlight
```

### 3.2 Monitoramento do NSPasteboard

- Não existe notificação de mudança do pasteboard; usar **polling de `changeCount`** (barato: um inteiro). Intervalo-base 0,4 s (configurável 0,2–1 s) com **adaptação** (ver 3.14: alonga em inatividade/Low Power/tela bloqueada, volta ao base após atividade), `Timer`/`DispatchSourceTimer` com `tolerance`/`leeway` (≥ 25 % do intervalo) em fila `.utility` — nunca no main thread; **só ler o conteúdo quando `changeCount` mudar**.
- Ao mudar:
  1. Capturar `frontmostApplication` (bundle id, nome, ícone) **no instante da detecção** (melhor aproximação da origem; documentar que não é 100% exata).
  2. `PrivacyFilter`: descartar se app em blocklist, se tipos `org.nspasteboard.ConcealedType`/`TransientType`/`AutoGeneratedType`/`com.agilebits.onepassword`/`de.petermaurer.TransientPasteboardType` presentes (conforme opções do usuário), se captura pausada, ou se Paste Stack decide desviar.
  3. Ignorar a própria escrita (marcar com tipo privado `app.clip.self` ao colar/copiar, ou comparar `changeCount` registrado após escrita própria).
  4. Ler **todas** as representações de **todos** os `pasteboardItems` (um copy pode ter vários itens, cada um com vários types) — inclusive UTIs dinâmicas (`dyn.*`) e proprietárias (ex.: `com.figma.*`, `com.microsoft.Excel.*`, `com.apple.keynote.*`, `com.apple.dt.*`); nenhuma UTI é descartada por ser desconhecida, apenas por regra explícita do usuário (config por tipo) ou de privacidade. Guardar a ordem dos types e o agrupamento por item para recolar idêntico.
  5. Passar a `ContentExtractor` → `ClipItem` (deriva `kind`/preview best effort; falhou ou desconhecido → `kind = other`, o dado bruto já está guardado).
- Pitfalls: itens com *promises* (`NSFilePromiseProvider`, dados lazy) — ler com tempo limite e fora do main; limitar tamanho (ex.: ignorar > 200 MB, configurável; acima do limite, em vez de perder o item silenciosamente, guardar as representações que cabem e marcar `isTruncated`, ou só os metadados, conforme a opção); coalescer cópias muito rápidas (debounce 50 ms).
- macOS 15.4+/26 introduz o aviso de privacidade de acesso ao pasteboard (`NSPasteboard.accessBehavior`/alertas "app acessou área de transferência"). **Risco real**: verificar o comportamento final nos macOS 26.x e prever UX de onboarding (a API `detect` de padrões em `NSPasteboard` pode ajudar a evitar leitura desnecessária).

### 3.3 Modelo de dados

**Entidades (Core Data / SwiftData):**

```
ClipItem
  id: UUID
  createdAt: Date        // 1ª captura
  lastUsedAt: Date       // última vez colado/recopiado (move para frente)
  useCount: Int
  kind: Enum { text, richText, image, file, document, link, color, pdf, mixed, other }  // `text/richText/image/pdf/document` = tipos de primeira classe do MVP (preview próprio + busca + teste de recolar); `other` = tipo desconhecido/proprietário → card genérico; kind é só derivado p/ preview, nunca filtra a captura
  primaryUTI: String?    // UTI "principal" (primeira/mais rica) p/ rótulo do card genérico
  isTruncated: Bool      // true se alguma representação excedeu o limite de tamanho e não foi guardada por inteiro
  title: String?         // rótulo (⌘R)
  previewText: String?   // até ~2 KB para card e FTS (texto: conteúdo; trecho de documento: texto derivado)
  fileName: String?      // nome(s) do(s) arquivo(s) copiado(s) (imagem/PDF/documento) — indexado no FTS5 no MVP
  fileUTI: String?       // UTI do arquivo (com.adobe.pdf, org.openxmlformats.wordprocessingml.document, com.apple.iwork.pages.sffpages…)
  thumbnailHash: String? // thumbnail em cache (QuickLookThumbnailing/ImageIO), descartável e regenerável
  contentIndexStatus: Enum { none, pending, done, failed }  // v1: OCR de imagem / texto de PDF e documentos; no MVP fica `none`
  contentHash: String    // SHA-256 normalizado (dedup)
  sourceAppBundleID: String?
  sourceAppName: String?
  byteSize: Int64
  isPinned (derivado de pinboards)  
  ocrText: String?
  representations: [ClipRepresentation]  (1:N, cascade)
  pinboards: [Pinboard] (N:N via PinboardEntry com order)

ClipRepresentation       // UMA linha por (NSPasteboardItem, UTI): TODAS as UTIs são guardadas, conhecidas ou não
  itemIndex: Int         // índice do NSPasteboardItem de origem (copy com vários itens)
  typeOrder: Int         // posição da UTI dentro do item (preserva a ordem original ao recolar)
  uti: String            // public.utf8-plain-text, public.rtf, public.html, public.png, public.file-url, com.figma.*, dyn.*…
  inlineData: Data?      // ≤ 64 KB inline (bytes brutos, sem conversão)
  blobHash: String?      // aponta para arquivo em Blobs/ (maior que o limiar)
  byteSize: Int64

Pinboard
  id, name, colorHex, sortOrder, createdAt
  entries: [PinboardEntry(itemID, order)]

IgnoredApp  { bundleID, name }
Setting     (UserDefaults, não no banco)
```

**Por tipo de conteúdo:**

| Tipo | Detecção (ordem de prioridade) | Representações guardadas | Card/preview |
|---|---|---|---|
| Arquivo(s) genérico(s) | `public.file-url` (não PDF/imagem/documento) | URLs (security-scoped bookmark se sandbox) + nome/ícone/tamanho; não copia o conteúdo do arquivo | ícone do arquivo + nome(s) |
| **Documento (arquivo)** — 1ª classe | `public.file-url` cuja UTI conforma a `.docx/.doc/.pages/.xlsx/.numbers/.key/.pptx` etc. | URL + bookmark + `fileName`/`fileUTI`/tamanho **+ snapshot do arquivo em blob** (≤ limite configurável, ligado por padrão) + todas as UTIs originais (inclui ícone/`NSFilenamesPboardType` legados) | thumbnail `QLThumbnailGenerator` do arquivo + nome |
| **Documento (conteúdo de dentro do app)** — 1ª classe | UTIs proprietárias/RTFD/HTML de Pages, Word, Excel, Keynote, Numbers (`com.apple.iWork.*`, `com.microsoft.*`, `com.apple.flat-rtfd`, `public.html`, TSV) | **todas** as UTIs como blob bruto, na ordem e agrupamento originais; `previewText` derivado do texto quando houver | ícone do app de origem + trecho (`previewText`) ou thumbnail da seleção quando existir imagem (`public.tiff/png`) |
| **Imagem** — 1ª classe | `public.png/tiff/jpeg/heic` (sem file-url); imagem como arquivo (`file-url` de imagem) também | original (todas as UTIs de imagem) em blob + thumbnail 512 px (para card); para arquivo, URL + snapshot | thumbnail + dimensões |
| Cor | string que casa regex de hex (regra do Paste) ou `com.apple.cocoa.pasteboard.color` | string + RGBA | swatch + hex |
| Link | `public.url` ou string que valida como URL única `http(s)` | URL + metadados (título, favicon, thumb) via LP, cache em blob | título + favicon + domínio |
| Rich text | `public.rtf`/`public.html`/`com.apple.flat-rtfd` | RTF/HTML + `.string` derivado | texto formatado (atributos) |
| **Texto** — 1ª classe | `public.utf8-plain-text` | UTF-8 (+ RTF/HTML quando acompanham) | texto renderizado (primeiras linhas, atributos de rich text, monoespaçado se parecer código) |
| **PDF** — 1ª classe | `com.adobe.pdf` (página/seleção copiada) **ou** `public.file-url` de `.pdf` (arquivo no Finder) | PDF bruto em blob; arquivo: URL + bookmark + snapshot (≤ limite) + `fileName` | miniatura da 1ª página via `QuickLookThumbnailing` (fallback PDFKit) + nome + nº de páginas |
| Misto | vários itens | todas | card combinado |
| **Desconhecido/proprietário (fallback universal)** | qualquer pasteboard que não casou acima, ou cujo `ContentExtractor` falhou (Figma, Excel, Keynote, Xcode, tipos `dyn.*`) | **todas as UTIs como blob bruto** (bytes inalterados) | `GenericClipCardView`: ícone do app de origem + tipo (UTI legível) + tamanho |

**Regra dos tipos de primeira classe:** cada um dos quatro (texto, imagem, PDF, documentos) precisa de (1) detecção determinística em `ContentExtractor` (ordem de prioridade acima), (2) card próprio com thumbnail/preview gerado em background (`QuickLookThumbnailing` para PDF/documentos-arquivo, ImageIO para imagem), (3) indexação FTS5 (MVP: conteúdo do texto; `fileName` + `sourceAppName` + `title` para imagem/PDF/documentos), (4) teste automatizado de recolagem fiel (UTIs idênticas e na mesma ordem) e (5) teste manual no app de destino (seção 7). Falha de thumbnail nunca bloqueia a captura: cai no ícone do tipo e regenera depois.

**Regra de fidelidade:** o `ClipItem` é sempre definido pelo conjunto bruto de `ClipRepresentation`s; `kind`/preview são derivados e descartáveis (podem ser recalculados). Recolar (`PasteService`) reescreve **todas** as UTIs, na ordem e agrupamento originais, e não depende de `kind`. Dedup (3.4) é sobre o conjunto bruto, não só sobre o preview.

### 3.4 Armazenamento, deduplicação e limites

- **Armazenamento bruto universal**: toda UTI de todo `NSPasteboardItem` vira um `ClipRepresentation` com os bytes originais (inline ≤ 64 KB, senão blob em `Blobs/`). Nada é convertido nem descartado por ser desconhecido; só `PrivacyFilter`, a configuração por tipo e o limite de tamanho excluem conteúdo. Representações de tipos proprietários são opacas para o app mas recoladas intactas.
- **Dedup**: `contentHash` = SHA-256 do conteúdo canônico (texto normalizado NFC + trim; bytes da imagem; lista de paths ordenada; para `other`/misto, hash ordenado de `(uti, bytes)` de todas as representações). Se o hash já existe: **não criar novo**, só atualizar `lastUsedAt`/mover para a frente (comportamento similar ao Paste Stack: copiar duplicado remove entrada anterior). Opção: manter o `createdAt` original.
- **Limiar inline**: ≤ 64 KB no banco; acima → blob em disco (sharding por 2 chars do hash).
- **Thumbnails** gerados em background (`CGImageSourceCreateThumbnailAtIndex`), cache separado e descartável.
- **Configurações da captura universal** (Settings → Captura): chave mestra "Guardar histórico de qualquer tipo de dado" (**ligada por padrão**) + interruptores por tipo (texto, rich text, imagens, arquivos, links, cores, PDF, outros/desconhecidos), todos ligados por padrão (texto, imagens, **PDF e documentos** são os quatro tipos de primeira classe; "arquivos" genérico e "outros" cobrem o resto; **snapshot de arquivos de documento/PDF** também configurável com limite de tamanho). Desligar "outros/desconhecidos" faz o monitor ignorar itens cujo único conteúdo é de tipo não reconhecido. Exceções de privacidade (3.11) e apps excluídos prevalecem sobre qualquer interruptor.
- **Limites**: tamanho máximo por item (padrão 200 MB, configurável; item acima do limite segue a política de 3.2: guardar parcial com `isTruncated` ou só metadados); orçamento de disco opcional com aviso; "histórico ilimitado" é o padrão, mas o gargalo prático é espaço — mostrar uso em Ajustes.
- **Retenção**: job `RetentionService` apaga itens não-pinados mais velhos que o período; blobs órfãos limpos por *garbage collection* (refcount via hash).
- **Exclusão**: exclusão real (apaga linha + blob órfão) com janela de desfazer em memória (⌘Z); compactação/VACUUM periódica.
- **Backup/integridade**: WAL do SQLite; migrações versionadas; export JSON (v1) opcional.

### 3.5 Painel flutuante (carrossel inferior)

- `ClipPanel: NSPanel` com `styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView]`, `level = .popUpMenu` (ou `.statusBar`), `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]`, `hidesOnDeactivate = false`, `isMovable = false`, `backgroundColor = .clear`, `hasShadow = true`; `becomesKeyOnlyIfNeeded`/override `canBecomeKey = true` para receber teclado (necessário para busca) **sem ativar o app** (manter o app anterior como ativo → o ⌘V cai no app certo).
- Posicionamento: `NSScreen` que contém `NSEvent.mouseLocation`; frame = largura total da `visibleFrame`, altura configurável (padrão ~300 pt), ancorado embaixo; animação de subida (transform/opacity, <250 ms, respeita Reduce Motion).
- Conteúdo: `NSHostingView` com SwiftUI: topo = barra (busca, chips de filtro, abas de pinboards, menu); corpo = `ScrollView(.horizontal)` + `LazyHStack` de cards, **mais recente à esquerda**; virtualização via `LazyHStack` + paginação de 50–100 itens do repositório (cursor por `lastUsedAt`).
- Visual: material `NSVisualEffectView`/`.regularMaterial`; Liquid Glass (`glassEffect`) em macOS 26 com fallback; cores do app de origem na barra superior de cada card.
- Foco/teclado: monitor local `NSEvent.addLocalMonitorForEvents(.keyDown)` mapeando atalhos do painel; `Esc` fecha; clique fora fecha (monitor global de `leftMouseDown`).
- Múltiplos monitores e Spaces/fullscreen: testar `fullScreenAuxiliary`.
- Fechar → restaurar o app anterior se necessário (`NSRunningApplication.activate` apenas quando o painel precisou virar key).

### 3.6 Atalho global

- Padrão ⇧⌘V (conflito com "Colar e Ajustar Estilo" em muitos apps — Paste usa o mesmo; manter e permitir troca). Gravador via `KeyboardShortcuts`. Atalhos separados: Paste Stack (⇧⌘C), pausa (⌘T no painel), pinboards.
- Implementação por Carbon `RegisterEventHotKey` — **não** exige permissão de Input Monitoring.

### 3.7 Colar no app ativo

Fluxo de `PasteService.paste(item, plain: Bool)`:
1. Guardar `NSWorkspace.shared.frontmostApplication` **antes** de mostrar o painel (`previousApp`).
2. Reescrever o pasteboard: `clearContents()` + `writeObjects`/`setData` para todas as representações (ou só `.string` se texto puro); marcar `app.clip.self` para o monitor ignorar.
3. Fechar painel com animação rápida.
4. Se `AXIsProcessTrusted()`: pequena espera (~50–80 ms) e postar `CGEvent` keyDown/keyUp de **V** com flag `.maskCommand` para `.cgSessionEventTap`/`.cghidEventTap`.
5. Se não confiável: manter item no pasteboard e mostrar notificação "Pressione ⌘V" + CTA para conceder Acessibilidade.
- Onboarding de permissão: `AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt: true])` + deep link `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`; detectar a concessão por polling leve e reagir sem reiniciar.
- Casos de borda: apps de terminal/remote desktop/VMs (⌘V remapeado), campos protegidos, `NSTextView` sem foco; documentar limitações.
- Imagens/arquivos: escrever os UTIs originais para o destino aceitar corretamente.

### 3.8 Paste Stack

- `⇧⌘C` alterna modo. Ativo: `ClipboardMonitor` desvia novas cópias para `StackItem[]` (ordem FIFO) e mostra uma HUD/aba "Stack" no painel (ou mini-painel flutuante).
- `⌘V` global: `CGEventTap` (ou `NSEvent.addGlobalMonitor` — este só observa, não consome) para **interceptar e substituir**: consome o ⌘V original, escreve o próximo item da pilha no pasteboard e reinjeta ⌘V. Exige Acessibilidade (tap ativo). Sem tap: fallback = botão/atalho do app que cola o próximo.
- Inverter ordem, remover item, copiar duplicado remove o anterior, esvaziar ao terminar ou sair do modo (opção: converter pilha em pinboard).
- Item colado sai da pilha; quando vazia, avisa e sai do modo (configurável).

### 3.9 Pinboards

- Abas coloridas no topo do painel; drag de card → aba (copia a referência, não o conteúdo); reordenar com `onMove`.
- Itens fixados **isentos de retenção**; apagar pinboard apaga entradas (com confirmação); itens continuam no histórico se também não fixados em outro lugar (decisão: a doc do Paste diz que apagar pinboard apaga os itens — replicar com confirmação clara).
- Atalhos: ⇧⌘N novo, ⌘←/→ navegar.

### 3.10 Busca e filtros

- **Escopo da busca por tipo — MVP:** texto → pelo **conteúdo** (`previewText`; texto longo indexado até o limite configurável); imagem, PDF e documentos → por **`fileName`, `sourceAppName` e `title`** apenas. **v1 (declarado fora do MVP):** OCR de imagem (Vision → `ocrText`), texto indexado de PDF (PDFKit) e de documentos (extração por formato) via a fila de background abaixo; `contentIndexStatus` registra o andamento. Se o MVP apertar, essas três indexações ficam na v1 sem alterar os critérios de aceite do MVP.
- FTS5 com colunas: `title`, `previewText`, `fileName`, `ocrText`, `sourceAppName`, `url`. Tokenizer `unicode61 remove_diacritics 2` + prefixo.
- Linguagem de filtro: chips estruturados (tipo, app, data, pinboard) + texto livre; sugestões à medida que digita.
- Debounce, cancelamento de busca anterior (`Task` cancelável), paginação por cursor.
- OCR: fila de background com baixa prioridade; reindexa quando termina; flag `ocrStatus`.
- "Jump to History": navegar até o item no timeline completo (limpando filtros) via `ScrollViewReader`.

### 3.11 Privacidade e exclusão de apps

- Lista de apps ignorados (UI para adicionar `.app` por seletor ou do menu de apps em execução); defaults: Senhas (`com.apple.Passwords`), 1Password, Bitwarden, KeePassXC, Keychain Access, Dashlane, LastPass.
- Opções: "ignorar conteúdo transitório" e "ignorar conteúdo confidencial" (convenção nspasteboard.org) — **on por padrão**.
- Heurística extra opcional: padrões de segredo (tokens, chaves privadas, cartões via Luhn) com "não salvar / salvar mas ocultar / avisar".
- Nunca registrar conteúdo em logs; `os_log` com `privacy: .private`.
- "Esconder no compartilhamento de tela": `sharingType = .none`.
- Itens sensíveis: exclusão segura (apagar blob + vacuum); opção de TTL curto para itens detectados como sensíveis.
- Dados nunca saem da máquina: sem iCloud, sem telemetria de conteúdo; (opcional) criptografia em repouso do banco/blobs com chave no Keychain (v2).
- Cuidar: navegadores vazam senhas copiadas sem marcador (como o próprio Paste avisa) → documentar.

### 3.12 Sync iCloud — FORA DE ESCOPO

Não há sync, CloudKit nem iOS/iPad. Todo o armazenamento é local (Core Data/SQLite + blobs em `Application Support`). Consequências: sem entitlements de iCloud/push, sem tombstones, sem resolução de conflitos; backup do usuário via Time Machine; export/import JSON local no v1/v2 como válvula de escape para migrar de Mac.

### 3.13 Quick Look, edição, Shortcuts, share extension, IA

- **Quick Look**: `QLPreviewPanel.shared()` com `QLPreviewPanelDataSource`; texto/rich/link → escreve arquivo temporário (`.txt`/`.rtf`/`.webloc`) para preview; imagem/PDF/vídeo/áudio direto do blob/arquivo.
- **Edição**: ⌘E abre editor (texto/rich text via `NSTextView`; link via campo + preview); salvar cria nova revisão no mesmo `ClipItem` (recalcula hash/dedup); ⌘R rótulo; ⌘N cria item.
- **App Intents** (v1): `AppEntity` para `ClipItem` e `Pinboard`; intents: buscar itens, obter último item, criar item, fixar em pinboard; `AppShortcutsProvider` para frases Siri.
- **Share/Action extension** (v2): extensão macOS que envia texto/URL/imagem ao app via App Group; exige sandbox da extensão (OK; app principal pode ficar sem sandbox, mas então o App Group usa container em `Library/Group Containers`).
- **MCP (v2)**: helper `clipmcp` (stdio) distribuído dentro do bundle; comunicação com o app via XPC/Unix socket em App Group; **consentimento explícito por ferramenta**, token por cliente revogável, somente leitura por padrão, escrita (save/pinboard) opt-in; não expor itens de apps/tipos marcados como sensíveis; log de acessos visível ao usuário.
- **IA local (v2)**: Foundation Models para "reescrever/resumir" no editor e "próximo item sugerido" (entrada: app em foco + janela + últimos N itens; tudo on-device; opt-in; fallback heurístico por frequência/contexto de app).

### 3.14 Desempenho e eficiência (requisito de primeira linha — CPU e RAM mínimas)

O app é um agente (`LSUIElement`) que fica ligado 24/7 em segundo plano: o custo em repouso importa mais que o pico. As metas abaixo valem **desde o MVP** e são critérios de aceite (seção 7, itens 5 e 5b–5f); a regra de projeto é "**medir antes de otimizar, mas nunca violar o orçamento**" — todo PR/feature roda os testes de performance (3.14.5) antes de entrar.

#### 3.14.1 Metas numéricas (alvo = o que se persegue; teto = o que reprova o MVP)

| Métrica | Alvo | Teto (aceite) | Condições de medição |
|---|---|---|---|
| CPU em repouso (painel fechado, sem cópias) | **~0 %** (idle; < 0,1 % médio) | **< 0,5 %** médio em 1 h; **zero** wakeups além do timer do pasteboard | Activity Monitor + Energy Log; sem Energy Impact "Alto" |
| CPU média em uso normal (~20 cópias/h + abrir painel ~30×/h) | **< 0,5 %** | **< 1 %** | Time Profiler / Activity Monitor, janela de 1 h |
| Pico de CPU numa cópia (captura + hash + persistência de texto/imagem comum) | < 30 ms de CPU, fora do main thread | < 100 ms; main thread bloqueado **< 8 ms** | Time Profiler, `os_signpost` |
| RAM residente (`footprint`), painel fechado, **10k itens** | **50–80 MB** | **≤ 100 MB** (substitui o antigo "< 150 MB") | `footprint -p Clip`, Activity Monitor (Memory), Allocations |
| RAM residente, painel aberto, 10k itens | < 120 MB | **≤ 150 MB** | idem |
| RAM residente, **50k itens**, painel fechado | < 100 MB | **≤ 150 MB** | crescimento sublinear (a RAM não escala com nº de itens) |
| Crescimento de RAM em 24 h ocioso | **0 MB** | **≤ 5 MB** (sem tendência de alta) | `footprint`/`vmmap` a cada hora; Allocations "Mark Generation" |
| Painel: ⇧⌘V → primeiro frame útil | **< 80 ms** | **< 150 ms** (p95, "quente") | `os_signpost` + XCTClockMetric |
| Busca (digitar → resultados) | < 50 ms | **< 100 ms** com 50k itens | XCTClockMetric no FTS5 |
| Memória devolvida após fechar o painel | volta a ≤ +5 MB do baseline em 5 s | ≤ +15 MB | `footprint` antes/depois |
| Disco (cache de thumbnails) | ≤ 200 MB | teto configurável (padrão 500 MB), LRU | `XCTStorageMetric` / `du` |

#### 3.14.2 Técnicas (obrigatórias no desenho; cada uma tem dono no código)

**Captura / monitor (`ClipCapture`)**
- **Polling adaptativo do `changeCount`**: intervalo-base 0,4 s; após N minutos sem mudança alonga em degraus (0,4 → 0,8 → 1,5 s, teto 2 s) e **volta imediatamente ao base** quando há atividade (cópia, ⌘C do teclado via evento, app frontal mudou). Em **Low Power Mode**, tela bloqueada/protetor de tela, sessão inativa (`NSWorkspace.screensDidSleepNotification`, `sessionDidResignActive`) o timer é **suspenso**; retoma na notificação oposta. Comparar só o inteiro `changeCount`; **nunca** ler `types`/dados sem mudança.
- **Timer com `tolerance`/`leeway`** (≥ 25 % do intervalo) para o sistema coalescer wakeups; `DispatchSourceTimer` em fila `.utility` (não `Timer` no main runloop). Um único timer no app inteiro (nada de timers por feature; retenção/GC pegam carona no mesmo ciclo ou rodam em `NSBackgroundActivityScheduler`).
- **Nada pesado no main thread**: leitura do pasteboard (inclusive *promises*), hash SHA-256 (streaming em blocos de 64 KB — nunca carregar um blob de 200 MB inteiro), gravação de blob, extração de preview, persistência e geração de thumbnail rodam em actors/filas de fundo; o main só publica o resultado já pronto.
- **Hashing, dedup, thumbnails e (v1) OCR/indexação em fila de baixa prioridade**: `QoS .utility` (captura/persistência) e `.background` (thumbnail regenerável, OCR, GC, VACUUM); concorrência limitada (`maxConcurrentOperationCount` 1–2); sob pressão térmica (`ProcessInfo.thermalState ≥ .fair`) ou Low Power, o trabalho `.background` é pausado.
- **Coalescer** cópias rápidas (debounce 50 ms) e **abortar** leitura se um novo `changeCount` chegar no meio.

**Armazenamento (`ClipStorage`)**
- **Blobs lidos de forma lazy e só sob demanda**: o `ClipItem` em memória carrega apenas metadados + `previewText` (≤ 2 KB) + `thumbnailHash`; **`ClipRepresentation.inlineData`/blobs só são lidos ao colar** (e para Quick Look na v1), via `mmap`/`FileHandle` com leitura em fluxo. Nunca manter bytes de representações em memória após gravar.
- **Core Data enxuto**: `fetchBatchSize` (≈ 40), `fetchLimit`/cursor (50–100 itens por página), `propertiesToFetch` só dos campos do card, `relationshipKeyPathsForPrefetching` vazio, **faulting** mantido (relação `representations` e `inlineData` como *fault*/`allowsExternalBinaryDataStorage`), `returnsObjectsAsFaults = true` nas listas, `shouldRefreshRefetchedObjects = false`, contexto de leitura de fundo e `viewContext` pequeno; `context.reset()`/`refreshAllObjects()` ao fechar o painel; **nenhum `NSFetchedResultsController` sobre o histórico completo**.
- **FTS5 com índice enxuto**: colunas só `title`, `previewText` (≤ 2 KB), `fileName`, `sourceAppName` (+ `url`, `ocrText` na v1); `content=` externo/`contentless` quando possível, tokenizer `unicode61 remove_diacritics 2`, **`prefix='2 3'`** (não indexar prefixos demais), sem armazenar texto duplicado; `PRAGMA journal_mode=WAL`, `synchronous=NORMAL`, `cache_size` pequeno e fixo (ex.: −4000 ≈ 4 MB), `mmap_size` moderado, `wal_checkpoint(TRUNCATE)` periódico e `VACUUM`/`optimize` só em `.background` e ocioso.
- **Thumbnails gerados uma única vez e cacheados em disco** (`Application Support/Clip/Thumbs/`, nome = hash, JPEG/HEIC 512 px longo, qualidade ~0,7) com **tamanho total limitado** (LRU, padrão 500 MB) e regenerável; nunca re-gerar a cada exibição. Item gravado → thumbnail agendado em `.background`; falha não bloqueia (ícone do tipo).
- **Imagens por downsampling com ImageIO, sem decodificar o original**: `CGImageSourceCreateThumbnailAtIndex` com `kCGImageSourceThumbnailMaxPixelSize`, `kCGImageSourceCreateThumbnailFromImageAlways`, `kCGImageSourceShouldCacheImmediately = false` e `kCGImageSourceShouldCache = false` para o original (decodifica só o necessário, pico de RAM ≈ tamanho do thumbnail, não da imagem de 8k). PDF/documentos: `QLThumbnailGenerator` (processo do sistema, fora do nosso heap) com tamanho-alvo; fallback PDFKit só da 1ª página.

**UI / painel (`ClipPanel`, `ClipUI`)**
- **Cards virtualizados/reciclados**: `LazyHStack` + paginação; **só os visíveis (+ margem de ~6 cards) têm thumbnail carregado**; ao sair da janela visível a imagem é solta (cancelar `Task` de carregamento em `onDisappear`). Cards são views leves (sem estado pesado, sem `GeometryReader` por card, sem sombras/blur caros por card).
- **`NSCache` com limite de custo** (`totalCostLimit` ≈ 24–32 MB, `countLimit` ≈ 120) para thumbnails decodificados, custo = bytes do bitmap; `evictsObjectsWithDiscardedContent`; esvazia no `NSApplication.didReceiveMemoryWarning`-equivalente (`DispatchSource.makeMemoryPressureSource`) e ao fechar o painel.
- **Painel liberado quando fechado**: ao ocultar, a árvore SwiftUI/`NSHostingView` é **destruída ou esvaziada** (painel "quente" mantém só o `NSPanel` vazio para abrir < 150 ms), `NSCache` limpo, `viewContext.reset()`; reabrir recarrega só a 1ª página do banco (fetch ≤ 20 ms). Se o orçamento de abertura (< 150 ms) não fechar, manter a hosting view mas descarregar conteúdo/imagens (decidir pelo spike F0).
- **Sem animações, timers, observers ou monitores de evento enquanto oculto**: `NSEvent` local/global monitors, `Combine`/`NotificationCenter` observers da UI, `onReceive` de timers e animações só existem com o painel visível; ao fechar são removidos (o único observador residente é o do monitor de captura + hotkey Carbon, que não consome CPU).
- **App Nap respeitado**: **não** chamar `ProcessInfo.beginActivity`/`disableAutomaticTermination` por padrão; o app é agente em segundo plano e deve poder entrar em App Nap (o timer com `leeway` permite coalescer); usar `NSBackgroundActivityScheduler` para tarefas periódicas (retenção, GC) em vez de timers próprios. Atividade de usuário (painel aberto, colar) usa `beginActivity(.userInitiated)` só durante a ação e termina em seguida.
- **Sem frameworks pesados**: apenas Foundation/AppKit/SwiftUI/CoreData/ImageIO/QuickLookThumbnailing/PDFKit e as 1–2 dependências já listadas (KeyboardShortcuts; GRDB só se justificado). Proibido: Electron/WebView residente, Combine em cadeias longas no caminho quente, ReactiveSwift/RxSwift, bibliotecas de imagem de terceiros, SwiftData *e* Core Data juntos. `WKWebView` (preview de link, v1) só instanciado sob demanda e liberado ao fechar. Binário e dependências revisados a cada fase (tamanho do `.app` e tempo de lançamento medidos).
- **Lançamento rápido e frio**: nenhum trabalho no `applicationDidFinishLaunching` além de abrir o store e registrar o hotkey/timer; migração, GC e thumbnails atrasados (`.background`, 30–60 s após o login).

**Observabilidade barata**: `os_signpost`/`OSSignposter` nos caminhos quentes (captura, abertura do painel, busca, fetch) — custo zero quando não há Instruments anexado; **nenhum** logging de conteúdo (privacidade) e nenhum contador/telemetria em runtime além dos signposts.

#### 3.14.3 Orçamento de desempenho por fase

| Fase | O que precisa estar medido e dentro do orçamento | Gate (reprova a fase se falhar) |
|---|---|---|
| **F0 — Spikes** | Spike (b) mede CPU do polling (alvo ~0 %, teto < 0,5 %) e wakeups/s no Activity Monitor/Energy Log; spike (a) mede abertura do painel (alvo < 80 ms, teto < 150 ms) com e sem esvaziar a hosting view; spike (d) mede RAM (`footprint`) e latência de busca com 100k itens sintéticos (busca < 100 ms; RAM não escala com nº de itens) e valida `fetchBatchSize`/faulting/FTS5 enxuto | Decisões de desenho (intervalo adaptativo, painel quente × destruído, Core Data × alternativas) tomadas com número; spike que estourar o teto muda o desenho **antes** da F1 |
| **F1 — Núcleo de captura** | Pipeline de captura fora do main thread; hash em streaming; blobs lazy; thumbnails com ImageIO/QuickLookThumbnailing em `.background` + cache em disco com LRU; fila de baixa prioridade; testes `XCTMetric` da captura (CPU/mem/clock) de texto, imagem 8k, PDF e `.docx` de 50 MB; **teste de ocioso de 1 h** | CPU ocioso < 0,5 %; RAM ≤ 100 MB com 10k itens sintéticos; captura de imagem grande sem pico de RAM > ~3× o thumbnail; **zero leaks** (Leaks/Allocations); main thread nunca bloqueado > 8 ms por captura |
| **F2 — Painel e colar (MVP)** | Cards virtualizados, `NSCache` com limite de custo, painel liberado ao fechar, sem observers/animações ocultos, App Nap respeitado; XCTMetric de abertura do painel, rolagem (hitches) e busca; **teste de 24 h ocioso** e **10k/50k itens** sem vazamento | **Todos os critérios 5, 5b–5f da seção 7** (aceite do MVP) |
| **F3 — v1 (A)** | Retenção, Compact, Quick Paste, filtros, cores, link preview, Quick Look **sem regressão** do orçamento (comparar com *baseline* da F2); `WKWebView`/Quick Look sob demanda e liberados | Nenhuma métrica da tabela 3.14.1 piora > 10 % vs. baseline salvo exceção justificada e documentada |
| **F4 — v1 (B)** | OCR/texto indexado de PDF/docs e Paste Stack: filas `.background` com pausa em Low Power/térmico, índice FTS5 com custo medido (tamanho do banco/itens), `CGEventTap` sem custo em repouso | OCR/indexação não eleva CPU ocioso nem RAM-teto; tap com reentrância guardada e custo ~0 quando inativo |
| **F5 — Hardening** | Perfil completo (Time Profiler, Allocations, Leaks, Energy Log, System Trace) em macOS 14/15/26; 24 h/7 dias de dogfooding com `footprint` logado de hora em hora; auditoria de dependências/tamanho | Metas-alvo (não só tetos) atingidas na matriz de macOS; sem Energy Impact "Alto"; sem tendência de crescimento de RAM em 7 dias |

*Quando a UTI/preview de v1 (OCR, Quick Look, link preview) não couber no orçamento, ele é adiado ou tornado opt-in — o orçamento tem precedência sobre a feature.*

#### 3.14.4 Como medir (ferramentas e procedimento, todos gratuitos e locais)

- **Instruments** (Xcode): *Time Profiler* (CPU e main thread), *Allocations* (+ *Mark Generation* para vazamento/crescimento "abandonado"), *Leaks*, *Energy Log* (impacto de energia/wakeups) e *System Trace*/*App Launch* quando necessário; sempre em build **Release**.
- **Activity Monitor**: colunas *CPU %*, *Memória*, *Wakeups ociosos* (Idle Wake Ups), *Impacto de energia* e *App Nap*; observar por ≥ 1 h.
- **Linha de comando**: `footprint -p Clip` (RAM "dirty" real, melhor que RSS), `vmmap --summary <pid>` (regiões, `MALLOC`, `IOSurface`), `leaks <pid>`, `top -pid <pid> -stats cpu,mem,idlew`, `sample <pid> 5` (perfil rápido), `powermetrics --samplers tasks` (wakeups/energia, exige sudo).
- **Teste de 24 h ocioso**: app instalado em `/Applications`, histórico com 10k itens sintéticos, sem interação; script local (`Scripts/perf-soak.sh`, shell + `footprint`/`top`) grava a cada 10 min `footprint`, CPU e wakeups em CSV; critério: crescimento ≤ 5 MB e CPU médio < 0,5 %.
- **Teste com 10k e 50k itens**: gerador sintético (`Scripts/seed-history`, alvo de teste) cria itens mistos (texto, rich, imagens 4–8k, PDFs, `.docx`, tipos proprietários); medir RAM com painel fechado/aberto, abrir/fechar o painel 200× (sem crescimento de `footprint`/leaks) e rolar do início ao fim.

#### 3.14.5 Testes de performance e regressão

- Suíte `ClipPerformanceTests` (XCTest) com `measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric(), XCTStorageMetric()])` para: captura de cada tipo de primeira classe, fetch da 1ª página, busca FTS5 (10k/50k), abertura/carga do painel (via `os_signpost` + `XCTOSSignpostMetric`), geração de thumbnail (imagem 8k, PDF, `.docx`), dedup e GC. *Baselines* gravados no repositório (`.xcbaseline`) e comparados localmente a cada mudança relevante (`xcodebuild test -only-testing:ClipPerformanceTests`); desvio > 10 % exige explicação ou correção. Roda **local, custo R$ 0** (CI é V1: na V1 o mesmo suíte roda no GitHub Actions como gate informativo).

---

## 4. Estrutura do projeto Xcode

Um workspace com app + pacotes Swift locais (SPM) para isolar domínio e acelerar testes.

```
Clip/
├─ Clip.xcodeproj / Clip.xcworkspace
├─ App/                           # target "Clip" (macOS app, LSUIElement)
│  ├─ ClipApp.swift               # @main, scenes (Settings, MenuBarExtra)
│  ├─ AppDelegate.swift           # NSApplicationDelegate: login item, onboarding
│  ├─ Resources/ (Assets, Localizable.xcstrings, Info.plist, Clip.entitlements)
│  └─ Composition/AppEnvironment.swift   # injeção de dependências
├─ Packages/
│  ├─ ClipCore/                   # domínio puro (sem UI): modelos, ContentKind,
│  │                              #  Deduplicator, ColorDetector, URLDetector, SecretDetector
│  ├─ ClipStorage/                # Core Data stack, ClipRepository, FTS5, BlobStore,
│  │                              #  RetentionService, Migrations, Export/Import JSON
│  ├─ ClipCapture/                # ClipboardMonitor, PrivacyFilter, ContentExtractor,
│  │                              #  SourceAppResolver, PasteboardWriter
│  ├─ ClipPaste/                  # PasteService (CGEvent), AccessibilityPermission,
│  │                              #  PasteStackController (CGEventTap)
│  ├─ ClipUI/                     # Views SwiftUI: cards por tipo, barra de busca, abas,
│  │                              #  tokens de design, previews, Settings views
│  ├─ ClipPanel/                  # ClipPanel (NSPanel), PanelController, posicionamento,
│  │                              #  KeyboardRouter, QuickLook coordinator
│  ├─ ClipSearch/                 # QueryParser, filtros, OCRService (Vision), LinkMetadataService
│  ├─ ClipIntents/                # (v1) App Intents / AppEntity / AppShortcuts
│  └─ ClipMCPKit/                 # (v2) contratos XPC + tools MCP
├─ Targets/
│  ├─ ClipShareExtension/         # (v2)
│  ├─ ClipMCPHelper/              # (v2) executável stdio
│  └─ ClipLoginHelper/            # opcional (SMAppService mainApp dispensa)
├─ Tests/
│  ├─ ClipCoreTests/ ClipStorageTests/ ClipCaptureTests/ ClipSearchTests/
│  └─ ClipUITests/                # XCUITest do painel e fluxo de colar
├─ Scripts/ (notarize.sh, make-dmg.sh, sparkle-sign.sh)
├─ Docs/ (ARCHITECTURE.md, PRIVACY.md, TEST-PLAN.md)
├─ README.md  LICENSE  CONTRIBUTING.md  CODE_OF_CONDUCT.md  SECURITY.md
└─ .github/
   ├─ workflows/ (ci.yml, release.yml)
   ├─ ISSUE_TEMPLATE/ (bug_report.yml, feature_request.yml)
   ├─ PULL_REQUEST_TEMPLATE.md
   └─ CODEOWNERS  dependabot.yml
```

Regras de dependência: `ClipCore` ← `ClipStorage`/`ClipCapture`/`ClipSearch` ← `ClipPaste`/`ClipPanel` ← `ClipUI` ← `App`. UI nunca fala com Core Data direto; sempre via `ClipRepository` (protocolo).

---

## 5. Permissões, sandbox, distribuição e riscos

### 5.1 Permissões

| Permissão | Para quê | Quando pedir |
|---|---|---|
| **Acessibilidade** (TCC) | Postar ⌘V (`CGEvent`), interceptar ⌘V do Paste Stack (tap) | No primeiro "colar direto", com tela de onboarding explicando; app funciona sem ela (só copia) |
| Input Monitoring | Só se usar `CGEventTap` de escuta em alguns cenários (preferir Acessibilidade) | Evitar; só se necessário |
| Acesso ao pasteboard (macOS 15.4+/26) | Alertas/regra de privacidade ao ler pasteboard programaticamente | Documentar; testar `NSPasteboard.accessBehavior` e fluxo de "Permitir sempre" |
| Notificações | Avisos (pausa, falha ao colar) | Opcional, lazy |
| Arquivos e Pastas | Só se salvar snapshots/ler arquivos copiados | Evitar no MVP |
| Login item | Abrir no login | `SMAppService.mainApp.register()` com opt-in |

### 5.2 Sandbox: Developer ID vs App Store

- **Posicionar CGEvent/Acessibilidade e `CGEventTap` global** é **incompatível com o App Sandbox** (apps sandboxed não podem controlar outros apps via Acessibilidade para injetar eventos de forma confiável). Isso é o principal motivo de clipboard managers com "colar direto" serem distribuídos fora da App Store (ou terem fallback).
- O Paste está na App Store — logo existe caminho viável, mas ele provavelmente usa mecanismo/entitlement especial e/ou colagem mais restrita (isso é **hipótese não confirmada** no relatório; validar em protótipo antes de decidir).
- **Recomendação**:
  - **MVP (pessoal, R$ 0): sem Developer ID e sem notarização** — build local pelo Xcode, **sem sandbox** (o sandbox continua desligado: CGEvent/Acessibilidade e pasteboard completo dependem disso), assinatura local conforme 5.2.1. Tudo o que segue abaixo sobre Developer ID, notarização, Sparkle, DMG e GitHub Releases é **V1**.
  - **V1: Developer ID + Hardened Runtime + notarização**, sem sandbox → acesso total a pasteboard, CGEvent, tap, helpers MCP. Atualização por Sparkle (appcast no GitHub). Distribuição: **DMG assinado e notarizado em GitHub Releases** (+ Homebrew cask opcional).
  - Open-source **não elimina** a necessidade de Developer ID + notarização: sem isso o Gatekeeper bloqueia o app baixado ("desenvolvedor não identificado"/"danificado"), e instruir usuários a contornar via `xattr`/clique-direito prejudica a adoção e a confiança. Quem compilar do código-fonte pode rodar com assinatura ad-hoc/local (documentar no README).
  - **v2: build App Store sandboxed** (variante com `#if APPSTORE`) com *paste direto degradado* (copia e instrui ⌘V ou usa API disponível), sem MCP helper (ou helper com XPC allowed) — decidir após prototipar o que a Apple aceita em review.
  - Entitlements Developer ID: `com.apple.security.automation.apple-events` (se usar scripts), `com.apple.security.cs.allow-jit` só se precisar. **Sem** `app-sandbox`, **sem** iCloud/push (app 100 % local; sem perfil de provisionamento especial).
- Notarização: `xcrun notarytool submit … --wait` + `stapler staple`; assinatura de helpers/XPC/frameworks com o mesmo Team ID e Hardened Runtime.
- **Custo e responsabilidade (V1)**: o Apple Developer Program (**US$ 99/ano**) fica com o mantenedor, e só é contratado quando a V1 for publicada; contribuidores não precisam dele para desenvolver/compilar localmente. Se o mantenedor deixar de pagar, novos releases notarizados param (risco R13).
- **Segredos de assinatura em GitHub Secrets** (nunca no repo): certificado Developer ID Application (`.p12` em base64) + senha, credenciais do `notarytool` (API key App Store Connect: key id, issuer id, `.p8`), chave privada EdDSA do Sparkle. O `release.yml` importa o certificado num keychain temporário do runner, assina, notariza, e apaga o keychain ao final. Disparo só por tag protegida (`v*`) e em ambiente `release` com aprovação manual; **PRs de forks nunca recebem os segredos** (usar `pull_request`, não `pull_request_target`).

### 5.2.1 MVP pessoal: build e instalação local, custo R$ 0

**Escopo:** só o Mac do dono. Sem Apple Developer Program, sem Developer ID, sem notarização, sem DMG, sem GitHub Releases/Actions, sem Sparkle, sem Homebrew (tudo isso é V1).

**Como compilar e instalar (gratuito):**
1. Xcode (gratuito, Mac App Store) → target do app → *Signing & Capabilities*: sem *App Sandbox*; escolher **uma** das assinaturas abaixo.
2. *Product › Archive* (ou *Product › Build* em Release) → copiar o `Clip.app` gerado para `/Applications` (ex.: `ditto Build/Products/Release/Clip.app /Applications/Clip.app`) e abrir de lá. Reinstalar = substituir o `.app` na mesma pasta.
3. Repositório: **git local** (`git init`) ou **repo privado gratuito no GitHub** (opcional, só backup). Nada é publicado no MVP.

**Opções de assinatura (todas gratuitas):**

| Opção | Estabilidade da identidade | Observação |
|---|---|---|
| "Sign to Run Locally" / ad-hoc (`-`) | **Instável**: cada build gera um *cdhash* diferente | Mais simples; é a que causa o re-prompt de Acessibilidade |
| Apple ID gratuito (**Personal Team**) no Xcode | Estável enquanto o certificado de desenvolvimento durar (renovação automática; vence em ~1 ano) | Basta logar com o Apple ID em *Xcode › Settings › Accounts* |
| **Certificado de assinatura de código autoassinado** criado no Acesso às Chaves (**recomendado**) | **Estável** em todas as builds | Não depende de conta nem de renovação anual da Apple |

**Efeito prático (o que muda no dia a dia):**
- **Gatekeeper não incomoda**: o app compilado no próprio Mac não recebe o atributo de quarentena, então abre normalmente, sem aviso de "desenvolvedor não identificado". (Só incomodaria se o `.app` fosse baixado/copiado de outra máquina — fora do escopo do MVP.)
- **Acessibilidade (TCC)**: a permissão é vinculada à *identidade de assinatura* do app (requisito designado). Com assinatura ad-hoc a identidade muda a cada rebuild, então o macOS pode **revogar/pedir de novo** a permissão de Acessibilidade depois de cada compilação (o item continua na lista mas deixa de funcionar). Mitigação gratuita: usar **sempre o mesmo certificado** (autoassinado estável ou Personal Team); com identidade estável a permissão **sobrevive aos rebuilds**. Se mesmo assim travar: remover o app em *Ajustes › Privacidade e Segurança › Acessibilidade* (botão −), reabrir e conceder de novo (ou `tccutil reset Accessibility <bundle id>`).
- Sem Hardened Runtime/notarização, sem restrição extra para o MVP (nenhum entitlement especial necessário).

**Passo a passo curto — certificado autoassinado estável:**
1. Abrir **Acesso às Chaves** (Keychain Access) → menu **Acesso às Chaves › Assistente de Certificado › Criar um Certificado…**
2. Nome: `Clip Local Signing`; **Tipo de identidade: Raiz Autoassinada**; **Tipo de certificado: Assinatura de Código**; marcar **Permitir que eu substitua os padrões** e, na tela de validade, usar um prazo longo (ex.: 3650 dias); *Criar*.
3. No chaveiro **login**, abrir o certificado → *Confiança* → **Ao usar este certificado: Confiar sempre** (ou *Assinatura de Código › Confiar sempre*); autenticar.
4. No Xcode: *Signing & Capabilities* → desmarcar *Automatically manage signing* e escolher a identidade `Clip Local Signing` (ou, via linha de comando: `codesign --force --deep --sign "Clip Local Signing" /Applications/Clip.app`). Usar **a mesma identidade em todas as builds**.
5. Conceder Acessibilidade ao `/Applications/Clip.app` **uma vez**; verificar após um rebuild que continua concedida (critério de aceite 15).
6. Backup do certificado (exportar `.p12` com senha) para não perder a identidade se formatar o Mac; se for perdida, basta recriar e conceder Acessibilidade de novo.

**Fica para a V1** (todas as linhas abaixo da recomendação em 5.2): Developer ID, notarização, Hardened Runtime obrigatório, DMG, Sparkle, GitHub Releases/Actions, Homebrew.

### 5.4 Licença OSS recomendada (V1)

| Opção | Prós | Contras |
|---|---|---|
| **MIT** (recomendada) | Máxima adoção e simplicidade; compatível com Sparkle/KeyboardShortcuts/GRDB (todas permissivas); não atrapalha uma eventual trilha App Store (v2); contribuições entram sem atrito | Qualquer um pode fazer fork fechado e até vendê-lo |
| GPLv3 | Copyleft: forks distribuídos precisam abrir o código, inibindo clones comerciais fechados | Incompatível com App Store para terceiros; se o dono quiser a variante App Store, precisa de CLA/relicenciamento dos contribuidores; afasta empresas |

Recomendação: **MIT**, por alinhar com "gratuito, sem cobrança" e com a pilha de dependências. Escolher GPLv3 só se o dono priorizar impedir forks proprietários; nesse caso adotar DCO/CLA desde o primeiro commit. Em ambos os casos: marca/nome/ícone **não** são licenciados (política de marca no README) e arquivo `LICENSE` + cabeçalho SPDX nos fontes.

### 5.3 Riscos técnicos (e mitigação)

| # | Risco | Impacto | Mitigação |
|---|---|---|---|
| R1 | **Privacidade do pasteboard em macOS 15.4+/26** (prompts/limitações de leitura em background) | Captura quebrada ou barulhenta | Spike na semana 1 em macOS 26; usar APIs de detecção de padrão; UX de onboarding; pior caso: fallback para leitura sob demanda |
| R2 | NSPanel não-ativante com campo de busca (precisa ser *key* sem ativar o app) | Colar vai para o app errado / foco perdido | Protótipo no marco M1; `canBecomeKey` + `previousApp` explícito; testes em Safari, Xcode, terminais, Electron |
| R3 | `CGEvent` ⌘V falha em apps especiais (terminais, VMs, RDP, campos seguros) | UX inconsistente | Fallback "copiado, pressione ⌘V"; lista de exceções; atraso configurável |
| R4 | Paste Stack interceptando ⌘V globalmente | Complexidade, permissões, bugs de loop | `CGEventTap` com guarda de reentrância; feature flag; desligamento automático se tap falhar |
| R5 | Sandbox/App Store review vs Acessibilidade | Não dá para ter paridade na loja | Escolher Developer ID primeiro |
| R6 | Performance com 100k+ itens e imagens grandes | Painel lento, memória | FTS5, paginação, thumbnails em disco, `LazyHStack`, perfis com Instruments (meta: painel abre < 120 ms; busca < 100 ms em 100k); orçamento completo na seção 3.14 |
| R18 | **Regressão de desempenho (CPU/RAM) ao longo do desenvolvimento** — vazamentos, wakeups extras, observers esquecidos com painel oculto, cache sem limite, retenção de bytes de blobs, features v1 (OCR, link preview, Quick Look) pesando em repouso | App que "come" CPU/RAM/bateria o dia todo: o requisito de primeira linha deixa de ser cumprido e o dono para de usá-lo | (1) **Orçamento por fase com gate** (3.14.3); (2) suíte **`ClipPerformanceTests` com `XCTMetric`** (clock, CPU, memória, armazenamento, signposts) e *baselines* `.xcbaseline` rodados **localmente** antes de cada merge relevante, desvio > 10 % reprova (custo R$ 0); (3) **teste de 24 h ocioso** e de **10k/50k itens** com `footprint`/`leaks`/Instruments (Allocations *Mark Generation*) na F2 e a cada fase; (4) revisão de checklist em todo PR/feature que toque captura/painel/storage: "cria timer, observer, `Task` longa ou cache? tem teto e é removido quando oculto?"; (5) política "orçamento > feature": o que estourar é adiado ou fica opt-in; (6) `os_signpost` nos caminhos quentes para diagnosticar rápido; (7) na V1, o mesmo suíte vira gate informativo no CI |
| R7 | Crescimento do armazenamento local e corrupção do banco (sem cópia na nuvem) | Perda de histórico, disco cheio | WAL + migrações testadas, aviso de uso de disco, GC de blobs, export JSON, orientar Time Machine |
| R8 | Falso positivo de privacidade (senhas indo para o histórico) | Risco de segurança/reputação | Defaults seguros, filtros por type/app, heurística de segredos, TTL, docs claras, auditoria |
| R9 | Detecção da app de origem imprecisa (cópia por app em background, atalhos de sistema) | Metadado errado | Documentar; heurística por `frontmostApplication` + janela; aceitar imprecisão |
| R10 | Mudanças de OS (Liquid Glass, APIs de Foundation Models, regras do pasteboard) | Retrabalho | Isolar em adaptadores; `#available`; CI em beta |
| R11 | Licenciamento/IP | Cópia da identidade do Paste num repo público | Nome, ícone e textos originais; paridade funcional apenas; revisão de PRs contra cópia de assets/código de terceiros; licença e atribuições (`THIRD_PARTY_NOTICES`) em dia |
| R12 | MCP expõe dados sensíveis a agentes | Vazamento | Opt-in por ferramenta, somente leitura padrão, filtros de sensível, log, revogação |
| R13 | **Custo e sustentabilidade do mantenedor (V1; no MVP o custo é R$ 0)** (US$ 99/ano, tempo de triagem de issues, sem receita) | Releases notarizados param; projeto abandonado | Documentar bus factor; GitHub Sponsors opcional; builds locais continuam possíveis; escopo enxuto; co-mantenedores após v1 |
| R14 | **Contribuições externas** (qualidade, bugs, código de procedência duvidosa/IA, escopo desviando) | Regressões, dívida técnica, risco de IP | `CONTRIBUTING.md` com escopo e critérios; CI obrigatório (build+testes+lint) e branch protegida; `CODEOWNERS`; revisão obrigatória do mantenedor; DCO (`Signed-off-by`) ou CLA conforme a licença; labels `good first issue`; PRs que tocam captura/privacidade/permissões exigem revisão extra |
| R17 | **MVP sem Apple Developer Program: permissão de Acessibilidade (TCC) invalidada a cada rebuild** quando a assinatura muda (ad-hoc) | Colar direto para de funcionar após cada compilação; re-prompt constante | Assinar sempre com o mesmo certificado: **autoassinado estável** (Acesso às Chaves) ou **Personal Team** (5.2.1); fallback "copiado, pressione ⌘V"; `tccutil reset Accessibility` se travar; critério de aceite 15 |
| R15 | **Segurança de supply chain (V1)** (dependência/ação comprometida, PR malicioso, vazamento de certificado) | Binário assinado com malware chega a usuários de um app que lê o clipboard | Dependências SPM fixadas por versão/hash e poucas; Dependabot; GitHub Actions fixadas por SHA; permissões mínimas de `GITHUB_TOKEN`; segredos só em ambiente `release` com aprovação e só em tags; `pull_request` (nunca `pull_request_target`) para forks; 2FA obrigatório e commits assinados do mantenedor; checksums SHA-256 e SBOM no Release; builds reproduzíveis na medida do possível; `SECURITY.md` com canal de divulgação privada; rotação de chaves documentada |
| R16 | **Privacidade num app OSS de clipboard** (alvo atraente para forks maliciosos que se passam pelo app; telemetria acidental por contribuições; issues públicas com conteúdo sensível) | Perda de confiança; vazamento | Sem telemetria por política (PR que adicione rede é recusado/exige revisão; teste de CI verifica ausência de uso de rede fora do Sparkle/LinkPresentation); `PRIVACY.md`; único canal oficial de download = Releases do repo (documentar para evitar forks falsos); templates de issue alertam para **não colar clipboard/logs com dados sensíveis**; logs nunca contêm conteúdo; política de marca para forks |

---

## 6. Roadmap em fases (1 pessoa sênior; ajustar ±30 % por equipe)

| Fase | Duração | Entregas | Marco verificável (demonstração) |
|---|---|---|---|
| **F0 — Spikes** (custo R$ 0; inclui criar o certificado autoassinado de 5.2.1) | 1 sem | (a) NSPanel não-ativante + foco, (b) polling + leitura no macOS do dono (sem exigir 14/15/26), (c) ⌘V via CGEvent, (d) Core Data+FTS5 com 100k itens sintéticos; **todos medindo CPU/RAM conforme o orçamento da 3.14.3** | 4 vídeos/logs: painel abre sem tirar foco do TextEdit e cola; monitor captura texto/imagem/arquivo; busca em 100k < 100 ms |
| **F1 — Núcleo de captura (universal)** | 2 sem | `ClipCore`, `ClipStorage`, `ClipCapture`, **captura/histórico universal: todas as UTIs de todos os `NSPasteboardItem` como blob bruto, `kind = other` + `GenericClipCardView`, `PasteboardWriter` recolando todas as UTIs na ordem original, interruptores por tipo (ligados por padrão) e limite de tamanho configurável**, menu bar, pausa, filtro de privacidade, dedup, blobs | Testes automatizados verdes; copiar 1000 itens variados (incluindo tipos proprietários) → histórico persiste após reiniciar; **item copiado de Figma/Excel/Finder/Xcode/Keynote é recolado idêntico no app de origem**; **os 4 tipos de primeira classe têm extração + thumbnail (`QuickLookThumbnailing`) + indexação (`previewText`/`fileName`/app) + teste automatizado de recolagem fiel (texto do Safari, imagem do Preview, PDF página/arquivo, `.docx` do Finder, trecho do Pages/Word)**; senha do gerenciador (type concealed) **não** entra |
| **F2 — Painel e colar (MVP pessoal, R$ 0)** | 3 sem | Painel carrossel, cards por tipo (**`TextCardView`, `ImageCardView`, `PDFCardView`, `DocumentCardView` + fallback genérico; thumbnails via `QuickLookThumbnailing`**), hotkey global, navegação por teclado básica, colar + texto puro, onboarding de Acessibilidade, busca simples (**texto por conteúdo; imagem/PDF/documentos por nome de arquivo + app**; OCR/texto de PDF e docs ficam na F4/v1), pinboards básicos, Settings mínimos | Roteiro manual de 20 passos passa em Safari/Xcode/Notes/Slack/Terminal **e os 5 testes de tipos de primeira classe (seção 7, itens 1d–1h) passam**; **orçamento de desempenho cumprido (critérios 5, 5b–5f: CPU ~0 % ocioso, RAM 50–80 MB/teto 100 MB, teste de 24 h e 10k/50k sem vazamento)**; **meta MVP atingida** (seção 7): instalado em `/Applications` via Xcode, Acessibilidade sobrevive a rebuild, custo R$ 0 |
| **F3 — Paridade v1 (A)** | 3 sem | Retenção, Compact/altura, Quick Paste ⌘1–9, atalhos completos, filtros (tipo/app/data), cores, link preview, Quick Look, edição/rótulo | Checklist de atalhos do Paste (seção do relatório) 100 % funcional; Quick Look abre PDF/imagem/texto |
| **F4 — Paridade v1 (B) + início do custo/distribuição** | 3 sem | **Paste Stack**, OCR (Vision) + **texto indexado de PDF/documentos** + busca, Jump to History, pinboards com cor/reorder/atalhos, App Intents, esconder em screen share, polimento Liquid Glass; **a partir daqui entram os itens pagos/de publicação (movidos do MVP): contratar Apple Developer Program (US$ 99/ano), certificado Developer ID, Hardened Runtime, Sparkle (appcast no GitHub)**; **preparação do repo público (privado até a F5)**: escolha da licença (MIT recomendada, ver 5.4) + `LICENSE`/SPDX, `.gitignore`, auditoria de segredos/assets de terceiros no histórico, `ci.yml` (GitHub Actions: build + testes em PR) | Demonstração Stack (copiar A,B,C → colar A,B,C em 3 apps); busca por texto dentro de screenshot; atualização via Sparkle em build de teste; CI verde num PR de teste |
| **F5 — Hardening e lançamento v1 (open-source)** | 2 sem | Perf (Instruments), acessibilidade (VoiceOver), localização pt-BR/en, **validação em macOS 14, 15 e 26**, **notarização (`notarytool`), DMG, CI (GitHub Actions) e publicação open-source**; **setup do repo público**: `README` (instalação, permissões, privacidade, build local), `CONTRIBUTING`, `CODE_OF_CONDUCT` (ex.: Contributor Covenant), `SECURITY.md`, templates de issue/PR, `CODEOWNERS`, branch protection, Dependabot; `release.yml` (tag `v*` → build, assinatura, notarização, DMG, GitHub Release, checksums, appcast) com segredos em GitHub Secrets; **Homebrew cask opcional**; `PRIVACY.md`; beta fechado/pré-release | Notarização aprovada; release de teste (`v0.x`/pré-release) gerado 100 % pelo CI e instalável em máquina limpa sem aviso do Gatekeeper; 2 semanas de dogfooding sem perda de dados; crash-free > 99,5 %; repo pronto para tornar público (checklist de auditoria concluído) |
| **F6 — v2: IA/MCP/extensões** | 4–5 sem | `clipmcp` + painel de permissões, Foundation Models (reescrever/sugerir), share extension, trilha App Store experimental | Claude Desktop/Code busca e lê histórico via MCP com consentimento; sugestão do próximo item com taxa de acerto medida |

**Custos por fase:** F0–F2 (MVP) = **R$ 0** (Xcode gratuito, git local ou repo privado gratuito); F3 = R$ 0; **F4/F5 (V1) = US$ 99/ano do Apple Developer Program** + Developer ID, notarização, CI e publicação no GitHub (GitHub público/Actions para repo público são gratuitos).

**Estimativa total**: MVP ≈ **6 semanas** (F0–F2); v1 ≈ **14 semanas**; v2 completo ≈ **19–20 semanas** a partir do início. Buffer de 20 % recomendado para surpresas de TCC/sandbox/OS.

---

## 7. Critérios de aceite do MVP

O MVP (pessoal, custo zero) está pronto quando **todos** os itens abaixo passam **no macOS instalado no Mac do dono** (não se exige 14/15/26 no MVP; a matriz é da V1), com build local pelo Xcode instalado em `/Applications`:

**Captura e histórico universal (prioridade nº 1) e tipos de primeira classe**
1. **Histórico independente do tipo de dado**: copiar texto, rich text/HTML, imagem, arquivo(s), URL, cor, PDF **e conteúdo de tipo desconhecido/proprietário** em ≥ 6 apps diferentes sempre cria um item no histórico com tipo, preview (ou card genérico: ícone do app de origem + tipo + tamanho) e app de origem; **nenhum copy de tipo não excluído por privacidade/configuração/limite de tamanho fica de fora**; reiniciar o app/Mac preserva o histórico.
1b. **Fidelidade de recolagem (teste verificável)**: copiar de **Figma** (camada/frame), **Excel** (intervalo de células), **Finder** (arquivo e pasta), **Xcode** (trecho de código com formatação) e **Keynote** (objeto/slide), e recolar o item do histórico **no app de origem** produz resultado idêntico ao colar direto da cópia original (comparação visual/estrutural; as UTIs gravadas pelo recolar coincidem com as originais, na mesma ordem). Itens sem preview específico aparecem como card genérico e também recolam idênticos.
1c. **Configurável**: em Configurações há chave mestra de captura universal e interruptores por tipo, ligados por padrão; desligar "outros/desconhecidos" impede novos itens desse tipo sem afetar os demais; item acima do limite de tamanho configurável não trava o app (guarda parcial com `isTruncated` ou só metadados, conforme a opção) e o usuário é informado.
**Tipos de primeira classe — texto, imagem, PDF e documentos (prioridade máxima; cada teste: item aparece no histórico com preview correto, é achável na busca e recola idêntico no app de destino — mesmas UTIs na mesma ordem e resultado visual/estrutural igual)**
1d. **Texto**: copiar um trecho de texto do **Safari** (plain+HTML) → card com texto renderizado; busca por uma palavra do **conteúdo** acha o item em < 100 ms; recolar (Return) em Notes/TextEdit preserva a formatação; ⇧Return cola texto puro idêntico à seleção.
1e. **Imagem**: copiar uma imagem do **Preview** (e um screenshot ⌃⇧⌘4) → card com thumbnail e dimensões; busca por **app de origem** ("Preview") e, para arquivo de imagem copiado no Finder, por **nome de arquivo**; recolar em Preview/Notes/Keynote produz imagem idêntica (bytes das UTIs de imagem iguais aos originais).
1f. **PDF**: (i) copiar uma **página/seleção de PDF** no Preview → item `kind=pdf` com thumbnail da 1ª página; (ii) copiar um **arquivo `.pdf` no Finder** → card com thumbnail `QuickLookThumbnailing` + nome; busca por nome de arquivo e por app; recolar o (i) no Preview e o (ii) numa pasta do Finder/anexo no Mail produz o mesmo PDF (hash do arquivo/blob igual).
1g. **Documento (arquivo)**: copiar um **`.docx`** (e um `.pages`/`.xlsx`/`.key`/`.numbers`) no **Finder** → card com thumbnail do arquivo e nome; busca por nome do arquivo; recolar numa pasta do Finder cria cópia idêntica (SHA-256 igual), inclusive se o original foi movido/apagado depois (snapshot).
1h. **Documento (conteúdo de dentro do app)**: copiar um trecho do **Pages** e um do **Word** (e uma célula/intervalo do Excel) → card com ícone do app + trecho; busca por texto do trecho (quando houver texto) e por app de origem; recolar **no mesmo app de origem** (e em TextEdit para o texto) reproduz formatação e conteúdo idênticos à colagem direta da cópia original.
1i. **Escopo de busca explícito**: no MVP, imagem/PDF/documentos **não** são achados pelo conteúdo interno (OCR e texto de PDF/docs são v1); o teste de aceite do MVP cobre apenas nome de arquivo + app de origem para esses três, e conteúdo para texto.
2. Itens duplicados não criam duplicatas (sobe o existente).
3. Itens marcados `ConcealedType`/`TransientType` e cópias feitas de apps na lista de exclusão **não** são salvos, mesmo com a captura universal ligada (teste com Senhas/1Password).
4. Pausar captura impede novas entradas e é visível no menu bar.
5. **Overhead (reconcilia e endurece o critério antigo "CPU < 1 % em repouso; memória < 150 MB com 10k itens")**: CPU em repouso **~0 %** (aceite: **< 0,5 %** médio em 1 h, sem Energy Impact "Alto", sem wakeups além do timer do pasteboard); CPU médio em uso normal **< 1 %** (alvo < 0,5 %); RAM residente (`footprint`) com 10k itens e painel fechado **alvo 50–80 MB, teto 100 MB** (o teto antigo de 150 MB passa a valer só para painel aberto e para 50k itens). Detalhe e tabela completa na seção 3.14.1.
5b. **Teste de 24 h ocioso**: app instalado em `/Applications` com 10k itens, sem interação por 24 h → crescimento de `footprint` **≤ 5 MB**, CPU médio **< 0,5 %**, app entra em App Nap quando aplicável, zero crash (medição horária por `Scripts/perf-soak.sh` + `footprint`/`top`; ver 3.14.4).
5c. **Escala sem vazamento**: com **10k** e com **50k** itens sintéticos (texto, rich, imagens grandes, PDFs, `.docx`, tipos proprietários), abrir/fechar o painel 200× e rolar o histórico inteiro não faz o `footprint` crescer (± 5 MB, sem tendência) e **Leaks/Allocations (Mark Generation) não reportam vazamento**; RAM com 50k itens e painel fechado ≤ 150 MB (não proporcional ao nº de itens).
5d. **Captura leve**: copiar uma imagem 8k, um PDF de 50 MB e um `.docx` de 50 MB não bloqueia o main thread (> 8 ms) nem eleva a RAM residente além de ~3× o thumbnail após a captura; blobs só são lidos ao colar (lazy) e thumbnails são gerados uma única vez e reaproveitados do cache em disco (limitado, LRU).
5e. **Painel eficiente**: ⇧⌘V → primeiro frame útil **< 150 ms (p95; alvo < 80 ms)** e, ao fechar, a memória volta a ≤ +15 MB do baseline em 5 s; **com o painel oculto não há animações, timers de UI, observers nem monitores de evento ativos** (verificado no Time Profiler/Energy Log: nenhuma atividade da UI).
5f. **Medição e regressão**: perfil em Instruments (Time Profiler, Allocations, Leaks, Energy Log) + Activity Monitor + `footprint`/`vmmap` registrado para cada critério acima; **`ClipPerformanceTests` (XCTMetric) verdes localmente** (`xcodebuild test`), com *baselines* versionados e desvio ≤ 10 %; tudo com custo R$ 0 (ver R18 e 3.14.5).

**Painel e colar**
6. ⇧⌘V (configurável) abre o painel inferior no display ativo em < 150 ms e o fecha com Esc ou clique fora, **sem tirar o foco** do app ativo.
7. Navegar com ←/→, Return cola no app ativo (⌘V sintético) e ⇧Return cola como texto puro; com Acessibilidade negada, o item é copiado e há aviso guiado para conceder permissão.
8. Colar funciona em Notes, TextEdit, Safari, Xcode, Slack (Electron) e Terminal.
9. Busca (⌘F ou digitar) filtra por texto/app em < 100 ms com 50k itens.

**Organização e controle**
10. Criar pinboard, fixar/desafixar itens via menu de contexto; pinboard persiste e filtra o painel.
11. Excluir item (Delete) com desfazer (⌘Z); "Erase History" nas Configurações com confirmação.
12. Configurações mínimas: atalho global, lista de apps ignorados, opções transitório/confidencial, captura universal por tipo + limite de tamanho, abrir no login, pausar.

**Qualidade e distribuição**
13. Zero perda de dados em 7 dias de uso interno contínuo; zero crash em 3 dias de dogfooding.
14. Testes automatizados: unidade (detectores, dedup, filtro de privacidade, repositório), **performance (`ClipPerformanceTests`, critério 5f)** + UI do fluxo "abrir → buscar → colar" passam **localmente** (`xcodebuild test`); CI é V1.
15. **Instala e roda no Mac do dono via Xcode** (build local assinado com certificado autoassinado estável/Personal Team, `.app` em `/Applications`); onboarding de Acessibilidade funcional sem reiniciar o app; **a permissão de Acessibilidade sobrevive a rebuilds** (conceder uma vez, recompilar, reinstalar e conferir que o colar direto continua funcionando sem novo prompt); **custo R$ 0** (nenhuma conta paga). *Removido do MVP e movido para a V1:* build notarizado/DMG em máquina limpa, Developer ID, GitHub Releases/CI/Sparkle/Homebrew.
16. Nenhum conteúdo copiado aparece em logs; sem tráfego de rede no MVP (verificável com Little Snitch/`nettop`).

---

## Anexo — Lacunas e decisões abertas

1. **Como o Paste real distribui "Direct Paste" na App Store** (mecanismo/entitlement) — não está no relatório; validar por protótipo antes de prometer versão App Store.
2. **Comportamento do pasteboard no macOS do dono** (privacidade; relevante sobretudo se for 15.4+/26) — spike obrigatório na F0; a verificação em 14/15/26 fica para a V1.
3. Core Data vs SwiftData — recomendação: Core Data; revisitar se SwiftData cobrir FTS5/volume sem gambiarra.
4. **Licença final** (MIT recomendada vs GPLv3; se GPLv3 ou se houver trilha App Store, definir DCO/CLA) e **nome/identidade do produto** (verificar disponibilidade do nome no GitHub, Homebrew e marcas; "Clip" é codinome). Modelo comercial foi decidido: **gratuito e open-source, sem cobrança**.
4b. **(V1; fora do MVP)** Organização/conta GitHub que hospedará o repo público, e quem será o titular do Apple Developer Program (US$ 99/ano) para a assinatura — o MVP não exige nenhum dos dois; se doações (GitHub Sponsors) serão aceitas.
5. Preços/recursos de concorrentes do relatório vêm em parte do blog do próprio Paste (fonte parcial); não bloqueiam o plano.
