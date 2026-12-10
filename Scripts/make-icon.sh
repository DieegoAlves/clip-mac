#!/usr/bin/env bash
# Regenera Resources/AppIcon.icns a partir de Resources/AppIcon.svg (usa Chrome headless para rasterizar).
set -euo pipefail
cd "$(dirname "$0")/.."
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
T="$(mktemp -d)"; SET="$T/AppIcon.iconset"; mkdir "$SET"
# o SVG tem 1024x1024 com margem transparente (corpo 824 px), como no grid de ícones do macOS
mk() { # tamanho_px arquivo
  cat > "$T/p.html" <<H
<body style="margin:0;background:transparent"><img src="file://$PWD/Resources/AppIcon.svg" width=$1 height=$1 style="display:block">
H
  "$CHROME" --headless --default-background-color=00000000 --hide-scrollbars --force-device-scale-factor=1 --screenshot="$2" --window-size=$1,$1 "file://$T/p.html" >/dev/null 2>&1
}
for s in 16 32 64 128 256 512 1024; do mk $s "$T/$s.png"; done
cp "$T/16.png" "$SET/icon_16x16.png";   cp "$T/32.png" "$SET/icon_16x16@2x.png"
cp "$T/32.png" "$SET/icon_32x32.png";   cp "$T/64.png" "$SET/icon_32x32@2x.png"
cp "$T/128.png" "$SET/icon_128x128.png"; cp "$T/256.png" "$SET/icon_128x128@2x.png"
cp "$T/256.png" "$SET/icon_256x256.png"; cp "$T/512.png" "$SET/icon_256x256@2x.png"
cp "$T/512.png" "$SET/icon_512x512.png"; cp "$T/1024.png" "$SET/icon_512x512@2x.png"
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "ok: Resources/AppIcon.icns"
