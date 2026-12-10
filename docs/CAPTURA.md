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

## Anotação
Menu do card (imagens) → "Anotar imagem…": janela simples (seta, retângulo, texto, desfoque/pixelização, desfazer). "Salvar" gera **um novo item** (o original é mantido) e copia o resultado.

## Medições (release, dados em diretório temporário, 60 s em repouso, `Scripts/perf-soak`-equivalente com o PID do binário de teste)
- ANTES (main 88fa08c): CPU 0,033 % · footprint 14,27 MB · 5 threads
- DEPOIS (esta branch): CPU 0,017 % · footprint 14,05 MB · 5 threads
- Após 3 capturas de 3 MB: footprint ~19,7 MB, estável (sem crescimento entre capturas), `malloc_zone_pressure_relief` 2 s depois de cada ação.
