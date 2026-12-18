# 07_finish.tcl - chip finishing theo đúng thứ tự lab 10
#   1 via nhiều lỗ  2 giãn dây  3 làm to dây  4 filler/decap
#   5 sửa DRC + timing  6 metal fill  -> sau mỗi bước time_design
# Lệnh nào ở server khác version: chép đúng lệnh trong lab 10 vào file user/lab10_<bước>.tcl,
# script sẽ dùng file đó thay cho lệnh mặc định.
proc lab10 {step default_cmds} {
    global ROOT
    set u [file join $ROOT user lab10_$step.tcl]
    if {[file exists $u]} { puts "lab10 $step: dùng $u"; uplevel #0 [list source $u]; return }
    foreach c $default_cmds { uplevel #0 [list try_cmd $c] }
}
proc tcheck {tag} {
    global RUN
    try_cmd {time_design -post_route -report_dir [file join $RUN rpt finish_$tag]}
}

# 1. via nhiều lỗ
lab10 via { {route_design -via_opt} }
tcheck via

# 2. giãn dây
lab10 spread { {route_design -wire_opt} }
tcheck spread

# 3. làm to dây: chỉ net còn dư slack (WIDEN_MIN_SLACK), rộng WIDEN_FACTOR lần.
#    Lệnh NDR khác nhau theo version nên mặc định chỉ báo; chép lệnh lab 10 vào user/lab10_widen.tcl.
lab10 widen { {puts "WARNING_SKIP: chưa có user/lab10_widen.tcl, bỏ qua bước làm to dây"} }
tcheck widen

# 4. filler / decap
try_cmd {set_db add_fillers_check_drc true}
if {$K(DECAP) eq "ir"} {
    # giai đoạn 2: decap chỉ ở điểm nóng IR do scripts/voltus/ir.tcl sinh ra
    set plan [file join $RUN rpt decap_plan.tcl]
    if {[file exists $plan]} { source $plan } else { skip "chưa có $plan (chạy scripts/voltus/ir.tcl trên bản base trước)" }
    set fill $FILLER_CELLS
} else {
    # lượt riêng cho decap: chung một lệnh thì tool có thể lấp khe lớn bằng FILL to trước, decap còn ít chỗ
    if {[llength $DECAP_CELLS] > 0} { add_fillers -base_cells $DECAP_CELLS -prefix DECAP } else { skip "DECAP_CELLS trống: thư viện không có decap" }
    set fill $FILLER_CELLS
}
if {[llength $fill] > 0} { add_fillers -base_cells $fill -prefix FILLER } else { skip "FILLER_CELLS trống" }

# 5. sửa DRC rồi timing (DRV trước, rồi setup/hold)
try_cmd {route_eco -fix_drc}
opt_design -post_route -drv
opt_design -post_route -setup -hold
tcheck eco

# 6. metal fill: macro row thì không (chip đi dây M5 trở lên ngay trên row; fill làm ở mức chip)
if {$K(MACRO)} {
    skip "macro row: không chèn metal fill"
} elseif {[llength $FILL_LAYERS] > 0} {
    lab10 fill [list [list add_metal_fill -layers $FILL_LAYERS -nets [list $GND_NET]]]
} else {
    lab10 fill { {add_metal_fill} }
}
tcheck fill

inv_metrics finish
inv_checks finish
