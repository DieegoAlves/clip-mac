# MVP essencial — Clip (clone do Paste, macOS-only, 100 % local; MVP pessoal e gratuito, V1 open-source)

**Decisão do dono (mais recente): o MVP é um programa SÓ DELE, para uso pessoal no próprio Mac, com CUSTO ZERO (R$ 0).** Open-source/GitHub público continua sendo o plano da **V1**, não do MVP. Consequências para o MVP:
- **Sem Apple Developer Program (US$ 99/ano)**: sem Developer ID, sem notarização, sem GitHub Releases/Actions/Sparkle/Homebrew/DMG — tudo isso passa para a V1 (F4/F5).
- **Build e instalação local pelo Xcode (gratuito)**, assinatura "Sign to Run Locally"/ad-hoc, Apple ID gratuito (Personal Team) ou certificado autoassinado estável; `.app` copiado para `/Applications`. Passo a passo no `paste-clone-plan.md` seção 5.2.1.
- **Repositório**: git local (ou repo privado gratuito no GitHub, opcional).
- **Efeito prático**: o Gatekeeper não incomoda no próprio Mac que compilou. Já a permissão de **Acessibilidade (TCC)** pode ser revogada/pedida de novo a cada rebuild quando a assinatura muda (ad-hoc). **Mitigação gratuita**: usar sempre o mesmo **certificado de assinatura de código autoassinado** criado no Acesso às Chaves (*Assistente de Certificado › Criar um Certificado… › Raiz Autoassinada › Assinatura de Código › Confiar sempre*; depois assinar todas as builds com ele), ou o Personal Team.
- **Testes** apenas no macOS do dono (não se exige validar em 14/15/26; isso é da V1).

**Requisito de primeira linha (decisão do dono): desempenho e eficiência — uso MÍNIMO de CPU e RAM.** O app fica ligado o dia todo; precisa ser imperceptível. Metas, técnicas, orçamento por fase e medição estão em `paste-clone-plan.md` seção 3.14; os critérios de aceite estão na seção 4 abaixo (itens "Desempenho"). Não altera nenhuma outra decisão (MVP pessoal R$ 0, macOS-only, 100 % local, histórico universal nº 1, 4 tipos de primeira classe).

Base: `paste-clone-plan.md` (fases F0–F2, ≈ 6 semanas, seção 7). Atualizado com a decisão do dono: **o mais importante do MVP é o histórico do que foi copiado, independente do tipo do dado**.

**Decisão do dono (tipos de primeira classe):** o histórico precisa garantir com prioridade máxima **TEXTO, IMAGEM, PDF e DOCUMENTOS** (`.docx/.pages/.xlsx/.key/.numbers` copiados no Finder e conteúdo copiado de dentro desses apps). **Confirmação: o MVP = esses 4 tipos + TODOS os itens abaixo (1–7); nada foi removido nem rebaixado — só se soma a prioridade dos 4 tipos.** Os demais tipos seguem preservados genericamente (blob bruto + card de fallback).

## 0. Os 4 tipos de primeira classe (preview, busca, recolar fiel)

