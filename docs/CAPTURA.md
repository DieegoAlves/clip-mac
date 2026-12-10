# Captura de tela (MVP) — decisões e medições

Branch `feat/captura-tela`. Módulo novo: `Sources/ClipScreenshot` (+ `ClipCore/Capture.swift`, `ClipStorage/ClipRepository+Capture.swift`).

## Técnica escolhida: `/usr/sbin/screencapture` como processo auxiliar

Testado em macOS 27.2.1 (Apple Silicon, tela 3024×1964 Retina), disparado do terminal do dono (que já tem a permissão):

| | `screencapture -x` (processo) | ScreenCaptureKit `SCScreenshotManager` (no processo) |
|---|---|---|
| Resultado | PNG 3024×1964, 3,1 MB, 0,30 s | CGImage 3840×2160, 0,24 s |
| Pico de RAM do processo da captura | 36,6 MB — **no processo filho, que morre em seguida** | 28,8 MB — **dentro do Clip** + framework carregado |
| Seleção de área/janela | **seletor nativo grátis** (`-i -s`, `-i -W`, espaço alterna) | não existe: teria de desenhar overlay próprio (SCContentSharingPicker só escolhe tela/janela inteira) |
| Permissão de Gravação de Tela | atribuída ao app que o lançou (processo "responsável") → o Clip | exige para o Clip, sempre |
| Código a manter | ~25 linhas | overlay de seleção, mapeamento de telas/janelas, permissões |

**Escolha: `screencapture`.** Menor atrito e menor RAM residente no Clip (nada fica carregado; o filho some). Mesma permissão de qualquer jeito.

**Não verificado:** o comportamento exato do TCC para um Clip *recém-instalado sem permissão* (se o macOS pede para o Clip ou só entrega a imagem sem as janelas de outros apps). O teste foi feito a partir de um terminal já autorizado; testar com o `.app` instalado do zero antes de prometer. Por isso a tela de ajuda da 1ª captura explica os dois casos (e mostra `CGPreflightScreenCaptureAccess`).

## Fluxo
1. Atalho global (Carbon, ids 2–4; padrão ⌃⌥⌘4 área, ⌃⌥⌘5 janela, ⌃⌥⌘3 tela cheia; configurável em Ajustes; ⇧⌘3/4/5/6 recusados) ou menu da barra.
2. 1ª vez: ajuda sobre a permissão e o aviso mensal do macOS 15+.
3. PNG → `CaptureStore`: > 8 MB vira JPEG q0,85; acima do limite por item dos Ajustes é recusado; grava no `BlobStore`/SQLite como item `image` com origem fixa `app.clip.mac.capture` / "Captura" (cabeçalho do card, e a busca por "captura" acha).
4. Mesma imagem vai para a área de transferência (só a representação PNG/JPEG) e o `changeCount` é marcado como escrita própria → o monitor não cria item duplicado (e, se criasse, o hash coincide e só "sobe" o item).
5. Teto de espaço: 1 GB de capturas; passando, as mais antigas **não fixadas** saem (a nova e as fixadas nunca).

## OCR sob demanda
Menu do card (imagens) → "Copiar texto da imagem": Vision `.fast`, imagem reduzida a ≤ 4096 px, texto ≤ 8 KB gravado em `preview_text` (o trigger FTS5 existente reindexa → a busca acha a captura pelo texto). Sem mudança de esquema. Nunca automático. O texto copiado entra no histórico como item de texto normal (o monitor o captura).

## Editor de captura de área (branch `feat/editor-captura`)

**Captura de área agora é própria** (janela e tela cheia continuam com o `screencapture` do sistema).
1. Atalho → `ScreenFreezer`: um `screencapture -x -D n` por monitor (mesma permissão de Gravação de Tela de antes; nada novo) → uma `CGImage` por tela, com o fator pixels/ponto real (Retina 2×, monitores 1× misturados).
2. `CaptureOverlayController`: uma janela sem borda por monitor (nível `screenSaver`) com a imagem congelada, escurecida fora da seleção. Arrastar cria a seleção; depois dela dá para **mover** (arrastar o miolo), **redimensionar** pelas 8 alças (cantos e lados) e ver as **dimensões em pixels** reais. Esc cancela. Só uma região por vez (começar em outro monitor limpa a anterior).
3. Barra de ferramentas junto à seleção (abaixo; acima se não couber; dentro se a seleção cobre tudo): Selecionar/mover, Seta, Linha, Retângulo, Elipse, Destaque, Desfoque, Pixelizar, Texto, Passo numerado (1, 2, 3…), desfazer/refazer (⌘Z / ⇧⌘Z), apagar (⌫), Cancelar, Salvar (⌘S), Salvar como… (⇧⌘S), Copiar (Enter, ⌘C). ⇧ ao desenhar trava 45°/quadrado. Setas do teclado empurram a anotação selecionada (⇧ = 10 px).
4. Cada anotação se seleciona (modo Selecionar), move, redimensiona por alças (seta/linha: as duas pontas; texto/passo: o canto escala a fonte) e apaga. Duplo clique num texto edita. Cada gesto é **um** passo de desfazer.
5. **Cor** (paleta de 8 + seletor de cor do sistema `NSColorPanel`), **espessura** (2/4/6/10 px) e **fonte** do texto (16–56). Valem para a próxima anotação e para a selecionada; a última escolha é lembrada (`editor.color/lineWidth/fontSize` em UserDefaults).
6. **Ações finais**: Copiar → PNG na área de transferência + histórico (como antes). Salvar → arquivo na pasta padrão (`~/Pictures/Clip`, configurável nos Ajustes, junto com PNG/JPEG), nome `Clip AAAA-MM-DD HH.mm.ss.png` (nunca sobrescreve: acrescenta ` 2`, ` 3`…) **e** registra no histórico. Salvar como… abre o `NSSavePanel` (formato pela extensão). O recorte é exportado em resolução original com as anotações desenhadas por cima.
7. **Editar imagem…** (menu do card de imagem, antes “Anotar imagem…”) abre a **mesma sessão/editor** numa janela (barra no topo, imagem inteira como região). Copiar/Salvar geram um **novo** item; o original é mantido.

