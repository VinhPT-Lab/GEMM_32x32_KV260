# icc2_pnr.tcl - ICC2: netlist DC -> floorplan -> nguồn -> place -> CTS -> route -> finish -> signoff.
# Chạy qua run_icc2.sh pnr. FROM=<bước> chạy lại từ bước đó (mở snapshot của bước trước), TO=<bước> dừng sau đó.
# Bước: init fp pwr place cts route finish signoff. Mỗi bước lưu block gemm_io_<bước> trong runs/gemm.nlib.
# Mức đầy đủ giống bản 45nm (pd45_chip/scripts/chip_pnr.tcl): 4 góc ss/ff × 125/-40 °C, OCV + CRPR, SI, NDR dây weight, CCD + tối ưu công suất,
# cổng chặn CTS, DRV + antenna trong vòng ECO, signoff riêng có SDF. Lệnh lệch version: WARNING_TRY rồi đi tiếp.
source [file join [file dirname [info script]] common.tcl]
set STEPS {init fp pwr place cts route finish signoff}
set FROM [env_or FROM init]; set TO [env_or TO signoff]
if {[lsearch $STEPS $FROM] < 0 || [lsearch $STEPS $TO] < 0} { puts "ERROR_STOP: FROM/TO phải là một trong: $STEPS"; exit 2 }
set LIB [file join $RUN gemm.nlib]
set R [file join $RUN rpt]
set_host_options -max_cores $CORES
proc first_ok {args} {
    foreach cmd $args { if {![catch {uplevel 1 $cmd} msg]} { return 1 }; puts "WARNING_TRY: $cmd\n    -> $msg" }
    puts "ERROR_STOP: không cách nào chạy được: [lindex $args 0]"; exit 2
}
proc snap {step} { global TOP; first_ok "save_block -as ${TOP}_$step -force" "save_block -as ${TOP}_$step"; puts "SNAPSHOT ${TOP}_$step" }
proc hard_macros {} { return [get_cells -hier -quiet -filter "is_hard_macro==true"] }
# tổng các số khớp regexp trong file báo cáo; -1 nếu không dòng nào khớp (version khác in khác)
proc num_in {file re} {
    if {![file exists $file]} { return -1 }
    set f [open $file]; set t [read $f]; close $f
    set m [regexp -all -inline -- $re $t]
    if {![llength $m]} { return -1 }
    set n 0; foreach {- k} $m { incr n $k }; return $n
}
proc lines_in {file re} {
    if {![file exists $file]} { return -1 }
    set f [open $file]; set t [read $f]; close $f
    return [llength [regexp -all -inline -line -- $re $t]]
}
# góc: tên -> {TLU+ nhiệt_độ biến_áp process vai_trò}. Bốn góc mặc định đều có trong saed32_sram_lp.ndm
# (đã đọc: ss/ff × 0,75/0,95/1,16 V × 125/-40 °C). ss -40 °C bắt hiệu ứng đảo nhiệt (32nm có thể chậm hơn khi lạnh),
# ff 125 °C bắt hold khi nóng. tt chỉ khi V_TT khác none (NDM SRAM của lab không có tt).
array set CORNER_DEF {
    ss125 {Cmax 125 V_SS 0.99 setup}
    ssm40 {Cmax -40 V_SS 0.99 setup}
    ffm40 {Cmin -40 V_FF 1.01 hold}
    ff125 {Cmin 125 V_FF 1.01 hold}
    tt    {Cnom 25  V_TT 1.0  report}
}
proc corners {} {
    set l [env_or CORNERS "ss125 ssm40 ffm40 ff125"]
    if {[env_or V_TT none] ne "none" && [lsearch $l tt] < 0} { lappend l tt }
    return $l
}
proc scenarios {} { set s {}; foreach c [corners] { lappend s func_$c }; return $s }
proc role_scs {role} { set s {}; foreach c [corners] { if {[lindex $::CORNER_DEF($c) 4] eq $role} { lappend s func_$c } }; return $s }
proc main_sc {} { return [lindex [role_scs setup] 0] }
proc wns_of {type sc} {
    if {[lsearch [scenarios] $sc] < 0} { return 0.0 }
    set p [get_timing_paths -delay_type $type -scenarios $sc -max_paths 1]
    if {[sizeof_collection $p] == 0} { return 0.0 }
    set s [get_attribute $p slack]; return [expr {$s eq "" || $s eq "INFINITY" ? 0.0 : $s}]
}
# setup xấu nhất trên các góc setup, hold xấu nhất trên các góc hold
proc worst {type} {
    set w 1e9; foreach sc [role_scs [expr {$type eq "max" ? "setup" : "hold"}]] { set s [wns_of $type $sc]; if {$s < $w} { set w $s } }
    return [expr {$w == 1e9 ? 0.0 : $w}]
}
# cổng chặn timing: setup ở mọi góc ss, hold ở mọi góc ff (tt chỉ báo cáo)
proc timing_ok {} { return [expr {[worst max] >= 0 && [worst min] >= 0}] }
proc timing_str {} {
    set s "setup=[worst max] hold=[worst min] |"
    foreach c [corners] {
        set r [lindex $::CORNER_DEF($c) 4]
        if {$r ne "hold"}  { append s " setup_$c=[wns_of max func_$c]" }
        if {$r ne "setup"} { append s " hold_$c=[wns_of min func_$c]" }
    }
    return $s
}
# DRV = vi phạm max_transition / max_capacitance / max_fanout trên mọi góc; -1 = không đọc được
proc drv_count {tag} {
    set f [file join $::R drv_$tag.rpt]
    if {[catch {redirect $f {report_constraints -all_violators -max_transition -max_capacitance -max_fanout -scenarios [scenarios]}}] &&
        [catch {redirect $f {report_constraints -all_violators}}]} { return -1 }
    return [lines_in $f {VIOLATED}]
}
# check_routes in cả DRC lẫn antenna; antenna -1 khi không có luật antenna (không chặn)
proc route_check {tag} {
    set f [file join $::R route_check_$tag.rpt]
    redirect $f {check_routes}
    return [list [num_in $f {Total number of DRCs\s*=\s*(\d+)}] [num_in $f {[Aa]ntenna[^=\n]*=\s*(\d+)}]]
}
proc ok0 {n} { return [expr {$n <= 0}] }   ;# 0 = sạch, -1 = không đo được (đã in WARNING trong log)

