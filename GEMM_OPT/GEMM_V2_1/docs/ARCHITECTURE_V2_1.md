# GEMM V2.1 — tile linh hoạt

Một START xử lý một tile M×N qua Q chunk, mỗi chunk K=64. M,N độc lập thuộc {32,64,96,128}. Array 32×32 weight-stationary và datapath DSP48E2 giữ nguyên. Hai input có ping-pong, output chỉ có một accumulator.

| RAM | Width × depth | Địa chỉ dùng | KiB | Macro 32×512 |
|---|---|---|---:|---:|
| Feature | 256×512 | 256×bank + b×M + r | 16 | 8 |
| Weight | 256×512 | 256×bank + b×N + 32g + t | 16 | 8 |
| Accumulator | 1024×512 | g×M + r | 64 | 32 |

Bank 0 luôn ở 0..255, bank 1 ở 256..511. loaded[0] chọn bank ghi, completed[0] chọn bank đọc. EMPTY → LOADING → READY khi đã nhận cả 2M và 2N beat → COMPUTING → EMPTY tại commit cuối. Mỗi luồng dừng độc lập khi đủ beat. Không ghi bank đang tính. Tối đa một chunk đệm trước.

## Lịch trong một chunk

block_id[2] là b=0,1. Với từng b, block_id[1:0] chạy g=0..N/32−1 rồi quay về 0. Mỗi block mất M+128 chu kỳ. Với t=0..31, r=0..M−1, step tính từ 0.

| Step | Tác vụ |
|---|---|
| 0..31 | Đọc 32 vector weight |
| 1..32 | Nạp vào hàng PE |
| 32..31+M | Đọc M vector feature |
| 33..32+M | Array nhận feature |
| 127..126+M | Đọc accumulator cũ trước commit một chu kỳ, trừ b=0 của chunk đầu |
| 128..127+M | Ghi M word INT32, mỗi word 32 lane |

Lần đầu cho mỗi g ghi đè mọi hàng đang dùng với tổng mới. Các lần sau cộng signed partial 21 bit mở rộng dấu vào INT32. Độ lớn tối đa 8192×128² = 134217728. Địa chỉ lớn nhất lần lượt là 2M−1, 2N−1 trong bank và MN/32−1 tại accumulator. Không cần xóa vùng ngoài tile. Reader bắt đầu sau commit cuối, chỉ tăng khi handshake, mỗi word thành bốn beat.

Compute = Q×2×(N/32)×(128+M). Không stall, stream = max(2M,2N) + Q + compute + 1 + MN/8. Mỗi chunk cần một chu kỳ launch. Có một chu kỳ đọc trước output. Chưa gồm giao dịch cấu hình và chi phí PS.