| Tipo | Preview (MVP) | Busca no MVP | Recolar fiel | Teste de aceite |
|---|---|---|---|---|
| **Texto** | texto renderizado (rich preservado, código monoespaçado) | pelo **conteúdo** (FTS5) | rich fiel (Return) / texto puro (⇧Return) | copiar texto do **Safari** → achar por palavra → recolar idêntico em Notes/TextEdit |
| **Imagem** | thumbnail + dimensões | por **nome de arquivo** e **app de origem** | mesmas UTIs, mesma ordem | imagem do **Preview** (e screenshot) → recolar idêntica |
| **PDF** | thumbnail da 1ª página via **`QuickLookThumbnailing`** (fallback PDFKit) | nome de arquivo + app de origem | PDF bruto / arquivo idêntico (hash igual) | página/seleção PDF **e** arquivo `.pdf` no Finder → recolar idêntico |
| **Documentos** | arquivo: thumbnail `QuickLookThumbnailing` + nome; conteúdo de app: ícone do app + trecho | nome de arquivo + app de origem (+ texto do trecho quando houver) | arquivo: cópia idêntica (snapshot, SHA-256 igual); conteúdo: UTIs proprietárias recoladas no app de origem | `.docx` no **Finder**; trecho do **Pages**/**Word** → recolar idêntico |

**Onde fica o que pesa:** no MVP imagem/PDF/documentos **não** são buscados pelo conteúdo interno. **OCR de imagem e texto indexado de PDF/documentos ficam na v1** (explícito; não bloqueiam o MVP).

## 1. Funcionalidades indispensáveis (ordem de importância)

1. **Captura e histórico UNIVERSAL — independente do tipo de dado.** Qualquer tipo de pasteboard entra: texto, rich text/RTF/HTML, imagens, arquivos/URLs de arquivo, links, cores, PDF e tipos desconhecidos/proprietários (Figma, Excel, Keynote, Xcode…). **Todas as representações (UTIs) de cada `NSPasteboardItem` são guardadas como blob bruto**, para recolar com fidelidade mesmo sem preview específico; tipos sem preview aparecem num **card genérico de fallback** (ícone do app de origem + tipo + tamanho). Mantém as exceções de privacidade (concealed/transient, apps excluídos) e o limite de tamanho configurável; é configurável por tipo nas Configurações, **ligada por padrão**. Inclui app de origem e persistência local. Sem isso não há produto; é a base de tudo.

   **Tipos de primeira classe do MVP (decisão do dono): TEXTO, IMAGEM, PDF e DOCUMENTOS** (`.docx/.pages/.xlsx/.key/.numbers` copiados no Finder **e** conteúdo copiado de dentro desses apps) — prioridade máxima de garantia: captura sem perda, **preview próprio**, **busca** e **recolar fiel no app de destino**, cada um com teste de aceite explícito. O MVP = estes 4 tipos **+ todos os outros itens desta lista** (nenhum removido ou rebaixado). Os demais tipos (cores, links, proprietários) continuam preservados de forma genérica (blob bruto + card de fallback), sem a mesma garantia de preview/busca.

   | Tipo | Preview próprio | Busca no MVP | Recolar fiel |
   |---|---|---|---|
   | Texto (plain + rich) | `TextCardView`: texto renderizado (atributos p/ rich, monoespaçado p/ código); `previewText` ≤ 2 KB no FTS5 | pelo **conteúdo** | reescreve todas as UTIs (rich fiel); ⇧Return só `.string` |
   | Imagem | `ImageCardView`: thumbnail 512 px (ImageIO) + dimensões; `public.png/tiff/jpeg/heic` brutos em blob | **nome de arquivo** (quando existir) + **app de origem** | reescreve as UTIs originais (mesma ordem) |
   | PDF | `PDFCardView`: thumbnail da 1ª página via `QuickLookThumbnailing` (fallback PDFKit); `com.adobe.pdf` bruto **e** `.pdf` copiado no Finder (URL + bookmark + metadados) | **nome de arquivo** + **app de origem** | reescreve UTIs/URLs originais |
   | Documentos | `DocumentCardView`: arquivo → thumbnail `QuickLookThumbnailing` + nome (snapshot do arquivo ligado por padrão ≤ limite configurável); conteúdo de dentro do app → todas as UTIs proprietárias (`com.apple.iWork.*`, `com.microsoft.*`, RTFD, HTML, TSV) em blob + ícone do app + `previewText` | **nome de arquivo** + **app de origem** (e texto do trecho quando houver) | fiel no app de destino |

   **OCR e texto indexado de PDF/documentos ficam na v1** (OCR de imagem via Vision; `PDFDocument.string` para PDF; extração por formato para documentos) — não afetam os critérios de aceite do MVP.
2. **Filtro de privacidade** (apps ignorados + `ConcealedType`/`TransientType`, ligado por padrão) — um gerenciador de clipboard que guarda senhas mata a confiança, ainda mais num app open-source auditável.
3. **Painel carrossel não-ativante + atalho global (⇧⌘V)** — é a cara do Paste e o maior risco de UX: abrir sem roubar o foco do app ativo.
4. **Colar no app ativo (Return) e como texto puro (⇧Return)**, com onboarding de Acessibilidade e fallback "copiado, pressione ⌘V" — fecha o ciclo copiar → ver → colar, que é o valor central.
5. **Busca (⌘F / digitar) com FTS5** — histórico ilimitado só é útil se der para achar o item rápido (< 100 ms).
6. **Pinboards básicos** (criar, fixar/desafixar via menu de contexto; itens fixados persistem) — principal diferencial de organização sobre o clipboard nativo.
7. **Menu bar + pausar captura + Settings mínimos** (atalho, apps ignorados, abrir no login, Erase History) e navegação por teclado básica com excluir/⌘Z — controle e segurança do usuário no dia a dia.

### Desempenho e eficiência (requisito transversal, vale para todos os itens acima)

| Meta | Alvo | Teto (aceite do MVP) |
|---|---|---|
| CPU em repouso | ~0 % | < 0,5 % médio em 1 h; sem wakeups além do timer |
| CPU média em uso normal | < 0,5 % | < 1 % |
| RAM (`footprint`) com 10k itens, painel fechado | 50–80 MB | ≤ 100 MB |
| RAM com 50k itens / painel aberto | < 100 MB / < 120 MB | ≤ 150 MB |
| Crescimento de RAM em 24 h ocioso | 0 MB | ≤ 5 MB |
| Painel abre (⇧⌘V → 1º frame) | < 80 ms | < 150 ms (p95) |

**Técnicas (resumo; detalhe em 3.14.2 do plano):** polling do `changeCount` com intervalo adaptativo (e suspenso em tela bloqueada/Low Power) e timer com `tolerance`/`leeway`; nada pesado no main thread; hashing/dedup/thumbnails em fila `.utility`/`.background`; blobs lidos lazy, só ao colar; thumbnails gerados uma vez e cacheados em disco com tamanho limitado (LRU); `NSCache` com limite de custo; cards virtualizados/reciclados com só os visíveis carregados; downsampling com ImageIO sem decodificar o original; Core Data com faulting/batch fetch/`fetchLimit`; FTS5 com índice enxuto; painel liberado quando fechado, sem animações/observers/monitores enquanto oculto; App Nap respeitado; sem frameworks pesados.

**Orçamento por fase:** F0 mede (polling, abertura do painel, 100k itens); F1 aplica no pipeline de captura + teste de ocioso de 1 h; F2 fecha todos os critérios (24 h ocioso, 10k/50k sem vazamento); fases seguintes não podem piorar > 10 % vs. baseline (tabela 3.14.3 do plano).

## 2. Os 3 maiores riscos técnicos e como o spike da F0 os elimina

| Risco | Por que mata o MVP | Spike F0 |
|---|---|---|
| **R1 — Privacidade do pasteboard no macOS 15.4+/26** (prompts/limites de leitura em background) | A captura pode quebrar ou ficar barulhenta; é o núcleo do app | Spike (b): polling de `changeCount` + leitura de texto/imagem/arquivo **no macOS do dono**; resultado define se segue polling, usa APIs de detecção de padrão ou leitura sob demanda, e o desenho do onboarding |
| **R2 — NSPanel não-ativante com campo de busca** (key sem ativar o app) | Foco perdido ou ⌘V caindo no app errado inutiliza o produto | Spike (a): painel abre sobre o TextEdit sem tirar o foco, aceita digitação, cola de volta; testar também Safari, Xcode, terminal, Electron |
| **R3 — ⌘V sintético via CGEvent (Acessibilidade) e sandbox** | Colar direto falha em apps especiais; sandbox/App Store inviabiliza a paridade | Spike (c): `CGEvent` ⌘V com e sem permissão + fallback, **assinando com o certificado autoassinado estável** e conferindo que a Acessibilidade sobrevive a um rebuild; confirma app **sem sandbox** como caminho (Developer ID é V1; App Store fica para v2). Complemento: spike (d) Core Data + FTS5 com 100k itens sintéticos garante busca < 100 ms (R6) |

**Risco adicional (R18) — regressão de desempenho (CPU/RAM):** vazamentos, wakeups extras, observers esquecidos com o painel oculto, caches sem limite ou features v1 pesadas fazem o app consumir recursos o dia todo. **Mitigação (custo R$ 0):** orçamento por fase com gate; suíte `ClipPerformanceTests` com `XCTMetric` (clock, CPU, memória, armazenamento, signposts) e baselines rodados localmente antes de cada merge relevante (desvio > 10 % reprova); teste de 24 h ocioso e de 10k/50k itens com Instruments/`footprint`/`leaks`; checklist de PR ("cria timer/observer/cache? tem teto e é removido quando oculto?"); orçamento tem precedência sobre feature.

Critério de saída da F0: 4 vídeos/logs (painel sem tirar foco e colando; monitor capturando texto/imagem/arquivo; ⌘V funcionando/fallback; busca em 100k < 100 ms) **+ números de CPU do polling, abertura do painel e RAM com 100k itens dentro do orçamento acima**.

## 3. O que NÃO entra no MVP (v1 / v2)

**v1 (lançamento público):** retenção configurável (MVP: só "sempre" + apagar tudo), pausa com duração, altura ajustável/Compact Mode, Quick Paste ⌘1–9, atalhos completos, Power Search (filtros tipo/app/data), **OCR de imagem e texto indexado de PDF/documentos**, Jump to History, cor/reorder/atalhos de pinboards, **Paste Stack**, Quick Look, cores (swatch hex), preview de link/navegador embutido, edição/rótulo/novo item, esconder em screen share, App Intents, localização, polimento Liquid Glass, e **toda a distribuição/custo (movida do MVP)**: Apple Developer Program (US$ 99/ano), Developer ID, notarização, DMG, Sparkle, GitHub Releases/Actions (CI), Homebrew cask, publicação open-source e validação em macOS 14/15/26.

**v2:** MCP (`clipmcp`), Intelligent Clipboard / Apple Intelligence, edição de imagem, share/action extension, build App Store sandboxed, criptografia em repouso.

**Fora de escopo definitivo:** iCloud/CloudKit/sync, iOS/iPad, Teams/pinboards compartilhados, licenciamento/pagamento.

**Também fora do MVP (trabalho de repositório):** tornar o repo público, `release.yml` completo, `CONTRIBUTING`/`SECURITY` e afins ficam para F4/F5; no MVP basta build local pelo Xcode instalado em `/Applications` (sem DMG, sem notarização, sem conta paga).

## 4. Definição de pronto (resumo da seção 7 do plano)

- **Histórico universal**: copiar texto, rich text, imagem, arquivo, URL, cor, PDF e tipos desconhecidos/proprietários em ≥ 6 apps sempre gera item (preview ou card genérico), com dedup e histórico preservado após reiniciar.
- **Tipos de primeira classe** (cada teste: item aparece com preview correto, é achável na busca e recola idêntico no app de destino — mesmas UTIs, mesma ordem):
  - **Texto**: copiar do Safari (plain+HTML) → card com texto renderizado; busca por palavra do **conteúdo** em < 100 ms; Return em Notes/TextEdit preserva formatação; ⇧Return cola texto puro idêntico à seleção.
  - **Imagem**: copiar do Preview (e screenshot ⌃⇧⌘4) → card com thumbnail e dimensões; busca por app de origem ("Preview") e, para arquivo copiado no Finder, por nome de arquivo; recolar em Preview/Notes/Keynote dá imagem idêntica (bytes das UTIs iguais).
  - **PDF**: (i) página/seleção copiada no Preview → `kind=pdf` com thumbnail da 1ª página; (ii) `.pdf` copiado no Finder → thumbnail `QuickLookThumbnailing` + nome; busca por nome e app; recolar (i) no Preview e (ii) no Finder/Mail gera o mesmo PDF (hash igual).
  - **Documento (arquivo)**: `.docx` (e `.pages/.xlsx/.key/.numbers`) copiado no Finder → thumbnail + nome; busca por nome; recolar no Finder cria cópia idêntica (SHA-256 igual), mesmo se o original foi movido/apagado (snapshot).
  - **Documento (conteúdo de dentro do app)**: trecho do Pages e do Word (e célula/intervalo do Excel) → ícone do app + trecho; busca por texto do trecho (quando houver) e por app; recolar no app de origem (e TextEdit para o texto) reproduz formatação e conteúdo idênticos.
  - **Escopo de busca**: no MVP imagem/PDF/documentos **não** são achados pelo conteúdo interno (OCR e texto de PDF/docs = v1); o teste cobre nome de arquivo + app de origem para esses três e conteúdo para texto.
- **Fidelidade (teste testável)**: copiar de Figma, Excel, Finder, Xcode e Keynote e recolar o item do histórico no app de origem dá resultado idêntico ao da cópia original (mesmas UTIs, mesma ordem).
- **Tipos de primeira classe (testes explícitos, cada um: aparece com preview correto, é achável e recola idêntico):** (a) texto copiado do **Safari** — busca pelo conteúdo, rich/plain fiel; (b) imagem do **Preview** — thumbnail, busca por app/nome, recolar idêntica; (c) **PDF** como página/seleção e como arquivo no Finder — thumbnail `QuickLookThumbnailing`, recolar com hash igual; (d) **`.docx`** (e `.pages/.xlsx/.key/.numbers`) no Finder — thumbnail, busca por nome, cópia idêntica mesmo se o original for movido (snapshot); (e) trecho do **Pages**/**Word** recolado no app de origem idêntico à colagem direta. Detalhe em `paste-clone-plan.md` seção 7, itens 1d–1i.
- Captura universal configurável por tipo nas Configurações (ligada por padrão) e com limite de tamanho configurável.
- Itens `Concealed`/`Transient` e apps ignorados **nunca** são salvos (mesmo com captura universal ligada); pausa visível no menu bar.
- ⇧⌘V abre o painel em < 150 ms sem tirar o foco; Return cola e ⇧Return cola texto puro (Notes, TextEdit, Safari, Xcode, Slack, Terminal); sem Acessibilidade → copia e guia o usuário.
- Busca < 100 ms com 50k itens; pinboards básicos persistem; Delete + ⌘Z e Erase History funcionam.
- **Desempenho (substitui e endurece o antigo "CPU < 1 % em repouso, memória < 150 MB com 10k itens")**:
  - CPU em repouso ~0 % (aceite < 0,5 % médio em 1 h, sem Energy Impact "Alto"); CPU média em uso normal < 1 %.
  - RAM (`footprint`) com 10k itens e painel fechado: alvo 50–80 MB, **teto 100 MB**; 150 MB só como teto com 50k itens ou painel aberto.
  - **Teste de 24 h ocioso**: crescimento de RAM ≤ 5 MB e CPU < 0,5 %.
  - **10k e 50k itens, abrir/fechar painel 200× e rolar tudo: sem vazamento** (Leaks/Allocations sem leaks, `footprint` estável ± 5 MB).
  - Captura de imagem 8k / PDF 50 MB / `.docx` 50 MB sem bloquear o main thread (> 8 ms) e sem pico residual de RAM; blobs só lidos ao colar; thumbnails gerados uma vez e em cache limitado.
  - Painel fechado = sem animações/timers/observers de UI; App Nap respeitado.
  - Medido com Instruments (Time Profiler, Allocations, Leaks, Energy Log), Activity Monitor, `footprint`/`vmmap`; `ClipPerformanceTests` (XCTMetric) verdes localmente. Itens 5, 5b–5f da seção 7 do plano.
- Zero conteúdo em logs e zero tráfego de rede.
- 7 dias de uso interno sem perda de dados (3 dias sem crash); testes unitários + UI "abrir → buscar → colar" verdes localmente (`xcodebuild test`; CI é V1).
- **Instala e roda no Mac do dono via Xcode** (`.app` em `/Applications`), **permissão de Acessibilidade sobrevive a rebuilds** (assinatura estável: certificado autoassinado ou Personal Team), **custo R$ 0**. Testado no macOS do dono (14/15/26 não exigidos). *(Removido do MVP → V1: DMG assinado/notarizado em máquina limpa.)*
