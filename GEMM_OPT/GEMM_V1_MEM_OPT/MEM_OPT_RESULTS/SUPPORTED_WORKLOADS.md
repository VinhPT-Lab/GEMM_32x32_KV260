# Điều kiện chạy job

Dùng M là số hàng phần cứng, B = K_padded/32 và C = N_padded/32. Pad K và N bằng 0 đến bội số 32 nếu cần. Cắt phần đệm ở đầu ra. Áp dụng đồng thời các điều kiện sau trước khi gửi DMA.

|Kiểm tra|Giới hạn|
|---|---|
|Trường row, K blocks, N blocks|9, 5, 5 bit. Các số đếm phải dương.|
|Feature Input|M × B ≤ 512 từ, địa chỉ row × B + k_block|
|Weight Input|32 × B × C ≤ 512 từ, nạp theo hàng K rồi n_block|
|Result|M × C ≤ 512 từ, địa chỉ n_block × M + row, phát theo row rồi n_block|
|Feature Feeder|M ≤ 128, tái sử dụng cho mỗi K block|
|Weight Feeder|32 × C ≤ 128, địa chỉ row_in_block × C + n_block|

Với M từ 2 đến 128 và C từ 1 đến 4, B tối đa là min(31, floor(512/M), floor(16/C)). Do đó K tối đa toàn cục là 512, chỉ đạt khi M ≤ 32 và N_padded = 32. Với M = N = 128, K tối đa 128. Đây là miền theo dung lượng sau khi loại M = 1. Mô phỏng lấy mẫu, chưa chứng minh mọi tổ hợp.

**Không gửi M = 1 trực tiếp.** Cả hai bản đều sai số và lặp TLAST ở 1×64×64. Trong In_buffer, lúc bắt đầu đọc, r_feature_read_row được đặt bằng 1. Với một hàng, điều kiện cuối hàng là 0, khác con trỏ vừa nạp. Feeder cũng có logic dành cho hàng kế tiếp. Không sửa controller trong phiên bản này. Với một hàng, pad thêm hàng 0 rồi bỏ kết quả hàng phụ hoặc dùng CPU.

Luôn cấu hình lúc idle, chờ ổn định rồi mới gửi, giữ cấu hình suốt job, TSTRB đủ 32 byte và TLAST đúng beat cuối của từng stream. Nhận hết output trước job kế tiếp. Phần cứng không có bộ kiểm tra capacity mới. Job ngoài miền có thể gây tràn, kẹt hoặc trả dữ liệu sai.

Tách M, N trước khi tách K nếu có thể. Khi K vượt trần, chia K và quản lý scaling từng phần ở phần mềm. INT8 đã qua làm tròn và bão hòa nên không đảm bảo khôi phục được kết quả full K. Xem [sai số và lưu lượng](PERFORMANCE_COMPARISON.md). Backend gốc không được chỉnh để tự áp dụng các giới hạn này.
