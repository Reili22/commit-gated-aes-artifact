# Out-of-context implementation of aes_mt_engine.
# Usage: vivado -mode batch -source vivado_rtl_impl.tcl -tclargs <rtl_dir> <out_dir> <ARCH> <NT> <part> <period_ns>
# Appends one CSV row to <out_dir>/summary.csv.
lassign $argv rtl out arch nt part period
set tag "arch${arch}_nt${nt}_[string map {- _} $part]_p${period}"
set odir [file join $out $tag]
file mkdir $odir
read_verilog [list [file join $rtl aes_sbox.v] [file join $rtl aes_round.v] [file join $rtl aes_mt_engine.v]]
set xdc [file join $odir clock.xdc]
set fp [open $xdc w]
puts $fp "create_clock -period $period -name clk \[get_ports clk\]"
close $fp
read_xdc -mode out_of_context $xdc
synth_design -top aes_mt_engine -part $part -mode out_of_context -generic ARCH=$arch -generic NT=$nt
opt_design
place_design
phys_opt_design
route_design
report_utilization -file [file join $odir utilization.rpt]
report_utilization -hierarchical -file [file join $odir utilization_hier.rpt]
report_timing_summary -file [file join $odir timing.rpt]
report_timing -max_paths 5 -file [file join $odir critical_paths.rpt]

proc util {rpt row} {
  set fp [open $rpt r]; set body [read $fp]; close $fp
  set esc [regsub -all {([][(){}.^$*+?|\\])} $row {\\\1}]
  if {[regexp -line "^\\|\\s*$esc\\s*\\|\\s*([0-9.]+)\\s*\\|" $body -> v]} { return $v }
  return NA
}
set rpt [file join $odir utilization.rpt]
set lut  [util $rpt "Slice LUTs"]
if {$lut eq "NA"} { set lut [util $rpt "CLB LUTs"] }
set lutl [util $rpt "LUT as Logic"]
set lutm [util $rpt "LUT as Memory"]
set ff   [util $rpt "Slice Registers"]
if {$ff eq "NA"} { set ff [util $rpt "CLB Registers"] }
set slice [util $rpt "Slice"]
if {$slice eq "NA"} { set slice [util $rpt "CLB"] }
set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
set fmax [format %.2f [expr {1000.0 / ($period - $wns)}]]
set csv [file join $out summary.csv]
set new [expr {![file exists $csv]}]
set fp [open $csv a]
if {$new} { puts $fp "arch,nt,part,period_ns,lut,lut_logic,lut_mem,ff,slice,wns_ns,whs_ns,fmax_mhz" }
puts $fp "$arch,$nt,$part,$period,$lut,$lutl,$lutm,$ff,$slice,$wns,$whs,$fmax"
close $fp
