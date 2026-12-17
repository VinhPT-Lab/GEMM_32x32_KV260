# Kiểm chứng mức GEMM_top

## Phương pháp

Icarus Verilog 13.0, clock 10 ns. verify.py tạo bench từ tb_GEMM_2_job_64x64.sv, giữ cách đóng gói, bộ phát ma trận, mô hình tích vô hướng và quantize_to_int8, đọc/ghi AXI-Lite, kiểm tra status và monitor AXI-Stream. Tệp gốc đặt P_BUFFER_DEPTH = 512 cho cả ba bộ nhớ. Bench dẫn xuất bỏ override này để bản gốc thực sự chạy 2400 và bản mới 512. Xử lý timeout chuyển sang watchdog vì Icarus gặp assertion nội bộ với disable fork của bench gốc. Các ca ít beat hạ ngưỡng kích hoạt đọc busy sau beat feature đầu tiên.

Mỗi lần chạy dùng hai job với dữ liệu khác nhau, không reset ở giữa. Seed 346 và 791 tạo gap đầu vào. TREADY đầu ra bị ngắt theo chu kỳ 7 và 11. Hai bench dùng cùng stimulus. TRACE ghi từng chu kỳ khi job đang hoạt động, gồm TVALID, TREADY, TLAST trên cả ba stream, cùng TDATA đầu ra khi valid. So sánh trực tiếp từng dòng và từng cửa sổ đếm chu kỳ. Golden kiểm tra từng byte theo vị trí, bao gồm giá trị −128, 127, shift 0 và khác 0, làm tròn và bão hòa. Các lần chạy clean luôn ready và phát liên tục sau handshake đầu.

## Bằng chứng

- [Các cặp trace](logs/equivalence.csv) liệt kê số chu kỳ và SHA256 của trace trùng nhau. [Bảng chu kỳ](PERFORMANCE_COMPARISON.md) ghi từng job của tám kích thước ưu tiên.
- 128×128×128 dùng đủ 512/512/512/128/128 từ. HITS gồm 5 cặp bit báo ghi địa chỉ 0 và cuối. READS trong [ca reset](logs/opt_128_128_128_reset.log) theo dõi hai đầu trên bus địa chỉ đọc. Cả hai job ghi nhận đủ mười bit. Assert giám sát bốn con trỏ của feeder. Kiểm tra reset ban đầu và reset khi mỗi input vừa nhận một beat, sau đó chạy lại hai job đầy. Chưa thử ngắt giữa quá trình tích lũy bằng reset.
- Đổi shape không reset từ 128×128×128 xuống 32×64×64 và từ 32×32×32 lên 128×128×128. So khớp với golden riêng của mỗi job. Thử thêm M = 2, 3, 31, 127 với K = N = 64 và M = 2 với K = 32 hoặc 512, N = 32.
- [Ca âm gốc](logs/base_1_64_64_edge.log) và [ca âm V1](logs/opt_1_64_64_edge.log) đều sai tại 1×64×64, sau đó lặp TLAST và timeout. Kết quả đầu kỳ vọng 5, nhận 3. Không tính ca âm là PASS của GEMM. Loại M = 1 khỏi miền sử dụng.
- Mô phỏng thường dùng bộ nhân signed 8×8 một chu kỳ. unisim.py thay toàn bộ 1.024 bộ nhân bằng [DSP48E2.v của Xilinx](https://github.com/Xilinx/XilinxUnisimLibrary/blob/master/verilog/src/unisims/DSP48E2.v) qua adapter unisim.v, MREG = 1, PREG = 0, GSR = 0. Model ghi phiên bản 2018.3. Không có netlist mult_IP gốc hay thư viện Vivado 2022.2 để đối chiếu trực tiếp. Đây là mô phỏng chức năng, không gồm trễ sau route.
