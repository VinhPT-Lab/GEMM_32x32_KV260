# =============================================================================
# chip_syn.tcl - Genus mức chip: gemm_chip (pad + gemm_io + GEMM_top), PE row là macro cứng.
# Chạy qua run_chip.sh syn. Ra runs/chip/out/chip.v, chip.sdc
# =============================================================================
source [file join [file dirname [info script]] chip_common.tcl]
banner "GENUS chip  period=$CFG(clk_period) ns"
set_db max_cpus_per_server $CFG(cores)
set_db information_level 7

read_libs $LIB(ss)
read_physical -lef $LEFS

# PE.v và PE_row.v KHÔNG đọc: ProcessingElementRow lấy từ thư viện của row đã cứng hoá
set rtl {}
foreach f [glob [file join $ROOT rtl *.v] [file join $ROOT rtl *.sv]] {
    if {[file tail $f] ni {PE.v PE_row.v}} { lappend rtl $f }
}
read_hdl -sv $rtl
elaborate $TOP
set unres 0
try_cmd {set unres [llength [get_db insts -if {.unresolved}]]}
check_design -unresolved > [file join $RUN rpt syn_unresolved.rpt]
if {$unres > 0} { puts "ERROR_STOP: $unres instance chưa có định nghĩa (xem rpt/syn_unresolved.rpt)"; exit 2 }

gen_chip_sdc [file join $RUN out input.sdc]
read_sdc [file join $RUN out input.sdc]

# giữ nguyên macro: 32 row, 8 + CFG(acc_rams) RAM, 60 pad
foreach c {ProcessingElementRow GEMM_RAM_64X512 GEMM_RAM_64X256 GEMM_RAM_64X256W PADDI PADDO} {
    try_cmd {set_db [get_db insts -if ".base_cell.name == $c"] .preserve true}
}
set n_rows [llength [get_db insts -if {.base_cell.name == ProcessingElementRow}]]
set n_ram  [llength [get_db insts -if {.base_cell.name == GEMM_RAM_64X512 || .base_cell.name == GEMM_RAM_64X256 || .base_cell.name == GEMM_RAM_64X256W}]]
set n_pad  [llength [get_db insts -if {.base_cell.name == PADDI || .base_cell.name == PADDO}]]
puts "macros: rows=$n_rows ram=$n_ram pads=$n_pad"
set n_ram_want [expr {8 + $CFG(acc_rams)}]   ;# 4 feature + 4 weight + accumulator
if {$n_rows != 32 || $n_ram != $n_ram_want || $n_pad != 60} { puts "ERROR_STOP: cần 32 row, $n_ram_want RAM, 60 pad"; exit 2 }

# lever diện tích: clock gating (gemm_io có thanh ghi beat 256 bit nạp theo từng 32 bit), effort cao
set_db lp_insert_clock_gating true
try_cmd {set_db lp_clock_gating_min_flops 4}
if {$CELLS(icg) ne ""} { try_cmd {set_db lp_clock_gating_cell [get_db lib_cells */$CELLS(icg)]} }
foreach e {generic map opt} { try_cmd [list set_db syn_${e}_effort high] }

# netlist không có lệnh assign (Innovus đọc assign kém), hằng số qua cell tie
try_cmd {set_db remove_assigns true}
try_cmd {set_db use_tiehilo_for_const unique}
syn_generic
syn_map
syn_opt
try_cmd {syn_opt -incremental}

set R [file join $RUN rpt]
report_timing -max_paths 10 > $R/syn_timing.rpt
report_area                 > $R/syn_area.rpt
report_gates                > $R/syn_gates.rpt
report_qor                  > $R/syn_qor.rpt
try_cmd {report_clock_gating > $R/syn_clock_gating.rpt}
write_hdl > [file join $RUN out chip.v]
write_sdc > [file join $RUN out chip.sdc]
puts "GENUS CHIP DONE"
exit
