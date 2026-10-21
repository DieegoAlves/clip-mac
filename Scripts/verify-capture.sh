#!/usr/bin/env bash
# Verificação ao vivo da captura: com o Clip.app JÁ RODANDO, copia texto, imagem, PDF e um .docx
# (como arquivo, igual ao Finder), um item concealed e um transient, repete um texto (dedup) e
# mostra o que entrou no banco via sqlite3. Sobrescreve o clipboard do usuário durante ~25 s.
#
#   Scripts/verify-capture.sh                 # usa ~/Library/Application Support/Clip
#   CLIP_DATA_DIR=/outro/dir Scripts/verify-capture.sh
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"

DB="${CLIP_DATA_DIR:-$HOME/Library/Application Support/Clip}/clip.sqlite"
WAIT="${WAIT:-3}"   # segundos entre cópias (o monitor pode estar no degrau lento de 2 s)
pgrep -x Clip >/dev/null || { echo "Clip não está rodando (open ~/Applications/Clip.app)" >&2; exit 1; }
[[ -f "$DB" ]] || { echo "banco não encontrado: $DB" >&2; exit 1; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
swiftc -O Scripts/dev-pb.swift -o "$TMP/dev-pb" 2>/dev/null
PB="$TMP/dev-pb"

# fixtures reais (nomes ASCII: o pasteboard recusa caminhos com acento fora de NFD)
printf 'Relatorio de teste do Clip\nsegundo paragrafo' > "$TMP/relatorio.txt"
textutil -convert docx "$TMP/relatorio.txt" -output "$TMP/Relatorio-Anual-Clip.docx"
cupsfilter "$TMP/relatorio.txt" > "$TMP/contrato-clip.pdf" 2>/dev/null
sips -s format png /System/Library/CoreServices/Finder.app/Contents/Resources/Finder.icns --out "$TMP/foto-clip.png" >/dev/null

q() { sqlite3 -header -column "$DB" "$1"; }
BEFORE=$(sqlite3 "$DB" "select count(*) from items")
step() { echo; echo "── $1"; }

step "1. texto";                     printf 'Receita de bolo de cenoura com cobertura de chocolate' | pbcopy; sleep "$WAIT"
step "2. imagem (public.tiff/png)";  "$PB" image "$TMP/foto-clip.png" >/dev/null; sleep "$WAIT"
step "3. PDF (com.adobe.pdf)";       "$PB" pdf "$TMP/contrato-clip.pdf" >/dev/null; sleep "$WAIT"
step "4. .docx como arquivo (public.file-url)"; "$PB" file "$TMP/Relatorio-Anual-Clip.docx" >/dev/null; sleep "$WAIT"
step "5. html + texto (como o Safari)"; "$PB" html "<b>Negrito do Safari</b>" "Negrito do Safari" >/dev/null; sleep "$WAIT"
step "6. tipo proprietário";         "$PB" custom >/dev/null; sleep "$WAIT"
step "7a. CONCEALED (senha) — não pode entrar"; "$PB" concealed "hunter2-SENHA-secreta" >/dev/null; sleep "$WAIT"
step "7b. TRANSIENT — não pode entrar";         "$PB" transient "token-transitorio-123" >/dev/null; sleep "$WAIT"
step "8. texto repetido (dedup: sobe o existente, use_count 2)"
printf 'Receita de bolo de cenoura com cobertura de chocolate' | pbcopy; sleep "$WAIT"

echo; echo "══ itens no banco ($BEFORE antes → $(sqlite3 "$DB" 'select count(*) from items') agora; esperado +6: text, image, pdf, document, richText, proprietário; o 8º é dedup e não cria item)"
q "select substr(id,1,8) id, kind, source_name app, primary_uti, coalesce(file_name,'') arquivo, use_count usos, byte_size bytes,
          (select count(*) from representations r where r.item_id=items.id) utis from items order by created_at"
echo
echo "══ busca FTS5"
q "select kind, coalesce(file_name,substr(preview_text,1,30)) achado from items where rowid in (select rowid from items_fts where items_fts match '\"relatorio\"*')"
q "select kind, substr(preview_text,1,30) achado from items where rowid in (select rowid from items_fts where items_fts match '\"cenoura\"*')"
echo
LEAK=$({ grep -rl -e hunter2 -e token-transitorio "$(dirname "$DB")" 2>/dev/null || true; } | wc -l | tr -d ' ')
echo "══ privacidade: arquivos do banco/blobs contendo a senha/token = $LEAK (esperado 0)"
[[ "$LEAK" == "0" ]] || { echo "FALHA: conteúdo concealed/transient vazou" >&2; exit 1; }
