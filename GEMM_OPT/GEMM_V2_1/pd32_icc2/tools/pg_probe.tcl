# pg_probe.tcl - soi lỗi nối chân nguồn SRAM (PGR-599) sau khi GATE pwr FAIL. Chỉ đọc, không sửa block.
#   cd pd32_icc2; fc_shell -f tools/pg_probe.tcl |& tee runs/rpt/pg_probe.txt      (CHIP=1: thêm env CHIP=1)
# Lấy 2 lỗi PGR-599 đầu (1 VSS, 1 VDD) trong log, in mọi hình / via / vùng cấm / cell trong 3 um quanh chân đó.
source [file join [file dirname [info script]] .. scripts common.tcl]
set log [file join $RUN log icc2.log]
set f [open $log]; set t [read $f]; close $f
set re {instance (\S+) pin (VDD|VSS) pin bbox \(([-\d.]+) ([-\d.]+)\)\(([-\d.]+) ([-\d.]+)\)}
set hits {}
foreach net {VSS VDD} { foreach {- i p x1 y1 x2 y2} [regexp -all -inline -- $re $t] { if {$p eq $net} { lappend hits [list $i $p $x1 $y1 $x2 $y2]; break } } }
if {![llength $hits]} { puts "PROBE: không thấy PGR-599 trong $log"; exit }
open_lib -read [file join $RUN gemm.nlib]
open_block ${TOP}_pwr_dbg
proc show {what cmd attrs} {
    if {[catch {uplevel 1 $cmd} objs]} { puts "  $what: lệnh lỗi: $objs"; return }
    puts "  $what: [sizeof_collection $objs]"
    foreach_in_collection o [index_collection $objs 0 24] {
        set l {}
        foreach a $attrs {
            if {[catch {get_attribute $o $a} v]} continue
            if {![catch {get_object_name $v} n] && $n ne ""} { set v $n }   ;# net, via_def là object
            lappend l "$a=$v"
        }
        puts "    [get_object_name $o]  [join $l {  }]"
    }
}
foreach h $hits {
    lassign $h i p x1 y1 x2 y2
    set c [get_cells $i]
    puts "\nPROBE $i pin $p ($x1 $y1)($x2 $y2)"
    puts "  cell ref=[get_attribute $c ref_name] orient=[get_attribute $c orientation] bbox=[get_attribute $c bbox]"
    set box [list [list [expr {$x1-3}] [expr {$y1-3}]] [list [expr {$x2+3}] [expr {$y2+3}]]]
    show "shapes"     {get_shapes -quiet -intersect $box}            {layer_name net shape_use width bbox}
    show "vias"       {get_vias -quiet -intersect $box}              {net via_def bbox}
    show "blockages"  {get_routing_blockages -quiet -intersect $box} {layer_name bbox}
    show "cells"      {get_cells -quiet -intersect $box}             {ref_name orientation bbox}
}
puts "\nPROBE_DONE"
exit
