# fc_syn.tcl - Fusion Compiler (fc_shell) tổng hợp thay DC (SYN=fc): máy trường báo DCSH-1 "Design Compiler is not enabled".
# Ra giống dc_syn.tcl: runs/out/gemm_io.v + gemm_io.sdc, icc2_pnr.tcl đọc tiếp như cũ.
# SRAM lấy thẳng từ NDM (có timing thật) nên không đọc rtl/sram_bbox.v. Chạy qua: SYN=fc ./run_icc2.sh syn
source [file join [file dirname [info script]] common.tcl]
banner "FC syn  period=$PERIOD ns"
set_host_options -max_cores $CORES
set LIB [file join $RUN fc_syn.nlib]
file delete -force $LIB
set refs [ref_libs]
if {[env_or TECH_TF ""] ne ""} { create_lib $LIB -technology $::env(TECH_TF) -ref_libs $refs
} else { create_lib $LIB -use_technology_lib [lindex $::env(NDM_STD) 0] -ref_libs $refs }

set rtl [rtl_files]
foreach {what cmd} [list analyze [list analyze -format sverilog -define MAC_MODEL $rtl] elaborate [list elaborate $TOP] \
                         set_top_module [list set_top_module $TOP]] {
    if {[catch {uplevel #0 $cmd} e]} { puts "ERROR_STOP: $what lỗi: $e"; exit 2 }
}
# thiếu loại SRAM trong NDM thì ô vẫn được đếm là macro, tổng hợp xong mới hỏng ở PnR: chặn từ đây (sau link, lúc này thư viện chắc chắn đã mở)
foreach c $SRAM_CELLS {
    if {![sizeof_collection [get_lib_cells -quiet */$c]]} { puts "ERROR_STOP: NDM_SRAM không có $c: chạy lại ./run_icc2.sh sramlib, hoặc đặt SRAM_SET=small"; exit 2 }
}
set n [sizeof_collection [get_cells -hier -quiet -filter "ref_name=~SRAMLP*"]]
puts "macros: sram=$n"
if {$n != $N_SRAM} { puts "ERROR_STOP: cần $N_SRAM macro SRAMLP*, có $n (NDM_SRAM đúng chưa?)"; exit 2 }
if {$CHIP} {
    set np [sizeof_collection [get_cells -hier -quiet -filter "ref_name=~*I1025_*"]]
    puts "macros: pad=$np"
    if {$np != $N_PAD} { puts "ERROR_STOP: cần $N_PAD pad tín hiệu *I1025_*, có $np (đã chạy bước padlib chưa?)"; exit 2 }
}

# một góc setup ss 125 °C khi tổng hợp, như DC đọc .db ss0p75v125c; ICC2 mở đủ 4 góc sau
make_pg
read_parasitic_tech -tlup $::env(TLU_MAX) -layermap $::env(TLU_MAP) -name Cmax
create_mode func; create_corner ss125
create_scenario -name func_ss125 -mode func -corner ss125
current_scenario func_ss125
set_parasitic_parameters -early_spec Cmax -late_spec Cmax
set_temperature 125
try_cmd {set_process_number 0.99}
set_volts V_SS
gen_sdc [file join $RUN out input.sdc]
source [file join $RUN out input.sdc]

# lever như dc_syn.tcl: đa ngưỡng (rvt/hvt/lvt cùng trong NDM_STD), công suất tổng, diện tích. Tên lệch version: WARNING_TRY
#   SYN_TO: logic_opto (nhanh, chưa chèn buffer: WNS ở đây vô nghĩa) | initial_opto (có buffer, timing tin được hơn, lâu hơn)
vt_dont_use
if {[env_or OPT_POWER 1]} { foreach {k v} {opt.power.mode total opt.power.effort high} { try_cmd [list set_app_options -name $k -value $v] } }
try_cmd {set_app_options -name opt.area.effort -value high}
if {[catch {compile_fusion -to [env_or SYN_TO logic_opto]} e]} { puts "ERROR_STOP: compile_fusion lỗi: $e"; exit 2 }

set R [rdir synth]
try_cmd {report_qor                  > $R/syn_qor.rpt}
try_cmd {report_timing -max_paths 10 > $R/syn_timing.rpt}
try_cmd {report_area                 > $R/syn_area.rpt}
try_cmd {report_power       > $R/syn_power.rpt}
try_cmd {report_clock_gating > $R/syn_clock_gating.rpt}
try_cmd {change_names -rules verilog -hierarchy}
set NET [file join $RUN out $TOP$SFX.v]
# không ghi chân nguồn và module lá (SRAM, cell chuẩn): ICC2 nối vào NDM như netlist DC
if {![try_cmd {write_verilog -exclude {pg_objects leaf_module_declarations} $NET}]} { write_verilog $NET }
try_cmd {write_sdc -output [file join $RUN out $TOP$SFX.sdc]}
set wns [get_attribute [get_timing_paths -delay_type max -max_paths 1] slack]
puts "SYN WNS=$wns"
set tns 0.0; set nvp 0
catch { foreach_in_collection p [get_timing_paths -delay_type max -max_paths 10000 -slack_lesser_than 0] { set tns [expr {$tns + [get_attribute $p slack]}]; incr nvp } }
qor synth wns $wns tns [format %.3f $tns] nvp $nvp area [val_in $R/syn_area.rpt {Total cell area:\s*([\d.]+)}] \
    cells [sizeof_collection [get_cells -hier -quiet -filter is_hard_macro==false]]
# mặc định không chặn theo WNS (logic_opto chưa có buffer); đặt GATE_SYN_WNS_MIN khi SYN_TO=initial_opto
set lim [env_or GATE_SYN_WNS_MIN ""]
gate synth [expr {$lim eq "" || $wns >= $lim}] "netlist [file tail $NET], WNS=$wns (ngưỡng: [expr {$lim eq "" ? "không" : $lim}])"
puts "FC DONE"
exit
