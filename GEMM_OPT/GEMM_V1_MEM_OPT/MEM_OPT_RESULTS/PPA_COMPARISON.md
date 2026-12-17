# Tài nguyên, timing, power

## So sánh trực tiếp được

|Chỉ tiêu|Gốc|V1|Giảm|
|---|---:|---:|---:|
|KiB logic của năm mảng|498|104|79,12%|
|RAMB36E2 do Yosys chọn|4|16|—|
|RAMB18E2 do Yosys chọn|232|29|—|
|Tile tương đương, riêng năm mảng|120|30,5|74,58%|

Các số trên là kết quả [ánh xạ bộ nhớ](MEMORY_ANALYSIS.md) bằng Yosys. Không lấy 111 tile toàn hệ thống của Vivado trừ 30,5 tile của phép thử Yosys. Phạm vi, thuật toán suy diễn và cách dùng URAM khác nhau.

## Vivado chưa có kết quả mới

Nguồn [README gốc](../docs/README.md) nêu 39.781 LUT, 85.656 FF, 111 BRAM, 8 URAM, 1.025 DSP48E2 và WNS +3,055 ns. Tcl đặt PL0 100 MHz. Không tìm thấy report Vivado gốc để xác minh độc lập. 3,046 W là giá trị tham chiếu từ yêu cầu. Đây là công suất ước lượng, chưa có phép đo trên board.

|Phạm vi V1|Chưa xác định|
|---|---|
|Vivado OOC và hệ thống sau route|LUT, LUT logic, LUT memory, FF, RAMB36E2, RAMB18E2, BRAM tile, DSP, URAM|
|Timing|WNS, TNS, WHS, THS, đường không ràng buộc|
|Kiểm tra|DRC, route status, methodology warnings|
|Công suất ước tính|Tổng, static, dynamic|

Không dùng mục tiêu 44 tile làm số đo. Chưa có bằng chứng timing closure hay mức giảm điện năng. Script build.tcl giữ cấu hình clock của BD. Không có XPR nên chưa thể xác minh strategy gốc. Script dùng mặc định Vivado và yêu cầu 8 thread trong các run qua threads.tcl, chưa có runme.log để kiểm chứng.
