# =============================================================================
# build_vivado.tcl : alur Vivado non-project untuk lift_basys3_top (Basys 3).
#
#   Dari root repository:
#     vivado -mode batch -source fpga/build_vivado.tcl
#
#   Hasil:
#     fpga/reports/   utilisasi, timing, Fmax, daya, DRC (dilacak Git, untuk Bab VI)
#     fpga/build/     checkpoint .dcp dan bitstream (diabaikan Git)
#     fpga/lift_basys3.bit   bitstream final (git add -f untuk menyimpannya)
# =============================================================================

set root  [file normalize [file join [file dirname [info script]] ..]]
set part  xc7a35tcpg236-1
set top   lift_basys3_top
set build [file join $root fpga build]
set rpt   [file join $root fpga reports]
file mkdir $build $rpt

# ---------------------------------------------------------------- sumber
read_verilog [glob [file join $root src *.v]]
read_verilog [glob [file join $root fpga *.v]]
read_xdc     [file join $root fpga basys3.xdc]

# ---------------------------------------------------------------- sintesis
synth_design -top $top -part $part
write_checkpoint -force [file join $build post_synth.dcp]
report_utilization -file [file join $rpt utilization_synth.rpt]

# ---------------------------------------------------------------- implementasi
opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force [file join $build post_route.dcp]

# ---------------------------------------------------------------- laporan
report_utilization                -file [file join $rpt utilization.rpt]
report_utilization -hierarchical  -file [file join $rpt utilization_hier.rpt]
report_timing_summary -max_paths 10 -file [file join $rpt timing_summary.rpt]
report_power                      -file [file join $rpt power.rpt]
report_drc                        -file [file join $rpt drc.rpt]

# Fmax perkiraan dari slack setup terburuk pada clock 100 MHz (periode 10 ns)
set period 10.0
set path   [get_timing_paths -delay_type max -max_paths 1 -nworst 1]
set wns    [get_property SLACK $path]
set fmax   [expr {1000.0 / ($period - $wns)}]
set fh [open [file join $rpt fmax.txt] w]
puts $fh "clock period      : $period ns (100 MHz)"
puts $fh "WNS (setup)       : $wns ns"
puts $fh [format "Fmax perkiraan    : %.1f MHz" $fmax]
puts $fh "jalur kritis      : [get_property STARTPOINT_PIN $path] -> [get_property ENDPOINT_PIN $path]"
close $fh
puts [format "### WNS = %s ns, Fmax ~ %.1f MHz" $wns $fmax]

# ---------------------------------------------------------------- bitstream
write_bitstream -force [file join $build lift_basys3.bit]
file copy -force [file join $build lift_basys3.bit] [file join $root fpga lift_basys3.bit]
puts "### Bitstream: fpga/lift_basys3.bit"
