# Ícone do Clip

Escolhido: **A · Pilha** (`conceito-a-pilha.svg` → `Resources/AppIcon.svg` / `AppIcon.icns`).
Cartões empilhados atrás de um cartão frontal com um clipe laranja = histórico de itens copiados. Poucas formas
grandes, legível a 16 px; roxo/índigo + laranja destaca na Dock e no Finder sem lembrar Paste/CopyClip.
Alternativas para trocar: `conceito-b-clipe.svg` (clipe de papel, mais detalhado/ruim a 16 px) e
`conceito-c-captura.svg` (molduras de captura + prancheta; mais "app de screenshot").
Prévias: `previas-conceitos.png` (256/128/32/16 px, fundo claro e escuro). Verificação do .app: `verificacao-icone-workspace.png`.

Trocar o ícone: copie o SVG escolhido para `Resources/AppIcon.svg`, rode `Scripts/make-icon.sh` (precisa do Chrome) e `Scripts/build-app.sh`.
Formato `.icon` (Icon Composer) não adotado: exige `actool` do Xcode 26+/camadas no bundle, fora do fluxo SwiftPM+CLT; o `.icns` funciona em macOS 14–27.

Spotlight listando `build/Clip.app`: mova a saída dos testes para fora do Spotlight, ex. `CLIP_BUILD_DIR=/tmp/clip-build`,
ou `touch build/.metadata_never_index` / renomear a pasta para `build.noindex`.
