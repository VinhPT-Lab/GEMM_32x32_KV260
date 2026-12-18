# =============================================================================
# plan.tcl - hình học chip, thuần Tcl (chạy được bằng tclsh để kiểm trước).
#   chip_plan row_w row_h std_area  -> điền mảng PLAN, kiểm chồng lấn, trả về số pad mỗi cạnh
#
#   Bố cục theo luồng dữ liệu (toạ độ so với góc dưới trái của core):
#     trên  : 4 RAM weight      -> weight đi xuống đỉnh mảng
#     trái  : 4 RAM feature     -> feature đi sang phải qua thanh ghi lệch hàng (kênh CHAN)
#     giữa  : 32 PE row chồng dọc, row 0 trên cùng, khe 1 hàng cell giữa hai row
#     dưới  : vùng cell (lệch cột, cộng dồn, gemm_io) rồi CFG(acc_rams) RAM accumulator
#   Cạnh die = core + 2*(góc pad + vùng ring). Không đủ chỗ cho pad thì nới core (pad-limited).
# =============================================================================
proc snap {v g} { return [expr {ceil($v/$g - 1e-9)*$g}] }

proc chip_plan {row_w row_h std_area} {
    global TECH RAM PAD CFG PLAN
    array unset PLAN
    set sw $TECH(site_w); set sh $TECH(site_h)
    lassign $RAM(GEMM_RAM_64X512) fw fh
    lassign $RAM(GEMM_RAM_64X256) aw ah
    lassign $RAM(GEMM_RAM_64X256W) ww wh
    set G $CFG(edge); set GM $CFG(halo); set CH $CFG(chan)
    set rows [expr {round($row_h/$sh)}]
    if {$rows % 2 != 1} { error "ERROR_STOP: row cao $rows hàng cell, phải lẻ (xem ROW_SITES)" }
    set pitch [expr {($rows + 1)*$sh}]
    set Ha [expr {32*$pitch - $sh}]

    # mỗi macro làm tròn theo lưới site tính từ cạnh ĐÃ làm tròn của macro trước (khe luôn >= GM)
    set acc {}; set x [snap $G $sw]; set acc_y [snap $G $sh]
    for {set k 0} {$k < $CFG(acc_rams)} {incr k} { lappend acc $x; set x [snap [expr {$x + $aw + $GM}] $sw] }
    set acc_right [expr {[lindex $acc end] + $aw}]
    set acc_top [expr {$acc_y + $ah}]
    set feat {}; set y [snap [expr {$acc_top + $GM}] $sh]; set fx [snap $G $sw]
    for {set k 0} {$k < 4} {incr k} { lappend feat $y; set y [snap [expr {$y + $fh + $GM}] $sh] }
    set feat_top [expr {[lindex $feat end] + $fh}]
    set xa [snap [expr {$fx + $fw + $GM + $CH}] $sw]
    set wx {}; set x $xa
    for {set k 0} {$k < 4} {incr k} { lappend wx $x; set x [snap [expr {$x + $ww + $GM}] $sw] }
    set core_w [snap [expr {max($acc_right, $xa + $row_w, [lindex $wx end] + $ww) + $G}] $sw]
    # vùng cell dưới mảng: đủ để cả chip đạt mật độ cell CFG(std_util). Phần không đặt được cell = RAM kèm halo
    # + cả khối mảng kèm halo (blockage cứng blk_array phủ luôn khe giữa các row), không chỉ 32 row
    set fixed [expr {$CFG(acc_rams)*($aw+$GM)*($ah+$GM) + 4*($ww+$GM)*($wh+$GM) + 4*($fw+$GM)*($fh+$GM) + ($row_w+$GM)*($Ha+$GM)}]
    set need [expr {$std_area / $CFG(std_util)}]
    set above [expr {$Ha + $GM + $wh + $G}]
    set Hd [expr {max($CFG(deskew_min), ($need + $fixed)/$core_w - $acc_top - $GM - $above)}]
    set ya [snap [expr {$acc_top + $GM + $Hd}] [expr {2*$sh}]]
    set wy [snap [expr {$ya + $Ha + $GM}] $sh]
    set core_h [snap [expr {max($wy + $wh, $feat_top) + $G}] $sh]

    # pad: 4 cạnh, mỗi cạnh tín hiệu + nguồn; nới core nếu cạnh không đủ dài
    set nsig [llength $CFG(signals)]
    set per_side_pwr [expr {2*$CFG(core_pwr_pairs) + 2*$CFG(io_pwr_pairs)}]
    set n_side [expr {int(ceil(double($nsig)/4)) + $per_side_pwr}]
    set zone [expr {$PAD(corner_s) + $CFG(ring_zone)}]
    set need_side [expr {$n_side*$PAD(w) - 2*$CFG(ring_zone)}]
    set PLAN(pad_limited) 0
    if {$core_w < $need_side} { set core_w [snap $need_side $sw]; set PLAN(pad_limited) 1 }
    if {$core_h < $need_side} { set core_h [snap $need_side $sh]; set PLAN(pad_limited) 1 }
    # lề die->core là bội của lưới site để toạ độ tuyệt đối vẫn nằm trên lưới
    set m [snap $zone [expr {$sh*10}]]
    set PLAN(die) [list [expr {$core_w + 2*$m}] [expr {$core_h + 2*$m}]]
    set PLAN(core) [list $m $m [expr {$m + $core_w}] [expr {$m + $core_h}]]
    set PLAN(margin) $m
    set PLAN(Hd) $Hd
    set PLAN(std_area) $std_area

    set M {}
    for {set k 0} {$k < $CFG(acc_rams)} {incr k} { lappend M [list acc$k GEMM_RAM_64X256 [expr {$m + [lindex $acc $k]}] [expr {$m + $acc_y}] $aw $ah R0] }
    for {set k 0} {$k < 4} {incr k} {
        lappend M [list feat$k GEMM_RAM_64X512 [expr {$m + $fx}] [expr {$m + [lindex $feat $k]}] $fw $fh R0]
        # MX: lật dọc, chân (cạnh trên của RAM) quay xuống đỉnh mảng -> dây weight ngắn
        lappend M [list wgt$k GEMM_RAM_64X256W [expr {$m + [lindex $wx $k]}] [expr {$m + $wy}] $ww $wh MX]
    }
    for {set r 0} {$r < 32} {incr r} {
        lappend M [list row$r ProcessingElementRow [expr {$m + $xa}] [expr {$m + $ya + (31 - $r)*$pitch}] $row_w $row_h R0]
    }
    set PLAN(macros) $M
    set PLAN(array) [list [expr {$m + $xa}] [expr {$m + $ya}] [expr {$m + $xa + $row_w}] [expr {$m + $ya + $Ha}]]

    # pad slot: trái (trên->dưới), trên (trái->phải), phải (trên->dưới), dưới (phải->trái)
    lassign $PLAN(die) dw dh
    set c $PAD(corner_s); set ph $PAD(h); set pw $PAD(w)
    set slots {}; set s 0
    foreach side {left top right bottom} {
        set kinds {}
        set nsig_here [expr {min($nsig - $s, int(ceil(double($nsig)/4)))}]
        # nguồn rải đều giữa các pad tín hiệu
        set pwr [concat [lrepeat $CFG(core_pwr_pairs) vdd vss] [lrepeat $CFG(io_pwr_pairs) vddio vssio]]
        set total [expr {$nsig_here + [llength $pwr]}]
        set every [expr {double($total)/[llength $pwr]}]
        set pi 0
        for {set i 0} {$i < $total} {incr i} {
            if {$pi < [llength $pwr] && $i >= int($pi*$every + $every/2)} { lappend kinds [lindex $pwr $pi]; incr pi } \
            else { lappend kinds sig:[lindex $CFG(signals) $s]; incr s }
        }
        set len [expr {($side eq "left" || $side eq "right") ? $dh - 2*$c : $dw - 2*$c}]
        set step [expr {$len / $total}]
        for {set i 0} {$i < $total} {incr i} {
            set p [snap [expr {$c + $i*$step + ($step - $pw)/2}] 0.01]
            switch $side {
                left   { set xy [list 0 [expr {$dh - $p - $pw}]] ; set o R270 }
                top    { set xy [list $p [expr {$dh - $ph}]]    ; set o R180 }
                right  { set xy [list [expr {$dw - $ph}] [expr {$dh - $p - $pw}]] ; set o R90 }
                bottom { set xy [list [expr {$dw - $p - $pw}] 0] ; set o R0 }
            }
            lappend slots [list [lindex $kinds $i] $side {*}$xy $o]
        }
    }
    if {$s != $nsig} { error "ERROR_STOP: chỉ xếp được $s / $nsig pad tín hiệu" }
    set PLAN(pads) $slots
    set PLAN(corners) [list [list 0 0 R0] [list [expr {$dw - $c}] 0 R90] [list [expr {$dw - $c}] [expr {$dh - $c}] R180] [list 0 [expr {$dh - $c}] R270]]
    # vùng chỉ có cell (cho sọc Metal4 nối rail Metal1 lên lưới nguồn), toạ độ tuyệt đối
    set R {}
    foreach box [list \
        [list [expr {$fx + $fw + $GM}] [expr {$acc_top + $GM}] [expr {$core_w - $G}] [expr {$ya - $GM}]] \
        [list [expr {$fx + $fw + $GM}] [expr {$ya - $GM}] [expr {$xa - $GM}] [expr {$core_h - $G}]] \
        [list $G [expr {$feat_top + $GM}] [expr {$fx + $fw + $GM}] [expr {$core_h - $G}]] \
        [list [expr {[lindex $wx end] + $ww + $GM}] [expr {$ya + $Ha + $GM}] [expr {$core_w - $G}] [expr {$core_h - $G}]] \
        [list [expr {$xa + $row_w + $GM}] [expr {$ya - $GM}] [expr {$core_w - $G}] [expr {$ya + $Ha + $GM}]]] {
        lassign $box x0 y0 x1 y1
        if {$x1 - $x0 >= 10 && $y1 - $y0 >= 10} { lappend R [list [expr {$m+$x0}] [expr {$m+$y0}] [expr {$m+$x1}] [expr {$m+$y1}]] }
    }
    set PLAN(std_regions) $R
    set PLAN(row_pitch) $pitch
    set PLAN(strap_offset) [expr {fmod($ya + $row_h/2.0, $pitch)}]
    plan_check
    return $n_side
}