# ---------------------------------------------------------------- init
proc st_init {} {
    global LIB TOP RUN
    file delete -force $LIB
    set refs [concat $::env(NDM_STD) $::env(NDM_SRAM)]
    if {[env_or TECH_TF ""] ne ""} { create_lib $LIB -technology $::env(TECH_TF) -ref_libs $refs
    } else { create_lib $LIB -use_technology_lib [lindex $::env(NDM_STD) 0] -ref_libs $refs }
    read_verilog -top $TOP [file join $RUN out $TOP.v]
    current_block $TOP
    link_block
    # giống initialization_settings.tcl của lab yanfuti (SAED32): lớp lẻ ngang, lớp chẵn dọc
    set_user_units -type time -value 1ns
    try_cmd {set_attribute [get_site_defs unit] symmetry Y}
    try_cmd {set_attribute [get_site_defs unit] is_default true}
    set_attribute [get_layers {M1 M3 M5 M7 M9}] routing_direction horizontal
    set_attribute [get_layers {M2 M4 M6 M8 MRDL}] routing_direction vertical
    set n [sizeof_collection [hard_macros]]
    if {$n != $::N_SRAM} { puts "ERROR_STOP: cần $::N_SRAM macro SRAM, link được $n (NDM_SRAM đúng chưa?)"; exit 2 }

    create_net -power VDD; create_net -ground VSS
    connect_pg_net -automatic
    # VDDL của SRAM (LEF ghi USE SIGNAL ở cả 2 loại): nối thẳng VDD, chạy một nguồn
    set vddl [get_pins -hier -quiet */VDDL]
    if {[sizeof_collection $vddl]} { connect_pg_net -net VDD $vddl }
    read_parasitic_tech -tlup $::env(TLU_MAX) -layermap $::env(TLU_MAP) -name Cmax
    read_parasitic_tech -tlup $::env(TLU_MIN) -layermap $::env(TLU_MAP) -name Cmin
    # tt dùng TLU+ nominal nếu có, không thì Cmax
    set tlu_tt Cmax
    if {[env_or TLU_NOM ""] ne ""} { read_parasitic_tech -tlup $::env(TLU_NOM) -layermap $::env(TLU_MAP) -name Cnom; set tlu_tt Cnom }

    # MCMM theo danh sách góc (CORNERS): ss cho setup, ff cho hold, tt (nếu bật) để báo cáo
    foreach c [corners] { if {![info exists ::CORNER_DEF($c)]} { puts "ERROR_STOP: CORNERS có '$c' lạ, chỉ được: [array names ::CORNER_DEF]"; exit 2 } }
    if {![llength [role_scs setup]] || ![llength [role_scs hold]]} { puts "ERROR_STOP: CORNERS cần ít nhất 1 góc ss và 1 góc ff"; exit 2 }
    foreach c {remove_scenarios remove_modes remove_corners} { try_cmd [list $c -all] }
    create_mode func
    set dflt {V_SS 0.75 V_FF 0.95 V_TT 0.85}
    foreach c [corners] {
        lassign $::CORNER_DEF($c) tlu t vv p role
        if {$tlu eq "Cnom"} { set tlu $tlu_tt }
        create_corner $c
        create_scenario -name func_$c -mode func -corner $c
        current_corner $c
        set_parasitic_parameters -early_spec $tlu -late_spec $tlu
        set_temperature $t
        try_cmd [list set_process_number $p]
        set_voltage [env_or $vv [dict get $dflt $vv]] -object_list [get_supply_nets VDD]
        set_voltage 0.0 -object_list [get_supply_nets VSS]
    }
    gen_sdc [file join $RUN out icc2.sdc]   ;# SDC sạch tự sinh (có derate OCV 0,95/1,05 như bản 45nm)
    foreach sc [scenarios] { current_scenario $sc; source [file join $RUN out icc2.sdc] }
    # công suất (leakage + dynamic) tính ở tt nếu có, không thì ở góc ss nóng
    set psc [expr {[lsearch [scenarios] func_tt] >= 0 ? "func_tt" : [main_sc]}]
    foreach c [corners] {
        set role [lindex $::CORNER_DEF($c) 4]
        set pw [expr {"func_$c" eq $psc}]
        set_scenario_status func_$c -active true -setup [expr {$role ne "hold"}] -hold [expr {$role ne "setup"}] \
            -leakage_power $pw -dynamic_power $pw -max_transition true -max_capacitance true
    }
    current_scenario [main_sc]
    # CRPR: bỏ phần bi quan ở đoạn clock chung của launch/capture (bản 45nm: timing_analysis_cppr both)
    try_cmd {set_app_options -name time.remove_clock_reconvergence_pessimism -value true}
    set_ignored_layers -max_routing_layer [env_or MAX_LAYER M8]
    # TIE thay hằng số, không chạm cell lạ
    try_cmd {set_lib_cell_purpose -include optimization [get_lib_cells */TIE*]}
    report_ref_libs > [file join $::R init_ref_libs.rpt]
    try_cmd {redirect [file join $::R init_pvt.rpt] {report_pvt}}
    puts "INIT scenarios=[scenarios] power=$psc tt_rc=$tlu_tt"
}

