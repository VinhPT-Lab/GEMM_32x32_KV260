# preflight_dc.tcl - dc_shell, vài giây: license DC + DC Ultra, .db đọc được, có SRAM trong .db không.
source [file join [file dirname [info script]] common.tcl]
set bad 0
foreach {lic need} {Design-Compiler 1 DC-Ultra-Features 0} {
    if {[catch {get_license $lic} r] || $r eq "" || $r eq "0"} {
        if {$need} { puts "PREFLIGHT_FAIL không lấy được license $lic"; incr bad } else { puts "PREFLIGHT_WARN không có license $lic: dc_syn dùng compile thường (kém hơn compile_ultra)" }
    } else { puts "PREFLIGHT license $lic ok" }
}
foreach db [concat $::env(DB_SS) [env_or DB_SRAM ""]] {
    if {[catch {read_file -format db $db} e] || $e eq "" || $e eq "0"} { puts "PREFLIGHT_FAIL đọc lỗi $db"; incr bad } else { puts "PREFLIGHT db [file tail $db] ok" }
}
if {[env_or DB_SRAM ""] ne ""} {
    foreach c {SRAMLP1RW64x32 SRAMLP2RW128x16} {
        if {![sizeof_collection [get_lib_cells -quiet */$c]]} { puts "PREFLIGHT_FAIL DB_SRAM không có $c"; incr bad }
    }
} else { puts "PREFLIGHT_WARN DB_SRAM trống: DC coi SRAM là hộp đen (rtl/sram_bbox.v)" }
puts "PREFLIGHT missing_must=$bad"
if {$bad == 0} { puts "DC_PREFLIGHT_OK" }
exit
