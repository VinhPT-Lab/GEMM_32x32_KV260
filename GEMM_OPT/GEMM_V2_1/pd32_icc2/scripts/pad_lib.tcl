# pad_lib.tcl - icc2_lm_shell (CHIP=1): NDM pad wire-bond SAED32 từ LEF + .db của EDK lib/io_std.
# Bộ lab chỉ có NDM cell chuẩn + SRAM, không có pad. Ra runs_chip/lib/saed32_io_wb.ndm, fc_syn/icc2_pnr đọc qua ref_libs.
# Chạy qua: CHIP=1 ./run_icc2.sh padlib
source [file join [file dirname [info script]] common.tcl]
set out [pad_ndm]
file delete -force $out
set steps [list create_workspace [list create_workspace saed32_io_wb -flow normal -technology $::env(TECH_TF)]]
# 4 góc như flow: ss0p95v (VDDIO 2,25 V) và ff1p16v (2,75 V) ở 125 / -40 °C
foreach db $::env(PAD_DB) { lappend steps "read_db [file tail $db]" [list read_db $db] }
lappend steps read_lef [list read_lef $::env(PAD_LEF)] check_workspace check_workspace commit_workspace [list commit_workspace -output $out]
foreach {what cmd} $steps {
    if {[catch {uplevel #0 $cmd} e]} { puts "ERROR_STOP: $what lỗi: $e"; exit 2 }
}
if {![file exists $out]} { puts "ERROR_STOP: commit_workspace không ra $out"; exit 2 }
puts "PADLIB_OK $out"
exit
