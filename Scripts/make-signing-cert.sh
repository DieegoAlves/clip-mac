#!/usr/bin/env bash
# Cria (uma vez) o certificado autoassinado de assinatura de código "Clip Local Signing".
# Usar SEMPRE a mesma identidade em todas as builds mantém estável o requisito designado do app
# (`identifier "app.clip.mac" and certificate leaf = H"…"`) — é o que faz a permissão de
# Acessibilidade (TCC) sobreviver a rebuilds. Equivale ao passo a passo manual do plano 5.2.1
# (Acesso às Chaves › Assistente de Certificado), mas scriptado.
#
# O certificado vai para um chaveiro DEDICADO (~/Library/Keychains/clip-signing.keychain-db,
# senha fixa e não secreta: protege só uma chave descartável que assina builds locais). Assim o
# codesign roda sem diálogo de permissão e o chaveiro de login não é tocado.
#
#   Scripts/make-signing-cert.sh --create   # cria SÓ se não existir (explícito: gerar outro certificado troca a
#                                           #   identidade e o macOS pede Acessibilidade/Colar de outros apps de novo)
#   Scripts/make-signing-cert.sh            # sem flag: não cria nada, só mostra o estado
#   Scripts/make-signing-cert.sh --status   # diz se a identidade existe e se já é VÁLIDA (confiada); não muda nada
#   Scripts/make-signing-cert.sh --trust    # + marca "Confiar sempre" para Assinatura de Código
#                                           #   (ABRE o diálogo de senha/Touch ID do macOS — só interativo)
#   CLIP_SIGN_IDENTITY="Outro Nome" ...     # muda o nome da identidade
#
# IMPORTANTE: o codesign só aceita identidade "válida", e uma autoassinada só é válida depois de
# confiada. Sem --trust o certificado existe mas o build-app.sh cai para ad-hoc com requisito fixo.
#
# Backup: veja README › "Backup da identidade de assinatura" (exportar .p12 manualmente, FORA do repo; este
# script nunca exporta a chave privada). Se perder a identidade, recriar com --create troca a identidade
# e é preciso conceder as permissões de novo.
set -euo pipefail

NAME="${CLIP_SIGN_IDENTITY:-Clip Local Signing}"
KEYCHAIN="${CLIP_KEYCHAIN:-$HOME/Library/Keychains/clip-signing.keychain-db}"
KC_PASS="clip-local-signing"
DAYS=3650
WANT_TRUST=0; WANT_CREATE=0
[[ "${1:-}" == "--trust" ]] && WANT_TRUST=1
[[ "${1:-}" == "--create" ]] && WANT_CREATE=1

if [[ "${1:-}" == "--status" ]]; then
    if [[ ! -f "$KEYCHAIN" ]] || ! security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$NAME\""; then
        echo "identidade \"$NAME\": NÃO existe → rode: $0 --trust"; exit 1
    fi
    if security find-identity -v -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$NAME\""; then
        echo "identidade \"$NAME\": existe e é VÁLIDA (build-app.sh vai usá-la)."; exit 0
    fi
    echo "identidade \"$NAME\": existe, mas NÃO está confiada (CSSMERR_TP_NOT_TRUSTED) → o build cai para ad-hoc."
    echo "  rode num terminal interativo (pede senha/Touch ID):  $0 --trust"; exit 1
fi

trust_cert() {
    local pem
    pem="$(mktemp -t clip-trust).pem"
    security find-certificate -c "$NAME" -p "$KEYCHAIN" > "$pem"
    security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$pem"
    rm -f "$pem"
    echo "Confiança de Assinatura de Código concedida."
}

if [[ -f "$KEYCHAIN" ]] && security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$NAME\""; then
    echo "Identidade \"$NAME\" já existe em $KEYCHAIN."
    [[ $WANT_TRUST -eq 1 ]] && trust_cert
    security find-identity -v -p codesigning "$KEYCHAIN" | grep "\"$NAME\"" \
        || echo "(ainda não confiada — rode '$0 --trust' num terminal interativo)"
    exit 0
fi

if [[ $WANT_CREATE -eq 0 ]]; then
    echo "identidade \"$NAME\" NÃO existe em $KEYCHAIN e NÃO será criada sem pedido explícito." >&2
    echo "  Tem backup (.p12)? Importe-o (README › Backup da identidade de assinatura) em vez de criar outra." >&2
    echo "  Instalação nova/descartável? Rode:  $0 --create   (depois:  $0 --trust)" >&2
    exit 3
fi
command -v openssl >/dev/null || { echo "openssl não encontrado" >&2; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
P12_PASS="clip-$(uuidgen)"

cat > "$TMP/openssl.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
CNF

openssl req -x509 -newkey rsa:2048 -nodes -days "$DAYS" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/openssl.cnf" 2>/dev/null

# PKCS#12 em algoritmos legados (3DES/SHA1): é o que o `security import` do macOS aceita.
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
    -out "$TMP/clip.p12" -passout "pass:$P12_PASS" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 2>/dev/null

if [[ ! -f "$KEYCHAIN" ]]; then
    security create-keychain -p "$KC_PASS" "$KEYCHAIN"
fi
security set-keychain-settings "$KEYCHAIN"            # sem auto-lock por tempo
security unlock-keychain -p "$KC_PASS" "$KEYCHAIN"
security import "$TMP/clip.p12" -k "$KEYCHAIN" -P "$P12_PASS" -T /usr/bin/codesign >/dev/null
# Libera a chave para o codesign sem diálogo (partition list).
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KC_PASS" "$KEYCHAIN" >/dev/null
echo "Identidade \"$NAME\" criada em $KEYCHAIN (validade ${DAYS} dias)."

if [[ $WANT_TRUST -eq 1 ]]; then
    trust_cert
else
    echo "Sem --trust: identidade ainda NÃO confiada (CSSMERR_TP_NOT_TRUSTED) — o codesign a recusa."
    echo "Rode '$0 --trust' num terminal interativo para confiar (pede senha/Touch ID)."
fi
security find-identity -p codesigning "$KEYCHAIN" | grep "\"$NAME\"" || true
