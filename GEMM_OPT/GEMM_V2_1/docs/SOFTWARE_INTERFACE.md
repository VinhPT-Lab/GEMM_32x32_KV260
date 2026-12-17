# GEMM V2.1 — giao diện KV260

Base dự kiến giữ 0xA0000000 trong BD. AXI-Lite 32 bit, cùng S_AXI_ACLK và S_AXI_ARESETN active-low. Giữ reset qua cạnh lên, nhả đồng bộ. Đợi phản hồi từng write hoặc dùng ordering MMIO tương đương.

| Offset | Truy cập | Nội dung | Reset |
|---|---|---|---|
| 0x00 | RW | K_CHUNKS, toàn bộ 32 bit phải nằm trong 1..128 | 0 |
| 0x04 | WO | bit 0 START, bit 1 CLEAR khi idle, xung ghi byte 0, START ưu tiên, đọc 0 | 0 |
| 0x08 | RO | bit 0 BUSY, 1 DONE, 2 ERROR | 0 |
| 0x0C | RW | [7:0] M, [15:8] N, [31:16] bỏ qua ghi và đọc 0 | 0x00008080 |

M,N là số hàng/cột trực tiếp, mỗi chiều 32/64/96/128. Ghi từng byte theo WSTRB. START khi idle chốt đồng thời ba tham số, xóa DONE cũ. Sai cấu hình → ERROR, BUSY=0, không nhận beat. START khi busy đặt ERROR và giữ job hiện hành. CLEAR không abort. Ghi cấu hình lúc busy chỉ đổi giá trị đọc lại và job sau. Phần mềm V2 bỏ qua 0x0C chạy 128×128 sau reset. Khi đổi client phải khôi phục 0x8080. V2 cũ không hỗ trợ packet ngắn, cần xác nhận overlay V2.1 trước khi dùng.

## Một job

1. Chia M/N logic thành tile ≤128, làm tròn đuôi lên 32. Q=ceil(K/64) ≤128. Pad bằng số nguyên 0. Dùng scale theo hàng feature và cột weight cố định suốt K. Không cắt K vượt 8192.
2. Kiểm tra idle và DMA sạch. Ghi 0x0C = (N << 8) | M, đọc lại. Ví dụ M=32,N=128 ghi 0x8020. Ghi đủ 32 bit Q tại 0x00. Arm DMA2 S2MM trước START=1.
3. Gửi cả hai MM2S, theo thứ tự chunk tăng dần riêng trên từng kênh. Poll đồng thời, cấp packet tiếp ngay khi kênh đó rảnh. Không đợi hết một luồng mới cấp luồng kia. Sync cache trước khi DMA đọc, chỉ tái sử dụng buffer sau completion.
4. Kiểm tra timeout và lỗi mọi kênh. Đợi DONE, BUSY=0, ERROR=0 và S2MM hoàn tất trước khi sync cho CPU, đọc kết quả và trim padding. Không khởi động job kế khi output chưa tiêu thụ.
5. Sai TLAST hoặc byte qualifier → ERROR, hạ BUSY. Stream dừng im cần watchdog host. Hủy output, reset DMA và reset đồng bộ core/streams nếu còn dữ liệu treo trước khi thử lại.

| Kênh | Packet | Byte | Beat | TLAST (từ 0) |
|---|---|---:|---:|---:|
| DMA0 feature | mỗi chunk | 64M | 2M | 2M−1 |
| DMA1 weight | mỗi chunk | 64N | 2N | 2N−1 |
| DMA2 result | mỗi job | 4MN | MN/8 | MN/8−1 |

Một beat 256 bit, TSTRB/TKEEP toàn 1. Chỉ truyền khi VALID và READY cùng cao. Giữ nguyên payload và TLAST khi stall. Simple DMA cần Q packet riêng cho mỗi input, không gộp chunk.

## Layout compact

Với q=0..Q−1, b=0..1, r=0..M−1, g=0..N/32−1, t,l=0..31, h=0..3, u=0..7. A và B tính từ gốc tile. Lane thấp nằm ở LSB.

| Stream | Beat trong packet | Giá trị |
|---|---|---|
| Feature | bM+r | byte l = A[r,64q+32b+l] |
| Weight | bN+32g+t | byte l = B[64q+32b+t,32g+l] |
| Result | 4(gM+r)+h | lane INT32 little-endian u = C[r,32g+8h+u] |

Input signed INT8. Với GGML W lưu dạng N hàng K phần tử, lấy B[k,n]=W[n,k]. Y = float(C)×sx[r]×sw[n]. Không shift hay saturation. Backend đề xuất M logic ≥32, decode M=1 trên CPU, cache W 256 MiB có giới hạn theo RAM, khóa cache gồm cả N tile và phiên bản layout.
