# Buoc 2: noi nguon tu pad vao luoi loi, dat 60 o tie, di day pad <-> loi, roi do. Mo thu_pad1, luu thu_pad2.
set P0 [pwd]; set T0 [clock seconds]
set h [open scripts/icc2_pnr.tcl]; set src [read $h]; close $h
set src [string range $src 0 [expr {[string first "\nset i0 " $src]-1}]]
eval [string map [list {[file dirname [info script]]} $P0/scripts] $src]
set R $P0/runs_chip/reports/pad2; file mkdir $R
proc bbox_of {o} { if {[string match _sel* $o] == 0} { set o [get_cells $o] }; return [join [get_attribute $o bbox]] }
proc P {s} { puts "KQ [expr {([clock seconds]-$::T0)/60}]ph $s" }
proc dung {s} { puts "KQ DUNG $s"; exit 1 }
proc luu {b} { first_ok "save_block -as $b -force" "save_block -as $b"; P "da luu $b" }
proc chu_nhat {net layer x0 y0 x1 y1} {
    set b [list [list $x0 $y0] [list $x1 $y1]]
    first_ok {create_shape -shape_type rect -layer $layer -boundary $b -net [get_nets $net] -shape_use stripe} \
        {create_shape -shape_type rect -layer $layer -boundary $b -net [get_nets $net]}
}
# So do rieng cua thu vien pad khong co trong repo. Tu lap tools/pad/pad_rieng.tcl theo LEF cua ban, gom:
#   set FS {...}      ;# be ngang cac o FILLER, don vi 0,1 um, lon truoc nho sau
#   array set RAY {VDD {{d0 d1} {d2 d3}} VSS {{d4 d5} {d6 d7}}}   ;# thanh M5 trong pad: khoang cach toi mep loi (um)
source $P0/tools/pad/pad_rieng.tcl
set LOI 0
if {[catch {
open_lib $P0/runs_chip/pad.nlib; open_block thu_pad1; link_block
lassign [join [die_bbox]] x0 y0 x1 y1
set a0 [expr {$x0+340}]; set b0 [expr {$y0+340}]; set a1 [expr {$x1-340}]; set b1 [expr {$y1-340}]
P "mo xong, go filler loi"
unfill_all

# --- cong chip: dat chan cong ngay tren mieng han day (PADIO, lop MRDL) cua pad
set cu 0; set moi 0
foreach_in_collection c [get_cells pad_*] {
    set port [get_ports -of_objects [get_nets n_[get_attribute $c name]]]
    set t [get_terminals -quiet -of_objects $port]
    if {[sizeof_collection $t]} { incr cu; remove_terminals $t }
    lassign [bbox_of [get_pins [get_attribute $c name]/PADIO]] u v w z
    set b [list [list $u $v] [list $w $z]]
    first_ok {create_terminal -port $port -layer MRDL -boundary $b} {create_terminal -of_objects $port -layer MRDL -boundary $b}
    incr moi
}
P "chan cong: dat $moi, go $cu chan cu"
if {$moi < $N_PAD} { dung "chi thay $moi/$N_PAD pad tin hieu" }

# --- nguon: thanh VDD/VSS trong pad nam tren M5, vi tri o RAY. Keo dai chinh cac dai M7/M8 cua luoi loi ra toi thanh do.
set SAU [expr {max([lindex $RAY(VDD) end 1],[lindex $RAY(VSS) end 1])+0.5}]   ;# be sau vung dat via
lassign [pg_drc $R/pg_truoc.rpt] n0 nen
foreach net {VDD VSS} {
    set SH(M7) {}; set SH(M8) {}
    foreach_in_collection s [get_shapes -of_objects [get_nets $net]] {
        set l [get_attribute $s layer_name]
        if {$l in {M7 M8}} { lappend SH($l) [bbox_of $s] }
    }
    foreach side {left right bottom top} {
        set c [get_cells "pad_* pwr_*"]; set t0 1e9; set t1 -1e9
        foreach_in_collection p $c {
            lassign [bbox_of $p] u v w z
            switch $side {
                left   { set ok [expr {abs($u-$x0)<1 && $w-$u>200}]; set r [list $v $z] }
                right  { set ok [expr {abs($w-$x1)<1 && $w-$u>200}]; set r [list $v $z] }
                bottom { set ok [expr {abs($v-$y0)<1 && $z-$v>200}]; set r [list $u $w] }
                top    { set ok [expr {abs($z-$y1)<1 && $z-$v>200}]; set r [list $u $w] }
            }
            if {$ok} { set t0 [expr {min($t0,[lindex $r 0])}]; set t1 [expr {max($t1,[lindex $r 1])}] }
        }
        set t0 [expr {$t0+2}]; set t1 [expr {$t1-2}]   ;# lui 2 um, khong sat filler
        foreach d $RAY($net) {
            lassign $d d0 d1
            switch $side {
                left   { chu_nhat $net M5 [expr {$x0+$PAD_H-$d1}] $t0 [expr {$x0+$PAD_H-$d0}] $t1 }
                right  { chu_nhat $net M5 [expr {$x1-$PAD_H+$d0}] $t0 [expr {$x1-$PAD_H+$d1}] $t1 }
                bottom { chu_nhat $net M5 $t0 [expr {$y0+$PAD_H-$d1}] $t1 [expr {$y0+$PAD_H-$d0}] }
                top    { chu_nhat $net M5 $t0 [expr {$y1-$PAD_H+$d0}] $t1 [expr {$y1-$PAD_H+$d1}] }
            }
        }
        set d [lindex $RAY($net) 1 1]; set k 0
        set lop [expr {$side in {left right} ? "M7" : "M8"}]
        foreach s [lsort -unique $SH($lop)] {
            lassign $s u v w z
            switch $side {
                left   { if {$w-$u>100 && $u<$a0+15 && $v>$t0 && $z<$t1} { chu_nhat $net M7 [expr {$x0+$PAD_H-$d}] $v [expr {$u+1}] $z; incr k } }
                right  { if {$w-$u>100 && $w>$a1-15 && $v>$t0 && $z<$t1} { chu_nhat $net M7 [expr {$w-1}] $v [expr {$x1-$PAD_H+$d}] $z; incr k } }
                bottom { if {$z-$v>100 && $v<$b0+15 && $u>$t0 && $w<$t1} { chu_nhat $net M8 $u [expr {$y0+$PAD_H-$d}] $w [expr {$v+1}]; incr k } }
                top    { if {$z-$v>100 && $z>$b1-15 && $u>$t0 && $w<$t1} { chu_nhat $net M8 $u [expr {$z-1}] $w [expr {$y1-$PAD_H+$d}]; incr k } }
            }
        }
        if {$k == 0} { dung "canh $side: khong thay dai $lop nao cua $net cham toi vong nguon" }
        switch $side {
            left   { set b [list [list [expr {$x0+$PAD_H-$SAU}] $t0] [list [expr {$x0+$PAD_H}] $t1]] }
            right  { set b [list [list [expr {$x1-$PAD_H}] $t0] [list [expr {$x1-$PAD_H+$SAU}] $t1]] }
            bottom { set b [list [list $t0 [expr {$y0+$PAD_H-$SAU}]] [list $t1 [expr {$y0+$PAD_H}]]] }
            top    { set b [list [list $t0 [expr {$y1-$PAD_H}]] [list $t1 [expr {$y1-$PAD_H+$SAU}]]] }
        }
        set v0 [sizeof_collection [get_vias -quiet -of_objects [get_nets $net]]]
        first_ok {create_pg_vias -nets $net -from_layers M5 -to_layers $lop -within_bbox $b -drc no_check} \
            {create_pg_vias -nets $net -from_layers $lop -to_layers M5 -within_bbox $b -allow_parallel_objects}
        P "nguon $net canh $side: $k dai $lop, [expr {[sizeof_collection [get_vias -quiet -of_objects [get_nets $net]]]-$v0}] cum via"
    }
}
pg_connect
lassign [pg_drc $R/pg_sau.rpt $nen] n1 - loai
P "DRC nguon them do noi pad: $n1 $loai"
redirect $R/pg_loi.rpt {check_pg_connectivity -nets {VDD VSS}}
P "treo nguon loi: cell=[num_in $R/pg_loi.rpt {Number of floating std cells:\s*(\d+)}] SRAM=[num_in $R/pg_loi.rpt {Number of floating hard macros:\s*(\d+)}] pad=[num_in $R/pg_loi.rpt {Number of floating I/O pads:\s*(\d+)}] day=[num_in $R/pg_loi.rpt {Number of floating wires:\s*(\d+)}]"

# --- o tie: trong loi, gan pad cua no nhat
foreach_in_collection c [get_cells pad_*] {
    lassign [bbox_of $c] u v w z; set m [expr {($u+$w)/2}]; set n [expr {($v+$z)/2}]
    set_cell_location -coordinates [list [expr {min(max($m,$a0+20),$a1-20)}] [expr {min(max($n,$b0+20),$b1-20)}]] tie_[get_attribute $c name]
}
legalize_placement -cells [get_cells tie_pad_*]
pg_connect
set xa 0
foreach_in_collection c [get_cells tie_pad_*] {
    lassign [bbox_of $c] u v w z
    if {$u<$a0 || $v<$b0 || $w>$a1 || $z>$b1} { incr xa }
}
P "dat [sizeof_collection [get_cells tie_pad_*]] o tie, nam ngoai loi: $xa"

# --- di day
P "bat dau di day"
first_ok {route_eco -reroute modified_nets_first_then_others} {route_eco}
try_cmd {route_detail -incremental true -max_number_iterations 20}
luu thu_pad2
lassign [route_check pad2] d a
P "di day: DRC=$d antenna=$a"
P "DRV=[drv_count pad2]"
redirect $R/lvs.rpt {check_lvs -max_errors 2000}
P "LVS=[num_in $R/lvs.rpt {Total number of (?:short|open|floating)[^\n]*?(?:is|=|:)\s*(\d+)} 2]"
update_timing -full
P "timing: [timing_str]"
foreach {t f} {max setup min hold} {
    redirect $R/$f.rpt {report_timing -delay_type $t -max_paths 5 -path_type full_clock -nets -capacitance}
}

# CHUA LAM: VDDIO can mien nguon rieng khai tu dau flow (UPF); them sau khi da co mien mac dinh thi tool tu choi.
} e]} { puts "KQ LOI $e"; puts [string range $::errorInfo 0 1500]; set LOI 1 }
P [expr {$LOI ? "HONG" : "PAD2_OK"}]
exit
