#!/usr/bin/env bash
# Compila em release, monta Clip.app (LSUIElement), assina e instala — tudo sem Xcode (só CLT).
#
#   Scripts/build-app.sh                 # build + bundle + assina + instala em ~/Applications
#   Scripts/build-app.sh --no-install    # só gera build/Clip.app
#   Scripts/build-app.sh --system        # instala em /Applications (pode pedir sudo)
#   CLIP_SIGN_IDENTITY="Nome"            # identidade de assinatura (padrão: "Clip Local Signing")
#
# Assinatura: usa a identidade estável de Scripts/make-signing-cert.sh (precisa estar confiada:
# `make-signing-cert.sh --trust`, interativo). Se não houver identidade VÁLIDA o build PARA (exit 3) —
# nunca gera certificado novo nem cai para ad-hoc sozinho, porque trocar a identidade invalida as
# permissões do TCC (Acessibilidade, Colar de outros apps). Ad-hoc só com CLIP_ALLOW_ADHOC=1 (teste,
# use com --no-install). Veja docs/DECISIONS.md D-06 e README › Backup da identidade de assinatura.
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
OUT="${CLIP_BUILD_DIR:-$ROOT/build}/$APP_NAME.app"   # CLIP_BUILD_DIR: diretório de saída alternativo (ex.: teste em /tmp)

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
    <key>CFBundleIconFile</key><string>AppIcon</string>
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
[[ -f "$ROOT/Resources/AppIcon.icns" ]] || { echo "Resources/AppIcon.icns ausente (Scripts/make-icon.sh o gera)" >&2; exit 1; }
cp "$ROOT/Resources/AppIcon.icns" "$OUT/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$OUT/Contents/PkgInfo"
plutil -lint "$OUT/Contents/Info.plist" >/dev/null

echo "==> assinando"
if [[ -f "$SIGN_KEYCHAIN" ]] && security find-identity -v -p codesigning "$SIGN_KEYCHAIN" 2>/dev/null | grep -q "\"$IDENTITY\""; then
    security unlock-keychain -p "$SIGN_KC_PASS" "$SIGN_KEYCHAIN"
    codesign --force --sign "$IDENTITY" --keychain "$SIGN_KEYCHAIN" --identifier "$BUNDLE_ID" "$OUT"
    echo "    identidade estável: $IDENTITY"
elif [[ "${CLIP_ALLOW_ADHOC:-0}" == "1" ]]; then
    echo "    AVISO: CLIP_ALLOW_ADHOC=1 — assinando ad-hoc (-s -). Esta build NÃO preserva as permissões (Acessibilidade," >&2
    echo "           Colar de outros apps) já concedidas ao Clip instalado; use só para teste descartável, sem instalar." >&2
    codesign --force --sign - --identifier "$BUNDLE_ID" -r="designated => identifier \"$BUNDLE_ID\"" "$OUT"
else
    # NUNCA cria nem troca a identidade sozinho: um certificado novo = identidade nova = TCC pede tudo de novo.
    echo "ERRO: identidade de assinatura \"$IDENTITY\" não encontrada/válida em $SIGN_KEYCHAIN." >&2
    echo "      O build PAROU de propósito (nada foi assinado nem instalado). Este script não gera certificado." >&2
    echo "      - Se o certificado existe mas não está confiado:  Scripts/make-signing-cert.sh --status  /  --trust" >&2
    echo "      - Se você tem o backup (.p12): importe-o (veja README › Backup da identidade de assinatura)." >&2
    echo "      - Só se for MESMO uma instalação nova/descartável: Scripts/make-signing-cert.sh --create" >&2
    echo "      - Build de teste sem instalar:  CLIP_ALLOW_ADHOC=1 Scripts/build-app.sh --no-install" >&2
    exit 3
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
