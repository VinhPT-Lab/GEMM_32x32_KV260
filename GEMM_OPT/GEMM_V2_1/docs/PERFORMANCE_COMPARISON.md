# V2 và V2.1 — AXI GEMM_top

XSim MAC_MODEL, cùng seed và ma trận logic, input liên tục và output luôn ready. V2 pad cả hai chiều lên 128 và kiểm tra cả phần pad. V2.1 cấu hình đúng M,N từng job. Dữ liệu từ reports/{v2,perf}_{cycles.csv,xsim.log}. Chạy python compare.py để đối chiếu lại.

Tổng từ trước cấu hình đến handshake cuối. V2 ghi Q và START (8 chu kỳ), V2.1 thêm TILE_CONFIG (4 chu kỳ theo AXI master của testbench). Stream tính từ sau START. W là chu kỳ đọc weight vào PE, nằm trong compute. Wait là chờ input ban đầu và launch mỗi chunk, không gồm một chu kỳ prefetch output. Overlap đếm chu kỳ compute có ít nhất một input handshake. Các cột này có giao nhau.

| M×K×N | RTL | Tổng | Stream | Compute | W | Wait | Overlap | Output | Byte F/W/Y | GOPS | PE % | Speedup | Sai |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| 32×896×128 | V2 | 30999 | 30991 | 28672 | 3584 | 270 | 3315 | 2048 | 114688/114688/65536 | 22.73 | 11.56 | 1.00000× | 0 |
| 32×896×128 | V2.1 | 18715 | 18703 | 17920 | 3584 | 270 | 3315 | 512 | 28672/114688/16384 | 37.65 | 19.15 | 1.65637× | 0 |
| 64×896×128 | V2 | 30999 | 30991 | 28672 | 3584 | 270 | 3315 | 2048 | 114688/114688/65536 | 45.46 | 23.12 | 1.00000× | 0 |
| 64×896×128 | V2.1 | 22811 | 22799 | 21504 | 3584 | 270 | 3315 | 1024 | 57344/114688/32768 | 61.78 | 31.42 | 1.35895× | 0 |
| 96×896×128 | V2 | 30999 | 30991 | 28672 | 3584 | 270 | 3315 | 2048 | 114688/114688/65536 | 68.19 | 34.68 | 1.00000× | 0 |
| 96×896×128 | V2.1 | 26907 | 26895 | 25088 | 3584 | 270 | 3315 | 1536 | 86016/114688/49152 | 78.56 | 39.96 | 1.15208× | 0 |
| 128×896×128 | V2 | 30999 | 30991 | 28672 | 3584 | 270 | 3315 | 2048 | 114688/114688/65536 | 90.92 | 46.25 | 1.00000× | 0 |
| 128×896×128 | V2.1 | 31003 | 30991 | 28672 | 3584 | 270 | 3315 | 2048 | 114688/114688/65536 | 90.91 | 46.24 | 0.99987× | 0 |
| 32×64×32 | V2 | 4362 | 4354 | 2048 | 256 | 257 | 0 | 2048 | 8192/8192/65536 | 2.88 | 1.47 | 1.00000× | 0 |
| 32×64×32 | V2.1 | 526 | 514 | 320 | 64 | 65 | 0 | 128 | 2048/2048/4096 | 23.92 | 12.17 | 8.29278× | 0 |
| 128×896×32 | V2 | 30999 | 30991 | 28672 | 3584 | 270 | 3315 | 2048 | 114688/114688/65536 | 22.73 | 11.56 | 1.00000× | 0 |
| 128×896×32 | V2.1 | 7963 | 7951 | 7168 | 896 | 270 | 3315 | 512 | 114688/28672/16384 | 88.49 | 45.01 | 3.89288× | 0 |

Useful MAC = M×K×N logic. GOPS = 2×MAC×0,096/tổng tại 96 MHz danh định. PE % = 100×MAC/(1024×tổng). Speedup = tổng V2/tổng RTL xét. Không tính padding vào tử số. Đây là chỉ số từ mô phỏng, chưa đo Fmax hoặc tốc độ PS/DMA thực.

M nhỏ giảm số hàng feed và commit, vẫn còn 128 chu kỳ cố định mỗi block. N nhỏ giảm cả số block. Với 128×896×128, stream và compute bằng V2. Ghi cấu hình thêm 4 chu kỳ (~0,013%). Có thể bỏ write nếu đã biết shadow giữ đúng 0x8080 và nắm quyền độc quyền.
