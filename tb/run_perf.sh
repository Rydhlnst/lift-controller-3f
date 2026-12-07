#!/bin/sh
# Analisis performa lift_core untuk beberapa tingkat lalu lintas penumpang.
#   sh tb/run_perf.sh
# Hasil ringkas ditulis ke tb/perf_results.txt.
set -u
cd "$(dirname "$0")/.." || exit 1
SRC="src/lift_timer.v src/lift_req_reg.v src/lift_sched.v src/lift_ctrl.v src/lift_core.v"
OUT=tb/perf_results.txt
: > "$OUT"

# "nama rate_per_menit persen_lobby"
for cfg in "seragam-1/mnt 1 0" "seragam-2/mnt 2 0" "seragam-4/mnt 4 0" \
           "seragam-6/mnt 6 0" "seragam-10/mnt 10 0" "seragam-15/mnt 15 0" \
           "upPeak70%-2/mnt 2 70" "upPeak70%-4/mnt 4 70"; do
    set -- $cfg
    name=$1; rate=$2; lobby=$3
    for seed in 1 2 3; do
        iverilog -g2005 -o tb/sim_perf.vvp -Ptb_lift_perf.RATE_PPM="$rate" \
            -Ptb_lift_perf.LOBBY_PCT="$lobby" -Ptb_lift_perf.SEED="$seed" \
            $SRC tb/tb_lift_perf.v || exit 1
        echo "### $name seed=$seed" >> "$OUT"
        vvp -n tb/sim_perf.vvp | grep '^PERF' >> "$OUT"
    done
done
cat "$OUT"

# Ringkasan rata-rata 3 seed per skenario (maks = nilai terbesar) -> tabel Markdown
awk '
/^### /   { split($2, a, " "); name = a[1]; sub(/^### /, "", $0); name = $1;
            if (!(name in n)) order[++k] = name; n[name]++ }
/AWT=/    { for (i = 1; i <= NF; i++) {
              if ($i ~ /^AWT=/)  { v = substr($i, 5);  awt[name] += v }
              if ($i ~ /^maxW=/) { v = substr($i, 6);  if (v > mw[name]) mw[name] = v } } }
/ATT=/    { for (i = 1; i <= NF; i++) {
              if ($i ~ /^ATT=/)  { att[name] += substr($i, 5) }
              if ($i ~ /^AJT=/)  { ajt[name] += substr($i, 5) }
              if ($i ~ /^maxJ=/) { v = substr($i, 6); if (v > mj[name]) mj[name] = v } } }
/throughput=/ { for (i = 1; i <= NF; i++) {
              if ($i ~ /^throughput=/) thr[name] += substr($i, 12)
              if ($i ~ /^motor=/)  { v = $i; sub(/motor=/, "", v); sub(/%/, "", v); mot[name] += v }
              if ($i ~ /^pintu=/)  { v = $i; sub(/pintu=/, "", v); sub(/%/, "", v); pin[name] += v } } }
/STATUS=OK/ { ok[name]++ }
END {
  print "| Skenario | AWT (s) | Tunggu maks (s) | ATT (s) | AJT (s) | Perjalanan maks (s) | Penumpang/jam | Motor jalan | Pintu terbuka | Terlayani |"
  print "|---|---|---|---|---|---|---|---|---|---|"
  for (j = 1; j <= k; j++) { s = order[j]; c = n[s];
    printf "| %s | %.1f | %.1f | %.1f | %.1f | %.1f | %.0f | %.1f %% | %.1f %% | %d/%d run |\n",
      s, awt[s]/c, mw[s], att[s]/c, ajt[s]/c, mj[s], thr[s]/c, mot[s]/c, pin[s]/c, ok[s], c }
}' "$OUT" > tb/perf_summary.md
echo; cat tb/perf_summary.md
