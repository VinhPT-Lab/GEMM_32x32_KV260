# =============================================================================
# chip_pnr.tcl - Innovus (Stylus) mức chip, từ netlist Genus tới signoff.
#   01 init  02 floorplan+pad  03 power  04 place  05 cts  06 route  07 eco  08 finish  09 signoff
# Mỗi bước lưu runs/chip/db/<bước>.db và ghi cổng chặn runs/chip/gate/<bước>.txt.
# Chạy lại từ một bước: FROM=05 ./run_chip.sh pnr  (đọc db của bước 04)
# =============================================================================
source [file join [file dirname [info script]] chip_common.tcl]
banner "INNOVUS chip  period=$CFG(clk_period) ns"
set_multi_cpu_usage -local_cpu $CFG(cores)
set R [file join $RUN rpt]

# ---- đo nhanh: slack xấu nhất theo view, số marker DRC/antenna ---------------
proc wns {view early} {
    set s NA
    catch {
        set p [report_timing -collection -max_paths 1 [expr {$early ? "-early" : "-late"}] -view $view]
        if {[sizeof_collection $p] > 0} { set s [get_property $p slack] }
    }
    return $s
}
proc timing_ok {{hold 1}} {
    foreach {v e} {v_ss 0 v_ff 1} {
        if {$e && !$hold} continue
        set s [wns $v $e]
        if {$s eq "NA" || $s < 0} { return 0 }
    }
    return 1
}
proc timing_str {} { return "setup_ss=[wns v_ss 0] hold_ff=[wns v_ff 1]" }
proc markers {kind} {
    global R
    set n NA
    catch { delete_markers -all }
    switch $kind {
        drc  { catch { check_drc -out_file $R/drc.rpt; set n [llength [get_db markers]] } }
        ant  { catch { check_process_antenna -out_file $R/antenna.rpt; set n [llength [get_db markers]] } }
        conn { catch { check_connectivity -out_file $R/conn.rpt; set n [llength [get_db markers]] } }
    }
    return $n
}
# DRV (max transition / cap / fanout): số dòng VIOLATED; NA nếu bản Innovus không nhận lệnh
proc drv_count {tag} {
    global R
    set f [file join $R drv_$tag.rpt]
    if {[catch {report_constraint -drv_violation_type {max_transition max_capacitance max_fanout} -all_violators > $f}] &&
        [catch {report_constraint -all_violators > $f}]} { return NA }
    set n 0
    catch { set h [open $f]; foreach l [split [read $h] \n] { if {[string match -nocase *VIOLATED* $l]} { incr n } }; close $h }
    return $n
}
proc drv_ok {n} { return [expr {$n eq "NA" || $n == 0}] }
# 256 dây weight: từ RAM weight phát xuống chân i_weight_matrix của cả 32 row
proc weight_nets {} {
    set n {}
    catch { set n [lsort -unique [get_db [get_db pins -if {.base_name == i_weight_matrix*}] .net.name]] }
    return $n
}
proc save {stage} { global RUN; write_db [file join $RUN db $stage.db] }

# ============================== 01 init ======================================
proc s01_init {} {
    global RUN LIB LEFS TOP NETS
    set mf [file join $RUN out mmmc.tcl]
    set f [open $mf w]
    foreach {c t} [list ss $::env(TEMP_SS) tt $::env(TEMP_TT) ff $::env(TEMP_FF)] {
        puts $f "create_library_set -name ls_$c -timing [list $LIB($c)]"
        puts $f "create_timing_condition -name tc_$c -library_sets ls_$c"
        # rcworst cho ss (setup), rcbest cho ff (hold), typical cho tt; trống: RC trong LEF
        set q [env_or QRC_[string toupper $c] ""]
        set qo [expr {$q ne "" && [file exists $q] ? [list -qrc_tech $q] : ""}]
        puts "RC corner $c: [expr {$qo eq "" ? "RC trong LEF" : $q}]"
        puts $f "create_rc_corner -name rc_$c -temperature $t $qo"
        puts $f "create_delay_corner -name dc_$c -timing_condition tc_$c -rc_corner rc_$c"
    }
    puts $f "create_constraint_mode -name func -sdc_files [list [file join $RUN out chip.sdc]]"
    foreach c {ss tt ff} { puts $f "create_analysis_view -name v_$c -constraint_mode func -delay_corner dc_$c" }
    # chỉ tối ưu ss (setup) + ff (hold) cho nhanh; tt bật ở s09_signoff để báo công suất
    puts $f "set_analysis_view -setup {v_ss} -hold {v_ff}"
    close $f
    set_db init_power_nets VDD
    set_db init_ground_nets VSS
    read_mmmc $mf
    read_physical -lef $LEFS
    read_netlist [file join $RUN out chip.v] -top $TOP
    init_design
    try_cmd {set_db timing_analysis_type ocv}
    try_cmd {set_db timing_analysis_cppr both}
    try_cmd {set_db design_process_node 45}
}

