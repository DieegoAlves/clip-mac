#!/usr/bin/env bash
# Compila em release, monta Clip.app (LSUIElement), assina e instala — tudo sem Xcode (só CLT).
#
#   Scripts/build-app.sh                 # build + bundle + assina + instala em ~/Applications
#   Scripts/build-app.sh --no-install    # só gera build/Clip.app
#   Scripts/build-app.sh --system        # instala em /Applications (pode pedir sudo)
#   CLIP_SIGN_IDENTITY="Nome"            # identidade de assinatura (padrão: "Clip Local Signing")
#
# Assinatura: usa a identidade estável de Scripts/make-signing-cert.sh (precisa estar confiada:
# `make-signing-cert.sh --trust`, interativo). Se não houver identidade VÁLIDA, cai para ad-hoc
# (`-s -`) e AVISA. O ad-hoc usa requisito designado fixo (`identifier "app.clip.mac"`) em vez do
# cdhash, para o requisito não mudar a cada build; se o TCC honra isso para Acessibilidade será
# verificado na F2 (colar via CGEvent). Veja docs/DECISIONS.md D-06.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

# Se o xcode-select aponta para um Xcode.app cuja licença não foi aceita, o `swift` recusa rodar.
# As Command Line Tools bastam para este projeto: usa-as explicitamente nesse caso.
if ! swift --version >/dev/null 2>&1 && [[ -d /Library/Developer/CommandLineTools ]]; then
    echo "AVISO: toolchain padrão indisponível (licença do Xcode?) — usando as Command Line Tools." >&2
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi

APP_NAME="Clip"
BUNDLE_ID="app.clip.mac"
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
IDENTITY="${CLIP_SIGN_IDENTITY:-Clip Local Signing}"
SIGN_KEYCHAIN="${CLIP_KEYCHAIN:-$HOME/Library/Keychains/clip-signing.keychain-db}"
SIGN_KC_PASS="clip-local-signing"
OUT="$ROOT/build/$APP_NAME.app"

INSTALL=1; DEST="$HOME/Applications"
for arg in "$@"; do
    case "$arg" in
        --no-install) INSTALL=0 ;;
        --system) DEST="/Applications" ;;
        *) echo "argumento desconhecido: $arg" >&2; exit 2 ;;
    esac
done

echo "==> swift build -c release"
swift build -c release --product "$APP_NAME" 2>&1 | grep -v 'ld: warning' || true
BIN_DIR="$(swift build -c release --show-bin-path 2>/dev/null)"
BIN="$BIN_DIR/$APP_NAME"
[[ -x "$BIN" ]] || { echo "binário não encontrado em $BIN" >&2; exit 1; }

echo "==> montando $OUT"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN" "$OUT/Contents/MacOS/$APP_NAME"
cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHumanReadableCopyright</key><string>Uso pessoal</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
printf 'APPL????' > "$OUT/Contents/PkgInfo"
plutil -lint "$OUT/Contents/Info.plist" >/dev/null

echo "==> assinando"
if [[ -f "$SIGN_KEYCHAIN" ]] && security find-identity -v -p codesigning "$SIGN_KEYCHAIN" 2>/dev/null | grep -q "\"$IDENTITY\""; then
    security unlock-keychain -p "$SIGN_KC_PASS" "$SIGN_KEYCHAIN"
    codesign --force --sign "$IDENTITY" --keychain "$SIGN_KEYCHAIN" --identifier "$BUNDLE_ID" "$OUT"
    echo "    identidade estável: $IDENTITY"
else
    echo "    AVISO: nenhuma identidade válida \"$IDENTITY\" — assinando ad-hoc (-s -) com requisito fixo." >&2
    echo "           A permissão de Acessibilidade pode ser pedida de novo a cada rebuild." >&2
    echo "           Para a identidade estável (UMA vez, num Terminal interativo — pede senha/Touch ID):" >&2
    echo "               \"$ROOT/Scripts/make-signing-cert.sh\" --trust && \"$ROOT/Scripts/build-app.sh\"" >&2
    echo "           Depois: conceda Acessibilidade ao Clip UMA vez; os próximos rebuilds mantêm a permissão." >&2
    codesign --force --sign - --identifier "$BUNDLE_ID" -r="designated => identifier \"$BUNDLE_ID\"" "$OUT"
fi
codesign --verify --strict --verbose=1 "$OUT" 2>&1 | sed 's/^/    /'
codesign -dr - "$OUT" 2>&1 | grep -i designated | sed 's/^/    /'

if [[ $INSTALL -eq 1 ]]; then
    echo "==> instalando em $DEST"
    mkdir -p "$DEST"
    if pgrep -x "$APP_NAME" >/dev/null; then
        echo "    encerrando Clip em execução"
        pkill -x "$APP_NAME" || true
        sleep 1
    fi
    TARGET="$DEST/$APP_NAME.app"
    if [[ "$DEST" == "/Applications" && ! -w "$DEST" ]]; then
        sudo rm -rf "$TARGET" && sudo ditto "$OUT" "$TARGET"
    else
        rm -rf "$TARGET" && ditto "$OUT" "$TARGET"
    fi
    echo "    instalado: $TARGET"
    echo "    abrir:     open \"$TARGET\""
else
    echo "==> pronto: $OUT"
fi
