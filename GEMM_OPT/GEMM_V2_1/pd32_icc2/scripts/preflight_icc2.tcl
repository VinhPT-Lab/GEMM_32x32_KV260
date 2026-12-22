# preflight_icc2.tcl - icc2_shell, vài phút: license, lệnh, NDM, TLU+ có dùng được không, trước khi chạy hàng giờ.
#   thiếu lệnh bắt buộc, NDM, TLU+ -> không in PREFLIGHT_OK, run_icc2.sh dừng.   còn lại (option, app option) chỉ cảnh báo.
source [file join [file dirname [info script]] common.tcl]
# Tách từ khi Tcl đã đóng đủ ngoặc và dấu nháy. Không thực thi nội dung script.
proc scan_script {script mode} {
    set words {}; set word ""
    foreach token [regexp -all -inline {[^ \t\n;]+|[ \t]+|[\n;]} "$script\n"] {
        if {![regexp {^[ \t\n;]} $token] || ![info complete $word]} {
            append word $token
            continue
        }
        if {$word ne ""} { lappend words $word; set word "" }
        if {$token in {"\n" ";"}} {
            if {[llength $words]} { scan_command $words $mode }
            set words {}
        }
    }
}
proc scan_command {words mode} {
    global own cmds apps
    set c [lindex $words 0]; set mode0 $mode
    # ba proc phụ của bước pwr chỉ được gọi trong try_cmd: thiếu lệnh ở đó không được chặn cả luồng
    if {$c in {try_cmd first_ok catch} || ($c eq "proc" && [lindex $words 1] in {channel_straps drc_where pg_probe})} { set mode try }
    if {$c eq "list" && [llength $words] > 1} {
        set words [lrange $words 1 end]; set c [lindex $words 0]
    }
    set args [lrange $words 1 end]
    if {[regexp {^[a-zA-Z]\w*_\w+$} $c] && ![dict exists $own $c]} {
        # Một option tuỳ chọn vẫn là try dù lệnh có chỗ khác bắt buộc.
        foreach opt [linsert $args 0 ""] {
            if {$opt ne "" && ![regexp {^-[a-zA-Z]\w*$} $opt]} continue
            if {$mode eq "must" || ![dict exists $cmds $c $opt]} { dict set cmds $c $opt $mode }
        }
    }
    if {$c eq "set_app_options" || ($c in {lappend set} && [lindex $args 0] eq "o") ||
        ($c eq "foreach" && [string first "set_app_options" [lindex $args end]] >= 0)} {
        set values $args
        if {$c eq "foreach"} { set values [lindex $args 1] }
        foreach a [regexp -all -inline {[\w$]+(?:\.[\w$]+)+} $values] {
            if {![regexp {^[a-z$]} $a]} continue
            if {[string match {$stage.*} $a]} {
                foreach stage {place_opt clock_opt route_opt} { dict set apps [string map [list {$stage} $stage] $a] 1 }
            } elseif {[string match {route.$s.*} $a]} {
                foreach s {global track detail} { dict set apps [string map [list {$s} $s] $a] 1 }
            } elseif {[string first $ $a] < 0} { dict set apps $a 1 }
        }
    }
    set i 0
    foreach w $args {
        incr i
        set last [expr {$i == [llength $args]}]
        set braced [expr {[string index $w 0] eq "\{"}]
        if {$braced || [string index $w 0] eq "\""} {
            set body [string range $w 1 end-1]
            if {$c eq "switch" && $last} {
                foreach {key b} $body { scan_script $b $mode }
                continue
            }
            if {$c in {try_cmd first_ok} || ($c eq "catch" && $i == 1) ||
                ($c in {redirect proc foreach foreach_in_collection while for} && $last) ||
                ($c eq "if" && [lindex $words $i-1] ne "elseif" && $i > 1)} {
                # phương án cuối của first_ok mà thiếu lệnh thì hết cách: tính như bắt buộc
                scan_script $body [expr {$c eq "first_ok" && $last ? $mode0 : $mode}]
                continue
            }
            if {$braced && $c ni {if expr while for}} continue
        }
        # Mỗi cặp [] có lệnh và option riêng, kể cả khi nằm trong biểu thức.
        set start 0
        while {[regexp -indices -start $start {(?:^|[^\\])(\[)} $w -> pos]} {
            set l [lindex $pos 0]; set r $l
            while {1} {
                set r [string first \] $w [incr r]]
                if {$r < 0 || [info complete [string range $w $l $r]]} break
            }
            if {$r < 0} break
            scan_script [string range $w $l+1 $r-1] $mode
            set start [expr {$r+1}]
        }
    }
}