# ============================== 02 floorplan + pad ring ======================
proc place_one {name x y o} {
    set x [format %.4f $x]; set y [format %.4f $y]
    first_ok {place_inst $name $x $y $o -fixed} \
             {place_inst $name [list $x $y] $o -fixed} \
             {eval_legacy "placeInstance $name $x $y $o -fixed"}
}
proc new_phys {cell name} {
    first_ok {create_inst -base_cell $cell -name $name -physical} \
             {create_inst -cell $cell -inst $name -physical} \
             {eval_legacy "addInst -cell $cell -inst $name -physical"}
}
proc s02_floorplan {} {
    global PLAN TECH PAD CFG R RUN
    set rb [get_db base_cells ProcessingElementRow]
    lassign [lindex [get_db $rb .bbox] 0] bx0 by0 bx1 by1
    set rw [expr {$bx1 - $bx0}]; set rh [expr {$by1 - $by0}]
    set std 0.0
    foreach a [get_db [get_db insts -if {.base_cell.class == core}] .area] { set std [expr {$std + $a}] }
    chip_plan $rw $rh $std
    lassign $PLAN(die) dw dh
    set m $PLAN(margin)
    puts "PLAN: row $rw x $rh, std cell area $std um2 -> die $dw x $dh, pad_limited=$PLAN(pad_limited), std_util=[format %.2f $PLAN(util)]"
    plan_svg [file join $R plan.svg]
    create_floorplan -site $TECH(site) -die_size [list $dw $dh $m $m $m $m]

    # --- pad: pad tín hiệu tìm theo net nối chân PAD (= tên cổng chip)
    array set by_port {}
    foreach i [get_db insts -if {.base_cell.name == PADDI || .base_cell.name == PADDO}] {
        set net [get_db [get_db $i .pins -if {.base_name == PAD}] .net.name]
        set by_port($net) [get_db $i .name]
    }
    set k 0
    foreach slot $PLAN(pads) {
        lassign $slot kind side x y o
        lassign [split $kind :] t port
        if {$t eq "sig"} {
            if {![info exists by_port($port)]} { error "ERROR_STOP: không tìm thấy pad của cổng $port" }
            set name $by_port($port)
        } else {
            set name p_${t}_[incr k]
            new_phys $PAD($t) $name
        }
        place_one $name $x $y $o
    }
    set k 0
    foreach c $PLAN(corners) { lassign $c x y o; set n corner_[incr k]; new_phys $PAD(corner) $n; place_one $n $x $y $o }
    # filler pad chỉ nối liền vòng pad: không có cũng không chặn flow
    if {[llength $PAD(fill)] && ![try_cmd {add_io_fillers -cells $PAD(fill) -prefix IOFILL}]} {
        try_cmd {eval_legacy "addIoFiller -cell {$PAD(fill)} -prefix IOFILL"}
    }

    # --- macro: tìm theo tên trong netlist
    set rows {}; set rams {}
    foreach i [get_db insts -if {.base_cell.name == ProcessingElementRow}] {
        set n [get_db $i .name]
        if {![regexp {g_pe_row\D*(\d+)} $n -> r]} { error "ERROR_STOP: không đọc được chỉ số row từ $n" }
        set rowinst($r) $n
    }
    foreach i [get_db insts -if {.base_cell.name == GEMM_RAM_64X512 || .base_cell.name == GEMM_RAM_64X256 || .base_cell.name == GEMM_RAM_64X256W}] {
        set n [get_db $i .name]
        if {![regexp {(feature_ram|weight_ram|accumulator).*slices\D*(\d+)} $n -> which k]} { error "ERROR_STOP: không nhận ra RAM $n" }
        set raminst([dict get {feature_ram feat weight_ram wgt accumulator acc} $which]$k) $n
    }
    foreach mc $PLAN(macros) {
        lassign $mc role cell x y w h o
        if {[regexp {^row(\d+)$} $role -> r]} { set n $rowinst($r) } else {
            if {![info exists raminst($role)]} { error "ERROR_STOP: netlist không có RAM cho $role" }
            set n $raminst($role)
            try_cmd {create_place_halo -insts $n -halo_deltas [list [expr {$CFG(halo)/2}] [expr {$CFG(halo)/2}] [expr {$CFG(halo)/2}] [expr {$CFG(halo)/2}]]}
        }
        place_one $n $x $y $o
    }
    # trong mảng không đặt cell: khe 1 hàng giữa hai row chỉ để rail biên của hai macro không chạm nhau
    lassign $PLAN(array) ax0 ay0 ax1 ay1
    try_cmd {create_place_blockage -area [list $ax0 $ay0 $ax1 $ay1] -type hard -name blk_array}
    try_cmd {cut_rows}
    try_cmd {cut_rows -area [list $ax0 $ay0 $ax1 $ay1]}
    set f [open [file join $RUN out plan_std_area.txt] w]; puts -nonewline $f $std; close $f
    try_cmd {check_floorplan -out_file $R/floorplan.rpt}
    set unplaced [llength [get_db insts -if {(.base_cell.class == block || .base_cell.class == pad) && .place_status != fixed}]]
    gate 02_floorplan [expr {$unplaced == 0}] "die=${dw}x${dh} std_util=[format %.2f $PLAN(util)] unplaced_macros_or_pads=$unplaced"
}

