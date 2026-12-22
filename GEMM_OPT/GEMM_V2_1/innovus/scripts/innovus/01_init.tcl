# 01_init.tcl - nạp netlist, LEF và MMMC. Row cứng cho chip (K(MACRO)): chỉ tối ưu ss (setup) + ff (hold), tt bật ở 08
set_multi_cpu_usage -local_cpu $CORES

# ---- sinh file MMMC cho thí nghiệm này -----------------------------------
proc rc_opt {kind} {
    set q [set ::QRC_$kind]; set c [set ::CAPTABLE_$kind]
    if {$q ne ""} { return [list -qrc_tech $q] }
    if {$c ne ""} { return [list -cap_table $c] }
    return {}
}
gen_sdc [file join $RUN syn pnr.sdc]
set mf [file join $RUN syn mmmc.tcl]
set f [open $mf w]
set views {}; set views_setup {}; set views_hold {}
foreach {c rc temp} [list TT TYP $TEMP_TT SS MAX $TEMP_SS FF MIN $TEMP_FF] {
    set libs [libs_of $c]
    if {[llength $libs] == 0} { puts "WARNING_SKIP: corner $c không có lib, bỏ view này"; continue }
    set lc [string tolower $c]; set lr [string tolower $rc]
    puts $f "create_library_set -name ls_$lc -timing [list $libs]"
    puts $f "create_timing_condition -name tc_$lc -library_sets ls_$lc"
    puts $f "create_rc_corner -name rc_$lr -temperature $temp [rc_opt $rc]"
    puts $f "create_delay_corner -name dc_$lc -timing_condition tc_$lc -rc_corner rc_$lr"
    lappend views v_$lc
    if {$K(MACRO) && $c eq "TT"} continue
    if {$c ne "FF"} { lappend views_setup v_$lc }
    if {$c ne "SS"} { lappend views_hold  v_$lc }
}
puts $f "create_constraint_mode -name func -sdc_files [list [file join $RUN syn pnr.sdc]]"
foreach v $views {
    set lc [string range $v 2 end]
    puts $f "create_analysis_view -name $v -constraint_mode func -delay_corner dc_$lc"
}
puts $f "set_analysis_view -setup [list $views_setup] -hold [list $views_hold]"
close $f

# ---- nạp thiết kế ---------------------------------------------------------
set_db init_power_nets  $PWR_NET
set_db init_ground_nets $GND_NET
read_mmmc $mf
read_physical -lef [lef_list]
read_netlist [file join $RUN syn netlist.v] -top $DESIGN
init_design
# thử bật TT ngay: không được thì dừng sau vài phút, không phải sau cả lượt P&R (08_signoff cần TT)
if {$K(MACRO)} { set_views {v_ss v_tt} {v_ff v_tt}; set_views v_ss v_ff }

connect_global_net $PWR_NET -type pg_pin -pin_base_name $PWR_PIN -inst_base_name *
connect_global_net $GND_NET -type pg_pin -pin_base_name $GND_PIN -inst_base_name *
try_cmd {connect_global_net $PWR_NET -type tie_hi -inst_base_name *}
try_cmd {connect_global_net $GND_NET -type tie_lo -inst_base_name *}

# phân tích timing kiểu OCV có CPPR, giống signoff thật
try_cmd {set_db timing_analysis_type ocv}
try_cmd {set_db timing_analysis_cppr both}
try_cmd {set_db design_process_node 45}
foreach c $DONT_USE { try_cmd {set_db [get_db base_cells $c] .dont_use true} }
if {$ROUTE_TOP_LAYER ne ""}    { try_cmd {set_db design_top_routing_layer $ROUTE_TOP_LAYER} }
if {$ROUTE_BOTTOM_LAYER ne ""} { try_cmd {set_db design_bottom_routing_layer $ROUTE_BOTTOM_LAYER} }
if {[llength $TIE_CELLS] > 0} { try_cmd {set_db add_tieoffs_cells $TIE_CELLS} }

# Thí nghiệm "mvt": cho phép đổi Vt khi tối ưu
if {$K(MVT)} {
    try_cmd {set_db opt_leakage_to_dynamic_ratio 1.0}
    try_cmd {set_db opt_power_effort high}
}
# Thí nghiệm "act": tối ưu công suất theo activity
if {$K(ACT)} {
    load_activity
    try_cmd {set_db opt_power_effort high}
    try_cmd {set_db opt_leakage_to_dynamic_ratio 0.5}
}
