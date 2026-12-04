set root [file normalize [pwd]]
set out [file join $root build kv260_ps_aes]
file mkdir $out
create_project -force kv260_ps_aes $out -part xck26-sfvc784-2LV-c
set_property board_part xilinx.com:kv260_som:part0:1.4 [current_project]
add_files [list [file join $root rtl aes_sbox.v] [file join $root rtl aes_round.v] \
  [file join $root rtl aes_mt_engine.v] [file join $root rtl kv260_ps_aes_axi.v]]
create_bd_design design_1
create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:* ps
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e -config {apply_board_preset "1"} [get_bd_cells ps]
set_property -dict [list CONFIG.PSU__FPGA_PL0_ENABLE {1} CONFIG.PSU__USE__M_AXI_GP0 {1} \
  CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {100}] [get_bd_cells ps]
create_bd_cell -type module -reference kv260_ps_aes_axi aes_axi
apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config {Master "/ps/M_AXI_HPM0_FPD" Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto}} [get_bd_intf_pins aes_axi/S_AXI]
connect_bd_net [get_bd_pins ps/pl_clk0] [get_bd_pins ps/maxihpm1_fpd_aclk]
validate_bd_design
save_bd_design
make_wrapper -files [get_files design_1.bd] -top
add_files -norecurse [list [file join $out kv260_ps_aes.gen sources_1 bd design_1 hdl design_1_wrapper.v]]
set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
open_run impl_1
report_timing_summary -file [file join $out timing_summary.rpt]
file copy -force [file join $out kv260_ps_aes.runs impl_1 design_1_wrapper.bit] [file join $out kv260_ps_aes.bit]
file copy -force [file join $out kv260_ps_aes.gen sources_1 bd design_1 ip design_1_ps_0 psu_init.tcl] \
  [file join $out psu_init.tcl]
write_hw_platform -fixed -include_bit -force -file [file join $out kv260_ps_aes.xsa]