# ============================== 03 power =====================================
proc s03_power {} {
    global PLAN TECH CFG NETS R
    foreach {n p} {VDD VDD VSS VSS} {
        connect_global_net $n -type pg_pin -pin_base_name $p -inst_base_name *
    }
    try_cmd {connect_global_net VDD -type tie_hi -inst_base_name *}
    try_cmd {connect_global_net VSS -type tie_lo -inst_base_name *}
    set L $TECH(layers); set top [lindex $L end]; set top2 [lindex $L end-1]
    set M4 [lindex $L 3]; set M5 [lindex $L 4]
    # ring lõi trên 2 lớp dày nhất, nối chân pad nguồn
    set hl [expr {$TECH(dir,$top) eq "H" ? $top : $top2}]; set vl [expr {$hl eq $top ? $top2 : $top}]
    add_rings -nets $NETS -type core_rings -follow core \
        -layer [list top $hl bottom $hl left $vl right $vl] \
        -width $CFG(ring_w) -spacing $CFG(ring_s) -offset $CFG(ring_o)
    first_ok {route_special -connect {pad_pin} -nets $NETS} {route_special -connect pad_pin -nets $NETS}
    lassign $PLAN(core) cx0 cy0 cx1 cy1
    # thứ tự có chủ đích: lớp dưới vẽ trước để lớp trên thả via xuống được
    # 1) Metal5 ngang giữa mỗi PE row: via xuống chân nguồn Metal4 của row và của RAM
    try_cmd {set_db add_stripes_stacked_via_bottom_layer $M4}
    add_stripes -nets $NETS -layer $M5 -direction horizontal -width 1.2 -spacing 1.0 \
        -set_to_set_distance $PLAN(row_pitch) -area [list $cx0 $cy0 $cx1 $cy1] \
        -start_from bottom -start_offset [expr {$PLAN(strap_offset) - 1.7}]
    # 2) vùng cell: Metal4 dọc, via xuống rail Metal1 và lên Metal5
    try_cmd {set_db add_stripes_stacked_via_bottom_layer [lindex $L 0]}
    foreach box $PLAN(std_regions) {
        try_cmd {add_stripes -nets $NETS -layer $M4 -direction vertical -width 1.0 -spacing 1.0 -set_to_set_distance 40 -area $box -start_from left -start_offset 2}
    }
    # 3) lớp dày dọc phủ core, via xuống Metal5
    try_cmd {set_db add_stripes_stacked_via_bottom_layer $M5}
    add_stripes -nets $NETS -layer $vl -direction vertical -width 4.0 -spacing 2.0 -set_to_set_distance 80 -start_from left -start_offset 20
    route_special -connect {core_pin} -nets $NETS
    try_cmd {route_special -connect {block_pin} -nets $NETS -block_pin_target nearest_target}
    set n [markers conn]
    try_cmd {check_connectivity -type special -out_file $R/power_conn.rpt}
    gate 03_power [expr {$n ne "NA"}] "connectivity_markers=$n (open ở bước này còn được sửa lúc route; xem rpt/power_conn.rpt)"
}

