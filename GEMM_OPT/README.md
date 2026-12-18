# GEMM_OPT – GEMM Accelerator on Kria KV260

## A. [GEMM_V2_2](GEMM_V2_2/)

### 1. Những thay đổi so với V2.1

- **Buffer theo model ~100M tham số** (Qwen3-100M: hidden 512, FFN 1536): buffer 96 KiB → 84 KiB.
- **Cắt thanh ghi:** gộp nhân và cộng vào một nhịp trong PE, trễ feature giữa các hàng giảm từ 2i xuống i, bỏ reset trên datapath, dùng thanh ghi trong DSP48E2.
- **Accumulator 26 bit:** an toàn tới K = 1984 (31 chunk); quá giới hạn thì báo ERROR.
- **Độ trễ pipeline:** 128 → 96 chu kỳ.

Giữ nguyên thuật toán: mảng 32×32 weight-stationary, ping-pong 2 bank, chunk K = 64, kết quả INT32, thanh ghi AXI-Lite.

### 2. Số liệu và kết quả chính

| Thông số (cả thiết kế, sau route) | V2.1 | V2.2 | Mức giảm |
|---|---:|---:|---:|
| LUT | 24.490 | 12.323 | 49,7% |
| FF | 55.950 | 25.133 | 55,1% |
| BRAM36 | 36 | 33,5 | 6,9% |
| DSP | 1.024 | 1.024 | — |
| Clock | 100 MHz | 100 MHz | — |
| WNS | +2,900 ns | +1,740 ns | — |
| Estimated Power | 2,941 W | 2,896 W | 1,5% |

- Mô phỏng: 37/37 job khớp từng bit với golden INT32 (mac 22, perf 6, board 4, sky 3, DSP48E2 UNISIM 2).
- Bitstream: [results/](GEMM_V2_2/results/) (`GEMM_V2_2.bit`, `.bit.bin`, `.xsa`), Vivado 2022.2.
- Gói Innovus 45nm (GPDK045) có I/O pad ring: [pd45_chip/](GEMM_V2_2/pd45_chip/), chưa chạy trên tool thật.

Chi tiết: [Báo cáo V2.2](GEMM_V2_2/BAO_CAO_V2_2.md) | [Kế hoạch PD](GEMM_V2_2/pd45_chip/PLAN.md)

---

## B. [GEMM_V2_1](GEMM_V2_1/)

### 1. Những thay đổi so với phiên bản cũ

- **Ping-pong buffer:** Chia Feature Buffer và Weight Buffer thành hai bank Ping và Pong, mỗi bank 8 KiB. Trong khi PE Array sử dụng dữ liệu của một bank, DMA có thể nạp dữ liệu tiếp theo vào bank còn lại.
- **Memory right-sizing:** Giảm depth của ba buffer chính từ 2400 xuống 512, đồng thời loại bỏ hai buffer trung gian Feature Feeder và Weight Feeder.
- **Flexible tile:** Cho phép M và N thay đổi độc lập theo các kích thước 32, 64, 96, 128. Mỗi K-chunk có kích thước 64, hỗ trợ tích lũy K đến 8192 trong một hardware job.
- **INT32 Output:** Giữ nguyên kết quả tích lũy INT32, loại bỏ Shift Table, rounding và saturation ở đầu ra. Việc dequantization được thực hiện trên CPU.

Giữ nguyên PE Array 32×32, 1024 PE và Weight-Stationary Dataflow.

### 2. Số liệu và kết quả chính

**Dung lượng bộ nhớ**

| Buffer | Phiên bản cũ | V2.1 |
|---|---:|---:|
| Feature Input | 75 KiB | 16 KiB |
| Weight Input | 75 KiB | 16 KiB |
| Result Buffer | 300 KiB | 64 KiB |
| Feature Feeder | 16 KiB | 0 |
| Weight Feeder | 32 KiB | 0 |
| **Tổng** | **498 KiB** | **96 KiB** |

**Giảm 80,72% dung lượng bộ nhớ logic.**

**Kết quả FPGA Implementation**

| Thông số | Phiên bản cũ | V2.1 | Mức giảm |
|---|---:|---:|---:|
| LUT | 39.781 | 24.490 | 38,44% |
| FF | 85.656 | 55.950 | 34,68% |
| BRAM | 111 | 36 | 67,57% |
| DSP | 1.025 | 1.024 | — |
| Clock | 100 MHz | 100 MHz | — |
| WNS | +3,055 ns | +2,900 ns | — |
| Estimated Power | 3,046 W | 2,941 W | 3,45% |

**Kết quả RTL Simulation**

- 23/23 hardware jobs sử dụng MAC_MODEL và 2/2 jobs sử dụng DSP48E2 UNISIM đạt yêu cầu, không có mismatch so với INT32 golden model.
- Flexible tile giúp tăng tốc 1,66 lần tại workload M×K×N = 32×896×128 so với V2 fixed-tile.
- Tích lũy toàn bộ chiều K trong phần cứng, không cần xuất INT8 partial results để cộng dồn trên CPU.

Kết quả từ mô phỏng V2 trước khi bổ sung flexible tile:

- Ping-pong giúp giảm latency từ 9,70–10,94%.
- Tại M=N=128, K=8192, output traffic giảm từ 240 KiB xuống 64 KiB, tương đương 73,33%.

