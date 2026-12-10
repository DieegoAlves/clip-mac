# Clip no macOS 27 ("Golden Gate"): o que muda, o que pode quebrar, o que melhorar

Data da pesquisa: 10/12/2026. Código auditado: `main` @ `88fa08c` (somente leitura; nada foi alterado no código).
Máquina de teste: macOS 27.2.1, Xcode 27.2 (Swift 6.4.2), Apple Silicon. O Clip instalado estava rodando havia ~22 h.

> **Como ler as marcas.** ✅ = confirmado em fonte oficial da Apple ou no SDK instalado aqui. 🔎 = observado nesta máquina.
> ⚠️ = só em fonte de terceiros (blog, fórum). ❓ = **não confirmei**; não vou supor.

---

## 1. Resumo (leia só isto se tiver pressa)

**Boa notícia:** o Clip não está quebrado no macOS 27.2.1. 🔎 O app ligado há 22 h usa **0,0 % de CPU e ~20 MB** de memória (`ps`), e o banco tem item capturado hoje às 11:07. Nenhuma API que o Clip usa foi removida (conferi nas notas oficiais e nos cabeçalhos do SDK 27).

**O que merece atenção (por ordem):**

| # | Risco | Situação | Esforço |
|---|-------|----------|---------|
| C1 | **Permissão de Acessibilidade mudou no macOS 27.3** (cola via ⌘V sintético) | ✅ oficial, em RC/beta; *quem já deu permissão mantém*; instalações novas podem cair num fluxo diferente | médio |
| C2 | **Privacidade da área de transferência** (`accessBehavior`): o Clip lê o pasteboard em segundo plano e **não trata** "perguntar"/"negar" | ✅ API oficial; ❓ não confirmei se a pergunta já é aplicada por padrão no 27.x | baixo–médio |
| C3 | **Assinatura própria**: trocar o certificado "Clip Local Signing" faz o macOS tratar como app novo | ⚠️ evidência de terceiro + decisão D-22 do projeto | baixo (disciplina) |
| A1 | `NSAttributedString.draw(with:options:)` marcado "a ser descontinuado" no SDK 27 (`CardView.swift:153,156`) | ✅ SDK instalado | baixo |

**As 3 melhores oportunidades** (detalhes na seção 5): (1) tratar `accessBehavior` + aviso amigável; (2) botão de "diagnóstico de permissões" que explica Acessibilidade/Colar de outros apps e o que fazer após atualizar; (3) teste de atualização + medição com 10 mil/50 mil itens (A3 e R2), que fecham as pendências do plano. O polling atual já custa ~0 % de CPU (R3: não mexer).

---

## 2. O que mudou no macOS 27 e afeta um app como o Clip

