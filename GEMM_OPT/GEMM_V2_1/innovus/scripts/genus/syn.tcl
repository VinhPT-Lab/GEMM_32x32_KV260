# =============================================================================
# syn.tcl - Genus: RTL -> netlist cho ProcessingElementRow
# Chạy: EXP=base genus -no_gui -files scripts/genus/syn.tcl -log runs/base/log/genus
# Ra: runs/<EXP>/syn/netlist.v, netlist.sdc, rpt/syn_*.rpt
# =============================================================================
source [file join [file dirname [info script]] .. common.tcl]
banner "GENUS  EXP=$EXP  period=$CLK_PERIOD ns"

set_db max_cpus_per_server $CORES
set_db information_level 7

# ---- thư viện --------------------------------------------------------------
# tổng hợp ở corner chậm (SS) nếu có, như flow chuẩn; không có thì dùng TT
set libs [libs_of SS]
if {[llength $libs] == 0} { set libs [libs_of TT] }
if {[llength $libs] == 0} { puts "ERROR: LIB_SS và LIB_TT trong env.tcl đều trống"; exit 1 }
read_libs $libs
if {[llength [lef_list]] > 0} { try_cmd {read_physical -lef [lef_list]} }
foreach c $DONT_USE { try_cmd {set_db [get_db lib_cells */$c] .dont_use true} }

# ---- RTL V2.2 ------------------------------------------------------------
set_db init_hdl_search_path [file join $ROOT rtl]
set rtl [list [file join $ROOT rtl PE.v] [file join $ROOT rtl PE_row.v]]
# file define đặt trước để chắc chắn MAC_MODEL có hiệu lực ở mọi version
set dfile [file join $RUN syn defines.v]
set f [open $dfile w]
foreach d $HDL_DEFINES { lassign [split $d =] n v; puts $f "`define $n $v" }
close $f
read_hdl [concat [list $dfile] $rtl]
elaborate $DESIGN
check_design -unresolved

gen_sdc [file join $RUN syn input.sdc]
read_sdc [file join $RUN syn input.sdc]

# ---- kỹ thuật theo thí nghiệm -------------------------------------------------
if {$K(CG)} {
    set_db lp_insert_clock_gating true
    try_cmd {set_db lp_clock_gating_min_flops 4}
    if {$ICG_CELL ne ""} { try_cmd {set_db lp_clock_gating_cell [get_db lib_cells */$ICG_CELL]} }
}
if {$K(MBFF)} {
    try_cmd {set_db use_multibit_cells true}
    try_cmd {set_db multibit_allow_unused_bits false}
}
if {$K(MVT)} {
    # cho tool đổi Vt theo slack: path dư slack -> HVT (rò ít)
    try_cmd {set_db opt_leakage_to_dynamic_ratio 1.0}
    try_cmd {set_db leakage_power_effort high}
}
proc read_activity_genus {} {
    global ACT_SAIF ACT_VCD ACT_SCOPE
    if {[file exists $ACT_SAIF]} {
        if {[try_cmd {read_saif -instance $ACT_SCOPE $ACT_SAIF}]} { return 1 }
    }
    if {[file exists $ACT_VCD]} {
        set sc [string map {/ .} $ACT_SCOPE]
        if {[try_cmd {read_vcd -static -vcd_scope $sc $ACT_VCD}]} { return 1 }
    }
    skip "không đọc được file activity (chạy sim/run_sim.sh trước)"
    return 0
}
if {$K(ACT)} {
    read_activity_genus
    try_cmd {set_db design_power_effort high}
    try_cmd {set_db opt_leakage_to_dynamic_ratio 0.5}
}

# ---- tổng hợp ----------------------------------------------------------------
# netlist không có lệnh assign (Innovus đọc assign kém), hằng số qua cell tie
try_cmd {set_db remove_assigns true}
try_cmd {set_db use_tiehilo_for_const unique}
if {$AREA_LEVERS} { foreach e {generic map opt} { try_cmd [list set_db syn_${e}_effort high] } }
syn_generic
syn_map
syn_opt

# công suất báo bằng CÙNG file activity cho mọi thí nghiệm (đọc sau tối ưu nếu không phải "act")
if {!$K(ACT)} { read_activity_genus }

set R [file join $RUN rpt]
report_timing -max_paths 5      > $R/syn_timing.rpt
report_area                     > $R/syn_area.rpt
report_gates                    > $R/syn_gates.rpt
report_power                    > $R/syn_power.rpt
try_cmd {report_clock_gating    > $R/syn_clock_gating.rpt}
try_cmd {report_multibit_inferencing > $R/syn_multibit.rpt}
report_qor                      > $R/syn_qor.rpt

write_hdl > [file join $RUN syn netlist.v]
write_sdc > [file join $RUN syn netlist.sdc]

# metric nhanh của synthesis (tổng hợp chi tiết do tools/collect_metrics.py đọc report)
set all NA; set seq NA
try_cmd {set all [llength [get_db insts]]}
try_cmd {set seq [llength [get_db insts -if {.is_flop}]]}
metric_write syn [list n_insts $all n_seq $seq]
puts "GENUS DONE"
exit
