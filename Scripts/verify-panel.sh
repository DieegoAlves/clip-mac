#!/usr/bin/env bash
# Mede, com o Clip INSTALADO (release), o painel: tempo de abertura e RAM com painel fechado/aberto/após N aberturas.
# Usa um banco sintético separado (CLIP_DATA_DIR) — não toca no histórico real — e os ganchos por sinal do app:
#   SIGUSR1 = alternar painel (mesmo caminho do atalho) · SIGUSR2 = benchmark abrir/fechar N× (CLIP_BENCH_N)
#
#   Scripts/verify-panel.sh <dir_com_clip.sqlite_seed> [N=50]      # gerar o seed: clip-seed <dir> 10000
# Restaura o Clip normal (histórico real) ao terminar.
set -euo pipefail
SEED="${1:?uso: verify-panel.sh <dir_seed> [N]}"; N="${2:-50}"
APP="$HOME/Applications/Clip.app/Contents/MacOS/Clip"
[[ -x "$APP" ]] || { echo "Clip não instalado (Scripts/build-app.sh)" >&2; exit 1; }
WORK="$(mktemp -d)"; cp -R "$SEED"/. "$WORK"/            # cópia: o benchmark mexe em Thumbs/ e no WAL
OUT="$WORK/bench.txt"

fp() { footprint -p "$1" --format bytes 2>/dev/null | sed -n 's/.*Footprint: \([0-9]*\) B.*/\1/p' | head -1 | awk '{printf "%.1f", $1/1048576}'; }
cleanup() { pkill -x Clip 2>/dev/null || true; sleep 1; open "$HOME/Applications/Clip.app" 2>/dev/null || true; rm -rf "$WORK"; }
trap cleanup EXIT

pkill -x Clip 2>/dev/null || true; sleep 1
CLIP_DATA_DIR="$WORK" CLIP_BENCH_N="$N" CLIP_BENCH_OUT="$OUT" "$APP" >/dev/null 2>&1 &
sleep 4; PID="$(pgrep -x Clip | head -1)"; [[ -n "$PID" ]] || { echo "Clip não subiu" >&2; exit 1; }
ITEMS=$(sqlite3 "$WORK/clip.sqlite" "select count(*) from items where deleted_at is null")
echo "pid=$PID itens=$ITEMS"
echo "RAM fechado, recém-aberto:        $(fp "$PID") MB"; sleep 6
echo "RAM fechado (10 s depois):        $(fp "$PID") MB"
kill -USR1 "$PID"; sleep 3
echo "RAM painel ABERTO (3 s):          $(fp "$PID") MB"
kill -USR1 "$PID"; sleep 5
echo "RAM 5 s após fechar:              $(fp "$PID") MB"
kill -USR2 "$PID"
for _ in $(seq 1 $((N + 40))); do [[ -s "$OUT" ]] && break; sleep 1; done
echo "benchmark ${N}×: $(cat "$OUT" 2>/dev/null || echo 'sem resultado')"
sleep 5
echo "RAM 5 s após ${N} abrir/fechar:   $(fp "$PID") MB"
kill -USR2 "$PID"; rm -f "$OUT"
for _ in $(seq 1 $((N + 40))); do [[ -s "$OUT" ]] && break; sleep 1; done
sleep 5
echo "RAM após 2×${N} abrir/fechar:     $(fp "$PID") MB"
echo "threads=$(ps -M -p "$PID" | tail -n +2 | wc -l | tr -d ' ')  cputime=$(ps -o cputime= -p "$PID" | tr -d ' ')"
