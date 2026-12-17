# GEMM_V1_MEM_OPT

Bản nguồn FPGA độc lập cho KV260, kèm RTL đối chứng và báo cáo trong [MEM_OPT_RESULTS](MEM_OPT_RESULTS/FINAL_AUDIT.md). Mã trong docs là tài liệu gốc, dùng [giới hạn mới](MEM_OPT_RESULTS/SUPPORTED_WORKLOADS.md) khi chọn kích thước. Không đưa thư mục baseline hoặc mã mô phỏng vào file set tổng hợp.

## Chạy lại

Từ thư mục này, dùng Python 3.13 và Icarus Verilog 13.0 có iverilog và vvp trong PATH. Các script dùng đường dẫn tương đối. Chạy trong bản giải nén riêng vì lệnh sẽ ghi lại log. unisim.py tải DSP48E2.v công khai của Xilinx và xác minh SHA256. Có thể đặt sẵn file này trong build nếu chạy offline. probe.py dùng yowasp-yosys 0.72. Các tool cài cục bộ trong build không đi kèm archive.

~~~powershell
python MEM_OPT_RESULTS/scripts/verify.py
python MEM_OPT_RESULTS/scripts/edges.py
python MEM_OPT_RESULTS/scripts/more.py
python MEM_OPT_RESULTS/scripts/reset.py
python MEM_OPT_RESULTS/scripts/unisim.py
python MEM_OPT_RESULTS/scripts/compare.py
python MEM_OPT_RESULTS/scripts/probe.py
~~~

Ca âm M=1 phải báo lỗi DUT trong log riêng. compare.py xác nhận cả lỗi dự kiến và các ca dương. Có thể chạy thêm python MEM_OPT_RESULTS/scripts/audit.py với đối số đường dẫn đến thư mục nguồn gốc để tái tạo diff và SHA256.

## Dựng phần cứng

Cần Vivado 2022.2, device xck26-sfvc784-2LV-c, board xilinx.com:kv260_som:part0:1.4 và IP catalog tương ứng. Chạy từ môi trường Vivado có Python trong PATH, ưu tiên đường dẫn giải nén ngắn trên Windows.

~~~powershell
vivado -mode batch -source MEM_OPT_RESULTS/scripts/build.tcl -log MEM_OPT_RESULTS/logs/vivado.log -journal MEM_OPT_RESULTS/logs/vivado.jou
~~~

Script mới thay cho chuỗi create_project.tcl và package_ip.tcl cũ. Script kiểm tra digest, dựng mult_gen signed 8×8 latency 1 từ mô tả, đóng gói đúng VLNV, nạp BD gốc, kiểm tra depth, tạo wrapper và các run. Nếu thành công, bit và XSA được đặt trong MEM_OPT_RESULTS. Cần kiểm lại trạng thái IP, đường timing chưa ràng buộc và cảnh báo methodology trước khi dùng trên board. Tcl chưa chạy trên Vivado trong môi trường này. Không có XCI gốc để kiểm chứng toàn bộ cấu hình multiplier. Không có bitstream hay XSA trong bản phân phối này.
