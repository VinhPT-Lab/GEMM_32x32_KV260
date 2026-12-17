# Verification V2.1

Vivado XSim 2022.2, Python 3.11 + NumPy 2.4.6, seed 2709. Test qua AXI-Lite và ba AXI-Stream của GEMM_top, có thêm suite qua kv260_gemm. Golden nhân ma trận signed INT32 trực tiếp từ INT8 trước khi pack. So sánh toàn bộ 256 bit mỗi beat, kể cả khi stall, kiểm tra qualifier và vị trí TLAST. CSV đo từ sau START, gồm stall. Xem reports/<mode>_xsim.log và reports/<mode>_cycles.csv.

| Mode | Job đạt | Kiểm tra | Mismatch |
|---|---:|---|---:|
| mac | 23/23 | MAC_MODEL, 16 shape K=64 và 7 job nhiều chunk | 0 |
| dsp | 2/2 | DSP48E2 UNISIM + glbl, 128×64×128 rồi 32×64×32 | 0 |
| sky | 3/3 | 48 instance SRAM mô phỏng, thêm 96×128×64 | 0 |
| board | 4/4 | Wrapper TKEEP, readback, byte mask, kiểm tra địa chỉ khi đọc RAM và ghi accumulator, thêm 96×192×64 và 32×128×128 | 0 |
| perf | 6/6 | V2.1 continuous input, output ready | 0 |
| v2 | 6/6 | V2 gốc với cùng dữ liệu logic có zero padding | 0 |

## MAC_MODEL với gap và backpressure

K=64 bắt đầu 128×128 theo mặc định, sau đó 32×32, rồi hết các cặp còn lại với M,N thuộc {32,64,96,128}. Không reset giữa các job số học. Job đầu không stall, các job sau dùng random gap riêng cho từng input và random output ready. Job 1 ghi shadow M=64,N=96,Q=128 trong lúc job 32×32,Q=1 đang busy, kiểm tra snapshot cũ và giữ beat cuối sáu chu kỳ. Job 2 trì hoãn weight hơn 3000 chu kỳ.

| M×K×N | Q | Compute | Stream | Overlap |
|---|---:|---:|---:|---:|
| 32×128×32 | 2 | 640 | 889 | 81 |
| 32×896×128 | 14 | 17920 | 18941 | 3496 |
| 64×896×128 | 14 | 21504 | 23176 | 3733 |
| 96×1152×96 | 18 | 24192 | 25973 | 4026 |
| 128×2048×128 | 32 | 65536 | 68589 | 9815 |
| 32×8192×128 | 128 | 163840 | 164992 | 34316 |
| 128×8192×128 | 128 | 262144 | 265284 | 40113 |

Cả hai job K=8192 ép A[0,:]=−128, B[:,0]=−128, B[:,1]=127. Hai kết quả đầu là 134217728 và −133169152. Kiểm tra tổng số handshake, độ dài compute, bank khác nhau khi overlap, cấm collision RAM, output ổn định khi stall và DONE sau handshake cuối.

## Kiểm tra lỗi

Đạt các test M=0, N=33, Q=0/129, thiếu TLAST ở biên 64 beat cho từng input, TLAST sớm và thiếu ở kích thước mặc định, strobe sai, dư input, START khi busy, CLEAR, reset giữa packet và khi giữ output. Có kiểm tra thứ tự AW/W, response stall và mask. Loop dùng timeout mô phỏng.

Giới hạn xác minh gồm UNISIM chỉ K=64, mô hình SRAM thay thế, chưa có DMA vật lý, PS, cache maintenance hoặc kiểm thử trên board. Không suy ra timing sau route từ XSim.
