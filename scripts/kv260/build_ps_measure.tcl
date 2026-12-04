# Resolve the repository from this script so Windows paths containing spaces
# never pass through xsct.bat argument parsing.
set root [file normalize [file join [file dirname [info script]] .. ..]]
setws [file join $root build kv260_ps_sw]
platform create -name kv260_ps_platform -hw [file join $root build kv260_ps_aes kv260_ps_aes.xsa] \
  -proc psu_cortexa53_0 -os standalone
platform generate
app create -name ps_measure -platform kv260_ps_platform -domain standalone_domain -template {Empty Application}
importsources -name ps_measure -path [file join $root scripts kv260 ps_measure.c]
app build -name ps_measure
exit
