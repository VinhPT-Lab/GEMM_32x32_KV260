# Buoc 1: noi die cua loi da PASS, them 60 pad tin hieu + 16 pad nguon + 4 goc + filler. Chua di day.
# Chay trong pd32_icc2: fc_shell -f tools/pad/xep_pad.tcl. Can runs_chip/pad.nlib la BAN SAO thu vien thiet ke cua loi; doi BLOCK_LOI theo ten block cua ban.
set BLOCK_LOI thu_sach5
set P0 [pwd]; set T0 [clock seconds]
set h [open scripts/icc2_pnr.tcl]; set src [read $h]; close $h
set src [string range $src 0 [expr {[string first "\nset i0 " $src]-1}]]
eval [string map [list {[file dirname [info script]]} $P0/scripts] $src]
# get_attribute can collection, cac ham san co dua vao ten cell
proc bbox_of {o} { if {[catch {sizeof_collection $o}]} { set o [get_cells $o] }; return [join [get_attribute $o bbox]] }
proc P {s} { puts "KQ [expr {([clock seconds]-$::T0)/60}]ph $s" }
proc dung {s} { puts "KQ DUNG $s"; exit 1 }
# So do rieng cua thu vien pad khong co trong repo. Tu lap tools/pad/pad_rieng.tcl theo LEF cua ban, gom:
#   set FS {...}      ;# be ngang cac o FILLER, don vi 0,1 um, lon truoc nho sau
#   array set RAY {VDD {{d0 d1} {d2 d3}} VSS {{d4 d5} {d6 d7}}}   ;# thanh M5 trong pad: khoang cach toi mep loi (um)
source $P0/tools/pad/pad_rieng.tcl
file mkdir $P0/thu
set LOI 0
if {[catch {
open_lib $P0/runs_chip/pad.nlib
first_ok {set_ref_libs -library [current_lib] -ref_libs [ref_libs]} {set_ref_libs -add [pad_ndm]}
open_block $BLOCK_LOI; link_block
P "mo xong: SRAM=[sizeof_collection [hard_macros]]"
set sram0 [bbox_of [index_collection [hard_macros] 0]]
lassign [join [die_bbox]] a0 b0 a1 b1

# --- noi die: le trai/duoi 340 um, le phai/tren lam tron toi 0,1 um de filler lap vua khit
set x0 [expr {$a0-340.0}]; set y0 [expr {$b0-340.0}]
set x1 [expr {ceil(($a1+340.0)*10)/10}]; set y1 [expr {ceil(($b1+340.0)*10)/10}]
set bd [list [list $x0 $y0] [list $x1 $y0] [list $x1 $y1] [list $x0 $y1]]
first_ok {set_attribute [current_block] boundary $bd} \
    {initialize_floorplan -control_type die -boundary $bd -keep_all}
lassign [join [die_bbox]] p q r s
if {abs($p-$x0)+abs($q-$y0)+abs($r-$x1)+abs($s-$y1) > 0.01} { dung "die chua noi duoc: $p $q $r $s" }
if {[bbox_of [index_collection [hard_macros] 0]] ne $sram0} { dung "SRAM bi doi cho khi noi die" }
P "die moi: [format %.1f [expr {$x1-$x0}]] x [format %.1f [expr {$y1-$y0}]] um = [format %.3f [expr {($x1-$x0)*($y1-$y0)/1e6}]] mm2"

# --- them pad vao netlist
create_net -power VDDIO; create_net -ground VSSIO
set k 0
dict for {side ps} $PAD_SIDES {
    set sfx [expr {$side in {left right} ? "_EW" : "_NS"}]; set ten($side) {}
    foreach p $ps {
        if {$p in {VDD VSS IOVDD IOVSS}} { lappend ten($side) [pad_of $side $p]; continue }
        set port [get_ports $p]; set net [get_nets -of_objects $port]
        if {[sizeof_collection $port] != 1 || [sizeof_collection $net] != 1} { dung "cong $p: port=[sizeof_collection $port] net=[sizeof_collection $net]" }
        set vao [expr {[get_attribute $port direction] eq "in"}]
        set c pad_[string map {[ _ ] {}} $p]
        create_cell $c [get_lib_cells */[expr {$vao ? "I1025" : "D8I1025"}]$sfx]
        catch {remove_terminals [get_terminals -quiet -of_objects $port]}
        disconnect_net -net $net $port
        create_net n_$c
        connect_net -net [get_nets n_$c] $port
        connect_net -net [get_nets n_$c] [get_pins $c/PADIO]
        connect_net -net $net [get_pins $c/[expr {$vao ? "DOUT" : "DIN"}]]
        create_cell tie_$c [get_lib_cells */TIEH_RVT]
        create_net e_$c
        connect_net -net [get_nets e_$c] [get_pins -of_objects [get_cells tie_$c] -filter "direction==out"]
        connect_net -net [get_nets e_$c] [get_pins $c/[expr {$vao ? "R_EN" : "EN"}]]
        lappend ten($side) $c; incr k
    }
}
if {$k != $N_PAD} { dung "chi them duoc $k/$N_PAD pad tin hieu" }
P "them $k pad tin hieu, 16 pad nguon"

# --- dat pad: LEF cho thay _EW o R0 co chan loi ben trai (canh phai), _NS o R0 co chan loi phia tren (canh duoi)
array set PAD_OR {right R0 left R180 bottom R0 top R180}
set cx [expr {($x0+$x1)/2}]; set cy [expr {($y0+$y1)/2}]
set nf 0
proc filler {side t d} {   ;# t, d tinh bang 0,1 um
    global x0 y0 x1 y1 FS nf PAD_H
    while {$d > 0} {
        foreach f $FS { if {$f <= $d} break }
        set c iofil_[incr nf]; create_cell $c [get_lib_cells */FILLER[expr {$f == 1 ? "01" : $f/10}]]
        set u [expr {$t/10.0}]
        switch $side {
            right  { place_at $c [expr {$x1-$PAD_H}] [expr {$y0+$u}] R0 }
            left   { place_at $c $x0 [expr {$y0+$u}] R180 }
            top    { place_at $c [expr {$x0+$u}] [expr {$y1-$PAD_H}] R90 }
            bottom { place_at $c [expr {$x0+$u}] $y0 R270 }
        }
        incr t $f; incr d -$f
    }
}
foreach side {bottom right top left} {
    place_side $side $ten($side) $x0 $y0 $x1 $y1
    set sig [lindex [lsearch -all -inline -not -regexp $ten($side) {^pwr_}] 0]
    if {[pad_faces_core $sig $side $cx $cy] == 0} { dung "pad canh $side quay nguoc" }
    lassign [bbox_of [get_cells [lindex $ten($side) 0]]] u v
    lassign [bbox_of [get_cells [lindex $ten($side) end]]] - - w z
    if {$side in {bottom top}} { set d0 [expr {$u-$x0}]; set d1 [expr {$w-$x0}]; set L [expr {$x1-$x0}] } \
    else { set d0 [expr {$v-$y0}]; set d1 [expr {$z-$y0}]; set L [expr {$y1-$y0}] }
    filler $side [expr {round($PAD_H*10)}] [expr {round(($d0-$PAD_H)*10)}]
    filler $side [expr {round($d1*10)}] [expr {round($L*10)-round($PAD_H*10)-round($d1*10)}]
}
# goc: o R0 rail nam o goc tren-trai cua o, tuc o goc duoi-phai cua die
set k 0
foreach {x y o} [list [expr {$x1-$PAD_H}] $y0 R0  [expr {$x1-$PAD_H}] [expr {$y1-$PAD_H}] R90  $x0 [expr {$y1-$PAD_H}] R180  $x0 $y0 R270] {
    create_cell corner_[incr k] [get_lib_cells */CORNER]; place_at corner_$k $x $y $o
}
set all [get_cells {pad_* pwr_* corner_* iofil_*}]
set_attribute $all physical_status fixed
P "dat xong: [sizeof_collection $all] o trong vong pad, filler $nf"

# --- kiem: tong dien tich phai kin vong, khong o nao chong nhau, rail tung o cham rail o ben
set f [open $P0/thu/pad1_o.txt w]; set dt 0
puts $f "DIE $x0 $y0 $x1 $y1"
foreach_in_collection c $all {
    set b [bbox_of $c]; lassign $b u v w z
    set dt [expr {$dt+($w-$u)*($z-$v)}]
    puts $f "[get_attribute $c name] [get_attribute $c ref_name] $b [get_attribute $c orientation]"
}
close $f
set can [expr {($x1-$x0)*($y1-$y0)-($x1-$x0-2*$PAD_H)*($y1-$y0-2*$PAD_H)}]
P "vong pad: tong dien tich o [format %.1f $dt] / can [format %.1f $can] um2"

pg_connect
foreach c [corners] { current_corner $c; set_volts [lindex $CORNER_DEF($c) 2] }
current_scenario [main_sc]
first_ok {save_block -as thu_pad1 -force} {save_block -as thu_pad1}
P "da luu thu_pad1"
update_timing -full
P "timing (day pad chua di): [timing_str]"
redirect $P0/thu/pad1_clk.rpt {report_timing -from [get_ports in_valid] -path_type full_clock -nets -capacitance -max_paths 1}
redirect $P0/thu/pad1_out.rpt {report_timing -to [all_outputs] -path_type full_clock -nets -capacitance -max_paths 3}
redirect $P0/thu/pad1_pg.rpt {check_pg_connectivity -nets {VDDIO VSSIO}}
} e]} { puts "KQ LOI $e"; puts [string range $::errorInfo 0 1500]; set LOI 1 }
P [expr {$LOI ? "HONG" : "PAD1_OK"}]
exit
