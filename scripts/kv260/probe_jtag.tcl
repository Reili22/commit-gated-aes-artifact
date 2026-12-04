connect
puts "=== TARGETS ==="
targets -target-properties
puts "=== PSU TARGET ==="
if {[catch {targets -set -filter {name =~ "PSU"}} msg]} {
  puts "PSU_SELECT_ERROR=$msg"
} else {
  puts "PSU_SELECTED"
  if {[catch {mrd -force 0xFF5E0200} val]} {
    puts "PSU_READ_ERROR=$val"
  } else {
    puts "PSU_RESET_REASON=$val"
  }
}
disconnect
exit
