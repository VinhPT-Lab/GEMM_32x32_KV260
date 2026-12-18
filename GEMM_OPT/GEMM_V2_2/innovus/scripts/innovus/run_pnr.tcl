# =============================================================================
# run_pnr.tcl - Innovus (Stylus): netlist -> layout, đủ các bước flow chuẩn
#   01 init  02 floorplan  03 powerplan  04 place  05 cts  06 route
#   07 finishing (lab 10)  08 signoff
# Chạy: EXP=base innovus -stylus -no_gui -files scripts/innovus/run_pnr.tcl -log runs/base/log/innovus
# Muốn dừng giữa chừng: STOP_AFTER=05 (chỉ chạy tới CTS). Db lưu ở runs/<EXP>/db/<bước>.db
# =============================================================================
set HERE [file dirname [info script]]
source [file join $HERE .. common.tcl]
source [file join $HERE metrics.tcl]
banner "INNOVUS  EXP=$EXP  period=$CLK_PERIOD ns"

set STOP_AFTER [expr {[info exists ::env(STOP_AFTER)] ? $::env(STOP_AFTER) : "08"}]
foreach s {01_init 02_floorplan 03_powerplan 04_place 05_cts 06_route 07_finish 08_signoff} {
    banner $s
    # lỗi Tcl giữa bước: in rõ và thoát mã 2, không rơi về dấu nhắc Innovus
    if {[catch {source [file join $HERE $s.tcl]} e]} { puts "ERROR_STOP: bước $s: $e"; exit 2 }
    write_db [file join $RUN db $s.db]
    if {[scan $s %d] == [scan $STOP_AFTER %d]} { break }   ;# so số: STOP_AFTER=05 qua expr thành 5
}
puts "INNOVUS DONE"
exit
