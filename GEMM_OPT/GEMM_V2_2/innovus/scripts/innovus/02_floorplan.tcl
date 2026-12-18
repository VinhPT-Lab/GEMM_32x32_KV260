# 02_floorplan.tcl - khung và chân giống macro row_v1 của OpenLane
#   khung : tỉ lệ cao/rộng ASPECT (row dài, dẹt), mật độ core K(UTIL)
#   chân  : giống pin_order.cfg của gen_openlane_files.py
#     trên : theo từng cột PE j: i_partial_sum_vector[21j..21j+20], i_weight_matrix[8j..8j+7]
#     dưới : o_partial_sum_vector cùng thứ tự -> psum cột j trên/dưới gần thẳng hàng
#     trái : feature, clock, điều khiển
if {$K(MACRO)} {
    # Hợp đồng với chip (pd45_chip/scripts/plan.tcl):
    #  - cao đúng ROW_SITES hàng cell, lẻ: row đặt ở hàng chẵn của chip, khe 1 hàng giữa hai row
    #  - lề 0: khung = core, không phí diện tích viền
    #  - 32 cột rộng cp; chân psum vào (trên) và ra (dưới) cùng toạ độ x, weight ở trên, Metal4
    #  - sọc nguồn Metal4 ở biên mỗi 4 cột, chân bắt đầu sau PIN_OFF để không đè sọc
    if {![info exists ::env(TECH_TCL)]} { error "ERROR_STOP: chế độ macro cần TECH_TCL (pd45_chip/run_chip.sh tự đặt)" }
    source $::env(TECH_TCL)
    set ROW_SITES 19
    set ML [lindex $TECH(layers) 3]
    set MP $TECH(pitch,$ML)
    set PIN_STEP [expr {2*$MP}]
    set PIN_OFF [expr {0.2 + 2*$STRIPE_WIDTH + $STRIPE_SPACING + 1.0}]
    set cell_area 0.0
    foreach a [get_db insts .area] { set cell_area [expr {$cell_area + $a}] }
    set H [expr {$ROW_SITES * $TECH(site_h)}]
    set g [expr {2*$TECH(site_w)}]
    set cp [expr {ceil($cell_area / ($K(UTIL) * $H) / 32.0 / $g) * $g}]
    set cp [expr {max($cp, ceil(($PIN_OFF + 29*$PIN_STEP + 1.0) / $g) * $g)}]
    set W [expr {32 * $cp}]
    puts "MACRO row: cell_area=$cell_area um2 util=$K(UTIL) -> W=$W H=$H cp=$cp"
    create_floorplan -site $TECH(site) -core_size [list $W $H 0 0 0 0]
    set f [open [file join $RUN out macro.txt] w]
    puts $f "W=$W\nH=$H\ncp=$cp\nrow_sites=$ROW_SITES\ncell_area=$cell_area\nutil=$K(UTIL)"
    close $f
} else {
create_floorplan -core_density_size $ASPECT $K(UTIL) $CORE_MARGIN $CORE_MARGIN $CORE_MARGIN $CORE_MARGIN
}

set PSW 21; set DW 8; set NCOL 32
set top {}; set bot {}
for {set j 0} {$j < $NCOL} {incr j} {
    for {set b 0} {$b < $PSW} {incr b} {
        lappend top "i_partial_sum_vector\[[expr {$PSW*$j+$b}]\]"
        lappend bot "o_partial_sum_vector\[[expr {$PSW*$j+$b}]\]"
    }
    for {set b 0} {$b < $DW} {incr b} {
        lappend top "i_weight_matrix\[[expr {$DW*$j+$b}]\]"
    }
}
set left {}
foreach p [get_db ports .name] {
    if {[lsearch -exact $top $p] < 0 && [lsearch -exact $bot $p] < 0} { lappend left $p }
}
if {$K(MACRO)} {
    proc track_x {x} { global MP TECH ML; set o $TECH(offset,$ML); return [format %.4f [expr {$o + round(($x - $o)/$MP)*$MP}]] }
    for {set j 0} {$j < $NCOL} {incr j} {
        for {set b 0} {$b < $PSW + $DW} {incr b} {
            set x [track_x [expr {$j*$cp + $PIN_OFF + $b*$PIN_STEP}]]
            if {$b < $PSW} {
                set pins [list [list "i_partial_sum_vector\[[expr {$PSW*$j+$b}]\]" Top $H] [list "o_partial_sum_vector\[[expr {$PSW*$j+$b}]\]" Bottom 0]]
            } else {
                set pins [list [list "i_weight_matrix\[[expr {$DW*$j+$b-$PSW}]\]" Top $H]]
            }
            foreach p $pins {
                lassign $p name side y
                first_ok \
                    {edit_pin -pin $name -assign [list $x $y] -layer $ML -side $side -fixed_pin 1 -snap track} \
                    {edit_pin -pin $name -assign [list $x $y] -layer $ML -side $side -fixed_pin 1} \
                    {edit_pin -pin $name -assign $x $y -layer $ML -side $side -fixed_pin 1}
            }
        }
    }
    first_ok {edit_pin -pin $left -side Left -layer $PIN_LAYER_H -spread_type side -fix_overlap 1 -fixed_pin 1} \
             {edit_pin -pin $left -side Left -layer $PIN_LAYER_H -spread_type side -fix_overlap 1}
} elseif {$PIN_LAYER_V ne "" && $PIN_LAYER_H ne ""} {
    # trên: trái -> phải; dưới: cũng trái -> phải (ngược chiều kim đồng hồ) để cột j thẳng hàng
    try_cmd {edit_pin -pin $top  -side Top    -layer $PIN_LAYER_V -spread_type side -spread_direction clockwise        -fix_overlap 1}
    try_cmd {edit_pin -pin $bot  -side Bottom -layer $PIN_LAYER_V -spread_type side -spread_direction counterclockwise -fix_overlap 1}
    try_cmd {edit_pin -pin $left -side Left   -layer $PIN_LAYER_H -spread_type side -fix_overlap 1}
} else {
    skip "PIN_LAYER_H/V trống: để Innovus tự đặt chân"
}

if {$ENDCAP_CELL ne ""}  { try_cmd {add_endcaps -prefix ENDCAP -cell $ENDCAP_CELL} }
if {$WELLTAP_CELL ne ""} { try_cmd {add_well_taps -cell $WELLTAP_CELL -cell_interval $WELLTAP_PITCH -prefix WELLTAP} }
try_cmd {check_floorplan -out_file [file join $RUN rpt floorplan.rpt]}
