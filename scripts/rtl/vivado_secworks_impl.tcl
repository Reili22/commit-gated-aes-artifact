# OOC implementation of secworks aes_core (original or commit-gated).
# vivado -mode batch -source vivado_secworks_impl.tcl -tclargs <src_dir> <out_dir> <tag> <part> <period>
lassign $argv src out tag part period
set odir [file join $out ${tag}_p${period}]
file mkdir $odir
foreach f {aes_sbox.v aes_inv_sbox.v aes_key_mem.v aes_encipher_block.v aes_decipher_block.v aes_core.v} {
  read_verilog [file join $src $f]
}
set xdc [file join $odir clock.xdc]
set fp [open $xdc w]; puts $fp "create_clock -period $period -name clk \[get_ports clk\]"; close $fp
read_xdc -mode out_of_context $xdc
synth_design -top aes_core -part $part -mode out_of_context
opt_design; place_design; phys_opt_design; route_design
report_utilization -file [file join $odir utilization.rpt]
report_timing_summary -file [file join $odir timing.rpt]
proc util {rpt row} {
  set fp [open $rpt r]; set body [read $fp]; close $fp
  set esc [regsub -all {([][(){}.^$*+?|\])} $row {\\1}]
  if {[regexp -line "^\|\s*$esc\s*\|\s*([0-9.]+)\s*\|" $body -> v]} { return $v }
  return NA
}
set rpt [file join $odir utilization.rpt]
set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set csv [file join $out summary.csv]
set new [expr {![file exists $csv]}]
set fp [open $csv a]
if {$new} { puts $fp "tag,part,period_ns,lut,ff,slice,bram18,wns_ns,fmax_mhz" }
set lut [util $rpt "Slice LUTs"]; set ff [util $rpt "Slice Registers"]; set sl [util $rpt Slice]; set br [util $rpt RAMB18]
puts $fp "$tag,$part,$period,$lut,$ff,$sl,$br,$wns,[format %.2f [expr {1000.0/($period-$wns)}]]"
close $fp
