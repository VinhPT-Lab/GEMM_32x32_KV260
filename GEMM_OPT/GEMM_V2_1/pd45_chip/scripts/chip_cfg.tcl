# chip_cfg.tcl - thông số chip ít khi đổi. Đường dẫn và số lõi ở config.sh.
set CFG(clk_period)     [expr {[info exists ::env(CLK_PERIOD)] ? $::env(CLK_PERIOD) : 10.0}]
set CFG(cores)          [expr {[info exists ::env(CORES)] ? $::env(CORES) : 8}]
set CFG(edge)           5.0    ;# um, từ biên core tới macro
set CFG(halo)           4.0    ;# um, khoảng cách giữa hai macro (halo đặt cell = halo/2)
set CFG(chan)           80.0   ;# um, kênh giữa RAM feature và mảng: V2.1 lệch hàng 2i = 7936 flop (V2.2: 3968, 40 um) + cây clock
set CFG(acc_rams)       16     ;# RAM accumulator 64x256: V2.1 cộng dồn 32 bit x 32 cột = 1024 bit / 64 (V2.2: 26 bit, 13)
set CFG(std_util)       0.60   ;# mật độ cell mục tiêu của vùng cell mức chip (chừa chỗ cho CTS, hold, ECO)
set CFG(deskew_min)     90.0   ;# um, vùng cell dưới mảng tối thiểu: ~10k flop lệch cột + cộng dồn
set CFG(ring_zone)      30.0   ;# um, từ pad tới core: ring VDD/VSS
set CFG(ring_w)         8.0
set CFG(ring_s)         2.0
set CFG(ring_o)         3.0
set CFG(core_pwr_pairs) 2      ;# cặp VDD/VSS lõi mỗi cạnh
set CFG(io_pwr_pairs)   1      ;# cặp VDDIO/VSSIO mỗi cạnh
set CFG(io_delay_pct)   0.30   ;# trễ ngoài chip của mỗi cổng, phần trăm chu kỳ
set CFG(eco_rounds)     5
# thứ tự pad tín hiệu quanh chip: trái (trên->dưới), trên, phải, dưới
set CFG(signals) {}
for {set i 0} {$i < 15} {incr i} { lappend CFG(signals) "in_data\[$i\]" }
for {set i 15} {$i < 30} {incr i} { lappend CFG(signals) "in_data\[$i\]" }
lappend CFG(signals) "in_data\[30\]" "in_data\[31\]" "in_sel\[0\]" "in_sel\[1\]" in_valid in_last in_ready clk rst_n \
    out_ready out_valid out_sel out_last irq "out_data\[0\]"
for {set i 1} {$i < 16} {incr i} { lappend CFG(signals) "out_data\[$i\]" }
