# Resolve the repository from this script so Windows paths containing spaces
# never pass through xsct.bat argument parsing.
set root [file normalize [file join [file dirname [info script]] .. ..]]
connect
targets -set -filter {name =~ "PSU"}
rst -system
after 1000
set psinit [file join $root build kv260_ps_aes psu_init.tcl]
if {![file exists $psinit]} {
  set psinit [file join $root build kv260_ps_sw kv260_ps_platform hw psu_init.tcl]
}
source $psinit
psu_init
psu_post_config
psu_ps_pl_isolation_removal
psu_ps_pl_reset_config
fpga -file [file join $root build kv260_ps_aes kv260_ps_aes.bit]
after 500
targets -set -filter {name =~ "Cortex-A53 #0"}
rst -processor
dow [file join $root build kv260_ps_sw ps_measure_ddr.elf]
con
set magic 0
for {set k 0} {$k < 200 && $magic ne "4B563236"} {incr k} {
  after 100
  set line [mrd -force 0x18000000]
  if {[regexp {18000000:\s+([0-9A-Fa-f]+)} $line -> v]} { set magic [string toupper $v] }
}
stop
if {$magic ne "4B563236"} { error "measurement timed out, magic=$magic" }
set out [open [file join $root results kv260_ps_cotenant_raw.csv] w]
puts $out "sample,victim_mode,arch,ps_ticks"
set countLine [mrd -force 0x18000004]
regexp {18000004:\s+([0-9A-Fa-f]+)} $countLine -> countHex
scan $countHex %x count
for {set i 0} {$i < $count} {incr i} {
  set addr [expr {0x18000010 + 16*$i}]
  set s [mrd -force $addr 4]
  set matches [regexp -all -inline {:\s+([0-9A-Fa-f]{8})} $s]
  set vals {}
  foreach {whole value} $matches { lappend vals $value }
  scan [lindex $vals 0] %x mode
  scan [lindex $vals 1] %x arch
  scan [lindex $vals 2] %x lo
  scan [lindex $vals 3] %x hi
  set ticks [expr {$lo + ($hi << 32)}]
  puts $out "$i,$mode,$arch,$ticks"
}
close $out
disconnect
exit
