# =============================================================================
# common.tcl - dùng chung cho Genus và Innovus
#   ROOT : thư mục gói này
#   EXP  : tên thí nghiệm (biến môi trường EXP, mặc định base)
#   RUN  : runs/<EXP>, nơi để mọi kết quả của thí nghiệm
# =============================================================================
set ROOT [file normalize [file join [file dirname [info script]] ..]]
# Chọn PDK bằng biến môi trường PDK: tsmc18 (mặc định, env.tcl) hoặc gpdk045 (env_gpdk045.tcl)
set PDK_TAG [expr {[info exists ::env(PDK)] ? $::env(PDK) : "tsmc18"}]
set ENV_FILE [expr {$PDK_TAG eq "tsmc18" ? "env.tcl" : "env_$PDK_TAG.tcl"}]
if {![file exists [file join $ROOT $ENV_FILE]]} { puts "ERROR: không có $ENV_FILE cho PDK=$PDK_TAG"; exit 1 }
source [file join $ROOT $ENV_FILE]
source [file join $ROOT scripts exp.tcl]

set RUN [file join $ROOT runs $PDK_TAG $EXP]
foreach d {syn db rpt out metrics log} { file mkdir [file join $RUN $d] }

# Chạy một lệnh; lỗi thì in WARNING_TRY rồi đi tiếp (lệnh lệch version không làm dừng flow).
# Sau mỗi lần chạy: grep WARNING_TRY trong log để biết lệnh nào cần sửa theo version server.
proc try_cmd {cmd} {
    if {[catch {uplevel 1 $cmd} msg]} {
        puts "WARNING_TRY: $cmd\n    -> $msg"
        return 0
    }
    return 1
}
# Thử lần lượt từng cách viết của một lệnh (khác nhau theo version); hết cách thì DỪNG flow.
proc first_ok {args} {
    foreach cmd $args {
        if {![catch {uplevel 1 $cmd} msg]} { return 1 }
        puts "WARNING_TRY: $cmd\n    -> $msg"
    }
    error "ERROR_STOP: không cách nào chạy được: [lindex $args 0]"
}
# đổi view đang bật (row cứng: chỉ ss/ff khi tối ưu, thêm tt ở signoff)
proc set_views {setup hold} {
    first_ok [list set_analysis_view -setup $setup -hold $hold] \
             [list eval_legacy "set_analysis_view -setup {$setup} -hold {$hold}"]
}
proc skip {what} { puts "WARNING_SKIP: $what" }
proc banner {s} { puts "\n==================== $s ====================\n" }

# Ghi metric dạng key=value, mỗi giai đoạn một file: runs/<EXP>/metrics/<stage>.txt
proc metric_write {stage kv} {
    global RUN EXP CLK_PERIOD
    set f [open [file join $RUN metrics $stage.txt] w]
    puts $f "exp=$EXP"
    puts $f "pdk=$::PDK_TAG"
    puts $f "stage=$stage"
    puts $f "clk_period_ns=$CLK_PERIOD"
    foreach {k v} $kv { puts $f "$k=$v" }
    close $f
}

# Sinh file SDC theo chu kỳ hiện tại (Genus và Innovus dùng chung).
proc gen_sdc {path} {
    global CLK_PORT RST_PORT CLK_PERIOD IO_DELAY_PCT CLK_UNCERTAINTY_SETUP CLK_UNCERTAINTY_HOLD
    global INPUT_TRANSITION OUTPUT_LOAD DRIVE_CELL DRIVE_PIN CLK_TRANSITION TIMING_DERATE MAX_FANOUT
    set io [format %.4f [expr {$CLK_PERIOD * $IO_DELAY_PCT}]]
    set f [open $path w]
    puts $f "# sinh tự động bởi common.tcl (chu kỳ $CLK_PERIOD ns), giống base.sdc của OpenLane 1.0.2"
    puts $f "create_clock -name clk -period $CLK_PERIOD \[get_ports $CLK_PORT\]"
    puts $f "set_clock_uncertainty -setup $CLK_UNCERTAINTY_SETUP \[get_clocks clk\]"
    puts $f "set_clock_uncertainty -hold  $CLK_UNCERTAINTY_HOLD \[get_clocks clk\]"
    puts $f "set_clock_transition $CLK_TRANSITION \[get_clocks clk\]"
    puts $f "set_timing_derate -early [expr {1.0 - $TIMING_DERATE}]"
    puts $f "set_timing_derate -late  [expr {1.0 + $TIMING_DERATE}]"
    puts $f "set_max_fanout $MAX_FANOUT \[current_design\]"
    puts $f "set ins \[remove_from_collection \[all_inputs\] \[get_ports {[string trim "$CLK_PORT $RST_PORT"]}\]\]"
    puts $f "set_input_delay  $io -clock clk \$ins"
    puts $f "set_output_delay $io -clock clk \[all_outputs\]"
    # reset bất đồng bộ: không tính timing qua chân reset
    if {$RST_PORT ne ""} { puts $f "set_false_path -from \[get_ports $RST_PORT\]" }
    if {$DRIVE_CELL ne ""} {
        # không tìm thấy cell thì tự lùi về input transition (không làm hỏng việc đọc SDC)
        puts $f "if \{\[catch \{set_driving_cell -lib_cell $DRIVE_CELL -pin $DRIVE_PIN \$ins\}\]\} \{ set_input_transition $INPUT_TRANSITION \$ins \}"
    } else {
        puts $f "set_input_transition $INPUT_TRANSITION \$ins"
    }
    puts $f "set_load $OUTPUT_LOAD \[all_outputs\]"
    close $f
}

# View dùng để báo công suất và năng lượng: TT nếu có lib TT (row cứng: sau khi 08_signoff bật TT), không thì SS
proc main_view {} {
    if {[llength $::LIB_TT] > 0 && (!$::K(MACRO) || [info exists ::TT_ON])} { return v_tt }
    return v_ss
}

# Danh sách LEF (bỏ ô trống, vì có PDK gộp tech và cell trong một file)
proc lef_list {} {
    set l {}
    foreach f [concat [list $::TECH_LEF] $::CELL_LEFS] { if {$f ne ""} { lappend l $f } }
    return $l
}

# Danh sách lib theo corner (thêm lib Vt khác khi thí nghiệm mvt)
proc libs_of {corner} {
    global K
    set base [set ::LIB_$corner]
    if {$K(MVT)} { set base [concat $base [set ::LIB_${corner}_MVT]] }
    return $base
}
