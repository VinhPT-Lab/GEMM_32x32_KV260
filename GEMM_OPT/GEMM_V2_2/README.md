# GEMM32 ping-pong V2.2

Bản tối ưu buffer và thanh ghi từ `GEMM_V2_1` (ping-pong V2). Một bộ RTL dùng cho cả bitstream KV260 và PD Innovus 45nm.

**Giữ nguyên:** mảng 32×32 weight-stationary, ping-pong 2 bank, chunk K=64, tile 32/64/96/128, kết quả INT32, thanh ghi AXI-Lite, gói DMA.

**Chưa có:** bitstream, timing sau route, số liệu Genus/Innovus. Máy soạn gói này không có Vivado lẫn Innovus.

## 1. Flow

```mermaid
flowchart TD
  A[config.json của model] -->|tools/buffer_calc.py| B[K max, số bit accumulator, KiB, BRAM, chu kỳ]
  B --> C[rtl/ V2.2]
  C -->|verify.py| D{Khớp golden INT32?}
  D -->|Sai| C
  D -->|Đúng| E[ip/ cùng VLNV, cùng cổng với V2.1]
  E -->|vivado/build.tcl| F{WNS và WHS >= 0?}
  F -->|Không| C
  F -->|Có| G[results/: .bit, .bit.bin, .xsa, report]
  C -->|PE.v, PE_row.v| H[innovus/: sim, Genus, Innovus GPDK045]
  H --> I[results/summary.md: diện tích, timing, pJ/MAC]
```

| Bước | Lệnh | Đầu ra | Trạng thái |
|---|---|---|---|
| 1. Tính buffer | `python -X utf8 tools/buffer_calc.py` | Bảng mục 2 | Đã chạy |
| 2. Mô phỏng | `python verify.py mac` (rồi `perf`, `board`, `sky`, `dsp`) | `reports/` | Đạt 37/37 job |
| 3. Bitstream | `vivado -mode batch -source vivado/build.tcl` | `results/` | **Chưa chạy** |
| 4. PD 45nm | Mục 7 | `innovus/results/summary.md` | **Chưa chạy** |

## 2. Model và buffer

| | Qwen3-100M | SmolLM2-135M-Instruct |
|---|---|---|
| Hugging Face | `adrianrob/qwen3-100m-evon-base` | `HuggingFaceTB/SmolLM2-135M-Instruct` |
| Kiến trúc | `Qwen3ForCausalLM` | `LlamaForCausalLM` (cùng họ: RMSNorm, RoPE, SwiGLU, GQA) |
| Tham số | 107.768.576 | 134.515.008 |
| Hidden / FFN / số lớp | 512 / 1536 / 21 | 576 / 1536 / 30 |
| K lớn nhất | 1536 = 24 chunk | 1536 = 24 chunk |
| Dùng để | Chốt kích thước phần cứng | Chạy demo |

Qwen3-100M là model nền, và checkpoint đặt tên tensor kiểu Megatron (`linear_qkv`, `linear_fc1`), nên phải đổi tên và tách tensor trước khi chuyển sang GGUF. SmolLM2 ở định dạng Hugging Face chuẩn. Phần cứng chạy được cả hai.

**Accumulator 26 bit.** Tổng lớn nhất khi K=1536 là 1536×128×128 = 25.165.824, cần 26 bit có dấu. 26 bit an toàn tới 31 chunk (K=1984). START với hơn 31 chunk trả về ERROR, không tràn âm thầm.

| RAM | V2.1 | V2.2 |
|---|---:|---:|
| Feature | 256×512 = 16 KiB | 16 KiB |
| Weight | 256×512 = 16 KiB | 16 KiB |
| Accumulator | 1024×512 = 64 KiB | 832×512 = 52 KiB |
| **Tổng** | **96 KiB** | **84 KiB** |
| BRAM36 (lõi GEMM) | 22,5 | 20 (yosys) |
| Macro SRAM 32×512 (ASIC) | 48 | 42 |

**Vì sao không giảm độ sâu.** Một RAMB36 rộng 72 bit đã sâu 512, nên giảm độ sâu không bớt BRAM nào:

| Tile lớn nhất M×N | KiB | BRAM36 | Chu kỳ so với 128×128 |
|---|---:|---:|---:|
| **128×128 (đang dùng)** | 84 | 20 | 1,00× |
| 128×64 | 50 | 20 | 1,01× |
| 64×64 | 29 | 20 | 1,39× |
| 32×32 | 11 | 20 | 2,19× |

Chu kỳ tính với DMA lý tưởng, 1 beat mỗi chu kỳ, chưa gồm chi phí PS cho mỗi job. Tile 128×64 đáng dùng khi làm cả chip ASIC vì giảm 40% SRAM, nhưng phải sửa `tile = 128` trong `ggml-fpga/fpga-internal.h` và số job tăng gấp đôi.

## 3. Thanh ghi đã cắt

| Thay đổi | File | FF mỗi PE |
|---|---|---:|
| Gộp nhân và cộng vào một nhịp: bỏ thanh ghi tích (16) và psum trễ (21) | `PE.v` | 74 → 37 |
| Trễ feature giữa các hàng giảm từ 2i xuống i | `PE_array.v` | 7.936 → 3.968 bit toàn mảng |
| Bỏ reset trên datapath | `PE*.v` | Vivado hết phải thêm khoảng 11 LUT/PE để giả lập reset |
| Weight, feature, psum nằm trong DSP48E2 (BREG, AREG, PREG) | `PE.v` | FPGA chỉ còn feature ở ngoài DSP |
| Bộ đếm chunk 8 → 5 bit | `tile.sv` | 9 FF tổng |

| Lõi GEMM | V2.1 | V2.2 | Giảm | Nguồn |
|---|---:|---:|---:|---|
| FF, FPGA | 40.066 | 8.264 | 79% | V2.1: Vivado sau route. V2.2: yosys |
| LUT, FPGA | 14.223 | khoảng 2.260 | 84% | Như trên |
| FF, ASIC (cả `GEMM_top`) | 94.957 | 53.828 | 43% | yosys cả hai |
| FF, một hàng PE | 2.360 | 1.184 | 50% | yosys cả hai |
| DSP48E2 | 1.024 | 1.024 | 0 | |

Số V2.2 trên FPGA là ước lượng. Số chính thức lấy từ `results/utilization.rpt` sau khi chạy Vivado.

**Đánh đổi.** Độ trễ pipeline đổi từ 128 xuống 96 chu kỳ, nên mỗi block nhanh hơn. Đổi lại, đường tới hạn trong PE dài thêm một bộ cộng 21 bit. Ở 100 MHz còn dư nhiều; nếu muốn ép tần số rất cao trên 45nm thì bản hai nhịp cũ lợi hơn.

| M×K×N | V2.1, chu kỳ | V2.2, chu kỳ | Nhanh hơn |
|---|---:|---:|---:|
| 32×896×128 | 18.703 | 15.119 | 1,24× |
| 64×896×128 | 22.799 | 19.215 | 1,19× |
| 96×896×128 | 26.895 | 23.311 | 1,15× |
| 128×896×128 | 30.991 | 27.407 | 1,13× |

## 4. Lịch một block (M+96 chu kỳ)

| Step | Việc |
|---|---|
| 0..31 | Đọc 32 vector weight |
| 1..32 | Nạp vào từng hàng PE |
| 31..30+M | Đọc M vector feature |
| 95..94+M | Đọc tổng cũ từ accumulator (bỏ qua ở lần ghi đầu) |
| 96..95+M | Ghi M hàng kết quả |

96 = 31 (đọc feature) + 1 (RAM) + 31 (lệch hàng) + 2 (PE) + 31 (lệch cột).

## 5. Mô phỏng

Icarus Verilog 13, so mọi bit của mọi beat đầu ra với tích ma trận INT32 tính bằng NumPy. Không có sai lệch.

| Bộ | Job đạt | Nội dung |
|---|---:|---|
| `mac` | 22/22 | 16 cỡ tile, K=512/1024/1536 (Qwen3-100M), K=576/1536 (SmolLM2), 31 chunk với toàn −128, lỗi giao thức, stall ngẫu nhiên |
| `perf` | 6/6 | Đo chu kỳ, bảng mục 3 |
| `board` | 4/4 | Qua wrapper KV260, kiểm tra địa chỉ RAM |
| `sky` | 3/3 | 42 macro SRAM 32×512 |
| `dsp` | 2/2 | Cả 1.024 DSP48E2 bằng model UNISIM của Xilinx |