set files {common.tcl icc2_pnr.tcl}
if {[env_or SYN dc] eq "fc"} { lappend files fc_syn.tcl }
set src ""; set own {}; set cmds {}; set apps {}
foreach file $files {
    set f [open [file join $ROOT scripts $file]]
    append src [read $f] "\n"; close $f
}
regsub -all {\\\n[ \t]*} $src " " src
regsub -all -line {(^|;)[ \t]*#.*$} $src {} src
foreach {- p} [regexp -all -inline -line {(?:^|;)[ \t]*proc\s+(\w+)} $src] { dict set own $p 1 }
scan_script $src must

# help của lệnh không có chỉ in CMD-040 chứ không báo lỗi Tcl: phải đọc chữ
proc have {c} {
    if {[llength [info commands $c]]} { return 1 }
    return [expr {![catch {redirect -variable t {help $c}}] && [regexp "(?n)^\\s*$c\\M" $t]}]
}
set bad 0; set checked 0; set unread {}
dict for {c opts} $cmds {
    if {![have $c]} {
        if {[dict get $opts ""] eq "must"} { puts "PREFLIGHT_MISSING_MUST $c"; incr bad
        } else { puts "PREFLIGHT_MISSING $c" }
        continue
    }
    if {[dict size $opts] == 1} continue
    set doc ""
    if {[catch {redirect -variable doc {help -verbose $c}}] ||
        ![regexp {(^|[^[:alnum:]_-])-[a-zA-Z]\w*} $doc]} { lappend unread $c; continue }
    set known {}
    foreach {- opt} [regexp -all -inline {(?:^|[^[:alnum:]_-])(-[a-zA-Z]\w*)} $doc] { dict set known $opt 1 }
    dict for {opt mode} $opts {
        if {$opt eq ""} continue
        incr checked
        # FC nhận viết tắt duy nhất như -hier của -hierarchical.
        if {[dict exists $known $opt] || [llength [dict keys $known $opt*]] == 1} continue
        puts "PREFLIGHT_BAD_OPT $c $opt $mode"   ;# chỉ cảnh báo: đọc chữ trong help có thể sai, bài smoke mới là bằng chứng
    }
}
if {[llength $unread]} { puts "PREFLIGHT_WARN không đọc được option từ help: $unread" }
dict for {a dummy} $apps {
    if {[catch {get_app_options $a} v] || $v eq "" || $v eq "0"} { puts "PREFLIGHT_BAD_APPOPT $a" }
}

# NDM: mở được, có đủ cell flow cần
set L [file join $RUN preflight.nlib]
file delete -force $L
set refs [concat $::env(NDM_STD) $::env(NDM_SRAM)]
if {[catch {
    if {[env_or TECH_TF ""] ne ""} { create_lib $L -technology $::env(TECH_TF) -ref_libs $refs
    } else { create_lib $L -use_technology_lib [lindex $::env(NDM_STD) 0] -ref_libs $refs }
} e]} { puts "PREFLIGHT_FAIL create_lib: $e"; incr bad }
foreach r $refs { try_cmd [list open_lib $r] }
set want {SHFILL* 1 TIE* 1 NBUFFX8_RVT 0 DCAP* 0}
foreach c $SRAM_CELLS { lappend want $c 1 }
foreach {pat need} $want {
    set n [sizeof_collection [get_lib_cells -quiet */$pat]]
    if {$n} { puts "PREFLIGHT cell $pat: $n" } elseif {$need} { puts "PREFLIGHT_FAIL không có cell $pat trong NDM"; incr bad } else { puts "PREFLIGHT_WARN không có cell $pat" }
}
if {[env_or ANT_CELL ""] ne "" && [env_or ANT_RULES ""] ne "" && ![sizeof_collection [get_lib_cells -quiet */$::env(ANT_CELL)]]} {
    puts "PREFLIGHT_WARN không có cell $::env(ANT_CELL): router sửa antenna bằng đổi lớp, không chèn diode"
}
try_cmd {current_lib [file tail $L]}   ;# open_lib ở trên đã chuyển sang NDM chỉ đọc
# TLU+ đọc được với file map (lỗi ở đây thường là tên lớp trong map lệch .tf)
try_cmd {create_block preflight_blk}
foreach {k nm} {TLU_MAX Cmax TLU_MIN Cmin TLU_NOM Cnom} {
    if {[env_or $k ""] eq ""} { if {$k ne "TLU_NOM"} { puts "PREFLIGHT_FAIL $k trống"; incr bad }; continue }
    if {[catch {read_parasitic_tech -tlup $::env($k) -layermap $::env(TLU_MAP) -name $nm} e]} {
        puts "PREFLIGHT_FAIL $k: $e"; incr bad
    } else { puts "PREFLIGHT tlu $k ok" }
}
if {[env_or ANT_RULES ""] ne ""} {
    if {[catch {source $::env(ANT_RULES)} e]} { puts "PREFLIGHT_WARN ANT_RULES nạp lỗi: $e (route vẫn chạy, không kiểm antenna)" } else { puts "PREFLIGHT antenna rules ok" }
}
try_cmd {close_lib -all}
file delete -force $L
puts "PREFLIGHT soát [dict size $cmds] lệnh, $checked option, [dict size $apps] app option"
puts "PREFLIGHT missing_must=$bad"
if {$bad == 0} { puts "PREFLIGHT_OK" }
exit