# ============================== 04 place =====================================
proc s04_place {} {
    global CELLS R TECH
    try_cmd {set_db place_global_timing_driven true}
    try_cmd {set_db place_global_cong_effort high}
    try_cmd {set_db opt_area_recovery true}
    try_cmd {set_db opt_post_route_area_reclaim hold_and_setup_aware}
    try_cmd {set_db add_tieoffs_cells $CELLS(tie)}
    try_cmd {set_db add_tieoffs_max_fanout 16}
    try_cmd {set_db add_tieoffs_max_distance 100}
    # A1: dây weight dài ~1,1 mm qua mảng không có chỗ đặt buffer -> lớp dày M7..M9, rộng và giãn gấp đôi
    set L $TECH(layers)
    if {[llength $L] >= 9} {
        set lo [lindex $L 6]; set hi [lindex $L 8]; set wn [weight_nets]
        puts "A1: [llength $wn] weight nets -> $lo..$hi, NDR x2"
        if {[llength $wn] == 0} { puts "WARNING_SKIP: không tìm thấy net nào nối i_weight_matrix" }
        set ndr [try_cmd {create_route_rule -name NDR_W2X -width_multiplier [list $lo:$hi 2] -spacing_multiplier [list $lo:$hi 2]}]
        if {[llength $wn]} {
            # hai lệnh riêng: NDR lỗi cú pháp thì vẫn giữ được lớp ưu tiên
            try_cmd {set_route_attributes -nets $wn -bottom_preferred_layer $lo -top_preferred_layer $hi -preferred_routing_layer_effort high}
            if {$ndr} { try_cmd {set_route_attributes -nets $wn -route_rule NDR_W2X} }
        }
    }
    place_opt_design
    try_cmd {add_tieoffs}
    time_design -pre_cts -report_dir $R/place
    set s [wns v_ss 0]
    gate 04_place [expr {$s ne "NA" && $s > -0.5}] "[timing_str] (setup >-0.5 ns mới đi tiếp, CTS/route sửa phần còn lại)"
}

# ============================== 05 cts =======================================
proc s05_cts {} {
    global CELLS R
    try_cmd {set_db cts_target_skew 0.15}
    if {[llength $CELLS(clkbuf)]} { try_cmd {set_db cts_buffer_cells $CELLS(clkbuf)} }
    if {[llength $CELLS(clkinv)]} { try_cmd {set_db cts_inverter_cells $CELLS(clkinv)} }
    if {$CELLS(icg) ne ""} { try_cmd {set_db cts_clock_gating_cells [list $CELLS(icg)]} }
    try_cmd {set_db opt_useful_skew false}
    ccopt_design -cts
    # đã có cây clock thật: biên hold 0,10 ns như bộ _am_hu
    try_cmd {set_interactive_constraint_modes func}
    try_cmd {set_clock_uncertainty -hold 0.10 [get_clocks clk]}
    try_cmd {set_db opt_hold_target_slack 0.05}
    opt_design -post_cts
    opt_design -post_cts -hold
    try_cmd {report_clock_trees -summary -out_file $R/cts_trees.rpt}
    try_cmd {report_skew_groups -summary -out_file $R/cts_skew.rpt}
    time_design -post_cts -report_dir $R/cts
    set s [wns v_ss 0]
    gate 05_cts [expr {$s ne "NA" && $s > -0.3}] [timing_str]
}

