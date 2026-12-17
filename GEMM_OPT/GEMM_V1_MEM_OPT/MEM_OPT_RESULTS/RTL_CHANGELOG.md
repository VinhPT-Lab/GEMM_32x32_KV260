# Thay đổi RTL

Mã nguồn FPGA mới nằm trong ../rtl. Bản đối chứng nằm trong ../baseline/rtl và dùng chung axi_ip đã kiểm SHA256. Chỉ năm file RTL khác bản gốc.

|File|Thay đổi|
|---|---|
|GEMM_top.v|Mặc định ba P_*_BUFFER_DEPTH từ 2400 xuống 512.|
|GEMM_core.v|Đồng bộ mặc định GemmAccelerator, giữ truyền parameter tới input và output.|
|In_buffer.v|Depth 512. Hai số từ kỳ vọng và hai bộ đếm ghi dùng $clog2(depth+1). Địa chỉ vật lý dùng $clog2(depth).|
|Out_buffer.v|Depth 512. Tăng độ rộng so với địa chỉ cho số từ kỳ vọng, hai bộ đếm pipeline và bộ đếm stream. Tại địa chỉ cuối, prefetch về 0 tường minh.|
|Buffer_feeder.v|Đặt hai localparam depth vật lý bằng 128, độc lập với số bit cấu hình.|

Giá trị 512 cần 10 bit, dù địa chỉ 0…511 chỉ cần 9 bit. Nếu giữ số từ kỳ vọng ở 9 bit, job đầy sẽ bị hiểu thành 0, làm mất điều kiện ready và sai TLAST. Bộ đếm feeder sẵn có biểu diễn được 128. Không cắt địa chỉ feeder về 7 bit để che trường hợp vượt giới hạn.

Gemm_compute_core.v, PE, PE_row, PE_array, Signed_adder, Right_shifter, toàn bộ AXI và Tcl BD giữ nguyên. Không sửa phần mềm, bảng shift, DMA, PS hoặc lịch tính. Các script mô phỏng tạo bench dẫn xuất trong build. Không đưa mult_sim.v hay unisim.v vào synthesis.

Đối chiếu [patch](logs/rtl.patch) và [SHA256](logs/source_sha256.csv).