# ---------------------------------------------------------------- floorplan
proc st_fp {} {
    initialize_floorplan -core_utilization [env_or CORE_UTIL 0.70] -side_ratio {1 1} -core_offset {12}
    set m [hard_macros]
    create_keepout_margin -type hard -outer {2 2 2 2} $m
    try_cmd {set_app_options -name plan.macro.grouping_by_hierarchy -value true}
    create_placement -floorplan -effort high
    set_attribute $m physical_status fixed
    place_pins -self
    set fixed [sizeof_collection [filter_collection $m "physical_status==fixed"]]
    report_utilization > [file join $::R fp_util.rpt]
    gate fp [expr {$fixed == $::N_SRAM}] "macro đặt + khoá: $fixed/$::N_SRAM"
}

# ---------------------------------------------------------------- nguồn
proc st_pwr {} {
    try_cmd {remove_pg_strategies -all}; try_cmd {remove_pg_patterns -all}
    create_pg_ring_pattern ring_pat -horizontal_layer M9 -vertical_layer M8 \
        -horizontal_width 3 -vertical_width 3 -horizontal_spacing 1 -vertical_spacing 1
    set_pg_strategy ring_st -core -pattern {{name: ring_pat}{nets: {VDD VSS}}{offset: {1 1}}}
    create_pg_mesh_pattern mesh_pat -layers {
        {{vertical_layer: M8}{width: 1.2}{spacing: interleaving}{pitch: 30}{offset: 10}}
        {{horizontal_layer: M9}{width: 1.2}{spacing: interleaving}{pitch: 30}{offset: 10}}}
    set_pg_strategy mesh_st -core -pattern {{name: mesh_pat}{nets: {VDD VSS}}} -extension {{stop: outermost_ring}}
    create_pg_macro_conn_pattern macro_pat -pin_conn_type scattered_pin -nets {VDD VSS}
    set_pg_strategy macro_st -macros [hard_macros] -pattern {{name: macro_pat}{nets: {VDD VSS}}}
    create_pg_std_cell_conn_pattern rail_pat -layers {M1}
    set_pg_strategy rail_st -core -pattern {{name: rail_pat}{nets: {VDD VSS}}}
    foreach s {ring_st mesh_st macro_st rail_st} { compile_pg -strategies $s }
    redirect [file join $::R pwr_connectivity.rpt] {check_pg_connectivity}
    redirect [file join $::R pwr_drc.rpt] {check_pg_drc}
    set fl [num_in [file join $::R pwr_connectivity.rpt] {[Ff]loating[^:\n]*:\s*(\d+)}]
    set dr [num_in [file join $::R pwr_drc.rpt] {[Tt]otal[^:\n]*:\s*(\d+)}]
    puts "PWR floating=$fl drc=$dr (-1 = không đọc được số, xem rpt/pwr_*.rpt)"
    gate pwr [expr {$fl <= 0 && $dr <= 0}] "nguồn: floating=$fl, DRC=$dr"
}

