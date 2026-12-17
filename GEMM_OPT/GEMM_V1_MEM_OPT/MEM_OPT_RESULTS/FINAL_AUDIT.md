# Đánh giá cuối cùng

**Hoàn tất RTL và đánh giá mô phỏng. Chưa có bản triển khai KV260.**

|Hạng mục|Kết quả và giới hạn|
|---|---|
|Bảo toàn bản gốc|Thao tác ghi trong thư mục GEMM_V1_MEM_OPT tách biệt. [SHA256](logs/source_sha256.csv) so sánh 31 file được sao chép, 26 giống hệt, 5 khác. baseline/rtl trùng source gốc.|
|Phạm vi|[Năm buffer](MEMORY_ANALYSIS.md) từ 498 xuống 104 KiB. [Diff](logs/rtl.patch) chỉ thay depth, các độ rộng đếm cần thiết và biên prefetch. Không thêm RAM, ping-pong hoặc phần cứng cộng full K.|
|Kiến trúc|Giữ 32×32 PE, 1.024 bộ nhân, weight-stationary, tích lũy INT32, lượng tử hóa và output INT8. Không đổi register map, giao thức, dây nối BD, cấu hình DMA, PS, reset, clock hoặc địa chỉ. Chỉ xác nhận trên source.|
|Mô phỏng|[Verification](VERIFICATION_REPORT.md) và [hiệu năng](PERFORMANCE_COMPARISON.md). Ca M = 1 lỗi trên cả hai bản. Xem [miền hỗ trợ](SUPPORTED_WORKLOADS.md) trước khi nạp job.|
|Suy diễn RAM|Yosys xcup thu được 120 → 30,5 tile cho năm mảng. [PPA](PPA_COMPARISON.md) phân biệt với số liệu Vivado gốc.|
|Vivado|Bị chặn vì không tìm thấy Vivado trên máy. Workspace cung cấp Tcl BD 2022.2, thiếu XPR, component.xml, XCI mult_IP, sản phẩm generate và report Vivado gốc. Tcl xuất từ BD có cảnh báo chưa validate. Không thấy override depth trong BD.|
|Sản phẩm phần cứng|Chưa chạy IP packaging, validate BD, OOC/top synthesis bằng Vivado, route, DRC, timing, power, bitstream hoặc XSA. Không tạo file giả. Script batch chỉ được kiểm tra cú pháp ở mức Tcl info complete.|

## Khả năng dựng lại

[Hướng dẫn](../README.md) và [script batch](scripts/build.tcl) dùng đường dẫn tương đối. Script cũ đóng gói user.org:user:GEMM_top:1.0 trong khi BD yêu cầu xilinx.com:user:GEMM_DSP_IP:1.0. Script mới đặt VLNV theo BD, dùng top GEMM_DSP_BD_wrapper, không sửa BD gốc. Customization và IP con cần xác nhận bằng Vivado trước khi sử dụng. Bộ công cụ và tài nguyên máy ghi ở [environment.txt](logs/environment.txt).

Archive nguồn loại thư mục build gồm phần mềm tạm, tệp biên dịch và các lượt thăm dò không dùng. Log Yosys kèm theo chỉ dành cho bước ánh xạ RAM hoàn tất. Không dùng lượt thử tổng hợp logic dừng ở ABC9 làm kết quả.
