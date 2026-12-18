# =============================================================================
# chip_common.tcl - dùng chung cho Genus và Innovus mức chip.
# Đọc config.sh qua biến môi trường (run_chip.sh đã export), tech.tcl do abstract/gen.py sinh.
# =============================================================================
set ROOT [file normalize [file join [file dirname [info script]] ..]]
# không qua expr: expr đổi "01" thành 1 và làm hỏng so sánh số bước
proc env_or {k d} { if {[info exists ::env($k)] && $::env($k) ne ""} { return $::env($k) }; return $d }
set RUN  [file join $ROOT runs chip]
set ABS  [file join $ROOT runs abstract]
set ROWD [file join $ROOT runs row]
foreach d {db rpt out log gate} { file mkdir [file join $RUN $d] }
source [file join $ROOT scripts chip_cfg.tcl]
source [file join $ABS tech.tcl]
source [file join $ROOT scripts plan.tcl]

set LIB(ss) [list $::env(LIB_SS) $ABS/sram_ss.lib $ABS/pads_ss.lib $ROWD/ProcessingElementRow_ss.lib]
set LIB(tt) [list $::env(LIB_TT) $ABS/sram_tt.lib $ABS/pads_tt.lib $ROWD/ProcessingElementRow_tt.lib]
set LIB(ff) [list $::env(LIB_FF) $ABS/sram_ff.lib $ABS/pads_ff.lib $ROWD/ProcessingElementRow_ff.lib]
set PAD_LEF [expr {[env_or GIO_LEF ""] ne "" ? $::env(GIO_LEF) : "$ABS/pads.lef"}]
set LEFS [list $::env(STD_LEF) $ABS/sram.lef $PAD_LEF $ROWD/ProcessingElementRow.lef]
set TOP gemm_chip
set NETS {VDD VSS}
foreach f [concat $LIB(ss) $LIB(tt) $LIB(ff) $LEFS] {
    if {![file exists $f]} { puts "ERROR_STOP: thiếu $f"; exit 2 }
}

# lỗi lệnh lệch version: ghi WARNING_TRY rồi đi tiếp (chỉ dùng cho lever tối ưu)
proc try_cmd {cmd} {
    if {[catch {uplevel 1 $cmd} msg]} { puts "WARNING_TRY: $cmd\n    -> $msg"; return 0 }
    return 1
}
# lệnh bắt buộc có nhiều cách viết: thử lần lượt, hết cách thì dừng flow
proc first_ok {args} {
    foreach cmd $args {
        if {![catch {uplevel 1 $cmd} msg]} { return 1 }
        puts "WARNING_TRY: $cmd\n    -> $msg"
    }
    error "ERROR_STOP: không cách nào chạy được: [lindex $args 0]"
}
proc banner {s} { puts "\n==================== $s ====================\n" }

# cổng chặn: ghi kết quả, FAIL thì thoát mã 3 để run_chip.sh dừng ngay
proc gate {stage ok why} {
    global RUN
    set f [open [file join $RUN gate $stage.txt] w]
    puts $f [expr {$ok ? "PASS" : "FAIL"}]; puts $f $why; close $f
    puts "GATE $stage: [expr {$ok ? {PASS} : {FAIL}}] $why"
    if {!$ok} { exit 3 }
}

proc gen_chip_sdc {path} {
    global CFG
    set p $CFG(clk_period)
    set io [format %.3f [expr {$p * $CFG(io_delay_pct)}]]
    set f [open $path w]
    puts $f "create_clock -name clk -period $p \[get_ports clk\]"
    puts $f "set_clock_uncertainty -setup 0.25 \[get_clocks clk\]"
    puts $f "set_clock_uncertainty -hold  0.25 \[get_clocks clk\]"
    puts $f "set_clock_transition 0.15 \[get_clocks clk\]"
    puts $f "set_timing_derate -early 0.95"
    puts $f "set_timing_derate -late  1.05"
    puts $f "set_max_fanout 16 \[current_design\]"
    puts $f "set ins \[remove_from_collection \[all_inputs\] \[get_ports {clk rst_n}\]\]"
    puts $f "set_input_delay  $io -clock clk \$ins"
    puts $f "set_output_delay $io -clock clk \[all_outputs\]"
    # reset vào bộ đồng bộ 2 flop trong gemm_io
    puts $f "set_false_path -from \[get_ports rst_n\]"
    close $f
}
