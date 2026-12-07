#!/bin/sh
# Menjalankan semua simulasi lift_core (Linux / WSL / macOS) dari mana saja:
#   sh tb/run_sim.sh
# Membutuhkan iverilog + vvp di PATH.
set -u
cd "$(dirname "$0")/.." || exit 1

SRC="src/lift_timer.v src/lift_req_reg.v src/lift_sched.v src/lift_ctrl.v src/lift_core.v"
TB="tb/lift_golden.v tb/tb_lift_core.v"

failed=0
for cfg in "tickdiv3 3 20261207" "tickdiv1 1 12345"; do
    set -- $cfg
    name=$1; div=$2; seed=$3
    echo "##### $name #####"
    if ! iverilog -g2005 -Wall -o "tb/sim_$name.vvp" \
            -Ptb_lift_core.TICK_DIV="$div" -Ptb_lift_core.SEED="$seed" $SRC $TB; then
        echo "COMPILE FAILED"; failed=$((failed + 1)); continue
    fi
    vvp -n "tb/sim_$name.vvp" | tee "tb/sim_$name.log"
    grep -q '^TEST PASSED' "tb/sim_$name.log" || failed=$((failed + 1))
    [ -f tb/waves/tb_lift_core.vcd ] && mv -f tb/waves/tb_lift_core.vcd "tb/waves/tb_lift_core_$name.vcd"
done

# Wrapper FPGA Basys 3 (core + debounce + tick + 7-segment)
echo "##### basys3 wrapper #####"
FPGA="fpga/debounce.v fpga/tick_gen.v fpga/sevenseg_mux.v fpga/lift_basys3_top.v"
if iverilog -g2005 -Wall -o tb/sim_basys3.vvp $SRC $FPGA tb/tb_lift_basys3.v; then
    vvp -n tb/sim_basys3.vvp | tee tb/sim_basys3.log
    grep -q '^TEST PASSED' tb/sim_basys3.log || failed=$((failed + 1))
else
    echo "COMPILE FAILED"; failed=$((failed + 1))
fi

if [ "$failed" -eq 0 ]; then echo "SEMUA SIMULASI PASSED"; exit 0
else echo "$failed konfigurasi GAGAL"; exit 1; fi
