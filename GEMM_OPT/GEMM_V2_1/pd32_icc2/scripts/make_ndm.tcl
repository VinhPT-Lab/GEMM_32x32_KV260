# make_ndm.tcl - icc2_lm_shell: tạo NDM từ LEF + .db của EDK cho những cell bộ lab không có. NDM_KIND:
#   sram (SRAM_SET=big): 3 loại SRAM to của lib/sram_lp -> $NDM_SRAM (runs_lib/, dùng chung cho runs/ runs_smoke/ runs_chip/)
#   pad  (CHIP=1)      : pad wire-bond của lib/io_std   -> runs_chip/lib/saed32_io_wb.ndm
# fc_syn/icc2_pnr đọc qua ref_libs. Chạy qua: ./run_icc2.sh sramlib | padlib
source [file join [file dirname [info script]] common.tcl]
set KIND $::env(NDM_KIND)
if {$KIND eq "sram"} { set out $::env(NDM_SRAM); set lef $::env(SRAM_LEF_PG); set dbs $::env(SRAM_DB)
} else { set out [pad_ndm]; set lef $::env(PAD_LEF); set dbs $::env(PAD_DB) }
# ghi vào thư mục tạm, xong mới dời ra: bị dừng giữa chừng thì không để lại NDM dở mà bước sau tưởng là xong
set tmp [file join [file dirname $out] tmp [file tail $out]]
file delete -force $out $tmp
file mkdir [file dirname $tmp]
set steps [list create_workspace [list create_workspace saed32_${KIND}_ws -flow normal -technology $::env(TECH_TF)]]
# EDK có 35 loại SRAM: chỉ lấy loại đang dùng. Bản tool không có tuỳ chọn này thì lấy cả 35, chỉ lâu hơn
if {$KIND eq "sram"} { lappend steps filter [list try_cmd [list set_app_options -name lib.workspace.include_design_filters -value $SRAM_CELLS]] }
# nhãn slow/fast như NDM của lab: corner có đặt set_process_label hay không đều khớp
foreach db $dbs { lappend steps "read_db [file tail $db]" [list read_db -process_label [expr {[string match *_ff* $db] ? "fast" : "slow"}] $db] }
lappend steps read_lef [list read_lef $lef] check_workspace check_workspace commit_workspace [list commit_workspace -output $tmp]
foreach {what cmd} $steps {
    if {[catch {uplevel #0 $cmd} e]} { puts "ERROR_STOP: $what lỗi: $e"; exit 2 }
}
if {![file exists $tmp]} { puts "ERROR_STOP: commit_workspace không ra NDM: xem dòng Error của check_workspace ở trên"; exit 2 }
file rename $tmp $out
puts "[string toupper $KIND]LIB_OK $out"
exit
