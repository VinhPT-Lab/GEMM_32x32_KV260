# Báo cáo ngắn: GEMM32 ping-pong V2.2

**Trạng thái:** RTL đã kiểm bằng mô phỏng (37/37 job khớp từng bit INT32). Bitstream đã build bằng Vivado 2022.2 ngày 18/12/2026: timing đạt, route sạch.

File build nằm trong `results/`: `GEMM_V2_2.bit`, `GEMM_V2_2.bit.bin`, `GEMM_V2_2.xsa`.

## Mục tiêu
Từ V2.1 (ping-pong V2): tính lại buffer cho model cỡ 100M tham số, cắt thanh ghi, không đổi thuật toán.
Giữ nguyên mảng 32×32 weight-stationary, ping-pong 2 bank, chunk K=64, kết quả INT32, thanh ghi AXI-Lite, gói DMA.

## Model dùng để chốt kích thước
Qwen3-100M (`adrianrob/qwen3-100m-evon-base`, 107,8M tham số): hidden 512, FFN 1536, 21 lớp. K lớn nhất là 1536, tức 24 chunk.
Accumulator 26 bit, an toàn tới 31 chunk (K=1984); quá 31 chunk thì trả ERROR, không tràn âm thầm.

## Kết quả
| | V2.1 | V2.2 | Giảm |
|---|---:|---:|---:|
| Buffer | 96 KiB | 84 KiB | 12,5% |
| BRAM36 (lõi GEMM) | 22,5 | 20 | 11% |
| FF FPGA (lõi GEMM) | 40.066 | 9.245 | 77% |
| LUT FPGA (lõi GEMM) | 14.223 | 2.046 | 86% |
| FF ASIC (`GEMM_top`) | 94.957 | 53.828 | 43% |
| FF một hàng PE | 2.360 | 1.184 | 50% |
| Độ trễ pipeline | 128 chu kỳ | 96 chu kỳ | 1,13–1,24× nhanh hơn |

Số FPGA của cả V2.1 và V2.2 đều lấy từ Vivado sau route.

**Cả thiết kế trên KV260** (PS + 3 DMA + GEMM, clock 100 MHz):

| Tài nguyên | Dùng | % chip |
|---|---:|---:|
| LUT | 12.323 | 10,5% |
| FF | 25.133 | 10,7% |
| BRAM36 | 33,5 | 23,3% |
| DSP48E2 | 1.024 | 82,1% |

- Timing: WNS +1,740 ns, WHS +0,010 ns, 0 đường lỗi trên 170.345 endpoint.
- Route: 82.232/82.232 net, 0 lỗi.
- Công suất ước lượng (vectorless): 2,896 W.

**Cách giảm:**
- Gộp nhân và cộng vào một nhịp trong PE.
- Trễ feature giữa các hàng giảm từ 2i xuống i.
- Bỏ reset trên datapath.
- Đẩy weight, feature, psum vào thanh ghi trong DSP48E2.
- Thu hẹp accumulator xuống 26 bit.

**Đánh đổi:** đường tới hạn trong PE dài thêm một bộ cộng 21 bit. Ở 100 MHz vẫn còn dư.

## Kiểm tra
Icarus Verilog, so mọi beat với tích ma trận NumPy:

| Bộ | Kết quả |
|---|---|
| mac | 22/22 |
| perf | 6/6 |
| board (wrapper KV260) | 4/4 |
| sky | 3/3 |
| dsp (1.024 DSP48E2, model UNISIM) | 2/2 |

## Việc còn lại
1. **Chạy trên board:** chép `GEMM_V2_2.bit.bin` vào overlay V2.1 và thay `firmware_sha256` trong `KV260_DEPLOY/V2_1` bằng SHA-256 của file `.bit.bin`. Chưa chạy trên KV260 thật.
2. **PD 45nm:** gói `pd45_chip/` (xem `pd45_chip/PLAN.md`), chạy trên server Chủ nhật 20/12.