# mức tối ưu (OPT_POWER=0 tắt phần công suất nếu chạy quá lâu). Tên option lệch version: WARNING_TRY rồi đi tiếp
#   CCD: cho clock tới FF lệch có lợi để mượn thời gian giữa các tầng; power total: đổi cell sang HVT, thu nhỏ cell
#   khi còn dư slack (thư viện có rvt/hvt/lvt); area effort high: thu hồi diện tích sau khi đạt timing
proc opt_options {stage} {
    set o [list $stage.flow.enable_ccd true]
    if {[env_or OPT_POWER 1]} { lappend o opt.power.mode total opt.power.effort high $stage.flow.enable_power true }
    lappend o opt.area.effort high
    switch $stage {
        place_opt { lappend o place_opt.final_place.effort high }
        clock_opt { lappend o clock_opt.hold.effort high }
    }
    foreach {n v} $o { try_cmd [list set_app_options -name $n -value $v] }
}

# ---------------------------------------------------------------- place
# dây weight (vào cổng i_weight_matrix của PE): đi xa nhất trong lõi -> lớp trên M6..M8, rộng và giãn gấp đôi (A1 của bản 45nm)
proc weight_nets {} { return [get_nets -quiet -of_objects [get_pins -hier -quiet */i_weight_matrix*]] }
proc st_place {} {
    try_cmd {set_app_options -name place.coarse.continue_on_missing_scandef -value true}
    try_cmd {set_app_options -name opt.common.max_net_length -value 400}
    try_cmd {set_app_options -name place.coarse.congestion_driven_max_util -value 0.85}
    if {[env_or NDR_WEIGHT 1]} {
        set wn [weight_nets]
        puts "NDR: [sizeof_collection $wn] dây weight -> NDR_W2X, lớp ưu tiên M6..[env_or MAX_LAYER M8]"
        if {[sizeof_collection $wn] == 0} { puts "WARNING: không tìm thấy dây nối i_weight_matrix (bỏ NDR)" } else {
            if {[try_cmd {create_routing_rule NDR_W2X -multiplier_width 2 -multiplier_spacing 2}]} {
                try_cmd {set_routing_rule $wn -rule NDR_W2X}
            }
            # hai lệnh riêng: NDR lỗi thì vẫn giữ được lớp ưu tiên; lớp dưới để mềm (vẫn chạm được chân M1)
            try_cmd {set_routing_rule $wn -min_routing_layer M6 -min_layer_mode soft -max_routing_layer [env_or MAX_LAYER M8]}
        }
    }
    opt_options place_opt
    place_opt
    redirect [file join $::R place_legality.rpt] {check_legality -verbose}
    report_qor > [file join $::R place_qor.rpt]
    set il [num_in [file join $::R place_legality.rpt] {[Ii]llegal[^:\n]*:\s*(\d+)}]
    set s [worst max]
    set lim [env_or PLACE_WNS_MIN -0.5]
    gate place [expr {$il <= 0 && $s > $lim}] "cell sai chỗ: $il, [timing_str] (setup ss > $lim ns mới đi tiếp, CTS/route sửa phần còn lại)"
}

