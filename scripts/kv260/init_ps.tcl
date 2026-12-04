# XSCT script: initialize the ZynqMP PS so that PL clock/reset are active.
set root [lindex $argv 0]
connect
targets -set -filter {name =~ "PSU"}
rst -system
after 1000
source [file join $root build kv260_release_probe psu_init.tcl]
psu_init
psu_post_config
psu_ps_pl_isolation_removal
psu_ps_pl_reset_config
after 500
fpga -file [file join $root build kv260_release_probe kv260_release_probe.bit]
after 500
disconnect
exit
