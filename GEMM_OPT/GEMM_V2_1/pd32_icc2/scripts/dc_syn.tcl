# dc_syn.tcl - Design Compiler: V2.1 (gemm_io + GEMM_top, phẳng) sang SAED32. Chạy qua run_icc2.sh syn.
# Ra runs/out/gemm_io.v, gemm_io.sdc. RTL dùng chung với bản 45nm, chỉ thay RAM bằng rtl/gemm_ram_saed32.v.
source [file join [file dirname [info script]] common.tcl]
banner "DC  period=$PERIOD ns"
set_host_options -max_cores $CORES

set_app_var target_library $::env(DB_SS)
set SRAM_DB [env_or DB_SRAM ""]
set_app_var link_library   [concat * $::env(DB_SS) $SRAM_DB]
# shortcut: không có .db SRAM thì SRAM là hộp đen, DC không thấy timing tới/từ SRAM; ICC2 tối ưu lại bằng NDM. Có .db thì đặt DB_SRAM.
if {$SRAM_DB eq ""} { puts "WARNING: DB_SRAM trống: SRAM là hộp đen trong DC (rtl/sram_bbox.v)" }
set_app_var hdlin_enable_hier_map true
try_cmd {set_app_var compile_seqmap_propagate_constants false}

define_design_lib WORK -path [file join $RUN work]
# gemm_chip.v (pad 45nm) không dùng; PE dùng bản nhân thường (MAC_MODEL), không DSP48E2
set rtl [list [file join $ROOT rtl gemm_ram_saed32.v]]
if {$SRAM_DB eq ""} { lappend rtl [file join $ROOT rtl sram_bbox.v] }
foreach f [lsort [glob [file join $RTL45 *.v] [file join $RTL45 *.sv]]] {
    if {[file tail $f] ne "gemm_chip.v"} { lappend rtl $f }
}
if {![analyze -format sverilog -define MAC_MODEL $rtl]} { puts "ERROR_STOP: analyze lỗi"; exit 2 }
if {![elaborate $TOP]} { puts "ERROR_STOP: elaborate lỗi"; exit 2 }
current_design $TOP
if {![link]} { puts "ERROR_STOP: link lỗi (thiếu .db SRAM?)"; exit 2 }
check_design > [file join $RUN rpt syn_check_design.rpt]

set srams [get_cells -hier -filter "ref_name =~ SRAMLP*"]
set n [sizeof_collection $srams]
set_dont_touch $srams
if {$SRAM_DB eq ""} { set_dont_touch [get_designs {SRAMLP2RW128x16 SRAMLP1RW64x32}] }
puts "macros: sram=$n"
if {$n != $N_SRAM} { puts "ERROR_STOP: cần $N_SRAM macro SRAMLP*, có $n"; exit 2 }

gen_sdc [file join $RUN out input.sdc]
source [file join $RUN out input.sdc]

# lever diện tích + leakage: đa ngưỡng (rvt/hvt/lvt trong target_library), clock gating, ultra
set_max_area 0
try_cmd {set_leakage_optimization true}
# như Genus bản 45nm: clock gating từ 4 flip-flop; netlist không có assign (chèn buffer), hằng số qua cell TIE
try_cmd {set_clock_gating_style -minimum_bitwidth 4 -positive_edge_logic integrated -control_point before}
try_cmd {set_fix_multiple_port_nets -all -buffer_constants}
try_cmd {set_app_var verilogout_no_tri true}
# không có license DC Ultra thì compile_ultra trả 0: lùi về compile thường, vẫn có clock gating
if {![compile_ultra -gate_clock -no_autoungroup]} {
    puts "WARNING: compile_ultra không chạy được (license DC-Ultra-Features?): dùng compile -map_effort high"
    compile -map_effort high -area_effort high -gate_clock
} else { try_cmd {compile_ultra -incremental -gate_clock} }

change_names -rules verilog -hierarchy
set R [file join $RUN rpt]
report_qor                      > $R/syn_qor.rpt
report_timing -max_paths 10     > $R/syn_timing.rpt
report_area -hierarchy          > $R/syn_area.rpt
report_power                    > $R/syn_power.rpt
try_cmd {report_clock_gating    > $R/syn_clock_gating.rpt}
try_cmd {report_threshold_voltage_group > $R/syn_vt.rpt}
set NET [file join $RUN out $TOP.v]
write -format verilog -hierarchy -output $NET
if {$SRAM_DB eq ""} {
    # bỏ module hộp đen khỏi netlist: ICC2 phải nối instance vào macro SRAM trong NDM
    set f [open $NET]; set t [read $f]; close $f
    # một tên mỗi lần: có nhóm (a|b) thì Tcl coi .*? là tham lam và xoá lố sang module khác
    set k 0
    foreach m {SRAMLP2RW128x16 SRAMLP1RW64x32} { incr k [regsub "module $m\\M.*?endmodule\n?" $t {} t] }
    set f [open $NET w]; puts -nonewline $f $t; close $f
    if {$k != 2} { puts "ERROR_STOP: không xoá được 2 module hộp đen SRAM khỏi netlist ($k)"; exit 2 }
}
write_sdc [file join $RUN out $TOP.sdc]
set wns [get_attribute [get_timing_paths -delay_type max -max_paths 1] slack]
puts "SYN WNS=$wns"
puts "DC DONE"
exit