# ---------------------------------------------------------------- CTS
proc st_cts {} {
    try_cmd {set_lib_cell_purpose -include cts [get_lib_cells {*/NBUFFX8_RVT */NBUFFX16_RVT */NBUFFX32_RVT */INVX8_RVT */INVX16_RVT}]}
    try_cmd {set_app_options -name cts.common.max_fanout -value 24}
    try_cmd {set_app_options -name cts.compile.enable_global_route -value true}
    # skew mục tiêu 0,15 ns như bản 45nm (cts_target_skew)
    try_cmd {set_clock_tree_options -clocks [get_clocks clk] -target_skew 0.15}
    opt_options clock_opt
    clock_opt -from build_clock -to route_clock
    # đã có cây clock thật: biên hold 0,10 ns như bản 45nm (trước CTS là 0,25 ns để dự phòng lệch clock)
    foreach sc [scenarios] { current_scenario $sc; try_cmd {set_clock_uncertainty -hold 0.10 [get_clocks clk]} }
    current_scenario [main_sc]
    clock_opt -from final_opto
    report_clock_qor > [file join $::R cts_clock_qor.rpt]
    report_qor > [file join $::R cts_qor.rpt]
    set s [worst max]
    gate cts [expr {$s > [env_or CTS_WNS_MIN -0.3]}] "[timing_str] (setup ss > [env_or CTS_WNS_MIN -0.3] ns mới route)"
}

# ---------------------------------------------------------------- route + ECO
proc st_route {} {
    foreach s {global track detail} { set_app_options -name route.$s.timing_driven -value true }
    # SI: route né nhiễu xuyên âm, timing tính cả nhiễu (bản 45nm: si_driven + delaycal_enable_si)
    try_cmd {set_app_options -name time.si_enable_analysis -value true}
    try_cmd {set_app_options -name route.global.crosstalk_driven -value true}
    try_cmd {set_app_options -name route.track.crosstalk_driven -value true}
    try_cmd {set_app_options -name route.common.post_detail_route_redundant_via_insertion -value medium}
    # antenna: có file luật (ANT_RULES) thì nạp, cho router tự sửa và chèn diode
    if {[env_or ANT_RULES ""] ne ""} {
        try_cmd {source $::env(ANT_RULES)}
        try_cmd {set_app_options -name route.detail.antenna -value true}
        try_cmd {set_app_options -name route.detail.insert_diodes_during_routing -value true}
        if {[env_or ANT_CELL ""] ne ""} { try_cmd {set_app_options -name route.detail.diode_libcell_names -value [get_object_name [get_lib_cells */$::env(ANT_CELL)]]} }
    } else { puts "WARNING: ANT_RULES trống: không kiểm antenna (đặt file luật antenna SAED32 trong config.sh)" }
    opt_options route_opt
    route_auto -max_detail_route_iterations 40
    route_opt
    # ECO: lặp tới khi sạch timing + DRC + antenna + DRV (tối đa ECO_ROUNDS vòng), không đổi floorplan
    set n [env_or ECO_ROUNDS 3]
    for {set i 1} {$i <= $n} {incr i} {
        lassign [route_check eco$i] d a; set v [drv_count eco$i]
        puts "ROUTE vòng $i: [timing_str] drc=$d antenna=$a drv=$v"
        if {[timing_ok] && [ok0 $d] && [ok0 $a] && [ok0 $v]} break
        route_opt
        if {![ok0 $d] || ![ok0 $a]} { try_cmd {route_detail -incremental true -max_number_iterations 20} }
    }
    lassign [route_check route] d a; set v [drv_count route]
    report_qor > [file join $::R route_qor.rpt]
    gate route [expr {[timing_ok] && [ok0 $d] && [ok0 $a] && [ok0 $v]}] "[timing_str] DRC=$d antenna=$a DRV=$v"
}

