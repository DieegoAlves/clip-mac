# Captura e gravação de tela no Clip — pesquisa de mercado

Data: 2026-12-10 · Escopo: só pesquisa, nenhum código foi alterado.

## 1. Resumo (leia só isto se tiver pressa)

- **Recomendação:** o MVP é **captura de tela estática (área, janela, tela cheia) que cai direto no histórico do Clip**, com atalho global, **OCR sob demanda** (copiar texto da imagem) e uma anotação mínima (seta, retângulo, desfoque). **Sem gravação de vídeo no MVP.**
- **Por quê:** é onde o Clip tem vantagem real. O histórico, a busca e o colar já existem; os concorrentes pagos vendem justamente "histórico + captura". E é barato: captura estática não deixa nada rodando em segundo plano.
- **Gravação de vídeo/GIF** fica para a v2 (e só como recurso simples). **Nuvem, câmera, editor de vídeo, captura com rolagem** ficam de fora no começo ou para "depois".
- **Cuidado principal:** pedir a permissão de **Gravação de Tela** pode ser um atrito grande (no macOS Sequoia o sistema volta a perguntar todo mês). Isso precisa de aviso claro na instalação.

---

## 2. O app atual (o que já existe)

Lido no README e no código:

- Swift 6, AppKit puro, SwiftPM, app de barra de menus (~13–14 MB de RAM, CPU ≈ 0 %). Módulos: `ClipCore`, `ClipStorage` (SQLite + FTS5 + blobs), `ClipCapture` (monitor da área de transferência), `ClipPaste`, `ClipUI` (`README.md`, seção "Estrutura").
- **Como imagens são guardadas hoje:** o item vira um registro no SQLite e o conteúdo vai para arquivo em `Blobs/<2 letras>/<sha256>` (`Sources/ClipStorage/BlobStore.swift:6-35`); mesmo conteúdo = mesmo arquivo (dedup). Miniaturas ficam num cache separado (`ThumbnailStore.swift`, pasta `Thumbs/`). O tipo "imagem" é detectado por UTI (`Sources/ClipCore/KindDetector.swift:22`). Limite padrão de 200 MB por item (README, "Ajustes").
- **O que isso significa:** uma captura de tela pode entrar no histórico **sem passar pelo pasteboard**: o app grava o PNG no `BlobStore` e cria o item direto no repositório. Já há busca (FTS5), pinboards, colar e miniaturas prontos para reaproveitar. O texto do OCR pode ir para o índice FTS5, e aí a busca acha o texto de dentro das imagens.
- O app **não faz rede** (README, "Privacidade"). Esse é um ponto de marca: qualquer recurso de nuvem quebraria essa promessa.
- Permissões hoje: só Acessibilidade (para colar). Captura de tela exige uma **nova** permissão (Gravação de Tela).

---

## 3. Mercado — tabela comparativa

Observação importante: **os preços divergem bastante entre as fontes** (várias são blogs comparativos). Marquei "≈" e "verificar" onde há conflito. Antes de citar um preço em qualquer lugar, confira na página oficial.

