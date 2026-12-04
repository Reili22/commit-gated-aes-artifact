# Build a KV260 bitstream containing autonomous VAR/HOLD release experiments.
# Vivado 2022.2: vivado -mode batch -source scripts/kv260/build_release_probe.tcl
if {[info exists ::env(PROJECT_ROOT)]} {
  set root [file normalize $::env(PROJECT_ROOT)]
} else {
  set root [file normalize [pwd]]
}
set out  [file join $root build kv260_release_probe]
file mkdir $out
create_project -force kv260_release_probe $out -part xck26-sfvc784-2LV-c
set_property board_part xilinx.com:kv260_som:part0:1.4 [current_project]
add_files [list [file join $root rtl aes_sbox.v] \
                [file join $root rtl aes_round.v] \
                [file join $root rtl aes_mt_engine.v] \
                [file join $root rtl kv260_release_probe.v]]

create_bd_design design_1
create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:* zynq_ultra_ps_e_0
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e \
  -config {apply_board_preset "1"} [get_bd_cells zynq_ultra_ps_e_0]
set_property -dict [list CONFIG.PSU__FPGA_PL0_ENABLE {1} \
                         CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {100}] \
  [get_bd_cells zynq_ultra_ps_e_0]
create_bd_cell -type module -reference kv260_release_probe release_probe_0
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins release_probe_0/clk]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_resetn0] [get_bd_pins release_probe_0/resetn]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] \
  [get_bd_pins zynq_ultra_ps_e_0/maxihpm0_fpd_aclk] \
  [get_bd_pins zynq_ultra_ps_e_0/maxihpm1_fpd_aclk]

create_bd_cell -type ip -vlnv xilinx.com:ip:vio:* vio_0
set_property -dict [list CONFIG.C_NUM_PROBE_IN {1} CONFIG.C_PROBE_IN0_WIDTH {224} \
                         CONFIG.C_NUM_PROBE_OUT {0}] [get_bd_cells vio_0]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins vio_0/clk]
connect_bd_net [get_bd_pins release_probe_0/probe_out] [get_bd_pins vio_0/probe_in0]
validate_bd_design
save_bd_design
make_wrapper -files [get_files design_1.bd] -top
add_files -norecurse [file join $out kv260_release_probe.gen sources_1 bd design_1 hdl design_1_wrapper.v]
set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
  error "Implementation failed: [get_property STATUS [get_runs impl_1]]"
}
open_run impl_1
report_timing_summary -file [file join $out timing_summary.rpt]
report_utilization -file [file join $out utilization.rpt]
file copy -force [file join $out kv260_release_probe.runs impl_1 design_1_wrapper.bit] \
  [file join $out kv260_release_probe.bit]
write_debug_probes -force [file join $out kv260_release_probe.ltx]
write_hw_platform -fixed -include_bit -force -file [file join $out kv260_release_probe.xsa]
puts "BITSTREAM=[file join $out kv260_release_probe.bit]"