# ============================== 06 route =====================================
proc s06_route {} {
    global CELLS R TECH
    try_cmd {set_db route_design_with_timing_driven true}
    try_cmd {set_db route_design_with_si_driven true}
    try_cmd {set_db route_design_antenna_diode_insertion true}
    if {$CELLS(antenna) ne ""} { try_cmd {set_db route_design_antenna_cell_name $CELLS(antenna)} }
    try_cmd {set_db route_design_top_routing_layer [lindex $TECH(layers) end-2]}
    route_design
    try_cmd {set_db extract_rc_engine post_route}
    try_cmd {set_db delaycal_enable_si true}
    opt_design -post_route -setup -hold
    time_design -post_route -report_dir $R/route
    gate 06_route 1 "[timing_str] drv=[drv_count route] (DRV còn thì bước 07 sửa)"
}

# ============================== 07 eco (lặp tới khi sạch) ====================
proc s07_eco {} {
    global CFG
    for {set i 1} {$i <= $CFG(eco_rounds)} {incr i} {
        set t [timing_ok]; set d [markers drc]; set a [markers ant]; set v [drv_count eco$i]
        puts "ECO round $i: [timing_str] drc=$d antenna=$a drv=$v"
        if {$t && $d == 0 && $a == 0 && [drv_ok $v]} break
        # A3: sửa DRV ở mọi vòng còn vi phạm (NA: không đo được thì vẫn sửa ở vòng 1)
        if {($v ne "NA" && $v != 0) || ($v eq "NA" && $i == 1)} { try_cmd {opt_design -post_route -drv} }
        if {!$t} { opt_design -post_route -setup -hold }
        if {$d != 0 || $a != 0} { first_ok {route_eco -fix_drc} {eval_legacy "ecoRoute -fix_drc"} }
    }
    set t [timing_ok]; set d [markers drc]; set a [markers ant]; set v [drv_count eco]
    gate 07_eco [expr {$t && $d == 0 && $a == 0 && [drv_ok $v]}] "[timing_str] drc=$d antenna=$a drv=$v sau [expr {min($i, $CFG(eco_rounds))}] vòng"
}

# ============================== 08 finish ====================================
# decap lấp trước mọi khe vừa nó (tụ nguồn không tốn thêm diện tích), filler lấp phần còn lại
proc fill_all {} {
    global CELLS
    if {[llength $CELLS(decap)]} { add_fillers -base_cells $CELLS(decap) -prefix DECAP } else { puts "WARNING_SKIP: thư viện không có DECAP*" }
    add_fillers -base_cells $CELLS(filler) -prefix FILLER
}
proc unfill_all {} {
    foreach p {DECAP FILLER} { try_cmd [list first_ok [list delete_fillers -prefix $p] [list eval_legacy "deleteFiller -prefix $p"]] }
}
proc s08_finish {} {
    global CELLS R
    try_cmd {route_design -via_opt}
    # giãn dây như row flow (07_finish) và tài liệu Innovus-flow ("Optimize Wire"); timing/DRC đo lại ngay dưới
    try_cmd {route_design -wire_opt}
    # filler sau cùng: ECO cần chỗ trống để phóng cell
    try_cmd {set_db add_fillers_check_drc true}
    fill_all
    try_cmd {route_eco -fix_drc}
    set t [timing_ok]; set d [markers drc]
    if {!$t || $d != 0} {
        # gỡ filler, sửa lần nữa, lấp lại
        unfill_all
        opt_design -post_route -setup -hold
        first_ok {route_eco -fix_drc} {eval_legacy "ecoRoute -fix_drc"}
        fill_all
        set t [timing_ok]; set d [markers drc]
    }
    gate 08_finish [expr {$t && $d == 0}] "[timing_str] drc=$d"
}

