# =============================================================================
# program_basys3.tcl : memprogram fpga/lift_basys3.bit ke Basys 3 lewat USB
# (JTAG). Board harus tersambung dan menyala.
#
#   Dari root repository:
#     vivado -mode batch -source fpga/program_basys3.tcl
# =============================================================================

set root [file normalize [file join [file dirname [info script]] ..]]
set bit  [file join $root fpga lift_basys3.bit]

if {![file exists $bit]} {
    error "Bitstream $bit belum ada; jalankan fpga/build_vivado.tcl dulu."
}

open_hw_manager
connect_hw_server
open_hw_target
set dev [lindex [get_hw_devices xc7a35t*] 0]
current_hw_device $dev
set_property PROGRAM.FILE $bit $dev
program_hw_devices $dev
puts "### Basys 3 terprogram dengan $bit"
close_hw_manager