# hộp của mọi vật thể; kiểm không chồng lấn và nằm trong khung
proc plan_boxes {} {
    global PLAN PAD CFG
    set b {}
    foreach mc $PLAN(macros) {
        lassign $mc n c x y w h
        lappend b [list $n $x $y [expr {$x+$w}] [expr {$y+$h}] [expr {[string match row* $n] ? 0 : $CFG(halo)/2.0}]]
    }
    foreach p $PLAN(pads) {
        lassign $p k side x y o
        set rot [expr {$o eq "R90" || $o eq "R270"}]
        set w [expr {$rot ? $PAD(h) : $PAD(w)}]; set h [expr {$rot ? $PAD(w) : $PAD(h)}]
        lappend b [list pad:$k $x $y [expr {$x+$w}] [expr {$y+$h}] 0]
    }
    foreach cn $PLAN(corners) {
        lassign $cn x y
        lappend b [list corner $x $y [expr {$x+$PAD(corner_s)}] [expr {$y+$PAD(corner_s)}] 0]
    }
    return $b
}
proc plan_check {} {
    global PLAN CFG
    lassign $PLAN(die) dw dh
    lassign $PLAN(core) cx0 cy0 cx1 cy1
    set b [plan_boxes]
    foreach x $b {
        lassign $x n x0 y0 x1 y1
        if {$x0 < -1e-6 || $y0 < -1e-6 || $x1 > $dw+1e-6 || $y1 > $dh+1e-6} { error "ERROR_STOP: $n ra ngoài die" }
        if {![string match pad:* $n] && $n ne "corner" && ($x0 < $cx0-1e-6 || $y0 < $cy0-1e-6 || $x1 > $cx1+1e-6 || $y1 > $cy1+1e-6)} {
            error "ERROR_STOP: $n ra ngoài core ($x0 $y0 $x1 $y1)"
        }
    }
    for {set i 0} {$i < [llength $b]} {incr i} {
        lassign [lindex $b $i] n x0 y0 x1 y1 h
        for {set j [expr {$i+1}]} {$j < [llength $b]} {incr j} {
            lassign [lindex $b $j] m u0 v0 u1 v1 k
            set e [expr {$h + $k - 1e-6}]
            if {$x0 < $u1+$e && $u0 < $x1+$e && $y0 < $v1+$e && $v0 < $y1+$e} { error "ERROR_STOP: $n chồng lên $m" }
        }
    }
    # mật độ cell tính độc lập từ toạ độ đã đặt: core trừ RAM kèm halo, trừ cả khối mảng kèm halo (blockage cứng).
    # Phần trống còn lại (>= 1 - CFG(std_util)) dành cho buffer CTS, sửa hold, ECO, decap, filler.
    set GM $CFG(halo); set blocked 0
    foreach mac $PLAN(macros) {
        lassign $mac n c x y w h
        if {![string match row* $n]} { set blocked [expr {$blocked + ($w+$GM)*($h+$GM)}] }
    }
    lassign $PLAN(array) ax0 ay0 ax1 ay1
    set blocked [expr {$blocked + ($ax1-$ax0+$GM)*($ay1-$ay0+$GM)}]
    set PLAN(util) [expr {$PLAN(std_area) / (($cx1-$cx0)*($cy1-$cy0) - $blocked)}]
    if {$PLAN(util) > $CFG(std_util) + 0.02} { error "ERROR_STOP: mật độ cell [format %.2f $PLAN(util)] vượt mục tiêu $CFG(std_util): không đủ chỗ cho buffer/ECO/decap/filler" }
    # vùng chỉ có cell không được đè lên macro (sọc Metal4 của vùng này sẽ cắt qua macro) hay lên nhau (sọc kép)
    set rb {}; foreach r $PLAN(std_regions) { lappend rb [concat region $r] }
    foreach r $PLAN(std_regions) {
        lassign $r x0 y0 x1 y1
        set rb [lrange $rb 1 end]
        foreach x [concat $b $rb] {
            lassign $x n u0 v0 u1 v1
            if {$x0 < $u1-1e-6 && $u0 < $x1-1e-6 && $y0 < $v1-1e-6 && $v0 < $y1-1e-6} { error "ERROR_STOP: vùng cell $r đè lên $n" }
        }
    }
}