### 2.1 Pasteboard / privacidade da área de transferência
- ✅ `NSPasteboard.accessBehavior` existe desde o macOS 15.4, com os casos `default`, `ask`, `alwaysAllow`, `alwaysDeny`. O padrão do pasteboard geral é **perguntar quando o acesso é programático**; acesso "originado pelo usuário e relacionado a colar" é sempre permitido. Depois do primeiro alerta o app passa a aparecer em Ajustes do Sistema e o usuário escolhe. Fonte: [NSPasteboard.AccessBehavior](https://developer.apple.com/documentation/appkit/nspasteboard/accessbehavior-swift.enum), [.default](https://developer.apple.com/documentation/appkit/nspasteboard/accessbehavior-swift.enum/default), [NSPasteboard](https://developer.apple.com/documentation/appkit/nspasteboard).
- ✅ Existem APIs de **detecção sem ler o conteúdo** (`detectedPatterns`, `detectedValues`): [padrões de detecção](https://developer.apple.com/documentation/appkit/nspasteboard-detection-patterns). Servem para "tem URL/telefone?" — não para um histórico completo.
- ✅ Nas notas do macOS 27.2, a chave de teste `EnablePasteboardPrivacyDeveloperPreview` foi **removida** — [notas do macOS 27.2](https://developer.apple.com/documentation/macos-release-notes/macos-27_2-release-notes). Isso sugere que o comportamento saiu do modo "preview", mas **a nota não diz que a pergunta é obrigatória para todos** (❓ não confirmado).
- ⚠️ Relatos de terceiros divergem: um dev diz que no 27.0.1 a chave de preview fazia a leitura travar em vez de mostrar o alerta, e que o reteste no 27.2 estava pendente ([kopi #21](https://github.com/code-devanshu/kopi/issues/21)); um artigo diz que "até meados de 2026 não era aplicado por padrão" ([DEV](https://dev.to/jrw0ng/macos-tahoe-has-built-in-clipboard-history-heres-what-its-still-missing-for-developers-2026-4eko)). O mesmo projeto notou que o painel se chama **"Colar de outros apps"** (*Paste from Other Apps*) e que a permissão sobreviveu a atualização com o mesmo certificado ([kopi #21](https://github.com/code-devanshu/kopi/issues/21)).
- 🔎 Teste nesta máquina: um binário de teste meu (sem interação) leu `accessBehavior = 2` (`alwaysAllow`). Não sei explicar por que não foi `default` (0): pode ser o padrão efetivo atual ou herança do Terminal. **Não tire conclusão disso.** Falta rodar o mesmo teste *dentro* do Clip.

### 2.2 Acessibilidade / ⌘V sintético (CGEvent) — **o ponto mais importante**
- ✅ **macOS 27.3 (beta 2 → RC):** "Device Control and Data Access" foi dividido em **"System & App Protection Override"** e **"Accessibility"**; há opção "perguntar toda vez", orientação para conceder só a apps específicos e um **indicador de transparência** quando um app controla outro. *"Todas as permissões já concedidas continuam valendo"* e *"apps conhecidos não são afetados"*. Apps de tecnologia assistiva podem pedir *entitlements* para o fluxo antigo; "detalhes dos entitlements em breve". Fonte: [notas do macOS 27.3](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes).
- ✅ Na mesma nota: apps que usam a API CoreGraphics para **postar eventos de teclado/mouse** podiam não mostrar a "atividade ao vivo" direito (corrigido). É exatamente o que o `CGEvent` do Clip faz.
- ⚠️ Cobertura: a lista "Accessibility" fica só para apps com "designação de acessibilidade" (leitores de tela etc.) e não aceita adição manual ([9to5Mac](https://9to5mac.com/2026/11/16/macos-27-3-includes-new-privacy-controls-for-full-disk-access-and-more/), [TidBITS](https://tidbits.com/2026/12/08/macos-27-3-makes-powerful-app-permissions-scarier-and-more-confusing/) — este último só aparece nos resultados de busca; não abri o artigo).
- ❓ **Não confirmei** qual das duas listas um app como o Clip (colar via ⌘V) usará em instalação nova no 27.3, nem o que `AXIsProcessTrusted()` devolve no modo "perguntar toda vez". Um post de fórum afirma que só apps assistivos seriam notarizados com o entitlement de Acessibilidade, mas a página do fórum bloqueou meu acesso e nenhuma outra fonte confirma notarização ([fórum Apple](https://developer.apple.com/forums/thread/858570)) — **tratei como não confirmado**.

### 2.3 Atalhos globais
- ❓ Nada nas notas do 27/27.2/27.3 sobre `RegisterEventHotKey` (Carbon). Não encontrei quebra nem depreciação. O Clip usa Carbon (`HotKeyManager.swift:33`), que não exige Input Monitoring.

### 2.4 Menu bar, materiais, Liquid Glass
- ✅ No macOS 27, **menus (barra e contexto) mostram menos ícones**: `NSMenu` esconde ícones simbólicos por padrão em apps ligados ao SDK 27; existe `NSMenuItem.preferredImageVisibility` — [notas do macOS 27](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes) (seção AppKit).
- ✅ Apps que adotaram Liquid Glass no macOS 26 recebem refinamentos automáticos; há um novo efeito de vidro interativo e ajustes de *scroll edge*: [Modernize your AppKit app (WWDC26)](https://developer.apple.com/videos/play/wwdc2026/289/) (resumo via busca; não li a transcrição completa).
- ⚠️ Blogs afirmam que a barra de menus agora é **uma única janela** (por isso Bartender/Ice e similares quebraram) — [Public Space](https://www.publicspace.net/blog/macos-27-menu-bar/). A Apple não documenta isso nas notas; o `NSStatusItem` público segue existindo (❓ sem confirmação oficial de mudança de API).
- ✅ Novidades de menor relevância: `NSRefreshController` (puxar-para-atualizar), `NSApplication.presentationOptions.disableScreenCornerInteractions`, mudanças em gesture recognizers/`NSTextView` — nada disso é usado pelo Clip (busquei no código).

### 2.5 SwiftUI, Swift 6.x, Xcode
- ✅ Xcode 27 traz **Swift 6.4**, exige macOS 26.6+ e só roda em Apple Silicon. Alvo de implantação ≥ 27.0 **não gera Universal por padrão** (sem x86_64). [Notas do Xcode 27](https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes).
- ✅ SwiftUI 27: menus com menos ícones, `FileDocument` descontinuado (o Clip não usa SwiftUI; D-13) — [notas do macOS 27](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes).
- ✅ Intel: apps Intel **não rodam no macOS 28** (aviso no "Obter Informações"). O Clip é só arm64 (verifiquei com `lipo`: `arm64`) — sem impacto.

### 2.6 App Intents / Spotlight / Shortcuts / Apple Intelligence
- ✅ App Intents: limite acumulado de 10 MB por `AppEntity`; renomeações de esquemas (ex.: `calendar.deleteEvent`) — irrelevante hoje, mas relevante **se** o Clip expuser intents. Notas do macOS 27 (link acima).
- ✅ Foundation Models: o modelo no dispositivo e `PrivateCloudComputeLanguageModel` têm correções; Core Spotlight tem `SpotlightSearchTool` com nota sobre limite de contexto do modelo local (mesmas notas).
- ✅ Core AI: o Neural Engine passou a ser restrito em segundo plano e exige entitlement novo (`…continued-processing.inference`) — **só importa se um dia o Clip rodar IA em background**; hoje não.
- ❓ Não encontrei nenhuma API oficial nova de "histórico de área de transferência" do sistema que substitua apps como o Clip (um artigo cita histórico nativo no Tahoe, mas é terceiro: [DEV](https://dev.to/jrw0ng/macos-tahoe-has-built-in-clipboard-history-heres-what-its-still-missing-for-developers-2026-4eko); não verifiquei).

### 2.7 Segurança / Gatekeeper / TCC
- ✅ `spctl --purge` novo (limpa entradas de apps não montados). ✅ "Apps não acessam mais o banco TCC local diretamente" (o Clip não acessa). ✅ Acesso a contêineres de **outros desenvolvedores** passa a ser negado por padrão (o Clip só usa `~/Library/Application Support/Clip`). Todas nas [notas do macOS 27](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes).
- ❓ Não encontrei mudança oficial do Gatekeeper para apps assinados por certificado próprio/ad-hoc. Continua valendo: sem notarização, o usuário precisa de "Abrir mesmo assim" em Privacidade e Segurança (comportamento descrito por terceiros, ⚠️).

---

## 3. Auditoria do código (o que pode quebrar ou mudar)

| Item | Onde | O que acontece no macOS 27 | Risco |
|------|------|----------------------------|-------|
| Leitura do pasteboard em segundo plano | `Sources/ClipCapture/PasteboardReading.swift:24` e `:32-34` (`pasteboardItems`, `item.data(forType:)`); disparo em `ClipboardMonitor.swift:150-188` | Acesso **programático** → sujeito a `ask`/`alwaysDeny`. Nenhum código lê `accessBehavior` (busca em `Sources`: zero ocorrências). Se negado, o histórico deixa de crescer **sem aviso**. | **Alto** (C2) |
| Verificação de tipos antes da leitura | `PasteboardReading.swift:21-27` + `CapturePipeline.swift:47` | Ler `item.types` também passa por `pasteboardItems`; ❓ não confirmei se isso já aciona o alerta. Se acionar, o filtro de sensível "antes de ler" deixa de ser gratuito. | Médio |
| ⌘V sintético | `Sources/ClipPaste/PasteService.swift:13-22` (`CGEvent`, `.cghidEventTap`) e `:60-62,90-91` | Fluxo de permissão novo no 27.3 (seção 2.2). O fallback "copiado, aperte ⌘V" já existe (`PasteResult.copiedNeedsAccessibility`) — **bom**. | **Alto** (C1) |
| Checagem de permissão | `Sources/ClipPaste/Accessibility.swift:13` (`AXIsProcessTrusted`), `:19` (prompt), `:24-26` (URL `Privacy_Accessibility`) | Pode apontar para o painel errado em instalação nova no 27.3; ❓ comportamento exato não confirmado. | Alto |
| Espera de concessão por *polling* | `Accessibility.swift:33-45` (timer de 1 s, ≤180 s) | Só existe enquanto espera — correto para CPU. Se a permissão virar "perguntar toda vez", o app nunca "vê" `isTrusted == true`. | Médio |
| Atalho global | `Sources/ClipPaste/HotKeyManager.swift:33` | Sem mudança conhecida (❓ sem nota oficial). | Baixo |
| Desenho de texto dos cards | `Sources/ClipUI/CardView.swift:153,156` (`NSAttributedString.draw(with:options:)`) | ✅ **Marcado `API_DEPRECATED … API_TO_BE_DEPRECATED`** no SDK 27 (conferi em `NSStringDrawing.h`). Ainda funciona; gera aviso de compilação. | Baixo |
| `NSMutableParagraphStyle` | `CardView.swift:142` | Um blog dizia "removido" no SDK 27; **o cabeçalho do SDK 27 instalado aqui prova que continua existindo** (`NSParagraphStyle.h:371`). Falso alarme. | Nenhum |
| Painel flutuante | `Sources/ClipUI/ClipPanel.swift:9-19` (`.nonactivatingPanel`, `level = .popUpMenu`) e `PanelController.swift:112-116` (monitor global de mouse) | Sem nota oficial de quebra. O monitor global de **mouse** não exige permissão extra (só teclado exige). ❓ Testar visualmente no Liquid Glass. | Baixo |
| Material do painel | `Sources/ClipUI/PanelContentView.swift:78` (`.hudWindow`, `blendingMode: .behindWindow`) | Continua disponível. Aparência pode diferir da regra do Liquid Glass; ❓ sem nota oficial. | Baixo |
| Menu do ícone | `Sources/Clip/AppDelegate.swift:142-154` | Itens sem ícone → a regra "menos ícones" **não afeta**. Gestores de ícone da barra (Bartender etc.) podem esconder o Clip (⚠️ terceiros). | Baixo |
| Selecionar `.app` | `Sources/ClipUI/SettingsWindowController.swift:328-329` | ✅ No SDK 27, `allowedContentTypes` ajusta `canChooseFiles/Directories` sozinho. Com `.applicationBundle` deve continuar escolhendo `.app`; **testar uma vez**. | Baixo |
| Iniciar no login | `SettingsWindowController.swift:103,263` (`SMAppService.mainApp`) | Sem nota de mudança. Exige o app estar no lugar certo e assinado de forma estável. | Baixo |
| Deployment target | `Package.swift:23` (`.macOS(.v14)`); `Scripts/build-app.sh:68` (`LSMinimumSystemVersion 14.0`) | Funciona no 27. Subir para 27 deixaria de gerar x86_64, mas o Clip já é só arm64. Só vale subir se usar API nova. | Nenhum |
| `swift-tools-version` | `Package.swift:1` (6.0) | Compatível com Swift 6.4 (não rodei build, por ser auditoria somente leitura). | Baixo |
| Entitlements / Hardened Runtime | `Scripts/build-app.sh:81,89` — `codesign` **sem** `--options runtime` e **sem** arquivo de entitlements; `Info.plist` gerado em `:51-74` sem chave de uso/permissão | Sem Hardened Runtime não dá para notarizar. Hoje não afeta o macOS 27 para uso pessoal. | Baixo (vira médio se for notarizar) |
| Assinatura estável | `Scripts/build-app.sh:79-81`; `docs/DECISIONS.md` D-22 | Requisito designado fixo (`identifier + certificate leaf`) — é o que mantém a permissão entre builds. ⚠️ Teste de terceiro no 27.0.1 mostrou o mesmo comportamento. | Médio (C3) |

---

## 4. Evidência coletada nesta máquina (macOS 27.2.1)
- `ps` do processo Clip (iniciado 09/12 12:36): **CPU 0,0 %, RSS ≈ 20 MB**, 22 h 47 min ligado. Mais que os ~14 MB do plano; pode ser crescimento normal (1.670 itens no banco) — vale registrar a tendência.
- `~/Library/Application Support/Clip/clip.sqlite`: 1.670 itens; **último item capturado hoje 11:07** → captura em segundo plano está funcionando hoje, sem sinal de bloqueio.
- Log do sistema (últimas 2 h) sem mensagens de pasteboard relacionadas ao Clip.
- `lipo -archs`: `arm64`. `codesign -dv`: `Identifier=app.clip.mac`, sem TeamIdentifier (esperado).
- O que **não** consegui verificar: o `accessBehavior` do **próprio Clip** (só um processo externo de teste) e o comportamento no 27.3 (esta máquina está no 27.2.1).

---

## 5. Oportunidades priorizadas

Escala de esforço: **P** (≤ 2 h), **M** (½ a 1 dia), **G** (vários dias). "CPU/Mem" = impacto esperado sobre o consumo em repouso.

### 5.1 CRÍTICO — pode quebrar no macOS 27

| ID | Ação | Esforço | CPU / Memória |
|----|------|---------|---------------|
| **C1** | **Preparar o colar para o 27.3.** (a) Testar numa máquina com 27.3 (RC) o colar via ⌘V com permissão antiga *e* com instalação limpa; (b) em `Accessibility.swift`, se `AXIsProcessTrusted()` for falso, **não** insistir: manter o fallback "copiado, aperte ⌘V" e mostrar o aviso com passos corretos; (c) abrir o painel certo de Ajustes (pode ser "System & App Protection Override"); (d) documentar no README os dois caminhos. Aguardar os detalhes de entitlement que a Apple prometeu. | M | Nenhum (só código de erro/UX). O polling de 1 s já existe e só roda enquanto espera. |
| **C2** | **Tratar `NSPasteboard.accessBehavior`.** Ler na inicialização e ao ativar o app; se `.ask`/`.alwaysDeny`, mostrar item no menu ("Clip não consegue ler a área de transferência — abrir Ajustes") e **parar o monitor** em vez de tentar ler (como faz o app Clipsody, segundo [PR #15](https://github.com/tillackt/clipsody/pull/15)). Testar o *primeiro alerta* com um app limpo (`tccutil reset Pasteboard app.clip.mac`, ❓ comando não confirmado em fonte oficial) e documentar. | P–M | Reduz CPU (para de tentar quando negado). Custo de memória ~0. |
| **C3** | **Congelar a identidade de assinatura.** Nunca regenerar o certificado "Clip Local Signing"; guardar backup do `.p12`; manter o requisito designado do `build-app.sh`. Isso preserva Acessibilidade *e* "Colar de outros apps" entre builds. | P (disciplina + backup) | Nenhum |

### 5.2 ALTO VALOR, BAIXO ESFORÇO

| ID | Ação | Esforço | CPU / Memória |
|----|------|---------|---------------|
| **A1** | Trocar `draw(with:options:)` por `draw(with:options:context:)` em `CardView.swift:153,156` (remove aviso do SDK 27). | P | Neutro. |
| **A2** | **Tela "Permissões e diagnóstico"** nos Ajustes: mostra, com verde/vermelho, Acessibilidade, `accessBehavior`, atalho global registrado e "Abrir no login"; botão "Copiar relatório". Reduz suporte e cobre o pendente "permissão depois de atualizar". | M | Nenhum em repouso (só ao abrir os Ajustes). |
| **A3** | **Teste de atualização**: script que gera duas builds com o mesmo certificado, instala uma sobre a outra e confirma que a permissão continua (fecha a pendência do plano; hoje só há evidência de terceiro). | P | Nenhum. |
| **A4** | Adicionar `--options runtime` ao `codesign` **só** se for notarizar; senão deixar como está. | P | Nenhum. |
| **A5** | Registrar a tendência de memória (RSS ≈ 20 MB hoje vs. ~14 MB no plano) no `perf-soak.sh`, para detectar vazamento lento. | P | Nenhum (medição). |

### 5.3 O RESTO (valor médio, ordem sugerida)

| ID | Ação | Esforço | CPU / Memória |
|----|------|---------|---------------|
| **R1** | **Notarização**: exige Apple Developer Program (US$ 99/ano) — contradiz o objetivo "sem custo". Alternativa sem custo: manter o passo extra "Abrir mesmo assim" documentado no README. Decisão do dono. | G (e dinheiro) | Nenhum. |
| **R2** | **Teste com 10 mil e 50 mil itens** com o `clip-seed` já existente; comparar com as metas do plano (abertura do painel, busca FTS5, RSS). Incluir arquivos grandes e Finder/Preview reais (pendência atual). | M | É medição; pode revelar memória a otimizar (ex.: thumbnails). |
| **R3** | Avaliar **mover o monitor de ativo (polling adaptativo) para híbrido**: hoje já custa ~0 % (🔎 0,0 %). Só vale se o macOS 27 oferecer notificação nativa de mudança — ❓ **não encontrei** API assim; manter o polling. | — (não fazer agora) | — |
| **R4** | **Intents/Atalhos** ("Colar o último item", "Buscar no histórico"): dá integração com Spotlight/Shortcuts. Cuidado com o limite de 10 MB por entidade ([notas](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes)); expor só id + prévia curta. | G | + memória do processo de intents (carrega sob demanda); deve ser um *target* separado para não pesar o app. |
| **R5** | Revisar visual no Liquid Glass 27: testar painel e Toast com "Reduzir transparência" e o novo controle de transparência; ajustar material se ficar ilegível. | P–M | Neutro. |
| **R6** | Foundation Models no dispositivo (resumo/título automático de itens longos): **não recomendado agora** — contraria "quase nenhum CPU/memória" (carregar modelo custa centenas de MB). Se um dia: sob demanda, nunca em captura. | G | **Alto aumento** — evitar. |
| **R7** | Documentar suporte: `LSMinimumSystemVersion` 14.0 mantido; só subir para 27 ao usar API 27 exclusiva. | P | Nenhum. |
| **R8** | Conferir se gerenciadores de ícones da barra de menus (Bartender/Ice) escondem o Clip no 27 e orientar no README. | P | Nenhum. |

### 5.4 O que eu **não** recomendo mexer
Trocar AppKit por SwiftUI (D-13, o painel é leve justamente por ser AppKit puro), mudar o filtro de sensíveis (continua o mesmo padrão `ConcealedType`/`TransientType`), ou subir o alvo para macOS 27 sem necessidade.

---

## 6. Pendências do plano e o que este estudo diz sobre elas
- **Assinatura/notarização:** ver R1 e C3. Nada novo e oficial no macOS 27 sobre Gatekeeper para apps com certificado próprio (❓).
- **Acessibilidade após atualizar:** evidência de terceiro (mesmo certificado → permissão mantida, macOS 27.0.1) é favorável; **falta provar no Clip** (A3). Para instalações novas no 27.3, ver C1.
- **Testes 10 mil / 50 mil itens:** ver R2. Hoje o banco real tem 1.670 itens e o app está em ~20 MB / 0 % CPU.

## 7. Não coberto
- Transcrições completas das sessões da WWDC 2026 (só o resumo da sessão "Modernize your AppKit app" via busca).
- Build/teste do Clip com o SDK 27 (auditoria foi somente leitura; não rodei `swift build`).
- Macs com macOS 27.3 e instalação limpa; comportamento real de `accessBehavior` dentro do Clip.
- Páginas bloqueadas por verificação de bot (fórum da Apple) e artigos pagos/indisponíveis.

---

## 8. Fontes
**Oficiais (Apple)**
- [macOS 27 Golden Gate Release Notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes)
- [macOS 27.2 Golden Gate Release Notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_2-release-notes)
- [macOS 27.3 Golden Gate (RC) Release Notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes)
- [Xcode 27 Release Notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes)
- [NSPasteboard](https://developer.apple.com/documentation/appkit/nspasteboard) · [AccessBehavior](https://developer.apple.com/documentation/appkit/nspasteboard/accessbehavior-swift.enum) · [AccessBehavior.default](https://developer.apple.com/documentation/appkit/nspasteboard/accessbehavior-swift.enum/default) · [Padrões de detecção](https://developer.apple.com/documentation/appkit/nspasteboard-detection-patterns)
- [Modernize your AppKit app — WWDC26](https://developer.apple.com/videos/play/wwdc2026/289/)
- Cabeçalhos do SDK 27 instalado (`NSPasteboard.h`, `NSStringDrawing.h`, `NSParagraphStyle.h`)

**Terceiros (⚠️ use com cautela)**
- [kopi #21 — reteste de privacidade do pasteboard no macOS 27.2](https://github.com/code-devanshu/kopi/issues/21)
- [clipsody PR #15 — respeitar acesso ao pasteboard](https://github.com/tillackt/clipsody/pull/15)
- [9to5Mac — macOS 27.3 e controles de privacidade](https://9to5mac.com/2026/11/16/macos-27-3-includes-new-privacy-controls-for-full-disk-access-and-more/)
- [TidBITS — macOS 27.3 e permissões](https://tidbits.com/2026/12/08/macos-27-3-makes-powerful-app-permissions-scarier-and-more-confusing/) (só trecho de busca)
- [Public Space — barra de menus no macOS 27](https://www.publicspace.net/blog/macos-27-menu-bar/)
- [DEV — histórico de área de transferência no Tahoe](https://dev.to/jrw0ng/macos-tahoe-has-built-in-clipboard-history-heres-what-its-still-missing-for-developers-2026-4eko)
- [Fórum Apple — entitlement de Acessibilidade no 27.3](https://developer.apple.com/forums/thread/858570) (inacessível para mim; não usado como fato)