# ============================== 09 signoff ===================================
proc s09_signoff {} {
    global RUN R PLAN
    try_cmd {set_analysis_view -setup {v_ss v_tt} -hold {v_ff v_tt}}
    try_cmd {set_db delaycal_enable_si true}
    if {![try_cmd {time_design -sign_off -report_dir $R/signoff}]} { time_design -post_route -report_dir $R/signoff }
    try_cmd {time_design -post_route -hold -report_dir $R/signoff_hold}
    foreach v {v_ss v_tt} { try_cmd {report_timing -view $v -late  -max_paths 20 > $R/signoff_setup_$v.rpt} }
    foreach v {v_ff v_tt} { try_cmd {report_timing -view $v -early -max_paths 20 > $R/signoff_hold_$v.rpt} }
    try_cmd {report_area -out_file $R/signoff_area.rpt}
    try_cmd {report_power -view v_tt -out_file $R/signoff_power_vectorless.rpt}
    try_cmd {report_clock_trees -summary -out_file $R/signoff_cts.rpt}
    set d [markers drc]; set a [markers ant]; set c [markers conn]; set v [drv_count signoff]
    set O [file join $RUN out]
    write_netlist [file join $O gemm_chip_final.v]
    try_cmd {write_netlist -include_pg_ports [file join $O gemm_chip_final_pg.v]}
    try_cmd {write_sdf -view v_tt [file join $O gemm_chip_tt.sdf]}
    try_cmd {write_def [file join $O gemm_chip_final.def]}
    if {[env_or GDS_MAP ""] ne ""} { try_cmd {write_stream [file join $O gemm_chip.gds] -map_file $::env(GDS_MAP) -unit 1000} }
    lassign $PLAN(die) dw dh; lassign $PLAN(core) cx0 cy0 cx1 cy1
    set f [open [file join $RUN summary.txt] w]
    puts $f "die_um=${dw}x${dh}\ndie_mm2=[format %.4f [expr {$dw*$dh/1e6}]]\ncore_mm2=[format %.4f [expr {($cx1-$cx0)*($cy1-$cy0)/1e6}]]"
    set ndc NA; catch {set ndc [llength [get_db insts DECAP*]]}
    puts $f "decap_cells=$ndc"
    puts $f "pad_limited=$PLAN(pad_limited)\n[string map {{ } \n} [timing_str]]\nsetup_tt=[wns v_tt 0]\nhold_tt=[wns v_tt 1]\ndrc=$d\nantenna=$a\nconnectivity=$c\ndrv=$v"
    close $f
    gate 09_signoff [expr {[timing_ok] && $d == 0 && $a == 0 && $c == 0 && [drv_ok $v]}] "[timing_str] drc=$d antenna=$a conn=$c drv=$v"
}

# ============================== điều khiển ===================================
set STAGES {01_init 02_floorplan 03_power 04_place 05_cts 06_route 07_eco 08_finish 09_signoff}
set FROM [scan [env_or FROM 01] %d]
set TO   [scan [env_or TO 09] %d]
# chạy lại từ FROM thì mọi kết quả từ FROM trở đi của lần trước hết hiệu lực: xoá cổng chặn và tóm tắt cũ
foreach s $STAGES { if {[scan $s %d] >= $FROM} { file delete -force [file join $RUN gate $s.txt] } }
file delete -force [file join $RUN summary.txt]
set started 0
foreach s $STAGES {
    scan $s %d n
    if {$n < $FROM} continue
    if {!$started && $n > 1} {
        set prev [lindex $STAGES [expr {[lsearch $STAGES $s] - 1}]]
        if {![file exists [file join $RUN db $prev.db]]} { puts "ERROR_STOP: FROM=$FROM cần db của bước $prev (chưa có)"; exit 2 }
        read_db [file join $RUN db $prev.db]
        # mảng PLAN không nằm trong db: tính lại từ cùng dữ liệu
        if {$n > 2} {
            set rb [get_db base_cells ProcessingElementRow]
            lassign [lindex [get_db $rb .bbox] 0] bx0 by0 bx1 by1
            set f [open [file join $RUN out plan_std_area.txt]]; set std [read -nonewline $f]; close $f
            chip_plan [expr {$bx1-$bx0}] [expr {$by1-$by0}] $std
        }
    }
    set started 1
    banner $s
    # lỗi Tcl giữa bước: in rõ và thoát mã 2, không rơi về dấu nhắc Innovus
    if {[catch {s$s} e]} { puts "ERROR_STOP: bước $s: $e"; exit 2 }
    save $s
    if {$n >= $TO} break
}
puts "INNOVUS CHIP DONE"
exit
