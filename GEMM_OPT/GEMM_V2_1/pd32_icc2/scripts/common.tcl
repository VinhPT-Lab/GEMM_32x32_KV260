# common.tcl - dùng chung cho dc_shell và icc2_shell. Đường dẫn lấy từ config.sh (run_icc2.sh export).
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set RTL45 [file normalize [file join $ROOT .. pd45_chip rtl]]
proc env_or {k d} { if {[info exists ::env($k)] && $::env($k) ne ""} { return $::env($k) }; return $d }
# CHIP=1: bản full chip có vòng pad (top gemm_chip, rtl/gemm_chip32.v), chạy riêng trong runs_chip/ để không đè kết quả lõi
set CHIP [expr {[env_or CHIP 0] eq "1"}]
set RUN  [file join $ROOT [expr {$CHIP ? "runs_chip" : "runs"}]]
foreach d {out rpt log gate lib} { file mkdir [file join $RUN $d] }
set TOP [expr {$CHIP ? "gemm_chip" : "gemm_io"}]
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

# ---- thư viện và nguồn dùng chung cho fc_syn.tcl và icc2_pnr.tcl
proc pad_ndm {} { return [file join $::RUN lib saed32_io_wb.ndm] }   ;# bước padlib tạo (scripts/pad_lib.tcl)
proc ref_libs {} {
    set l [concat $::env(NDM_STD) $::env(NDM_SRAM)]
    if {$::CHIP} { lappend l [pad_ndm] }
    return $l
}
# lưới nguồn: VDD/VSS lõi; CHIP thêm VDDIO/VSSIO của vòng pad. VDDL của SRAM (LEF ghi USE SIGNAL) nối VDD.
# Chân *PAD của pad nguồn (chỗ hàn dây) nối vào đúng lưới của nó.
proc make_pg {} {
    create_net -power VDD; create_net -ground VSS
    if {$::CHIP} { create_net -power VDDIO; create_net -ground VSSIO }
    pg_connect
}
# gọi lại sau khi thêm cell (filler, decap)
proc pg_connect {} {
    set nets {VDD {VDD VDDL VDDPAD} VSS {VSS VSSPAD}}
    if {$::CHIP} { lappend nets VDDIO {VDDIO VDDIOPAD} VSSIO {VSSIO VSSIOPAD}
    } else { connect_pg_net -automatic }   ;# một nguồn: tự nối; CHIP có 2 nguồn nên nối theo tên chân
    foreach {net pins} $nets {
        foreach p $pins { set c [get_pins -hier -quiet */$p]; if {[sizeof_collection $c]} { connect_pg_net -net $net $c } }
    }
}
# điện áp theo góc: lõi V_SS/V_FF/V_TT (config.sh); CHIP thêm VDDIO 2,25/2,75/2,5 V như thư viện saed32io_wb
proc set_volts {vv} {
    set_voltage [env_or $vv [dict get {V_SS 0.75 V_FF 0.95 V_TT 0.85} $vv]] -object_list [get_supply_nets VDD]
    set_voltage 0.0 -object_list [get_supply_nets VSS]
    if {$::CHIP} {
        set_voltage [dict get {V_SS 2.25 V_FF 2.75 V_TT 2.5} $vv] -object_list [get_supply_nets VDDIO]
        set_voltage 0.0 -object_list [get_supply_nets VSSIO]
    }
}
# ---- vòng pad (CHIP=1): 60 pad tín hiệu (tên cổng chip) + 4 pad nguồn mỗi cạnh, 19 pad/cạnh.
# Trái/phải dùng cell _EW, trên/dưới _NS: phải khớp rtl/gemm_chip32.v (icc2_pnr.tcl kiểm lại).
proc bits {name lo hi} { set l {}; for {set i $lo} {$i <= $hi} {incr i} { lappend l "$name\[$i\]" }; return $l }
proc with_power {sigs} {   ;# chèn pad nguồn rải đều giữa 15 pad tín hiệu
    set o {}; set k 0
    foreach s $sigs { lappend o $s; incr k; switch $k { 2 {lappend o VDD} 6 {lappend o VSS} 10 {lappend o IOVDD} 13 {lappend o IOVSS} } }
    return $o
}
set PAD_SIDES [dict create \
    left   [with_power [bits in_data 0 14]] \
    top    [with_power [bits in_data 15 29]] \
    right  [with_power [concat [bits in_data 30 31] [bits in_sel 0 1] in_valid in_last clk rst_n_async out_ready \
                               in_ready out_valid out_sel out_last irq {out_data[15]}]] \
    bottom [with_power [bits out_data 0 14]]]
set N_PAD 60
