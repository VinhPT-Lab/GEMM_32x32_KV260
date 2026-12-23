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
set R [file join $RUN reports]   ;# vòng chạy dưới đổi R sang reports/<bước>/ trước mỗi bước
set_host_options -max_cores $CORES
proc first_ok {args} {
    foreach cmd $args { if {![catch {uplevel 1 $cmd} msg]} { return 1 }; puts "WARNING_TRY: $cmd\n    -> $msg" }
    error "không cách nào chạy được: [lindex $args 0] ($msg)"
}
proc snap {step} {
    global TOP SFX RUN; set b ${TOP}_$step$SFX
    # file gate = dấu "block này thuộc lần chạy này" (gate ghi đè khi đo xong). Bước trước chạy lại hoặc lưu hỏng thì xoá: block cũ còn đó
    set g [file join $RUN gate $step$SFX.txt]
    if {[catch {first_ok "save_block -as $b -force" "save_block -as $b"} e]} { file delete $g; error $e }
    puts "SNAPSHOT $b"
    if {$step ne "init" && ![file exists $g]} { set f [open $g w]; puts $f "FAIL\nblock đã lưu nhưng bước chưa đo xong"; close $f }
}
proc hard_macros {} { return [get_cells -hier -quiet -filter "is_hard_macro==true && ref_name=~SRAM*"] }   ;# chỉ SRAM, không tính pad
# tổng các số khớp regexp trong file báo cáo; -1 = không đọc được (version khác in khác).
# need: tổng 0 chỉ đáng tin khi thấy đủ chừng ấy dòng, không thì báo cáo thiếu mục nào đó vẫn thành "sạch"
proc num_in {file re {need 1}} {
    if {![file exists $file]} { return -1 }
    set f [open $file]; set t [read $f]; close $f
    set m [regexp -all -inline -- $re $t]
    set n 0; foreach {- k} $m { incr n $k }
    return [expr {!$n && [llength $m] < 2*$need ? -1 : $n}]
}
proc lines_in {file re} {
    if {![file exists $file]} { return -1 }
    set f [open $file]; set t [read $f]; close $f
    return [llength [regexp -all -inline -line -- $re $t]]
}
# góc: tên -> {TLU+ nhiệt_độ biến_áp process vai_trò}. V_SS/V_FF: bộ SRAM big hoặc CHIP=1 là 0,95/1,16 V,
# bộ small không pad 0,75/0,95 V (saed32_sram_lp.ndm có cả hai mức, 125/-40 °C). ss -40 °C bắt hiệu ứng đảo nhiệt (32nm có thể chậm hơn khi lạnh),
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
# path xấu nhất ở một góc; bản tool không nhận -scenarios thì chuyển góc hiện hành (mọi gate timing đọc qua đây)
proc paths_of {type sc args} {
    if {![catch {get_timing_paths -delay_type $type -scenarios $sc {*}$args} p]} { return $p }
    current_scenario $sc
    set p [get_timing_paths -delay_type $type {*}$args]
    current_scenario [main_sc]
    return $p
}
proc wns_of {type sc} {
    if {[lsearch [scenarios] $sc] < 0} { return 0.0 }
    set p [paths_of $type $sc -max_paths 1]
    set s [expr {[sizeof_collection $p] ? [get_attribute $p slack] : ""}]
    if {![string is double -strict $s] || abs($s) > 1e6} { puts "WARNING: $sc không có path $type nào có slack"; set ::NOPATH 1; return 0.0 }
    return $s
}
# setup xấu nhất trên các góc setup, hold xấu nhất trên các góc hold
proc worst {type} {
    set w 1e9; foreach sc [role_scs [expr {$type eq "max" ? "setup" : "hold"}]] { set s [wns_of $type $sc]; if {$s < $w} { set w $s } }
    return [expr {$w == 1e9 ? 0.0 : $w}]
}
# cổng chặn timing: setup ở mọi góc ss, hold ở mọi góc ff (tt chỉ báo cáo); ngưỡng GATE_WNS_MIN / GATE_WHS_MIN
# làm tròn 1 ps: smoke từng FAIL vì hold -0,00003 ns
proc timing_ok {} { return [expr {[format %.3f [worst max]] >= [env_or GATE_WNS_MIN 0] && [format %.3f [worst min]] >= [env_or GATE_WHS_MIN 0]}] }
proc drc_ok {n} { return [within $n [env_or GATE_DRC_MAX 0]] }
# TNS / số endpoint vi phạm setup ở góc setup chính (tối đa QOR_MAX_PATHS path: quá thì ghi ">=N")
proc tns_nvp {sc} {
    set lim [env_or QOR_MAX_PATHS 10000]
    if {[catch {paths_of max $sc -max_paths $lim -slack_lesser_than 0} p]} { return {-1 -1} }
    set n [sizeof_collection $p]; set t 0.0
    foreach_in_collection x $p { set s [get_attribute $x slack]; if {[string is double -strict $s]} { set t [expr {$t + $s}] } }
    return [list [format %.3f $t] [expr {$n >= $lim ? ">=$lim" : $n}]]
}
# report chung của mỗi bước vào reports/<bước>/: util + số cell; timing (top 10 setup/hold); congestion
proc step_qor {st {timing 1} {cong 0}} {
    set u [file join $::R util.rpt]
    try_cmd {redirect $u {report_utilization}}
    qor $st util [val_in $u {Utilization Ratio:\s*([\d.]+)}] cells [sizeof_collection [get_cells -hier -quiet -filter is_hard_macro==false]]
    if {$timing} {
        try_cmd {redirect [file join $::R timing_setup.rpt] {report_timing -scenarios [role_scs setup] -delay_type max -max_paths 10}}
        try_cmd {redirect [file join $::R timing_hold.rpt] {report_timing -scenarios [role_scs hold] -delay_type min -max_paths 10}}
        lassign [tns_nvp [main_sc]] t n
        qor $st wns [worst max] whs [worst min] tns $t nvp $n
    }
    if {$cong} {
        set c [file join $::R congestion.rpt]
        try_cmd {redirect $c {report_congestion}}
        # % ô lưới global route bị tràn (cả hai hướng)
        qor $st overflow [val_in $c {Both Dirs[^(\n]*\(\s*([\d.]+)\s*%}]
    }
}
proc timing_str {} {
    set s "setup=[worst max] hold=[worst min] |"
    foreach c [corners] {
        set r [lindex $::CORNER_DEF($c) 4]
        if {$r ne "hold"}  { append s " setup_$c=[wns_of max func_$c]" }
        if {$r ne "setup"} { append s " hold_$c=[wns_of min func_$c]" }
    }
    return $s
}
# DRV = vi phạm max_transition / max_capacitance trên mọi góc; -1 = không đọc được. Đối chiếu thêm số của report_qor
proc drv_count {tag} {
    set f [file join $::R drv_$tag.rpt]
    set n -1
    if {[try_cmd {redirect $f {report_constraints -all_violators -max_transition -max_capacitance -scenarios [scenarios]}}]} {
        # mỗi lỗi in hai dòng VIOLATED (dây và chân): đọc dòng tổng, không có thì mới đếm dòng
        set n [num_in $f {Number of max_\w+ violation\(s\):\s*(\d+)}]
        if {$n < 0} { set n [lines_in $f {VIOLATED}] }
    }
    try_cmd {redirect -append $f {report_qor}}
    return [expr {max($n, [num_in $f {Nets with Violations:\s*(\d+)}])}]
}
# luật antenna chỉ sống trong phiên: finish / signoff chạy riêng thì nạp lại, không thì check_routes bỏ qua antenna
proc antenna_rules {} {
    if {[env_or ANT_RULES ""] ne "" && ![info exists ::ANT_ON]} { set ::ANT_ON [try_cmd {source $::env(ANT_RULES)}] }
}
# check_routes -> {DRC + net hở, antenna}. Net chưa đi dây vẫn cho DRC=0 nên phải cộng net hở; antenna -1 khi không có luật antenna
proc route_check {tag} {
    set f [file join $::R route_check_$tag.rpt]
    antenna_rules
    redirect $f {check_routes}
    return [list [num_in $f {Total number of (?:DRCs|open nets)\s*=\s*(\d+)} 2] [num_in $f {[Aa]ntenna[^=\n]*=\s*(\d+)}]]
}
proc ok0 {n} { return [expr {$n <= 0}] }   ;# 0 = sạch, -1 = không đo được (đã in WARNING trong log)

# ---------------------------------------------------------------- init
proc st_init {} {
    global LIB TOP RUN
    file delete -force $LIB
    set refs [ref_libs]
    if {[env_or TECH_TF ""] ne ""} { create_lib $LIB -technology $::env(TECH_TF) -ref_libs $refs
    } else { create_lib $LIB -use_technology_lib [lindex $::env(NDM_STD) 0] -ref_libs $refs }
    read_verilog -top $TOP [file join $RUN out $TOP.v]
    vt_dont_use
    current_block $TOP
    link_block
    # giống initialization_settings.tcl của lab yanfuti (SAED32): lớp lẻ ngang, lớp chẵn dọc
    set_user_units -type time -value 1ns
    try_cmd {set_attribute [get_site_defs unit] symmetry Y}
    try_cmd {set_attribute [get_site_defs unit] is_default true}
    set_attribute [get_layers {M1 M3 M5 M7 M9}] routing_direction horizontal
    set_attribute [get_layers {M2 M4 M6 M8 MRDL}] routing_direction vertical
    set n [sizeof_collection [hard_macros]]
    if {$n != $::N_SRAM} { error "cần $::N_SRAM macro SRAM, link được $n (NDM_SRAM đúng chưa?)" }
    if {$::CHIP} {
        set np [sizeof_collection [get_cells -quiet -filter "ref_name=~*I1025_*"]]
        if {$np != $::N_PAD} { error "cần $::N_PAD pad tín hiệu ở top, link được $np" }
    }

    make_pg   ;# common.tcl: VDD/VSS (+ VDDIO/VSSIO khi CHIP), VDDL của SRAM nối VDD
    read_parasitic_tech -tlup $::env(TLU_MAX) -layermap $::env(TLU_MAP) -name Cmax
    read_parasitic_tech -tlup $::env(TLU_MIN) -layermap $::env(TLU_MAP) -name Cmin
    # tt dùng TLU+ nominal nếu có, không thì Cmax
    set tlu_tt Cmax
    if {[env_or TLU_NOM ""] ne ""} { read_parasitic_tech -tlup $::env(TLU_NOM) -layermap $::env(TLU_MAP) -name Cnom; set tlu_tt Cnom }

    # MCMM theo danh sách góc (CORNERS): ss cho setup, ff cho hold, tt (nếu bật) để báo cáo
    foreach c [corners] { if {![info exists ::CORNER_DEF($c)]} { error "CORNERS có '$c' lạ, chỉ được: [array names ::CORNER_DEF]" } }
    if {![llength [role_scs setup]] || ![llength [role_scs hold]]} { error "CORNERS cần ít nhất 1 góc ss và 1 góc ff" }
    foreach c {remove_scenarios remove_modes remove_corners} { try_cmd [list $c -all] }
    create_mode func
    foreach c [corners] {
        lassign $::CORNER_DEF($c) tlu t vv p role
        if {$tlu eq "Cnom"} { set tlu $tlu_tt }
        create_corner $c
        create_scenario -name func_$c -mode func -corner $c
        current_corner $c
        set_parasitic_parameters -early_spec $tlu -late_spec $tlu
        set_temperature $t
        try_cmd [list set_process_number $p]
        set_volts $vv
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
    try_cmd {set_attribute [get_lib_cells */TIE*] dont_touch false}
    try_cmd {set_attribute [get_lib_cells */TIE*] dont_use false}
    try_cmd {set_lib_cell_purpose -include optimization [get_lib_cells */TIE*]}
    try_cmd {report_ref_libs > [file join $::R init_ref_libs.rpt]}
    try_cmd {redirect [file join $::R init_pvt.rpt] {report_pvt}}
    puts "INIT scenarios=[scenarios] power=$psc tt_rc=$tlu_tt"
}

# ---------------------------------------------------------------- vòng pad (CHIP=1)
# Pad wire-bond SAED32: _NS 40x300 um (trên/dưới), _EW 300x40 (trái/phải), CORNER 300x300.
# Mỗi cạnh 19 pad xếp sát nhau ở giữa cạnh: rail VDDIO/VSSIO/VDD/VSS trong pad nối liền qua các pad kề nhau.
# Hướng pad đoán theo quy ước thường gặp (chân PADIO ra mép die); đặt xong đo lại vị trí chân, sai thì lật cả cạnh.
set PAD_H 300.0; set PAD_W 40.0
array set PAD_OR {bottom R0 top R180 left R180 right R0}
proc bbox_of {o} { return [join [get_attribute $o bbox]] }   ;# {x0 y0 x1 y1}
proc die_bbox {} {
    if {![try_cmd {set box [get_attribute [current_block] boundary_bbox]}] || [llength $box] != 2} {
        set box [get_attribute [current_block] bbox]
    }
    return $box
}
# đặt sao cho góc dưới trái của bbox (sau xoay) đúng {x y}, dù tool hiểu -coordinates là gốc cell hay góc bbox
proc place_at {c x y o} {   ;# chưa khoá: cell đã fixed thì không dời / lật lại được, pad_ring khoá cả vòng ở cuối
    set_cell_location -coordinates [list $x $y] -orientation $o $c
    lassign [bbox_of $c] bx by
    if {abs($bx-$x) + abs($by-$y) > 0.001} {
        set_cell_location -coordinates [list [expr {2*$x-$bx}] [expr {2*$y-$by}]] -orientation $o $c
    }
}
# pad của một mục trong PAD_SIDES: tên cổng -> pad nối cổng đó (phải đúng biến thể _NS/_EW của cạnh); pad nguồn -> tạo mới
proc pad_of {side p} {
    set sfx [expr {$side in {left right} ? "_EW" : "_NS"}]
    if {$p in {VDD VSS IOVDD IOVSS}} {
        set n pwr_${side}_$p
        if {![sizeof_collection [get_cells -quiet $n]]} {
            set lc [get_lib_cells -quiet */$p$sfx]
            if {![sizeof_collection $lc]} { error "không có cell pad $p$sfx trong NDM pad" }
            create_cell $n $lc
        }
        return $n
    }
    set c [get_cells -quiet -of_objects [get_nets -quiet $p] -filter "ref_name=~*I1025_*"]
    if {[sizeof_collection $c] != 1} { error "cổng $p: cần đúng 1 pad, thấy [sizeof_collection $c]" }
    set ref [get_attribute $c ref_name]
    if {![string match *$sfx $ref]} { error "cổng $p ở cạnh $side cần cell *$sfx, RTL dùng $ref (sửa rtl/gemm_chip32.v cho khớp PAD_SIDES)" }
    return [get_object_name $c]
}
proc place_side {side cells x0 y0 x1 y1} {
    global PAD_H PAD_W PAD_OR
    set len [expr {[llength $cells]*$PAD_W}]
    set L [expr {$side in {bottom top} ? $x1-$x0 : $y1-$y0}]
    set t [expr {round(($L-$len)/2.0*10)/10.0}]   ;# lưới 0,1 um: khớp filler nhỏ nhất FILLER01
    foreach c $cells {
        switch $side {
            bottom { place_at $c [expr {$x0+$t}] $y0 $PAD_OR($side) }
            top    { place_at $c [expr {$x0+$t}] [expr {$y1-$PAD_H}] $PAD_OR($side) }
            left   { place_at $c $x0 [expr {$y0+$t}] $PAD_OR($side) }
            right  { place_at $c [expr {$x1-$PAD_H}] [expr {$y0+$t}] $PAD_OR($side) }
        }
        set t [expr {$t+$PAD_W}]
    }
}
# hướng đúng: chân vào lõi (DOUT/DIN) gần tâm die hơn chân PADIO
proc pad_faces_core {c side cx cy} {
    set core [get_pins -quiet $c/DOUT]; if {![sizeof_collection $core]} { set core [get_pins -quiet $c/DIN] }
    set d {}
    foreach pin [list $core [get_pins -quiet $c/PADIO]] {
        lassign [bbox_of $pin] a b e f
        lappend d [expr {$side in {bottom top} ? abs(($b+$f)/2.0-$cy) : abs(($a+$e)/2.0-$cx)}]
    }
    return [expr {[lindex $d 0] < [lindex $d 1]}]
}
# trả {ok lý_do}
proc pad_ring {} {
    global PAD_H PAD_W PAD_OR
    set off [env_or PAD_OFFSET 340]   ;# pad 300 um + 40 um cho ring nguồn lõi và dây từ pad vào
    initialize_floorplan -core_utilization [env_or CORE_UTIL 0.70] -side_ratio {1 1} -core_offset [list $off]
    lassign [join [die_bbox]] x0 y0 x1 y1
    set cx [expr {($x0+$x1)/2.0}]; set cy [expr {($y0+$y1)/2.0}]
    set need [expr {2*$PAD_H + [llength [dict get $::PAD_SIDES left]]*$PAD_W}]
    if {min($x1-$x0, $y1-$y0) < $need} { return [list 0 "die [expr {$x1-$x0}]x[expr {$y1-$y0}] nhỏ hơn $need um cần cho 19 pad + 2 góc mỗi cạnh: tăng PAD_OFFSET"] }
    set bad {}
    foreach side {bottom right top left} {
        set cells {}; foreach p [dict get $::PAD_SIDES $side] { lappend cells [pad_of $side $p] }
        place_side $side $cells $x0 $y0 $x1 $y1
        set sig [lindex [lsearch -all -inline -not -regexp $cells {^pwr_}] 0]
        if {![pad_faces_core $sig $side $cx $cy]} {
            set PAD_OR($side) [expr {$PAD_OR($side) eq "R0" ? "R180" : "R0"}]
            puts "PAD cạnh $side: chân PADIO quay vào lõi, lật sang $PAD_OR($side)"
            place_side $side $cells $x0 $y0 $x1 $y1
            if {![pad_faces_core $sig $side $cx $cy]} { lappend bad $side }
        }
    }
    set k 0
    # LEF: ở R0 rail nằm ở góc trên-trái của ô CORNER, tức R0 là góc dưới-phải của die
    foreach {x y o} [list $x0 $y0 R270  [expr {$x1-$PAD_H}] $y0 R0  [expr {$x1-$PAD_H}] [expr {$y1-$PAD_H}] R90  $x0 [expr {$y1-$PAD_H}] R180] {
        set n corner_[incr k]
        create_cell $n [get_lib_cells */CORNER]
        place_at $n $x $y $o
    }
    # filler nối rail vòng pad tới góc; tool không nhận lệnh thì vòng pad vẫn liền trong từng cạnh (19 pad sát nhau)
    try_cmd {create_io_filler_cells -reference_cells {FILLER50 FILLER40 FILLER35 FILLER20 FILLER15 FILLER10 FILLER5 FILLER1 FILLER01}}
    pg_connect   ;# pad nguồn, góc, filler vừa tạo ở trên chưa nối VDD/VSS/VDDIO/VSSIO
    set all [get_cells -quiet -filter "ref_name=~*I1025_* || ref_name=~CORNER || name=~pwr_*"]
    set_attribute $all physical_status fixed
    set nfix [sizeof_collection [filter_collection $all "physical_status==fixed"]]
    try_cmd {redirect [file join $::R fp_pads.rpt] {report_cells -physical $all}}
    puts "PAD die=[expr {$x1-$x0}]x[expr {$y1-$y0}] um, pad+góc khoá: $nfix/[expr {$::N_PAD+20}], cạnh sai hướng: [expr {[llength $bad] ? $bad : "không"}]"
    return [list [expr {$nfix == $::N_PAD+20 && ![llength $bad]}] "pad+góc khoá $nfix/[expr {$::N_PAD+20}], sai hướng: [expr {[llength $bad] ? $bad : "không"}]"]
}

# ---------------------------------------------------------------- floorplan
proc st_fp {} {
    if {$::CHIP} { set pads [pad_ring] } else {
        initialize_floorplan -core_utilization [env_or CORE_UTIL 0.70] -side_ratio {1 1} -core_offset {12}
    }
    set m [hard_macros]
    # ring nguồn M5/M6 quanh mỗi SRAM chiếm ~2,4 um ra ngoài: keepout 3 um để ring hai SRAM kề nhau không chạm
    set ko [env_or SRAM_KEEPOUT 3]
    create_keepout_margin -type hard -outer [list $ko $ko $ko $ko] $m
    try_cmd {set_app_options -name plan.macro.grouping_by_hierarchy -value true}
    # không xoay SRAM 90°: sai hướng poly, và chân nguồn M5 thành cột dọc nên không ra được bằng M4 (PGR-599). Gate dưới đếm lại
    try_cmd {set_macro_constraints -allowed_orientations [env_or SRAM_ORIENT {R0 R180 MX MY}] $m}
    create_placement -floorplan -effort high
    set rotated 0
    foreach_in_collection cell $m {
        if {[get_attribute $cell orientation] in {R90 R270 MXR90 MYR90}} { incr rotated }
    }
    set_attribute $m physical_status fixed
    if {!$::CHIP} { place_pins -self }   ;# CHIP: cổng chip nằm trên pad, không cần chân block
    set fixed [sizeof_collection [filter_collection $m "physical_status==fixed"]]
    step_qor fp 0
    set u $::QOR(fp,util); set um [env_or GATE_FP_UTIL_MAX 0.80]
    set why "macro đặt + khoá: $fixed/$::N_SRAM, SRAM xoay 90°=$rotated, util=$u (<= $um)"
    set ok [expr {$fixed == $::N_SRAM && !$rotated && [within $u $um]}]
    if {$::CHIP} { set ok [expr {$ok && [lindex $pads 0]}]; append why ", [lindex $pads 1]" }
    gate fp $ok $why
}

# ---------------------------------------------------------------- nguồn
# DRC lưới nguồn -> {số lỗi tăng so với nền, bảng loại -> số, phần tăng viết ra chữ}; {-1 {} {}} = không đọc được.
# So từng loại để phần giảm của lớp này không che lỗi mới ở lớp khác. Bỏ cell chuẩn: chưa đặt, đang chồng ở gốc toạ độ.
proc pg_drc {file {base {}}} {
    redirect $file {check_pg_drc -ignore_std_cells}
    set f [open $file]; set t [read $f]; close $f
    set counts {}; set sum 0
    foreach {- n kind} [regexp -all -inline -line {^[ \t]*(\d+)[ \t]+(\S.* on \S+)[ \t]*$} $t] {
        regsub -all {s\M} $kind {} kind   ;# tool in "1 insufficient spacing" nhưng "4 insufficient spacings"
        dict incr counts $kind $n; incr sum $n
    }
    if {[regexp {Total number of errors found:\s*(\d+)} $t -> tot]} {
        if {$tot > $sum} { dict incr counts "loại khác" [expr {$tot-$sum}] }
    } elseif {!$sum && ![regexp -nocase {no errors found} $t]} { return {-1 {} {}} }
    set new 0; set txt {}
    dict for {kind n} $counts {
        if {[dict exists $base $kind]} { incr n -[dict get $base $kind] }
        if {$n > 0} { incr new $n; lappend txt "$kind=$n" }
    }
    return [list $new $counts [join $txt {, }]]
}
# Khe giữa hai SRAM hẹp hơn bước dải M2 thì rail M1 trong khe có thể không có nguồn, cell đặt vào đó sẽ treo:
# thêm dải M4 dọc trong khe như pns.tcl của lab, sau khi nối chân SRAM (chân cũng lên bằng M4, phải được đi trước).
# channel_threshold = khe hẹp nhất còn chèn; khe nhỏ nhất ở đây là 2 x SRAM_KEEPOUT = 6 um.
# Làm tăng DRC thì gỡ ra. Trả {DRC mới, loại} đo lần cuối.
proc float_wires {} {
    redirect $::R/pwr_connectivity.rpt {check_pg_connectivity -nets {VDD VSS}}
    return [num_in $::R/pwr_connectivity.rpt {Number of floating wires:\s*(\d+)}]
}
proc channel_straps {base dr0} {
    set w0 [float_wires]
    create_pg_special_pattern chan_pat -insert_channel_straps {{layer: M4} {direction: vertical} {width: 0.2} {channel_between_objects: macro} {channel_threshold: 5}}
    set_pg_strategy chan_st -core -pattern {{name: chan_pat} {nets: {VDD VSS}}}
    compile_pg -strategies chan_st -tag channel_straps
    lassign [pg_drc $::R/pwr_drc.rpt $base] dr - kinds
    if {$dr0 >= 0 && ($dr < 0 || $dr > $dr0)} {
        puts "PWR dải M4 trong khe SRAM làm tăng DRC $dr0 -> $dr ($kinds): gỡ ra"
        try_cmd {compile_pg -undo}
        lassign [pg_drc $::R/pwr_drc.rpt $base] dr - kinds
    }
    puts "PWR khe SRAM: dây treo $w0 -> [float_wires]"
    return [list $dr $kinds]
}
# Khe hẹp cạnh SRAM không có dải M2 nào chạm được lưới: rail M1 ở đó không có nguồn, filler lấp vào thành cell treo (LVS cũng đếm).
# Gỡ rail đó, cấm đặt cell ở hai hàng kề nó (1,6 um mỗi bên, dưới một hàng cell 1,672 um). Đã chạy trên FC W-2024.09: treo 380 -> 0.
proc drop_rails {} {
    redirect $::R/pwr_connectivity_rail.rpt {set ::PGF [check_pg_connectivity -nets {VDD VSS}]}
    set n 0; set area 0
    foreach_in_collection s $::PGF {
        if {[get_attribute $s object_class] ne "shape" || [get_attribute $s layer_name] ni {M1 M5}} continue
        if {[get_attribute $s layer_name] eq "M1"} {
            lassign [get_attribute $s bbox] ll ur; lassign $ll x0 y0; lassign $ur x1 y1
            create_placement_blockage -type hard -boundary [list [list $x0 [expr {$y0-1.6}]] [list $x1 [expr {$y1+1.6}]]]
            incr n; set area [expr {$area+($x1-$x0)*1.672}]
        }
        remove_shapes -force $s
    }
    puts "PWR rail cụt: gỡ $n đoạn M1, cấm đặt cell khoảng [format %.4f [expr {$area/1e6}]] mm2"
}
# Nối chân nguồn SRAM (ô 0,3 um trên M5) vào ring theo một cách, thay dây của cách trước, rồi đo
# -> {SRAM treo, DRC mới, số chân không nối được (PGR-599), loại DRC mới}
#   m54: lên bằng M4 (như lab)   m56: lên bằng M6   *_via: bỏ kiểm DRC ở via   w025: dây 0,25 um   force: bỏ kiểm DRC
set PIN_WAYS {m54 m56 m54_via m56_via m56_w025 m56_force}
set PIN_TRY 0
set PIN_ON ""   ;# cách đang nằm trong layout
proc sram_pins {name base} {
    global R
    set id ${name}_[incr ::PIN_TRY]   ;# tên pattern/strategy không được trùng khi dựng lại
    if {$::PIN_TRY > 1} { remove_routes -net_types {power ground} -macro_pin_connect }
    set ::PIN_ON ""
    set layers [expr {[string match m54* $name] ? "M5 M4" : "M5 M6"}]
    if {$name eq "m56_w025"} {
        create_pg_macro_conn_pattern pin_$id -pin_conn_type scattered_pin -layers $layers -width {0.25 0.25}
    } else {
        create_pg_macro_conn_pattern pin_$id -pin_conn_type scattered_pin -layers $layers
    }
    set st pin_st_$id
    set_pg_strategy $st -macros [hard_macros] -pattern [list [list pattern: pin_$id] {nets: {VSS VDD}}]
    redirect -tee -file $R/pwr_$name.log {
        if {$name eq "m56_force"} {
            compile_pg -strategies $st -ignore_drc
        } elseif {$name in {m54_via m56_via m56_w025}} {
            compile_pg -strategies $st -ignore_via_drc
        } else { compile_pg -strategies $st }
    }
    set ::PIN_ON $name
    set vd [lines_in $R/pwr_$name.log {^Warning: .* net VDD .*\(PGR-599\)}]
    set vs [lines_in $R/pwr_$name.log {^Warning: .* net VSS .*\(PGR-599\)}]
    redirect $R/pwr_connectivity.rpt {check_pg_connectivity -nets {VDD VSS}}
    set fl [num_in $R/pwr_connectivity.rpt {Number of floating hard macros:\s*(\d+)}]
    lassign [pg_drc $R/pwr_drc.rpt $base] dr - kinds
    puts "PWR cách $name: SRAM treo=$fl, chân lỗi PGR-599=[expr {$vd+$vs}] (VDD $vd, VSS $vs), DRC mới=$dr $kinds"
    return [list $fl $dr [expr {$vd+$vs}] $kinds]
}
# DRC vừa đo nằm đâu: mỗi loại lấy 200 lỗi đầu, đếm bao nhiêu chạm SRAM (lỗi sẵn trong frame) và in 3 vị trí
# -> số lỗi KHÔNG chạm SRAM trong mẫu đó
# Vị trí từng loại DRC. Trả số lỗi không phải có sẵn trong frame SRAM (hay pad): không nằm trọn trong nó, hoặc ở lớp trên M5.
# want: tổng số lỗi check_pg_drc báo; tool trả thiếu vị trí thì phần thiếu cũng tính vào
proc drc_where {{want 0}} {
    set d DRC_report_by_check_pg_drc
    catch {open_drc_error_data $d}
    set errs [get_drc_errors -error_data $d]; set tot [sizeof_collection $errs]
    if {$tot < $want} { puts "PWR DRC: tool chỉ trả về $tot/$want vị trí lỗi trong $d"; set tot $want }
    set boxes {}; foreach_in_collection c [get_cells -hier -quiet -filter physical_status==fixed] { lappend boxes [bbox_of $c] }
    set hit {1 1 0 0}; set at {}; set i 0; set old 0
    foreach_in_collection e $errs {
        if {[incr i] > 300000} break   ;# shortcut: quá 300.000 lỗi thì phần sau tính cho lưới, lưới hỏng tới mức đó thì khỏi đếm kỹ
        set k [get_attribute $e type_name]
        catch {append k " [get_object_name [get_attribute $e layers]]"}
        set b [bbox_of $e]; lassign $b x0 y0 x1 y1
        incr n($k); incr in($k) 0
        if {$n($k) <= 3} { dict lappend at $k $b }
        if {[regexp {(M[6-9]|VIA[5-8]|RDL)} $k]} continue
        foreach m [linsert $boxes 0 $hit] {   ;# lỗi đi theo cụm: thử SRAM của lỗi trước đã
            lassign $m a0 b0 a1 b1
            if {$x0 >= $a0 && $y0 >= $b0 && $x1 <= $a1 && $y1 <= $b1} { set hit $m; incr in($k); incr old; break }
        }
    }
    foreach k [lsort [array names n]] { puts "PWR DRC $k: $n($k) lỗi, $in($k) có sẵn trong SRAM, vd [dict get $at $k]" }
    return [expr {$tot-$old}]
}
# Gate pwr FAIL: soi luôn trong phiên này -> reports/pwr/pg_probe.txt, khỏi phải mở tool lần nữa. Chỉ đọc.
#   hình / via / vùng cấm / cell trong 3 um quanh 1 chân VSS và 1 chân VDD không nối được; 3 vị trí đầu của mỗi loại DRC
proc pg_probe {log} {
    set f [open $log]; set t [read $f]; close $f
    foreach net {VSS VDD} {
        set re "instance (\\S+) pin $net pin bbox \\((\[-\\d.]+) (\[-\\d.]+)\\)\\((\[-\\d.]+) (\[-\\d.]+)\\)"
        if {![regexp $re $t -> i x1 y1 x2 y2]} { puts "PROBE $net: không có PGR-599 trong $log"; continue }
        set c [get_cells $i]
        puts "\nPROBE $i pin $net ($x1 $y1)($x2 $y2)"
        puts "  cell ref=[get_attribute $c ref_name] orient=[get_attribute $c orientation] bbox=[get_attribute $c bbox]"
        set box [list [list [expr {$x1-3}] [expr {$y1-3}]] [list [expr {$x2+3}] [expr {$y2+3}]]]
        foreach {cmd attrs} {
            get_shapes            {layer_name net shape_use width bbox}
            get_vias              {net via_def bbox}
            get_routing_blockages {layer_name bbox}
            get_cells             {ref_name orientation bbox}
        } {
            if {[catch {$cmd -quiet -intersect $box} objs]} { puts "  $cmd: $objs"; continue }
            puts "  $cmd: [sizeof_collection $objs]"
            set k 0
            foreach_in_collection o $objs {
                if {[incr k] > 25} break
                set l {}
                foreach a $attrs {
                    if {[catch {get_attribute $o $a} v]} continue
                    if {![catch {get_object_name $v} n] && $n ne ""} { set v $n }   ;# net, via_def là object
                    lappend l "$a=$v"
                }
                puts "    [get_object_name $o]  [join $l {  }]"
            }
        }
    }
    drc_where
}
# Cấu trúc theo pns.tcl của lab ICC2_BLI (cùng SAED32 + SRAMLP): lưới M7/M8, dải M2 nối rail M1 lên M7,
# ring M5/M6 riêng quanh từng SRAM (nối thẳng từ M8/M9 xuống chân M5 thì chồng via lỗi DRC), rail M1 không đi qua SRAM.
proc st_pwr {} {
    set ways [env_or PG_PIN_RECIPE $::PIN_WAYS]
    foreach w $ways { if {$w ni $::PIN_WAYS} { error "PG_PIN_RECIPE '$w' lạ, chọn trong: $::PIN_WAYS" } }
    # nền: lỗi có sẵn trong frame SRAM khi chưa vẽ gì
    if {[catch {pg_drc $::R/pwr_drc_base.rpt} r]} { puts "WARNING_TRY: check_pg_drc trước khi vẽ\n    -> $r"; set r {-1 {} {}} }
    lassign $r bg base
    try_cmd {remove_pg_strategies -all}; try_cmd {remove_pg_patterns -all}; try_cmd {remove_pg_via_master_rules -all}
    set m [hard_macros]
    set mk [list macros_with_keepout: [get_object_name $m]]
    # ring lõi M9/M8: lưới M7/M8 dừng ở đây
    create_pg_ring_pattern ring_pat -horizontal_layer M9 -vertical_layer M8 \
        -horizontal_width 3 -vertical_width 3 -horizontal_spacing 1 -vertical_spacing 1
    set_pg_strategy ring_st -core -pattern {{pattern: ring_pat}{nets: {VDD VSS}}{offset: {1 1}}}
    compile_pg -strategies ring_st
    # lưới chính M7 ngang / M8 dọc (độ rộng, bước như lab)
    create_pg_mesh_pattern mesh_pat -layers {
        {{horizontal_layer: M7}{width: 1.104}{spacing: interleaving}{pitch: 13.376}{offset: 0.856}{trim: true}}
        {{vertical_layer: M8}{width: 4.64}{spacing: interleaving}{pitch: 19.456}{offset: 6.08}{trim: true}}} \
        -via_rule {{intersection: adjacent}{via_master: default}}
    # CHIP: lưới kéo tới vòng pad để chạm chân VDD/VSS của pad nguồn; tool không nhận thì dừng ở ring lõi (cổng chặn bắt)
    if {!$::CHIP || ![try_cmd {set_pg_strategy mesh_st -core -pattern {{pattern: mesh_pat}{nets: {VDD VSS}}} -extension {{stop: pad_ring}}}]} {
        set_pg_strategy mesh_st -core -pattern {{pattern: mesh_pat}{nets: {VDD VSS}}} -extension {{stop: outermost_ring}}
    }
    # dải M2 dọc (1 rộng + 2 hẹp mỗi bước) để rail M1 có chỗ lên M7, không đi qua SRAM
    create_pg_mesh_pattern m2_pat -layers {
        {{vertical_layer: M2}{track_alignment: track}{width: 0.44 0.192 0.192}{spacing: 2.724 3.456}{pitch: 9.728}{offset: 1.216}{trim: true}}}
    set_pg_strategy m2_st -core -pattern {{pattern: m2_pat}{nets: {VDD VSS}}} -blockage $mk
    # đã đặt luật via riêng thì chỗ không nêu tên sẽ không có via: thiếu dòng thứ hai, vòng lõi M8/M9 đứng rời khỏi lưới
    set_pg_strategy_via_rule via_m2_m7 -via_rule {
        {{{strategies: {m2_st}}{layers: {M2}}} {{strategies: {mesh_st}}{layers: {M7}}} {via_master: {default}}}
        {{{strategies: {mesh_st}}{layers: {M7 M8}}}{existing: {ring}}{via_master: {default}}}}
    compile_pg -strategies {mesh_st m2_st} -via_rule via_m2_m7
    # ring M5/M6 quanh từng SRAM, nối xuống từ lưới đã có
    create_pg_ring_pattern sram_ring -horizontal_layer M5 -horizontal_width {1} -vertical_layer M6 -vertical_width {1} -corner_bridge false
    set_pg_strategy sram_ring_st -macros $m -pattern {{pattern: sram_ring}{nets: {VSS VDD}}{offset: {0.3 0.3}}}
    set_pg_strategy_via_rule via_ring -via_rule {
        {{{strategies: {sram_ring_st}}{layers: {M5}}}{existing: {strap}}{via_master: {default}}}
        {{{strategies: {sram_ring_st}}{layers: {M6}}}{existing: {strap}}{via_master: {default}}}}
    compile_pg -strategies sram_ring_st -via_rule via_ring
    # rail M1 cell chuẩn: không đi qua SRAM + keepout (đè lên M1/CO trong SRAM là hàng triệu lỗi DRC), via chỉ lên M2
    create_pg_std_cell_conn_pattern rail_pat -layers {M1}
    set_pg_strategy rail_st -core -pattern {{pattern: rail_pat}{nets: {VDD VSS}}} -blockage $mk \
        -extension {{stop: outermost_ring}{direction: L B R T}}
    set_pg_strategy_via_rule via_rail -via_rule {{intersection: adjacent}{via_master: default}}
    compile_pg -strategies rail_st -via_rule via_rail
    lassign [pg_drc $::R/pwr_drc_grid.rpt $base] gd grid kinds
    set out 0
    if {$gd > 0} {
        # tool có thể chưa kiểm frame SRAM khi chưa có dây nguồn nào, nên số tăng chưa chắc của lưới: tách theo vị trí
        puts "PWR CẢNH BÁO: DRC trước khi vẽ=$bg, vẽ lưới xong thêm $gd ($kinds): tách theo vị trí"
        if {[try_cmd {set out [drc_where [expr [join [dict values $grid] +]]]}]} {
            set out [expr {min($out,$gd)}]; set bg [expr {max($bg,0)+$gd-$out}]; set base $grid; set gd 0; set kinds ""
        }
    }
    puts "PWR DRC có sẵn=$bg, lưới thêm=[expr {$gd+$out}] $kinds"
    # chân nguồn SRAM vào ring: thử lần lượt, dừng ở cách sạch; không có thì giữ cách ít SRAM treo, rồi ít DRC, rồi ít chân lỗi nhất
    set best ""
    foreach w $ways {
        if {[catch {sram_pins $w $base} s]} { puts "WARNING_TRY: PWR cách $w\n    -> $s"; continue }
        # m56_force: chỉ lấy khi check_pg_drc (đo độc lập) xác nhận không thêm DRC; có DRC thì chỉ để xem cái gì cản
        if {$w eq "m56_force" && [llength $ways] > 1 && ([lindex $s 1] < 0 || [lindex $s 1] > $gd)} continue
        set key 0; foreach n [lrange $s 0 2] { set key [expr {$key*10**9 + ($n < 0 ? 10**8 : $n)}] }
        if {$best eq "" || $key < $kbest} { set best $w; set kbest $key; set res $s }
        if {[lindex $s 0] == 0 && 0 <= [lindex $s 1] && [lindex $s 1] <= $gd && [lindex $s 2] == 0} break
    }
    if {$best eq ""} { error "không chạy được cách nối chân SRAM nào: $ways" }
    if {$::PIN_ON ne $best} { set res [sram_pins $best $base] }
    lassign $res fl dr pg kinds
    if {[env_or PG_CHANNEL 1] && ![try_cmd {lassign [channel_straps $base $dr] dr kinds}]} { lassign [pg_drc $::R/pwr_drc.rpt $base] dr - kinds }
    try_cmd {drop_rails}
    redirect $::R/pwr_connectivity.rpt {check_pg_connectivity -nets {VDD VSS}}
    # VDDIO/VSSIO nối qua rail các pad kề nhau, chỉ báo cáo; gate tính SRAM và pad trên VDD/VSS (cell chuẩn chưa đặt nên luôn treo ở đây)
    if {$::CHIP} { try_cmd {redirect $::R/pwr_connectivity_io.rpt {check_pg_connectivity -nets {VDDIO VSSIO}}} }
    set conn $::R/pwr_connectivity.rpt
    set fl [num_in $conn {Number of floating hard macros:\s*(\d+)}]   ;# đọc lại: dải khe vẽ sau khi đo
    set pads [num_in $conn {Number of floating I/O pads:\s*(\d+)}]
    if {$pads > 0} { set fl [expr {max(0,$fl)+$pads}] }
    set fw [num_in $conn {Number of floating wires:\s*(\d+)}]
    puts "PWR chọn $best: floating=$fl drc=$dr chân lỗi=$pg, dây treo=$fw (-1 = không đọc được số, xem reports/pwr/)"
    if {$dr >= 0 || $out} { set dr [expr {max($dr,0)+$out}] }
    qor pwr drc $dr float $fl
    set fm [env_or GATE_PWR_FLOAT_MAX 0]; set dm [env_or GATE_PWR_DRC_MAX 0]
    # dây treo tính cả vòng lõi rời lưới; LVS ở signoff cũng đếm, biết ở đây sớm hơn nhiều giờ
    set ok [expr {[within $fl $fm] && [within $dr $dm] && $fw <= 0 && ($dr >= 0 || $best ne "m56_force")}]   ;# vẽ bỏ kiểm DRC thì phải đo được DRC
    if {!$ok} { try_cmd {redirect $::R/pg_probe.txt {pg_probe $::R/pwr_$best.log}} }
    gate pwr $ok "cách $best: SRAM/pad treo=$fl (<= $fm), dây treo=$fw, DRC mới=$dr (<= $dm)[expr {$out ? " gồm $out lỗi của lưới ngoài SRAM" : ""}][expr {$kinds eq "" ? "" : ": $kinds"}], có sẵn=$bg, chân chưa nối=$pg"
}

# mức tối ưu (OPT_POWER=0 tắt phần công suất nếu chạy quá lâu). Tên option lệch version: WARNING_TRY rồi đi tiếp
#   CCD: cho clock tới FF lệch có lợi để mượn thời gian giữa các tầng; power total: đổi cell sang HVT, thu nhỏ cell
#   khi còn dư slack (thư viện có rvt/hvt/lvt); area effort high: thu hồi diện tích sau khi đạt timing
proc opt_options {stage} {
    set o [list $stage.flow.enable_ccd true]
    if {[env_or OPT_POWER 1]} { lappend o opt.power.mode total opt.power.effort high $stage.flow.enable_power true }
    lappend o opt.area.effort high
    switch $stage {
        place_opt {
            set effort [env_or PLACE_EFFORT high]
            lappend o place_opt.final_place.effort $effort place_opt.place.congestion_effort $effort opt.timing.effort high
        }
        clock_opt { lappend o clock_opt.place.effort high clock_opt.place.congestion_effort high }
    }
    foreach {n v} $o { try_cmd [list set_app_options -name $n -value $v] }
}

# ---------------------------------------------------------------- place
# dây weight (vào cổng i_weight_matrix của PE): đi xa nhất trong lõi -> lớp trên M6..M8, rộng và giãn gấp đôi (A1 của bản 45nm)
proc weight_nets {} {
    set p [get_pins -hier -quiet */i_weight_matrix*]
    if {[sizeof_collection $p]} {
        set n [get_nets -quiet -of_objects $p]
        if {[sizeof_collection $n]} { return $n }
    }
    # FC có thể đã xoá biên module PE.
    return [get_nets -hier -quiet {*i_weight_matrix* *weights*}]
}
# lib/sram cho mỗi chân ra tải tối đa chỉ đủ khoảng 100 um dây, bảng timing chỉ đo tới mức nhỏ hơn nữa; place_opt không tự sửa (còn 1952 chân vượt).
# Đặt sẵn một buffer ngay ngoài keepout, cạnh gần chân nhất. Đã chạy trên FC W-2024.09: chân SRAM vượt tải 1972 -> 0.
proc sram_buffers {} {
    set ref [get_object_name [index_collection [get_lib_cells */NBUFFX4_RVT] 0]]
    set ko [env_or SRAM_KEEPOUT 3]; set new {}
    foreach_in_collection c [hard_macros] {
        lassign [get_attribute $c bbox] ll ur; lassign $ll x0 y0; lassign $ur x1 y1
        foreach_in_collection p [get_pins -of_objects $c -filter "direction==out"] {
            set net [get_nets -quiet -of_objects $p]
            if {![sizeof_collection $net] || ![sizeof_collection [get_flat_pins -quiet -of_objects $net -filter "direction==in"]]} continue
            lassign [get_attribute $p bbox] a b
            set x [expr {([lindex $a 0]+[lindex $b 0])/2.0}]; set y [expr {([lindex $a 1]+[lindex $b 1])/2.0}]
            set at [lindex [lsort -real -index 0 [list \
                [list [expr {$x-$x0}] [expr {$x0-$ko-3}] $y] [list [expr {$x1-$x}] [expr {$x1+$ko+1}] $y] \
                [list [expr {$y-$y0}] $x [expr {$y0-$ko-3}]] [list [expr {$y1-$y}] $x [expr {$y1+$ko+1}]]]] 0]
            set b [add_buffer $p $ref]
            set_cell_location -coordinates [lrange $at 1 2] $b
            append_to_collection new $b
        }
    }
    puts "PLACE buffer sát chân ra SRAM: [sizeof_collection $new]"
    if {![sizeof_collection $new]} { error "không chèn được buffer nào" }
    legalize_placement -cells $new
    set_attribute $new physical_status legalize_only
    set_size_only $new true   ;# đổi cỡ được, không được bỏ
}
proc st_place {} {
    try_cmd {sram_buffers}
    try_cmd {set_app_options -name place.coarse.continue_on_missing_scandef -value true}
    try_cmd {set_app_options -name opt.common.max_net_length -value [env_or MAX_NET_LEN 400]}
    try_cmd {set_app_options -name place.coarse.congestion_driven_max_util -value [env_or PLACE_MAX_UTIL 0.85]}
    if {[env_or NDR_WEIGHT 1] && [try_cmd {set wn [weight_nets]}]} {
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
    snap place   ;# lệnh tốn giờ: giữ kết quả trước khi đo
    set lf [file join $::R place_legality.rpt]
    try_cmd {redirect $lf {check_legality -verbose}}
    # chỉ chặn cell dời được (cột đầu của dòng TOTAL); SRAM đã khoá lệch lưới site là bình thường
    set il [num_in $lf {(?n)^\s*(\d+)\s+\d+\s+\d+\s+TOTAL}]
    if {$il < 0} { set il [num_in $lf {TOTAL\s+(\d+)\s+Violations}] }
    # cell nằm trên rail không có nguồn: biết ngay ở đây, không đợi tới signoff
    pg_connect
    try_cmd {redirect [file join $::R place_pg.rpt] {check_pg_connectivity -nets {VDD VSS}}}
    set nf [num_in [file join $::R place_pg.rpt] {Number of floating std cells:\s*(\d+)}]
    try_cmd {report_qor > [file join $::R place_qor.rpt]}
    step_qor place 1 1; qor place float $nf
    set s [worst max]
    set lim [env_or GATE_PLACE_WNS_MIN -0.5]; set cm [env_or GATE_CONG_MAX 1.0]; set ov $::QOR(place,overflow)
    gate place [expr {$il <= 0 && $nf <= 0 && $s > $lim && [within $ov $cm]}] \
        "cell sai chỗ: $il, cell treo nguồn: $nf, overflow=$ov% (<= $cm), [timing_str] (setup ss > $lim ns mới đi tiếp, CTS/route sửa phần còn lại), DRV=[drv_count place]"
}

# ---------------------------------------------------------------- CTS
proc st_cts {} {
    # chỉ buffer/inverter RVT lớn cho cây clock; cổng clock và FF để tool đổi cỡ được khi CCD
    set buf {*/NBUFFX8_RVT */NBUFFX16_RVT */NBUFFX32_RVT */INVX8_RVT */INVX16_RVT */CGL* */*DFF*}
    try_cmd {set_lib_cell_purpose -exclude cts [get_lib_cells */*]}
    try_cmd {set_attribute [get_lib_cells $buf] dont_touch false}
    try_cmd {set_attribute [get_lib_cells $buf] dont_use false}
    try_cmd {set_lib_cell_purpose -include cts [get_lib_cells $buf]}
    try_cmd {set_app_options -name cts.common.max_fanout -value [env_or CTS_MAX_FANOUT 24]}
    if {[env_or CTS_MAXTRAN ""] ne ""} { try_cmd {set_max_transition $::env(CTS_MAXTRAN) -clock_path [get_clocks clk]} }
    try_cmd {set_app_options -name cts.compile.enable_global_route -value true}
    # skew mục tiêu 0,15 ns như bản 45nm (cts_target_skew)
    try_cmd {set_clock_tree_options -clocks [get_clocks clk] -target_skew [env_or CTS_SKEW 0.15]}
    opt_options clock_opt
    clock_opt -from build_clock -to route_clock
    # đã có cây clock thật: biên hold 0,10 ns như bản 45nm (trước CTS là 0,25 ns để dự phòng lệch clock)
    foreach sc [scenarios] { current_scenario $sc; try_cmd {set_clock_uncertainty -hold [env_or CTS_HOLD_UNC 0.10] [get_clocks clk]} }
    current_scenario [main_sc]
    clock_opt -from final_opto
    snap cts
    try_cmd {report_clock_qor > [file join $::R cts_clock_qor.rpt]}
    try_cmd {report_qor > [file join $::R cts_qor.rpt]}
    step_qor cts 1 1
    set s [worst max]; set lim [env_or GATE_CTS_WNS_MIN -0.3]
    gate cts [expr {$s > $lim}] "[timing_str] (setup ss > $lim ns mới route)"
}

# ---------------------------------------------------------------- route + ECO
# route_opt chỉ sửa tải vừa chạm giới hạn, đo lại lố 0,1 đến 0,4%: cho nó thấy tải dư 2% rồi trả về đúng trước khi đo.
# Đã chạy trên FC W-2024.09: DRV 29 -> 1; dư 3% còn 3, không tốt hơn
proc route_opt_margin {} {
    try_cmd {set_extraction_options -late_cap_scale 1.02 -late_ccap_scale 1.02}
    set rc [catch {route_opt} e]
    try_cmd {set_extraction_options -late_cap_scale 1.0 -late_ccap_scale 1.0}
    if {$rc} { error $e }
}
# route_opt bỏ sót cổng yếu kéo dây dài (76 SRAM: 265 dây, lố tới 94%). Sửa thẳng: đổi cổng cùng họ cỡ lớn hơn;
# hết cỡ thì mỗi nhánh dài một buffer riêng (một buffer chung cho cả cụm chỉ dời chỗ quá tải: DRV đứng ở 8).
# Trả về số cell đã đổi. Đã chạy trên FC W-2024.09: DRV 790 -> 32 nhờ đổi cỡ, 8 -> 0 nhờ tách nhánh
proc drv_eco {tag} {
    set h [open [file join $::R drv_$tag.rpt]]; set txt [read $h]; close $h
    # tên dài thì số nằm ở dòng dưới; dây lỗi ở nhiều góc: lấy góc tải nặng nhất
    foreach {- pin n lim act} [regexp -all -inline {\n\s+(PIN : )?(\S+)\s+([\d.]+)\s+([\d.]+)\s+-[\d.]+\s+\(VIOLATED\)} $txt] {
        if {$pin eq "" && $lim > 0 && (![info exists bad($n)] || $act > [lindex $bad($n) 1])} { set bad($n) [list $lim $act] }
    }
    set new {}; set up 0; set buf 0; set left 0
    foreach n [array names bad] {
        lassign $bad($n) lim act
        if {[catch {
            set net [get_nets -quiet $n]
            if {![sizeof_collection $net]} { set net [get_nets -hier -quiet $n] }
            set p [index_collection [get_flat_pins -quiet -of_objects $net -filter "direction==out"] 0]
            set c [get_cells -quiet -of_objects $p]; set to {}
            if {[regexp {^(\S+)X([1-9]\d*)_([A-Z]+)$} [get_attribute $c ref_name] - b x vt]} {
                foreach l [get_object_name [get_lib_cells -quiet "*/${b}X*_$vt"]] {
                    if {[regexp "(?:^|/)${b}X(\\d+)_$vt\$" $l - y] && $y > $x && $y >= 1.05*$x*$act/$lim} { lappend to [list $y $l] }
                }
            }
            if {[llength $to]} {
                size_cell $c [lindex [lsort -integer -index 0 $to] 0 1]; incr up
                # buffer clock bị tool khoá: to ra mà không dời được thì đè dây nguồn
                if {[get_attribute $c physical_status] eq "application_fixed"} { set_attribute $c physical_status placed }
                append_to_collection new $c
            } else {
                lassign [lindex [get_attribute $c bbox] 0] px py
                foreach_in_collection s [get_flat_pins -quiet -of_objects $net -filter "direction==in"] {
                    lassign [lindex [get_attribute $s bbox] 0] a b; set len [expr {abs($a-$px)+abs($b-$py)}]
                    if {$len < 100} continue
                    # buffer nằm cạnh cổng phát; nhánh dài quá sức buffer lớn nhất (đo khoảng 1100 um) thì lùi ra
                    set x [expr {$len > 450 ? 32 : 8}]; set f [expr {max(0.02, 1-1100.0/$len)}]
                    set c [add_buffer $s [get_object_name [index_collection [get_lib_cells "*/NBUFFX${x}_RVT"] 0]]]
                    append_to_collection new $c; incr buf
                    set_cell_location -coordinates [list [expr {$px+$f*($a-$px)}] [expr {$py+$f*($b-$py)}]] $c
                }
            }
        } e]} { if {[incr left] == 1} { puts "WARNING: DRV $n: $e" } }
    }
    puts "ROUTE sửa DRV: [array size bad] dây, đổi cỡ $up, thêm buffer $buf, không sửa được $left"
    if {![sizeof_collection $new]} { return 0 }
    legalize_placement -cells $new
    pg_connect
    first_ok {route_eco -reroute modified_nets_first_then_others} {route_eco}
    try_cmd {route_detail -incremental true -max_number_iterations 20}
    return [sizeof_collection $new]
}
# hết DRV mà timing hoặc DRC hỏng theo thì route_opt một lượt rồi dọn DRV lần nữa
proc drv_clean {} {
    foreach k {1 2} {
        foreach i {1 2 3} { if {[drv_count fix$k$i] <= 0 || ![drv_eco fix$k$i]} break }
        if {$i == 1} return   ;# không đổi gì: timing, DRC để bước gọi tự xử
        if {$k == 2 || ([timing_ok] && [drc_ok [lindex [route_check fix$k] 0]])} break
        route_opt_margin
        try_cmd {route_detail -incremental true -max_number_iterations 20}
    }
}
proc st_route {} {
    foreach s {global track detail} { try_cmd {set_app_options -name route.$s.timing_driven -value true} }
    try_cmd {set_app_options -name route.global.effort_level -value high}
    try_cmd {set_app_options -name route.global.timing_driven_effort_level -value high}
    # SI: route né nhiễu xuyên âm, timing tính cả nhiễu (bản 45nm: si_driven + delaycal_enable_si)
    try_cmd {set_app_options -name time.si_enable_analysis -value true}
    try_cmd {set_app_options -name route.global.crosstalk_driven -value true}
    try_cmd {set_app_options -name route.track.crosstalk_driven -value true}
    try_cmd {set_app_options -name route.common.post_detail_route_redundant_via_insertion -value [env_or REDUNDANT_VIA medium]}
    # antenna: có file luật (ANT_RULES) thì nạp, cho router tự sửa và chèn diode
    if {[env_or ANT_RULES ""] ne ""} {
        antenna_rules
        try_cmd {set_app_options -name route.detail.antenna -value true}
        try_cmd {set_app_options -name route.detail.antenna_fixing_preference -value use_diodes}
        try_cmd {set_app_options -name route.detail.insert_diodes_during_routing -value true}
        if {[env_or ANT_CELL ""] ne ""} { try_cmd {set_app_options -name route.detail.diode_libcell_names -value $::env(ANT_CELL)} }
    } else { puts "WARNING: ANT_RULES trống: không kiểm antenna (đặt file luật antenna SAED32 trong config.sh)" }
    opt_options route_opt
    first_ok {route_auto -max_detail_route_iterations [env_or ROUTE_ITERS 40]} {route_auto}
    route_opt_margin
    snap route
    # ECO: lặp tới khi sạch timing + DRC + antenna + DRV (tối đa ECO_ROUNDS vòng), không đổi floorplan
    set n [env_or ECO_ROUNDS 3]
    for {set i 1} {$i <= $n} {incr i} {
        lassign [route_check eco$i] d a; set v [drv_count eco$i]
        puts "ROUTE vòng $i: [timing_str] drc=$d antenna=$a drv=$v"
        if {[timing_ok] && [drc_ok $d] && [ok0 $a] && [ok0 $v]} break
        route_opt_margin
        if {![drc_ok $d] || ![ok0 $a]} { try_cmd {route_detail -incremental true -max_number_iterations 20} }
    }
    drv_clean
    lassign [route_check route] d a; set v [drv_count route]
    try_cmd {report_qor > [file join $::R route_qor.rpt]}
    step_qor route 1 0; qor route drc $d
    gate route [expr {[timing_ok] && [drc_ok $d] && [ok0 $a] && [ok0 $v]}] "[timing_str] DRC=$d antenna=$a DRV=$v"
}

# ---------------------------------------------------------------- finish: decap + filler
proc by_size {cells} {   ;# lớn trước nhỏ sau (SHFILL128 ... SHFILL1); DCAP_RVT không có số
    set l {}
    foreach_in_collection c $cells {
        set n [get_object_name $c]
        if {![regexp {(?:SHFILL|DCAP)(\d+)} $n - k]} { set k 0 }
        lappend l [list $k $n]
    }
    set o {}; foreach p [lsort -integer -decreasing -index 0 $l] { lappend o [lindex $p 1] }; return $o
}
proc fill_all {} {
    # create_stdcell_fillers chỉ nhận loại filler; DCAP của SAED32 ghi là end_cap và FC không cho đổi (CHF-003, ATTR-25)
    set dcap [get_lib_cells -quiet */DCAP* -filter "design_type==filler"]
    if {[sizeof_collection $dcap]} {
        # decap có kim loại: gỡ cái gây DRC trước, SHFILL sau đó lấp cả chỗ vừa gỡ (hàng cell phải kín)
        try_cmd {create_stdcell_fillers -lib_cells [by_size $dcap]}
        pg_connect
        try_cmd {remove_stdcell_fillers_with_violation}
    } else { puts "WARNING: không có DCAP loại filler: chỉ lấp SHFILL, không có decap" }
    create_stdcell_fillers -lib_cells [by_size [get_lib_cells */SHFILL*]]
    pg_connect
    # filler có thể nằm quá gần dây đã đi (Diff net spacing): router sửa sau khi lấp, không phải trước
    if {![drc_ok [lindex [route_check fill] 0]]} { try_cmd {route_detail -incremental true -max_number_iterations 20} }
}
proc unfill_all {} { try_cmd {remove_cells [get_cells -hier -quiet -filter "ref_name=~SHFILL* || ref_name=~DCAP*"]} }
proc st_finish {} {
    # không giãn / nới dây như bản 45nm: đo trên FC thấy DRV 29 -> 71 -> 471
    drv_clean   ;# chạy FROM=finish từ block route còn DRV; đã sạch thì chỉ đo một lần
    fill_all
    lassign [route_check finish] d a
    if {![timing_ok] || ![drc_ok $d]} {
        # như bản 45nm: gỡ filler, sửa thêm một lượt, lấp lại
        unfill_all
        route_opt_margin
        try_cmd {route_detail -incremental true -max_number_iterations 20}
        drv_clean
        fill_all
        lassign [route_check finish2] d a
    }
    step_qor finish 1 0; qor finish drc $d
    gate finish [expr {[timing_ok] && [drc_ok $d] && [ok0 $a]}] "[timing_str] DRC=$d antenna=$a sau khi lấp filler"
}

# ---------------------------------------------------------------- signoff: đo lại hết, xuất file
proc st_signoff {} {
    global TOP RUN
    try_cmd {set_app_options -name time.si_enable_analysis -value true}
    try_cmd {update_timing -full}
    unset -nocomplain ::NOPATH
    lassign [route_check signoff] d a; set v [drv_count signoff]
    set lf [file join $::R signoff_lvs.rpt]
    first_ok {redirect $lf {check_lvs -max_errors 2000}} {redirect $lf {check_lvs}}
    # chỉ đếm dòng lỗi (short/open/floating); dòng "Total number of input nets" là số đếm, không phải lỗi
    set lvs [num_in $lf {Total number of (?:short|open|floating)[^\n]*?(?:is|=|:)\s*(\d+)} 2]
    redirect [file join $::R signoff_pg.rpt] {check_pg_connectivity -nets {VDD VSS}}
    if {$::CHIP} { try_cmd {redirect [file join $::R signoff_pg_io.rpt] {check_pg_connectivity -nets {VDDIO VSSIO}}} }
    set fl [num_in [file join $::R signoff_pg.rpt] {Number of floating (?:std cells|hard macros|I/O pads):\s*(\d+)} 6]   ;# 3 mục x 2 net; dây treo không tính
    foreach sc [scenarios] {
        try_cmd {report_timing -scenarios $sc -delay_type max -max_paths 20 > [file join $::R signoff_setup_$sc.rpt]}
        try_cmd {report_timing -scenarios $sc -delay_type min -max_paths 20 > [file join $::R signoff_hold_$sc.rpt]}
    }
    try_cmd {report_qor > [file join $::R signoff_qor.rpt]}
    set psc [expr {[lsearch [scenarios] func_tt] >= 0 ? "func_tt" : [main_sc]}]
    set power [file join $::R signoff_power_vectorless.rpt]
    catch {first_ok {report_power -scenarios $psc > $power} {report_power > $power}}
    try_cmd {report_clock_qor > [file join $::R signoff_clock_qor.rpt]}
    set design [file join $::R signoff_design.rpt]
    catch {first_ok {report_design -library -netlist -floorplan -routing > $design} {report_design > $design}}
    set O [file join $RUN out$::SFX]; file mkdir $O   ;# sweep xuất ra thư mục riêng
    set t0 [clock seconds]
    set net [file join $O ${TOP}_pnr.v]
    first_ok {write_verilog -exclude {pg_objects physical_only_cells} $net} {write_verilog $net}
    set net [file join $O ${TOP}_pnr_pg.v]
    try_cmd {write_verilog -exclude {physical_only_cells} $net}
    try_cmd {write_def [file join $O $TOP.def]}
    try_cmd {write_parasitics -output [file join $O $TOP]}
    # SDF mọi góc: mô phỏng sau PnR chạy được cả max (ss) lẫn min (ff)
    foreach sc [scenarios] { current_scenario $sc; try_cmd {write_sdf [file join $O ${TOP}_[string range $sc 5 end].sdf]} }
    current_scenario [main_sc]
    try_cmd {write_sdc -output [file join $O ${TOP}_pnr.sdc]}
    set want [list ${TOP}_pnr.v ${TOP}_pnr_pg.v $TOP.def $TOP*.spef* ${TOP}_pnr.sdc]
    foreach c [corners] { lappend want ${TOP}_$c.sdf }
    set gds {}
    # mỗi biến có thể là nhiều file cách nhau dấu cách (EDK: 1 GDS mỗi macro SRAM)
    foreach k {GDS_STD GDS_SRAM} { set gds [concat $gds [env_or $k ""]] }
    if {[llength $gds] && [env_or GDS_MAP ""] ne ""} {
        lappend want $TOP.gds
        try_cmd {write_gds -hierarchy all -long_names -layer_map $::env(GDS_MAP) -merge_files $gds [file join $O $TOP.gds]}
    } else { puts "WARNING: GDS_STD/GDS_SRAM/GDS_MAP trống: không xuất GDS" }
    # lệnh xuất hỏng chỉ in WARNING_TRY, file cũ cùng tên vẫn nằm đó: chỉ tính file có nội dung và vừa ghi
    set miss {}
    foreach p $want {
        set new 0
        foreach g [glob -nocomplain -directory $O $p] { if {[file size $g] && [file mtime $g] >= $t0} { set new 1 } }
        if {!$new} { lappend miss $p }
    }

    lassign [die_bbox] lo hi
    set die [expr {([lindex $hi 0]-[lindex $lo 0]) * ([lindex $hi 1]-[lindex $lo 1]) / 1e6}]
    set ndc 0; catch {set ndc [sizeof_collection [get_cells -hier -quiet -filter "ref_name=~DCAP*"]]}
    set sum [join [list \
        "die_mm2=[format %.4f $die] clk_ns=$::PERIOD sram=$::N_SRAM[expr {$::CHIP ? " pad=$::N_PAD+16 nguồn+4 góc" : ""}]" \
        [timing_str] \
        "drc=$d antenna=$a drv=$v lvs=$lvs pg_floating=$fl decap_cells=$ndc   (-1 = không đọc được số, xem reports/signoff/)" \
        "cells=[sizeof_collection [get_cells -hier -filter is_hard_macro==false]] (xem reports/signoff/)"] \n]
    set f [open [file join $RUN summary$::SFX.txt] w]; puts $f $sum; close $f
    puts "SUMMARY [string map {\n { | }} $sum]"
    step_qor signoff 1 0; qor signoff drc $d float $fl area [format %.4f $die]
    # bước cuối: số không đọc được thì không được coi là sạch
    set unread {}
    foreach {k n} [list DRC $d DRV $v LVS $lvs PG $fl] { if {$n < 0} { lappend unread $k } }
    if {$a < 0 && [env_or ANT_RULES ""] ne ""} { lappend unread antenna }
    if {[info exists ::NOPATH]} { lappend unread timing }
    gate signoff [expr {![llength $unread] && ![llength $miss] && [timing_ok] && [drc_ok $d] && [ok0 $a] && [ok0 $v] && [ok0 $lvs] && [ok0 $fl]}] \
        "[timing_str] DRC=$d antenna=$a DRV=$v LVS=$lvs PG_floating=$fl die=[format %.3f $die] mm2[expr {[llength $unread] ? " | không đọc được: $unread, xem tay reports/signoff/" : ""}][expr {[llength $miss] ? " | chưa xuất được: $miss" : ""}]"
}

# ---------------------------------------------------------------- chạy
set i0 [lsearch $STEPS $FROM]; set i1 [lsearch $STEPS $TO]
# chạy lại từ FROM: cổng chặn và tóm tắt cũ từ FROM trở đi hết hiệu lực
foreach st [lrange $STEPS $i0 end] { file delete -force [file join $RUN gate $st$SFX.txt] }
file delete -force [file join $RUN summary$SFX.txt]
if {$i0 > 0} {
    set prev ${TOP}_[lindex $STEPS [expr {$i0-1}]]
    if {[catch {open_lib $LIB; open_block $prev; link_block} e]} { puts "ERROR_STOP: không mở được block $prev, chạy bước trước đó đã: $e"; exit 2 }
    puts "mở $prev"
    set n [sizeof_collection [hard_macros]]
    if {$n != $N_SRAM} { puts "ERROR_STOP: block $prev có $n SRAM, SRAM_SET đang đặt cần $N_SRAM: đặt lại SRAM_SET cho đúng, hoặc chạy lại từ synth"; exit 2 }
    set g [file join $RUN gate [lindex $STEPS [expr {$i0-1}]].txt]
    if {$i0 > 1 && ![file exists $g]} { puts "ERROR_STOP: block $prev là của lần chạy cũ (có bước trước nó vừa chạy lại): chạy lại bước [lindex $STEPS [expr {$i0-1}]] trước"; exit 2 }
    if {[file exists $g]} {
        set f [open $g]; gets $f v; gets $f why; close $f
        if {$v eq "FAIL"} { puts "GATE bước trước đang FAIL ($why): vẫn chạy tiếp vì bạn gọi bước này" }
    }
}
foreach st [lrange $STEPS $i0 $i1] {
    banner "ICC2 $st"
    set R [rdir $st]
    foreach cmd [list "st_$st" "snap $st"] {
        # lỗi Tcl giữa bước: in rõ rồi thoát mã 2, không rơi về dấu nhắc tool. SMOKE: đi tiếp để dò hết các bước trong một lần
        if {[catch $cmd e]} { puts "ERROR_STOP: bước $st: $e"; if {!$SMOKE} { exit 2 } }
    }
}
puts "ICC2 DONE"
exit