# ---------------------------------------------------------------- finish: decap + filler
proc by_size {cells} {   ;# lớn trước nhỏ sau (SHFILL128 ... SHFILL1)
    set l {}; foreach_in_collection c $cells { set n [get_attribute $c name]; regexp {(\d+)} $n -> k; lappend l [list $k [get_object_name $c]] }
    set o {}; foreach p [lsort -integer -decreasing -index 0 $l] { lappend o [lindex $p 1] }; return $o
}
proc fill_all {} {
    set dcap [get_lib_cells -quiet */DCAP*]
    if {[sizeof_collection $dcap]} { try_cmd {create_stdcell_fillers -lib_cells [by_size $dcap]} } else { puts "WARNING: không có DCAP" }
    create_stdcell_fillers -lib_cells [by_size [get_lib_cells */SHFILL*]]
    connect_pg_net -automatic
    try_cmd {remove_stdcell_fillers_with_violation}
}
proc unfill_all {} { try_cmd {remove_cells [get_cells -hier -quiet -filter "ref_name=~SHFILL* || ref_name=~DCAP*"]} }
proc st_finish {} {
    # giãn + nới dây như bước 08 của bản 45nm (route_design -wire_opt): bớt lỗi chế tạo; timing/DRC đo lại ngay dưới
    try_cmd {spread_wires}
    try_cmd {widen_wires}
    fill_all
    lassign [route_check finish] d a
    if {![timing_ok] || ![ok0 $d]} {
        # như bản 45nm: gỡ filler, sửa thêm một lượt, lấp lại
        unfill_all
        route_opt
        try_cmd {route_detail -incremental true -max_number_iterations 20}
        fill_all
        lassign [route_check finish2] d a
    }
    gate finish [expr {[timing_ok] && [ok0 $d] && [ok0 $a]}] "[timing_str] DRC=$d antenna=$a sau khi giãn dây + lấp decap + filler"
}