proc plan_svg {path} {
    global PLAN
    lassign $PLAN(die) dw dh
    set s [expr {800.0/max($dw,$dh)}]
    set f [open $path w]
    puts $f "<svg xmlns='http://www.w3.org/2000/svg' width='[expr {int($dw*$s)+20}]' height='[expr {int($dh*$s)+20}]' font-family='sans-serif' font-size='9'>"
    puts $f "<rect x='10' y='10' width='[expr {$dw*$s}]' height='[expr {$dh*$s}]' fill='#fafafa' stroke='#333'/>"
    lassign $PLAN(core) a b c d
    puts $f "<rect x='[expr {10+$a*$s}]' y='[expr {10+($dh-$d)*$s}]' width='[expr {($c-$a)*$s}]' height='[expr {($d-$b)*$s}]' fill='#fff' stroke='#999' stroke-dasharray='4'/>"
    foreach x [plan_boxes] {
        lassign $x n x0 y0 x1 y1
        set col [expr {[string match row* $n] ? "#9ecae1" : [string match pad:sig* $n] ? "#fdd49e" : [string match pad:* $n] ? "#c7e9c0" : $n eq "corner" ? "#ddd" : "#bcbddc"}]
        puts $f "<rect x='[expr {10+$x0*$s}]' y='[expr {10+($dh-$y1)*$s}]' width='[expr {($x1-$x0)*$s}]' height='[expr {($y1-$y0)*$s}]' fill='$col' stroke='#555' stroke-width='0.3'/>"
        if {[regexp {^(acc|feat|wgt)} $n] || $n in {row0 row31}} {
            puts $f "<text x='[expr {12+$x0*$s}]' y='[expr {10+($dh-$y1)*$s+10}]'>$n</text>"
        }
    }
    puts $f "</svg>"
    close $f
}
