# 03_powerplan.tcl - giống PDN của row_v1: không ring, sọc dọc Metal4, rail Metal1 theo hàng cell
set nets [list $PWR_NET $GND_NET]
if {!$K(MACRO) && $RING_LAYER_H ne "" && $RING_LAYER_V ne ""} {
    add_rings -nets $nets -type core_rings -follow core \
        -layer [list top $RING_LAYER_H bottom $RING_LAYER_H left $RING_LAYER_V right $RING_LAYER_V] \
        -width $RING_WIDTH -spacing $RING_SPACING -offset $RING_OFFSET
} else { skip "RING_LAYER_H/V trống: không vẽ ring" }

if {$K(MACRO)} {
    # sọc ở biên cột 0, 4, 8, ...: chân psum/weight nằm sau PIN_OFF nên không chạm sọc
    add_stripes -nets $nets -layer $STRIPE_LAYER -direction vertical \
        -width $STRIPE_WIDTH -spacing $STRIPE_SPACING \
        -set_to_set_distance [expr {4*$cp}] -start_from left -start_offset 0.2
} elseif {$STRIPE_LAYER ne ""} {
    add_stripes -nets $nets -layer $STRIPE_LAYER -direction vertical \
        -width $STRIPE_WIDTH -spacing $STRIPE_SPACING \
        -set_to_set_distance $STRIPE_PITCH -start_from left -start_offset $STRIPE_OFFSET
} else { skip "STRIPE_LAYER trống: không vẽ sọc nguồn" }

route_special -connect {core_pin} -nets $nets
try_cmd {check_connectivity -type special -out_file [file join $RUN rpt power_conn.rpt]}
