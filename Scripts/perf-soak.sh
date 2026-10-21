#!/usr/bin/env bash
# Mede CPU/RAM/wakeups do Clip em repouso e grava um CSV (plano 3.14.4, versão sem Instruments).
#
#   Scripts/perf-soak.sh [duração_s=600] [intervalo_s=10] [arquivo.csv]
#
# - RAM: `footprint -p` (bytes "sujos" reais; melhor que RSS).
# - CPU: média = Δ(tempo de CPU acumulado de `ps`) / Δ(parede) sobre a janela inteira (precisão de
#   centésimos de segundo ÷ minutos = ordem de 0,001 %); `top` dá o instantâneo por amostra.
# - Wakeups: coluna IDLEW do `top` (acordadas ociosas por segundo na janela de 2 s da amostra).
# Não mexa no clipboard durante a medição: cada cópia volta o timer ao intervalo-base.
set -euo pipefail

DURATION="${1:-600}"
STEP="${2:-10}"
CSV="${3:-perf-soak-$(date +%Y%m%d-%H%M%S).csv}"
PID="$(pgrep -x Clip | head -1 || true)"
[[ -n "$PID" ]] || { echo "Clip não está rodando" >&2; exit 1; }

# "H:MM:SS.cc" / "M:SS.cc" → segundos
cpu_seconds() {
    awk -F: '{ if (NF==3) print $1*3600+$2*60+$3; else if (NF==2) print $1*60+$2; else print $1 }' <<<"$1"
}

echo "t_s,footprint_mb,rss_kb,cpu_time_s,top_cpu_pct,idle_wakeups,threads" > "$CSV"
START=$(date +%s)
CPU0=$(cpu_seconds "$(ps -o cputime= -p "$PID" | tr -d ' ')")
FIRST_FP=""
while :; do
    NOW=$(date +%s); T=$((NOW - START))
    kill -0 "$PID" 2>/dev/null || { echo "Clip encerrou durante a medição" >&2; exit 1; }
    FP_B=$(footprint -p "$PID" --format bytes 2>/dev/null | sed -n 's/.*Footprint: \([0-9]*\) B.*/\1/p' | head -1)
    FP_MB=$(awk -v b="${FP_B:-0}" 'BEGIN { printf "%.2f", b/1048576 }')
    RSS=$(ps -o rss= -p "$PID" | tr -d ' ')
    CPUT=$(cpu_seconds "$(ps -o cputime= -p "$PID" | tr -d ' ')")
    TOP=$(top -pid "$PID" -l 2 -s 2 -stats pid,cpu,idlew,threads 2>/dev/null | tail -1)
    TCPU=$(awk '{print $2}' <<<"$TOP"); IDLEW=$(awk '{print $3}' <<<"$TOP"); THR=$(awk '{print $4}' <<<"$TOP" | tr -d '+')
    echo "$T,$FP_MB,$RSS,$CPUT,$TCPU,$IDLEW,$THR" >> "$CSV"
    [[ -z "$FIRST_FP" ]] && FIRST_FP="$FP_MB"
    (( T >= DURATION )) && break
    sleep "$STEP"
done

END=$(date +%s); WALL=$((END - START))
awk -F, -v wall="$WALL" -v cpu0="$CPU0" 'NR>1 {
        if (min=="" || $2<min) min=$2; if ($2>max) max=$2; last=$2; if (NR==2) first=$2
        cpu=$4; idl+=$6; n++; tc+=$5
    } END {
        printf "janela: %d s, %d amostras\n", wall, n
        printf "footprint MB: início %.2f  fim %.2f  mín %.2f  máx %.2f  Δ %+.2f\n", first, last, min, max, last-first
        printf "CPU média (Δcputime/Δparede): %.4f %%  (cputime %.2f s em %d s)\n", (cpu-cpu0)/wall*100, cpu-cpu0, wall
        printf "top %%CPU médio das amostras: %.2f   wakeups ociosos/s médio: %.2f\n", tc/n, idl/n
    }' "$CSV"
echo "CSV: $CSV"