Arquitetura: lógica pura em `ClipCore` (`SelectionGeometry`, `AnnotationItem/Document`, `AnnotationStyleStore`, `CaptureSaveSettings`, `SaveNaming`; testada sem AppKit) e AppKit em `ClipScreenshot` (`EditorSession`, `CaptureEditorView` + `EditorCanvas`, `EditorToolbarView`, `AnnotationRenderer`, `CaptureOverlayController`, `AnnotationWindowController`, `CaptureFileWriter`). Nada disso existe em repouso: sessão, janelas, barra e imagens são criadas ao acionar e soltas ao fechar (+ `malloc_zone_pressure_relief` 2 s depois). Sem bibliotecas de terceiros, sem rede.

Detalhe que custou caro: o Clip é app de barra de menus (`accessory`); um atalho global não o torna “ativo”, então a janela do overlay não virava janela-chave e Esc/Enter/⌘Z/texto não chegavam. `CaptureOverlayController.activateApp()` ativa explicitamente (verificado ao vivo com `clip-editor-live`: ativo e Esc cancela).

Limites conhecidos: desfoque é “reduzir e ampliar suavizando” (não gaussiano; use Pixelizar para ocultar texto com mais segurança); texto é de uma linha; a barra não é arrastável; o overlay de vários monitores usa ~100 MB **enquanto aberto** (3 telas, 1 Retina + 2 Full HD) e devolve ao fechar. Desenvolvimento: `swift run clip-editor-live [saida.png]` abre só o overlay (sem Clip.app, sem banco); `CLIP_EVIDENCE_DIR=docs/captura-editor swift test --filter EvidenceTests` regenera as imagens em `docs/captura-editor/`.

## Medições (release, dados em diretório temporário, 60 s em repouso, `Scripts/perf-soak`-equivalente com o PID do binário de teste)
- ANTES (main 88fa08c): CPU 0,033 % · footprint 14,27 MB · 5 threads
- DEPOIS (esta branch): CPU 0,017 % · footprint 14,05 MB · 5 threads
- Após 3 capturas de 3 MB: footprint ~19,7 MB, estável (sem crescimento entre capturas), `malloc_zone_pressure_relief` 2 s depois de cada ação.

## Medições do editor (release, dados em diretório temporário, 25 s em repouso)
- ANTES (main 31689a5): footprint 15 MB · CPU 0,0 %
- DEPOIS (feat/editor-captura): footprint 14 MB · CPU 0,0 % (nada novo roda em repouso)
- Overlay aberto em 3 monitores (`clip-editor-live`): 99 MB de pico, transitório.


## Correção: teclado, Copiar e vários monitores no overlay (`fix/captura-teclado-copiar`)

Reproduzido no `Clip.app` real (atalho/sinal com o Finder em primeiro plano, 3 telas), não só no `clip-editor-live`:

- **Causa 1 — app nunca ficava ativo.** Com a ativação cooperativa do macOS 14+, `NSApp.activate` de um app `accessory` acionado por atalho global é recusado (`frontmost` seguia sendo o Finder): a janela não virava chave, Esc/⌘C/Enter não chegavam e o 1º clique era engolido (`acceptsFirstMouse` falso) — o botão Copiar “não funcionava” e nada fechava o overlay. Correção: o app vira `.regular` só enquanto o overlay existe (restaura no fechamento), `acceptsFirstMouse` nos controles, roteamento de teclas (`OverlayKeyRouting`: Esc cancela; Enter e ⌘C copiam, o mesmo caminho do botão), monitor local de teclado e, se o app não ficar ativo, atalhos globais Carbon (Esc/Return/⌘C) só nessa situação; item **Cancelar captura** no menu da barra; falha ao gerar a imagem fecha o overlay e avisa (`EditorOutcome.failed`). Nada roda em repouso: monitores/atalhos nascem em `present` e morrem em `close`.
- **Causa 2 — monitor sem overlay.** `NSWindow(contentRect: screen.frame, …, screen: screen)` trata o `contentRect` como relativo à origem daquela tela; somando de novo o frame global, os externos (x = −1920 e −3840) caíam em x = −3840 e −7680 (um sobre outro monitor, outro fora de todos). Correção: `OverlayWindow.make(frame:)` sem `screen:` + `setFrame`. Mapeamento NSScreen→`-D n` extraído em função pura testada.
- Ferramenta de teste: `kill -URG <pid do Clip>` abre a captura de área (como o atalho).
