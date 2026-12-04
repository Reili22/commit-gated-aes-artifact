# Run after programming build/kv260_release_probe/kv260_release_probe.xsa/bit.
# It reads the autonomous experiment from VIO and writes a machine-readable CSV.
if {[info exists ::env(PROJECT_ROOT)]} {
  set root [file normalize $::env(PROJECT_ROOT)]
} else {
  set root [file normalize [pwd]]
}
set out [file join $root results kv260_board_release.csv]
file mkdir [file dirname $out]
open_hw_manager
connect_hw_server
open_hw_target
set dev [lindex [get_hw_devices xck26*] 0]
if {$dev eq ""} { error "No xck26 device found on the opened hardware target" }
current_hw_device $dev
set_property PROGRAM.FILE [file join $root build kv260_release_probe kv260_release_probe.bit] $dev
set_property PROBES.FILE [file join $root build kv260_release_probe kv260_release_probe.ltx] $dev
program_hw_devices $dev
refresh_hw_device $dev
set vio [lindex [get_hw_vios -of_objects $dev] 0]
refresh_hw_vio $vio
set probe [lindex [get_hw_probes -of_objects $vio] 0]
set_property INPUT_VALUE_RADIX HEX $probe
set raw [get_property INPUT_VALUE $probe]
set v [expr 0x$raw]
proc field {v lo width} { expr {($v >> $lo) & ((1 << $width) - 1)} }
set fp [open $out w]
puts $fp "architecture,resource,aes128_cycles,aes192_cycles,aes256_cycles"
foreach {arch basek basec} {VAR 0 96 HOLD 48 144} {
  puts $fp "$arch,key_expander,[field $v $basek 16],[field $v [expr {$basek+16}] 16],[field $v [expr {$basek+32}] 16]"
  puts $fp "$arch,round_core,[field $v $basec 16],[field $v [expr {$basec+16}] 16],[field $v [expr {$basec+32}] 16]"
}
close $fp
set done_var [field $v 192 1]
set done_hold [field $v 193 1]
set pass_var [field $v 194 3]
set pass_hold [field $v 197 3]
if {!$done_var || !$done_hold || $pass_var != 7 || $pass_hold != 7} {
  error "Experiment incomplete: done=$done_var/$done_hold pass=$pass_var/$pass_hold raw=$raw"
}
puts "RAW=$raw"
puts "CSV=$out"
close_hw_manager