START với 32 chunk trả ERROR đúng như thiết kế. Testbench hàng PE khớp mô hình từng chu kỳ với cả bản Verilog thường và bản DSP48E2, và báo lỗi khi cố tình làm sai RTL.

Chạy lại được trên máy không có Vivado: cần Icarus Verilog 13 và NumPy. Có Vivado trên PATH thì `verify.py` tự dùng XSim.

## 6. Tạo bitstream

Cần Vivado **2022.2** kèm board file KV260 SOM 1.4. Bản build V2.1 cũ dùng tối đa khoảng 7 GB RAM.

```
vivado -mode batch -source vivado/build.tcl
```

- File tạm nằm ở `C:/gemm32_build` (đổi bằng biến `GEMM_BUILD`), tránh OneDrive khoá file và đường dẫn quá dài.
- Script in `STEP 1/6` tới `STEP 6/6`. Timing âm thì dừng, không xuất bitstream.
- Đầu ra trong `results/`: `GEMM_V2_2.bit`, `GEMM_V2_2.bit.bin`, `GEMM_V2_2.xsa` và các report.
- Script mới chỉ được chạy khô bằng lệnh giả, chưa chạy trên Vivado thật.

Block design và địa chỉ giữ nguyên, nên driver `gemm_v21_dual` và overlay V2.1 dùng lại được. Khi đưa lên board phải thay firmware và `firmware_sha256` trong `KV260_DEPLOY/V2_1`. Backend cho phép K tới 8192, còn phần cứng này tối đa 1984: hai model ở mục 2 không chạm giới hạn, model lớn hơn thì có.

## 7. PD trên Innovus 45nm

`innovus/` là gói `pe_row_innovus` cũ của bạn, thay RTL V2.2. Khối chạy PD vẫn là `ProcessingElementRow`.

```
cd innovus
CLK_PERIOD=10.0 ./sim/run_sim.sh
PDK=gpdk045 CLK_PERIOD=10.0 ./run_exp.sh base
PDK=gpdk045 CLK_PERIOD=10.0 ./run_exp.sh cg
```

Khác gói cũ:
- Không còn chân reset và chuỗi dịch weight; weight vào thẳng qua `i_weight_matrix` ở cạnh trên.
- `HDL_DEFINES` là `MAC_MODEL=1`, để Genus tổng hợp phép nhân thường thay cho DSP48E2.
- Biên hold sau CTS là 0,10 ns, giống bộ `_am_hu` trong báo cáo 2/12.
- Testbench tự so psum với mô hình, sai thì dừng.

Nếu script trên server mới hơn bản trong Downloads, chỉ chép `rtl/`, `sim/`, hai dòng `RST_PORT` và `HDL_DEFINES` trong env, đoạn `RST_PORT` trong `common.tcl`, và `02_floorplan.tcl`. Phải chạy lại `base` với RTL mới rồi mới so các thí nghiệm khác.

PD cả chip (pad ring, 32 row, 21 SRAM) nằm trong [pd45_chip/PLAN.md](pd45_chip/PLAN.md). GPDK045 không có SRAM nên SRAM là abstract theo mật độ OpenRAM FreePDK45.

## 8. Còn giảm được nữa nhưng chưa làm

| Cách | Lợi | Lý do chưa làm |
|---|---|---|
| Truyền feature qua cascade ACIN/ACOUT của DSP | Bỏ gần hết 7.936 FF còn lại trên FPGA | Buộc 32 chuỗi dài 32 DSP khi DSP đã dùng 82%. Dễ hỏng placement, cần Vivado để thử |
| Bỏ cổng HPM1 thừa trong block design | Khoảng 1.300 FF và 1.200 LUT | Sửa BD cần Vivado để kiểm |
| Ghép 2 phép nhân INT8 vào một DSP | Giảm tới một nửa DSP | Đổi datapath |
