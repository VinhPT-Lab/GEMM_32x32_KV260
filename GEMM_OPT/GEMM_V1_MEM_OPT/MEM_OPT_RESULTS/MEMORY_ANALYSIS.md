# Dung lượng và ánh xạ bộ nhớ

Bảng tính theo cấu hình GEMM_top, mỗi KiB bằng 8.192 bit. Hai cột cuối là primitive do Yosys 0.72 chọn cho UltraScale+ ở bước map_memory.

|Buffer|Bit/từ|Depth cũ → mới|KiB cũ → mới|Ánh xạ cũ|Ánh xạ mới|
|---|---:|---:|---:|---|---|
|Feature Input|256|2400 → 512|75 → 16|37 RAMB18E2|4 RAMB36E2|
|Weight Input|256|2400 → 512|75 → 16|37 RAMB18E2|4 RAMB36E2|
|Result Buffer|1024|2400 → 512|300 → 64|143 RAMB18E2|29 RAMB18E2|
|Feature Feeder|256|512 → 128|16 → 4|4 RAMB36E2|4 RAMB36E2|
|Weight Feeder|256|1024 → 128|32 → 4|15 RAMB18E2|4 RAMB36E2|
|Tổng|||498 → 104|120 tile|30,5 tile|

Giảm 394 KiB, tương đương 79,12% dung lượng khai báo của năm buffer. Dữ liệu lưu trong Result là 32 lane INT32. Stream trả 32 lane INT8 sau lượng tử hóa. Thanh ghi trọng số trong compute core và các bộ nhớ khác ngoài năm buffer không thuộc tổng này.

Yosys ánh xạ cả năm thành BRAM. Một RAMB18E2 tính nửa tile. Feature Feeder vẫn cần bốn RAMB36E2 vì mỗi lần truy cập đọc cả 256 bit. Giảm depth không tự động giảm số khối theo cùng tỷ lệ. Kết quả trên chưa qua place & route, chưa xác nhận lựa chọn BRAM, URAM, LUTRAM hoặc FF của Vivado.

[Log gốc](reports/memory_base.log) và [log mới](reports/memory_opt.log) liệt kê mapping memory, stat và từng cell theo tên mảng. Cùng GemmAccelerator, cùng tùy chọn xcup, GemmComputeCore là black box trong phép thử bộ nhớ. Các cảnh báo về pipe và weight_buffer trong lúc đọc file thư viện thuộc compute core riêng, không thuộc năm mảng trên.