Chi tiết: [Architecture](GEMM_V2_1/docs/ARCHITECTURE_V2_1.md) | [Verification](GEMM_V2_1/docs/VERIFICATION_REPORT.md) | [Performance](GEMM_V2_1/docs/PERFORMANCE_COMPARISON.md) | [Implementation Reports](GEMM_V2_1/results/)

---

## C. [GEMM_V1_MEM_OPT](GEMM_V1_MEM_OPT/)

### 1. Những thay đổi so với phiên bản cũ

Chỉ tối ưu dung lượng bộ nhớ và điều chỉnh address, counter tương ứng với kích thước buffer mới.

Giữ nguyên PE Array, DSP datapath, Weight-Stationary Dataflow, Buffer Feeder, Shift Table, INT8 Output và giao diện phần mềm V1.

Không bổ sung Ping-pong hoặc cơ chế tích lũy K mới.

| Buffer | Depth cũ | Depth mới |
|---|---:|---:|
| Feature Input | 2400 | 512 |
| Weight Input | 2400 | 512 |
| Result Buffer | 2400 | 512 |
| Feature Feeder | 512 | 128 |
| Weight Feeder | 1024 | 128 |

### 2. Số liệu và kết quả chính

Dung lượng bộ nhớ giảm từ **498 KiB xuống 104 KiB, tương đương 79,12%.**

**Kết quả FPGA Implementation**

| Thông số | Phiên bản cũ | MEM_OPT |
|---|---:|---:|
| LUT | 39.781 | 39.600 |
| FF | 85.656 | 85.594 |
| BRAM | 111 | 44 |
| DSP | 1.025 | 1.025 |
| WNS | +3,055 ns | +3,046 ns |
| Estimated Power | 3,046 W | 3,027 W |

- Giảm 60,36% tài nguyên BRAM.
- Timing đạt yêu cầu tại 100 MHz, không có routing error.
- 19 cặp simulation trace của baseline và MEM_OPT tham chiếu trùng khớp trong 117.449 chu kỳ.

Do dung lượng buffer nhỏ hơn, software cần chia các ma trận lớn thành nhiều hardware jobs phù hợp.

| Tile M×N | K tối đa/job |
|---|---:|
| 32×32 | 512 |
| 64×64 | 256 |
| 96×96 | 160 |
| 128×128 | 128 |

Chi tiết: [RTL Audit](GEMM_V1_MEM_OPT/results/audit/AUDIT.md) | [Implementation Reports](GEMM_V1_MEM_OPT/results/)

---

## D. [llama.cpp](llama.cpp-fpga/)

### 1. Những thay đổi so với phiên bản cũ

- **FPGA Backend:** Tách phần xử lý FPGA thành backend riêng `ggml-fpga`, thay vì tích hợp trực tiếp vào `ggml-cpu`.
- **Dual-mode:** Một bộ software hỗ trợ cả MEM_OPT và V2.1, lựa chọn hardware trước khi chạy inference.
- **Software Tiling:** Hỗ trợ logical K đến 8192, không còn giới hạn K=896 như cấu hình offload cũ. Các phép MUL_MAT phù hợp với M ≥ 32 được offload xuống FPGA; decode M=1 vẫn chạy CPU.
- **Weight Cache:** Cache packed INT8 weights với dung lượng mặc định 256 MiB, có thể cấu hình và tái sử dụng qua nhiều graph trong cùng backend context.
- **Linux Driver:** Sử dụng kernel driver riêng cho từng accelerator, giảm dung lượng DMA buffer và bổ sung kiểm tra hardware identity.
- **Performance Monitoring:** Bổ sung đo throughput, latency, DMA traffic, cache hit rate, power, energy/token và numerical error. Kết quả được xuất dưới dạng CSV và JSON.

### 2. Số liệu và kết quả chính

**Các model mục tiêu**

| Model | Hidden Size | FFN Size |
|---|---:|---:|
| Qwen2.5-0.5B-Instruct | 896 | 4864 |
| Gemma 3 1B | 1152 | 6912 |
| Llama 3.2 1B | 2048 | 8192 |

**Dung lượng DMA Buffer**

| Buffer | Phiên bản cũ | V2.1 |
|---|---:|---:|
| Feature | 64 MiB | 8 KiB |
| Weight | 400 MiB | 8 KiB |
| Result | 64 MiB | 64 KiB |
| **Tổng** | **528 MiB** | **80 KiB** |

Dung lượng trên không bao gồm host weight cache.

**Software Verification**

- V2.1: 31 host regression cases PASS.
- MEM_OPT: 8.192 phần tử golden và 57.344 mẫu kiểm tra shift, rounding và saturation không có mismatch.
- Hỗ trợ Q4_K, Q5_K, Q6_K, Q4_0 và Q8_0 qua host verification.
- Cross compile ARM64 thành công bằng WSL Ubuntu 22.04, GCC 11.4.

**Runtime Mode**

| GGML_FPGA_MODE | Chức năng |
|---|---|
| off | CPU-only |
| mem_opt | GEMM_V1_MEM_OPT |
| v21 | GEMM_V2_1 |

Hướng dẫn build: [FPGA Build Guide](llama.cpp-fpga/FPGA.md)

Các file chạy board: [KV260_DEPLOY](KV260_DEPLOY/)

---

**Trạng thái hiện tại:** Đã hoàn thành RTL verification, FPGA implementation, bitstream và cross compilation. Kernel driver, DMA thực tế, inference và benchmark ba model trên KV260 chưa được xác minh. Power trong các bảng là giá trị ước tính từ Vivado, không phải công suất đo trên board.
