# Lay toa do day noi pad voi loi (chi doc) -> thu/day_pad.txt. Chay trong pd32_icc2: fc_shell -f tools/ve_day/day_pad.tcl
catch {open_lib -read [pwd]/runs_chip/pad.nlib}; catch {open_block -read thu_pad2}
set f [open thu/day_pad.txt w]; set n 0
foreach_in_collection c [get_cells pad_*] {
    foreach_in_collection t [get_nets -of_objects [get_pins -of_objects $c]] {
        if {[get_attribute $t name] in {VDD VSS VDDIO VSSIO}} continue
        if {[catch {set s [get_shapes -of_objects $t]}]} continue
        foreach_in_collection x $s { puts $f "[get_attribute $x layer_name] [join [get_attribute $x bbox]]"; incr n }
    }
}
close $f; puts "KQ day pad: $n doan"
exit
