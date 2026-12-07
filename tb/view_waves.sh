#!/bin/sh
# Membuka waveform simulasi di GTKWave dengan tampilan sinyal yang sudah diatur
# (tb/waves/lift_core.gtkw) dan zoom ke bagian skenario berarah T1..T13.
#   sh tb/view_waves.sh            -> konfigurasi tickdiv3 (default)
#   sh tb/view_waves.sh tickdiv1   -> konfigurasi tickdiv1
# Jalankan tb/run_sim.sh dulu agar file .vcd tersedia.
cd "$(dirname "$0")/.." || exit 1
cfg=${1:-tickdiv3}
vcd="tb/waves/tb_lift_core_$cfg.vcd"
[ -f "$vcd" ] || { echo "File $vcd tidak ada; jalankan sh tb/run_sim.sh dulu."; exit 1; }

# Waktu akhir rekaman skenario berarah (uji acak tidak direkam / $dumpoff).
t_end=$(awk '/^#/{last=substr($0,2)} /\$dumpoff/{print last; exit}' "$vcd")
tcl=$(mktemp /tmp/lift_view_XXXXXX.tcl)
[ -n "$t_end" ] && echo "gtkwave::setZoomRangeTimes 0 $t_end" > "$tcl"

exec gtkwave -S "$tcl" "$vcd" tb/waves/lift_core.gtkw