| Ferramenta | Captura (área / janela / tela) | Rolagem | OCR | Anotação / desfoque | GIF / vídeo | Imagem fixa na tela | Nuvem | Histórico | Preço (≈) |
|---|---|---|---|---|---|---|---|---|---|
| **App nativo macOS** (⇧⌘5) | Sim (tela inteira, janela, área) | Não | Não (só pelo Live Text do sistema nas imagens) | Marcação básica no Visualização/miniatura | Grava tela, microfone, cliques, timer; HDR no macOS 26+ | Não | Só iCloud/arquivos | Não | Grátis |
| **CleanShot X** | Sim | Sim | Sim | Sim, completo | Sim (vídeo e GIF) | Sim | Sim (opcional, 1 GB no plano básico) | Sim | ≈ US$ 29–35 único + atualizações, e plano Pro por assinatura (valores conflitam, verificar) |
| **Shottr** | Sim | Sim | Sim | Sim, inclui pixelar/desfocar só o texto | **Não grava vídeo** | Sim (fixar flutuante) | Links (S3 e outros) | Não confirmado | ≈ US$ 8–30 único (conflito entre fontes) |
| **Xnapper** | Sim (área e janela) | **Não** | Sim (usa o Vision da Apple) | Sim (seta, forma, texto, desfoque) + fundo bonito | Não citado | Não citado | Não | Sim | ≈ US$ 30–50 único (1 ano de atualizações) |
| **Snagit** | Sim | Sim | Não confirmado | Sim, completo + ferramentas de IA | Sim | Não citado | Sem nuvem própria | Biblioteca | ≈ US$ 39/ano (assinatura) |
| **Loom** | Gravação de tela + câmera | — | — | — | Sim (foco em vídeo) | — | Sim (é nuvem) | Biblioteca | Grátis: 5 min por vídeo e 25 vídeos; pago ≈ US$ 18/usuário/mês |
| **Kap** | Área/tela | — | — | — | Sim: GIF, MP4, WebM, APNG; áudio, trim, plugins | — | Por plugins | — | Grátis, MIT, código aberto |
| **ScreenFloat** | Sim | Não citado | Detecta e-mails/telefones/links | Sim | Sim, com áudio | **É o foco** (flutua sobre outros apps) | Não | Navegador de capturas | ≈ US$ 15 (App Store/ MacUpdate) |
| **Capto** | Sim | Não confirmado | Não confirmado | Sim | Sim | Não citado | Não | Biblioteca | ≈ US$ 30 único |
| **Monosnap** | Sim | Não confirmado | Não confirmado | Sim | Vídeo/GIF | Não citado | Sim (própria) | Não | Grátis com compras no app; plano pago |
| **Zappy (Zapier)** | Sim (área, qualquer app) | Não citado | Não citado | Sim | Vídeo e GIF | Não citado | Só com conta Zapier paga | Local | Grátis |

"Não citado / não confirmado" = a pesquisa não achou a informação, não quer dizer que a função não exista.

### Diferenciais e reclamações por ferramenta