# ---------------------------------------------------------------- signoff: đo lại hết, xuất file
proc st_signoff {} {
    global TOP RUN
    try_cmd {set_app_options -name time.si_enable_analysis -value true}
    try_cmd {update_timing -full}
    lassign [route_check signoff] d a; set v [drv_count signoff]
    redirect [file join $::R signoff_lvs.rpt] {check_lvs -max_errors 2000}
    # chỉ đếm dòng lỗi (short/open/floating); dòng "Total number of input nets" là số đếm, không phải lỗi
    set lvs [num_in [file join $::R signoff_lvs.rpt] {Total number of [^:\n]*(?:short|open|floating)[^:\n]*:\s*(\d+)}]
    redirect [file join $::R signoff_pg.rpt] {check_pg_connectivity}
    set fl [num_in [file join $::R signoff_pg.rpt] {[Ff]loating[^:\n]*:\s*(\d+)}]
    foreach sc [scenarios] {
        report_timing -scenarios $sc -delay_type max -max_paths 20 > [file join $::R signoff_setup_$sc.rpt]
        report_timing -scenarios $sc -delay_type min -max_paths 20 > [file join $::R signoff_hold_$sc.rpt]
    }
    report_qor > [file join $::R signoff_qor.rpt]
    set psc [expr {[lsearch [scenarios] func_tt] >= 0 ? "func_tt" : [main_sc]}]
    report_power -scenarios $psc > [file join $::R signoff_power_vectorless.rpt]
    report_utilization > [file join $::R signoff_util.rpt]
    try_cmd {report_clock_qor > [file join $::R signoff_clock_qor.rpt]}
    report_design -library -netlist -floorplan -routing > [file join $::R signoff_design.rpt]
    set O [file join $RUN out]
    write_verilog -exclude {physical_only_cells} [file join $O ${TOP}_pnr.v]
    try_cmd {write_verilog -include {pg_netlist} -exclude {physical_only_cells} [file join $O ${TOP}_pnr_pg.v]}
    try_cmd {write_def [file join $O $TOP.def]}
    try_cmd {write_parasitics -output [file join $O $TOP]}
    # SDF mọi góc: mô phỏng sau PnR chạy được cả max (ss) lẫn min (ff)
    foreach sc [scenarios] { try_cmd [list write_sdf -scenario $sc [file join $O ${TOP}_[string range $sc 5 end].sdf]] }
    write_sdc -output [file join $O ${TOP}_pnr.sdc]
    set gds {}
    # mỗi biến có thể là nhiều file cách nhau dấu cách (EDK: 1 GDS mỗi macro SRAM)
    foreach k {GDS_STD GDS_SRAM} { set gds [concat $gds [env_or $k ""]] }
    if {[llength $gds] && [env_or GDS_MAP ""] ne ""} {
        try_cmd {write_gds -design $TOP -hierarchy all -long_names -layer_map $::env(GDS_MAP) -merge_files $gds [file join $O $TOP.gds]}
    } else { puts "WARNING: GDS_STD/GDS_SRAM/GDS_MAP trống: không xuất GDS" }

    lassign [get_attribute [current_block] boundary_bbox] lo hi
    set die [expr {([lindex $hi 0]-[lindex $lo 0]) * ([lindex $hi 1]-[lindex $lo 1]) / 1e6}]
    set ndc 0; catch {set ndc [sizeof_collection [get_cells -hier -quiet -filter "ref_name=~DCAP*"]]}
    set f [open [file join $RUN summary.txt] w]
    puts $f "die_mm2=[format %.4f $die] clk_ns=$::PERIOD sram=$::N_SRAM"
    puts $f "[timing_str]"
    puts $f "drc=$d antenna=$a drv=$v lvs=$lvs pg_floating=$fl decap_cells=$ndc   (-1 = không đọc được số, xem rpt/signoff_*.rpt)"
    puts $f "cells=[sizeof_collection [get_cells -hier -filter is_hard_macro==false]] (xem rpt/signoff_*.rpt)"
    close $f
    puts "SUMMARY [string map {\n { | }} [exec cat [file join $RUN summary.txt]]]"
    gate signoff [expr {[timing_ok] && [ok0 $d] && [ok0 $a] && [ok0 $v] && [ok0 $lvs] && [ok0 $fl]}] \
        "[timing_str] DRC=$d antenna=$a DRV=$v LVS=$lvs PG_floating=$fl die=[format %.3f $die] mm2"
}

# ---------------------------------------------------------------- chạy
set i0 [lsearch $STEPS $FROM]; set i1 [lsearch $STEPS $TO]
# chạy lại từ FROM: cổng chặn và tóm tắt cũ từ FROM trở đi hết hiệu lực
foreach st [lrange $STEPS $i0 end] { file delete -force [file join $RUN gate $st.txt] }
file delete -force [file join $RUN summary.txt]
if {$i0 > 0} {
    set prev ${TOP}_[lindex $STEPS [expr {$i0-1}]]
    open_lib $LIB
    open_block $prev
    link_block
    puts "mở $prev"
}
foreach st [lrange $STEPS $i0 $i1] {
    banner "ICC2 $st"
    # lỗi Tcl giữa bước: in rõ rồi thoát mã 2, không rơi về dấu nhắc icc2_shell
    if {[catch {st_$st} e]} { puts "ERROR_STOP: bước $st: $e"; exit 2 }
    snap $st
}
puts "ICC2 DONE"
exit
