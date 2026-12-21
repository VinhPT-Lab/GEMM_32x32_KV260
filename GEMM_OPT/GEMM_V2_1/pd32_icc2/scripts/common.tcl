# common.tcl - dùng chung cho dc_shell và icc2_shell. Đường dẫn lấy từ config.sh (run_icc2.sh export).
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set RTL45 [file normalize [file join $ROOT .. pd45_chip rtl]]
set RUN  [file join $ROOT runs]
foreach d {out rpt log gate} { file mkdir [file join $RUN $d] }
set TOP gemm_io          ;# lõi không pad: SAED32 lab không kèm thư viện IO pad
proc env_or {k d} { if {[info exists ::env($k)] && $::env($k) ne ""} { return $::env($k) }; return $d }
set PERIOD [env_or CLK_PERIOD 10.0]
set CORES  [env_or CORES 8]

# lệnh lệch version: ghi WARNING_TRY rồi đi tiếp (chỉ dùng cho lever tối ưu)
proc try_cmd {cmd} {
    if {[catch {uplevel 1 $cmd} msg]} { puts "WARNING_TRY: $cmd\n    -> $msg"; return 0 }
    return 1
}
proc banner {s} { puts "\n==================== $s ====================\n" }
# cổng chặn: FAIL thì thoát mã 3, run_icc2.sh dừng ngay
proc gate {stage ok why} {
    global RUN
    set f [open [file join $RUN gate $stage.txt] w]
    puts $f [expr {$ok ? "PASS" : "FAIL"}]; puts $f $why; close $f
    puts "GATE $stage: [expr {$ok ? {PASS} : {FAIL}}] $why"
    if {!$ok} { exit 3 }
}

# ràng buộc giống bản 45nm (chip_common.tcl), cổng reset ở lõi tên rst_n_async
proc gen_sdc {path} {
    global PERIOD
    set io [format %.3f [expr {$PERIOD * 0.30}]]
    set f [open $path w]
    puts $f "create_clock -name clk -period $PERIOD \[get_ports clk\]"
    puts $f "set_clock_uncertainty -setup 0.25 \[get_clocks clk\]"
    puts $f "set_clock_uncertainty -hold  0.25 \[get_clocks clk\]"
    puts $f "set_clock_transition 0.15 \[get_clocks clk\]"
    puts $f "set_max_fanout 16 \[current_design\]"
    # OCV như bản 45nm (chip_common.tcl): đường sớm nhanh hơn 5 %, đường muộn chậm hơn 5 %
    puts $f "set_timing_derate -early 0.95"
    puts $f "set_timing_derate -late  1.05"
    puts $f "set ins \[remove_from_collection \[all_inputs\] \[get_ports {clk rst_n_async}\]\]"
    puts $f "set_input_delay  $io -clock clk \$ins"
    puts $f "set_output_delay $io -clock clk \[all_outputs\]"
    puts $f "set_false_path -from \[get_ports rst_n_async\]"
    close $f
}
# 224 macro: 96 SRAMLP1RW64x32 (feature 4 x 16, weight 4 x 8) + 128 SRAMLP2RW128x16 (accumulator 16 x 8)
set N_SRAM 224