- **App nativo (⇧⌘5):** sem custo e sem instalar nada; opções de microfone, cliques do mouse, timer e save location; "Gravar janela" só no macOS Tahoe 26+ e áudio do sistema só no 27+ [Apple Support](https://support.apple.com/102618). Limite: sem rolagem, sem OCR, sem histórico próprio, e alguns apps (ex.: Apple TV) bloqueiam gravação.
- **CleanShot X:** o mais completo. Funções: rolagem, OCR, anotação, gravação, nuvem opcional [Setapp](https://setapp.com/app-reviews/cleanshot-x-vs-shottr), [TechRadar](https://www.techradar.com/reviews/cleanshot-x-for-mac-review). **Reclamações:** "fadiga de assinatura", recursos Pro só por assinatura, e um usuário relata que a rolagem piorou na 4.8.7 [Setapp (avaliações)](https://setapp.com/en/apps/cleanshot/customer-reviews), [Tidbits](https://tidbits.com/watchlist/cleanshot-x-5-0/). Preços: [Toolradar](https://toolradar.com/tools/cleanshot) (conflitam entre fontes).
- **Shottr:** leve, rápido, foco em pixel (régua, pixelar, combinar, fixar); sem gravação de vídeo; OCR bom em texto impresso, fraco em manuscrito/fontes decorativas [BitDoze](https://www.bitdoze.com/shottr-mac-screenshot-tool/), [Shottr](https://www.shottr.cc/). O dev já disse que pretende subir o preço no futuro.
- **Xnapper:** foco em imagem "bonita" para redes (fundo, balanceamento automático); **sem rolagem e sem nuvem**; atualizações por 1 ano [Gappsy](https://gappsy.com/tools/xnapper/), [Toolradar](https://toolradar.com/tools/xnapper). Usa o Vision da Apple para OCR, a mesma API que o Clip usaria.
- **Snagit:** só assinatura desde 2026 (≈ US$ 39/ano); a queixa principal é o preço; versão Mac vista como menos "nativa" que as concorrentes [Capterra](https://www.capterra.com/p/209649/Snagit/pricing/), [TechSmith](https://www.techsmith.com/Snagit-pricing.html), [ScreenSnap (blog de concorrente, peso menor)](https://www.screensnap.pro/blog/snagit-for-mac-review).
- **Loom:** é produto de vídeo na nuvem. Plano grátis limitado a 5 min/25 vídeos [Atlassian](https://support.atlassian.com/loom/docs/available-loom-plans/). Houve reclamações de desempenho (app Electron) e a Atlassian diz ter reescrito o app Mac em tecnologia nativa [Atlassian Community](https://community.atlassian.com/forums/Loom-questions/Please-update-Loom-app-to-bump-Electron-and-fix-performance/qaq-p/3137971), [Atlassian Blog](https://www.atlassian.com/blog/loom/all-new-loom-for-mac). Não é concorrente direto do Clip.
- **Kap:** grátis e MIT, grava e exporta GIF/MP4/WebM/APNG, com plugins [GitHub (wulkano/Kap)](https://github.com/wulkano/kap/blob/main/), [getkap.co](https://getkap.co/). Escrito em TypeScript/Electron (inferência: a página fala "tecnologia web"), ou seja, **pesado** para o padrão de leveza do Clip.
- **ScreenFloat:** a ideia central é "imagem flutuante sobre os outros apps" e um navegador de capturas [App Store](https://apps.apple.com/app/screenfloat/id414528154), [MacStories](https://www.macstories.net/reviews/screenfloat-2-0-floating-reference-screenshots-and-management-from-the-macs-menu-bar/).
- **Capto e Monosnap:** produtos mais antigos, sem diferencial claro; informações de preço de 2024 ou fragmentadas [FitGap](https://us.fitgap.com/products/018843/capto), [Monosnap na App Store](https://apps.apple.com/app/monosnap-screenshot-editor/id540348655).
- **Zappy:** grátis, mas a nuvem só vale com conta Zapier paga; avaliação de 2020 achou faltarem recursos [Zapier](https://zapier.com/zappy), [How-To Geek](https://www.howtogeek.com/667850/how-to-use-zappy-a-new-screenshot-and-annotation-tool-for-mac/).

### O que o mercado diz (padrões)

1. O recurso que mais se repete nos apps bons: **área + OCR + anotação/desfoque + imagem fixa**. Isso é "captura estática" e é leve.
2. Quem grava vídeo bem vira **produto de vídeo** (Loom, Snagit, CleanShot), com nuvem, conta e preço recorrente.
3. A principal reclamação do segmento é **preço/assinatura**. Um app grátis, local e MIT é um diferencial legítimo.
4. O segundo atrito é **a permissão de gravação de tela** (seção 4).

---

## 4. APIs da Apple

**Aviso:** esta pesquisa **não achou medições** de CPU/memória. Os custos abaixo são o que a documentação Apple afirma (com link) ou **estimativa minha, marcada "(estimativa)"**. Antes de decidir, medir com o próprio `Scripts/perf-soak.sh` do projeto.

| API | Para que serve | Mín. macOS | Custo (CPU / RAM) | Permissão |
|---|---|---|---|---|
| **`SCScreenshotManager.captureImage`** (ScreenCaptureKit) | Uma foto da tela/janela/área; devolve `CGImage` | 14.0 [Apple Docs](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager.md) | Só custa no instante do clique, nada em repouso. A Apple diz que o framework usa a GPU e tem menos CPU que métodos antigos [WWDC22 10156](https://developer.apple.com/videos/play/wwdc2022-10156). RAM: um buffer de imagem (4K ≈ 30 MB sem compressão, estimativa) liberado após gravar o PNG | Gravação de Tela |
| **`SCStream`** (ScreenCaptureKit) | Fluxo contínuo de quadros (base da gravação) | 12.3 (estimativa; confirmar) | Buffers em memória de GPU, conversão por hardware [WWDC22 10155](https://developer.apple.com/videos/play/wwdc2022-10155). **Custo contínuo enquanto grava.** Reduz com menos quadros/s e resolução (a Apple sugere 10 fps para conteúdo parado) | Gravação de Tela |
| **`SCContentSharingPicker`** | Seletor de sistema (o usuário escolhe tela/janela) | 14 (do WWDC23, de memória) | O próprio sistema desenha o seletor. Evita montar UI própria | Em tese dispensa a permissão geral, pois o usuário escolhe cada vez (conhecimento geral, **não verificado aqui**) |
| **`SCRecordingOutput`** | Grava direto em arquivo, sem escrever o código do codificador | 15 (conhecimento geral, **não verificado**) | Codificação por hardware (H.264/HEVC) | Gravação de Tela |
| **AVFoundation** (`AVAssetWriter`, `AVCaptureSession`) | Codificar vídeo/áudio, microfone, câmera | 10.7+ | Vídeo: custo contínuo, mas o codificador roda em hardware. Câmera e microfone: mais um fluxo ativo | Microfone e Câmera (permissões separadas) |
| **Vision `VNRecognizeTextRequest`** (OCR) | Ler texto de uma imagem | 10.15+ | Nível `fast` ≈ 0,25 s, `accurate` ≈ 2 s nos slides do WWDC19 (de máquina antiga; hoje é mais rápido); `fast` tem a menor memória [Apple Docs](https://developer.apple.com/documentation/vision/recognizing-text-in-images.md), [WWDC19 234](https://devstreaming-cdn.apple.com/videos/wwdc/2019/234rye7511ohnx5dmvl/234/234_text_recognition_in_vision_framework.pdf?dl=1). Roda **só quando pedido** | Nenhuma (processa uma imagem que você já tem) |
| **`CGWindowListCreateImage`** (antigo) | Foto da tela pelo método velho | Vem sendo descontinuado em favor do ScreenCaptureKit (conhecimento geral, **não verificado**) | — | Gravação de Tela |

### Permissão de Gravação de Tela — o ponto delicado

- No macOS Sequoia (15), o sistema passou a **voltar a perguntar a cada mês** ("Permitir por um mês"), inclusive para apps que usam ScreenCaptureKit; não há "permitir sempre" nem como o desenvolvedor contornar. Na 15.1 a Apple reduziu os avisos para quem usa o app com frequência [MacRumors](https://www.macrumors.com/2024/08/15/macos-sequoia-screen-recording-app-permissions/), [TidBITS](https://tidbits.com/2024/08/19/apple-reduces-excessive-sequoia-permission-requests-shifts-to-monthly), [TechRadar](https://techradar.com/computing/mac-os/on-macos-sequoia-youll-only-have-to-deal-with-screen-recording-permission-pop-ups-once-a-month-rather-than-once-a-week), [MacRumors 15.1](https://macrumors.com/2024/10/07/apple-screen-recording-popup-update).
- **Risco específico do Clip:** o app é assinado com certificado próprio. O README já avisa que a Acessibilidade pode ter de ser reconcedida em certas situações. A permissão de Gravação de Tela provavelmente se comporta igual, e o item "confirmar se a permissão sobrevive a atualizações" que já está pendente na missão passa a valer em dobro. **Testar** antes de prometer.
- Alternativa de menor atrito para o MVP: usar o utilitário do sistema `screencapture` (o mesmo do ⇧⌘4) como processo auxiliar. Ele é do sistema e é quem pede a permissão. (conhecimento geral, **não verificado nesta pesquisa**; vale um teste rápido porque pode evitar a permissão no próprio Clip.)

---

## 5. Recomendação em fases

Regra de ouro: **nada novo pode rodar em repouso.** O Clip continua com CPU ≈ 0 % e RAM na casa dos 14 MB quando não estiver capturando. Toda função nova só consome quando o usuário aciona.

### MVP — "Captura que cai no histórico" (a menor coisa que vale a pena)

1. **Atalho global** para: capturar **área**, **janela** e **tela cheia** (um atalho para cada ou um atalho que abre o seletor).
2. A imagem vai **direto para o histórico** (PNG no `BlobStore`, item novo no repositório, miniatura gerada) **e** é copiada para a área de transferência, para colar na hora. Isso usa 100 % da infraestrutura que já existe.
3. **OCR sob demanda:** botão/atalho "copiar texto da imagem" (Vision, nível `fast` por padrão). Guardar o texto no índice de busca para que **a busca do Clip ache o texto dentro das capturas**. Esse é o diferencial natural em relação a qualquer concorrente.
4. **Anotação mínima:** seta, retângulo, texto e **desfoque/pixelização** (muito pedido, e útil para privacidade).
5. **Fechar a permissão com clareza:** tela de ajuda na primeira captura, explicando a Gravação de Tela e o aviso mensal no Sequoia.
6. **Privacidade:** capturas ficam locais; opção de excluir; ícone/etiqueta "Captura" no card.

Critério de pronto de desempenho: com o app parado, CPU/RAM iguais às de hoje; pico de RAM durante a captura liberado em poucos segundos; medir com `Scripts/perf-soak.sh`.

### v2 — "Mais útil no dia a dia"

- **Imagem fixa na tela** (fixar a captura numa janelinha flutuante). Barato (uma janela com uma imagem) e muito usado (Shottr, ScreenFloat, CleanShot).
- **Gravação de tela simples** em MP4 (e/ou GIF curto), **sem áudio no começo**, com limite de duração e de tamanho, salvando no histórico. Via `SCRecordingOutput`/`SCStream` + codificador por hardware. Colocar um indicador na barra de menus enquanto grava e **parar sozinho** no limite.
- **Áudio do microfone** na gravação (acrescenta uma permissão).
- **Captura com atraso (timer)** e **repetir a última área**.

### Depois (só se fizer falta de verdade)

- **Captura com rolagem** (é difícil de fazer bem e os próprios usuários reclamam de regressão no CleanShot).
- **Cópia/colagem de várias capturas em sequência**, "combinar imagens".
- **Exportar para arquivo/pasta** com nome padronizado e arrastar para fora do painel.
- **Ferramentas de "imagem bonita"** (fundo, margem, sombra) estilo Xnapper.

### O que NÃO vale fazer (e por quê)

| Não fazer | Motivo |
|---|---|
| **Nuvem, links de compartilhamento, conta** | Quebra a promessa "sem rede, sem conta" do Clip; exige servidor, custo e segurança. É onde Loom/CleanShot cobram assinatura. |
| **Gravação com câmera (rosto), "estilo Loom"** | É produto de vídeo: câmera, mixagem, edição, hospedagem. Peso alto (AVFoundation com mais um fluxo) e foge do foco. Há apps prontos. |
| **Editor de vídeo (cortar, legendas, zoom automático)** | Muito escopo, quase nenhuma relação com área de transferência. Para recortar, o Visualização/QuickTime já resolve. |
| **Gravação de tela contínua/ininterrupta, ou "buffer das últimas N horas"** | Fere a regra de CPU ≈ 0 %, enche disco e levanta questão grave de privacidade. |
| **Captura de rolagem no MVP** | Complexa (emenda de imagens, páginas dinâmicas) e é uma fonte de bugs frequente nos concorrentes. |
| **OCR automático em toda captura** | Gasta CPU sem o usuário pedir. Fazer sob demanda (ou em segundo plano e baixa prioridade, com limite) mantém a leveza. |
| **Bibliotecas de terceiros (Electron, ffmpeg embutido)** | Deixa o app 10× maior. O Kap é a prova: stack web, bem pesado. O sistema já tem codificador por hardware. |
| **Reescrever o Cmd+Shift+5** | O sistema já grava vídeo, com microfone e timer, de graça. O valor do Clip é **o histórico e a busca**, não substituir o utilitário da Apple. |

---

## 6. Riscos e perguntas em aberto

1. **Permissão de Gravação de Tela com certificado próprio**: testar se ela some depois de atualizar o app (o mesmo risco já listado para a Acessibilidade).
2. **Tamanho do histórico**: capturas em PNG de tela 4K/Retina são grandes (vários MB cada). Definir compressão (ex.: PNG otimizado ou HEIC/JPEG para capturas grandes) e teto de espaço, senão o histórico incha rápido. O limite de 200 MB por item e o teto de miniaturas já existem, mas não consideram uso intenso de captura.
3. **Medir** (não há números públicos): CPU e RAM de um pico de captura 4K e de 1 minuto de gravação, no Mac do dono.
4. **Conferir os preços** na página oficial de cada concorrente antes de usar em qualquer comunicação; as fontes divergem.
5. Itens marcados "(conhecimento geral, **não verificado**)" ou "(estimativa)" acima devem ser confirmados na documentação da Apple antes de virarem decisão técnica (`SCContentSharingPicker`, `SCRecordingOutput`, `screencapture` como auxiliar, versão mínima do `SCStream`).

---

## 7. Fontes

**Apple**
- [SCScreenshotManager (Apple Docs)](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager.md)
- [Meet ScreenCaptureKit — WWDC22 10156](https://developer.apple.com/videos/play/wwdc2022-10156)
- [Take ScreenCaptureKit to the next level — WWDC22 10155](https://developer.apple.com/videos/play/wwdc2022-10155)
- [Recognizing text in images (Vision)](https://developer.apple.com/documentation/vision/recognizing-text-in-images.md)
- [Text Recognition in Vision Framework — WWDC19 234 (PDF)](https://devstreaming-cdn.apple.com/videos/wwdc/2019/234rye7511ohnx5dmvl/234/234_text_recognition_in_vision_framework.pdf?dl=1)
- [How to record the screen on Mac — Apple Support](https://support.apple.com/102618)

**Permissão de Gravação de Tela (Sequoia)**
- [MacRumors — monthly permission](https://www.macrumors.com/2024/08/15/macos-sequoia-screen-recording-app-permissions/)
- [TidBITS — Apple reduz os pedidos](https://tidbits.com/2024/08/19/apple-reduces-excessive-sequoia-permission-requests-shifts-to-monthly)
- [TechRadar — uma vez por mês](https://techradar.com/computing/mac-os/on-macos-sequoia-youll-only-have-to-deal-with-screen-recording-permission-pop-ups-once-a-month-rather-than-once-a-week)
- [MacRumors — ajuste no 15.1](https://macrumors.com/2024/10/07/apple-screen-recording-popup-update)

**Concorrentes**
- CleanShot X: [Setapp — CleanShot vs Shottr](https://setapp.com/app-reviews/cleanshot-x-vs-shottr), [TechRadar — review](https://www.techradar.com/reviews/cleanshot-x-for-mac-review), [Toolradar](https://toolradar.com/tools/cleanshot), [Setapp — avaliações](https://setapp.com/en/apps/cleanshot/customer-reviews), [Tidbits — CleanShot X 5.0](https://tidbits.com/watchlist/cleanshot-x-5-0/)
- Shottr: [shottr.cc](https://www.shottr.cc/), [BitDoze](https://www.bitdoze.com/shottr-mac-screenshot-tool/)
- Xnapper: [Gappsy](https://gappsy.com/tools/xnapper/), [Toolradar](https://toolradar.com/tools/xnapper)
- Snagit: [TechSmith — preços](https://www.techsmith.com/Snagit-pricing.html), [Capterra](https://www.capterra.com/p/209649/Snagit/pricing/), [ScreenSnap (blog de concorrente)](https://www.screensnap.pro/blog/snagit-for-mac-review)
- Loom: [Atlassian — planos](https://support.atlassian.com/loom/docs/available-loom-plans/), [Atlassian Community — Electron/desempenho](https://community.atlassian.com/forums/Loom-questions/Please-update-Loom-app-to-bump-Electron-and-fix-performance/qaq-p/3137971), [Atlassian Blog — novo Loom nativo](https://www.atlassian.com/blog/loom/all-new-loom-for-mac)
- Kap: [GitHub wulkano/Kap](https://github.com/wulkano/kap/blob/main/), [getkap.co](https://getkap.co/)
- ScreenFloat: [App Store](https://apps.apple.com/app/screenfloat/id414528154), [MacStories](https://www.macstories.net/reviews/screenfloat-2-0-floating-reference-screenshots-and-management-from-the-macs-menu-bar/)
- Capto: [FitGap](https://us.fitgap.com/products/018843/capto) · Monosnap: [App Store](https://apps.apple.com/app/monosnap-screenshot-editor/id540348655)
- Zappy: [Zapier](https://zapier.com/zappy), [How-To Geek](https://www.howtogeek.com/667850/how-to-use-zappy-a-new-screenshot-and-annotation-tool-for-mac/)

**Local (código do clip-mac):** `README.md`, `Sources/ClipStorage/BlobStore.swift`, `Sources/ClipCore/KindDetector.swift`, `docs/DECISIONS.md` (D-04 blobs e limites).
