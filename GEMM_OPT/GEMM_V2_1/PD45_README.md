# GEMM32 V2.1: PD Innovus 45nm (GPDK045)

Trên GitHub: `GEMM_OPT/GEMM_V2_1` (bản máy: thư mục `GEMM32_V2_1`). Cùng flow PD với `GEMM_V2_2` (ring pad, cổng chặn mỗi bước, ECO, decap, QRC, `check`), chạy trên RTL V2.1 (`GEMM_OPT/GEMM_V2_1`, nhánh `gemm-opt`).
Mục đích: so diện tích / timing / công suất của V2.1 với V2.2 trong cùng điều kiện (100 MHz, cùng thư viện, cùng cách chọn RAM).

| Thư mục | Nội dung |
|---|---|
| `rtl/` | RTL V2.1 gốc (chỉ để đối chiếu, flow không đọc) |
| `innovus/` | Flow cứng hoá PE row (RTL V2.1 trong `innovus/rtl`) |
| `pd45_chip/` | Flow chip: RTL V2.1 + bản ASIC của RAM (`pd45_chip/rtl`), xem `pd45_chip/PLAN.md` |

Cách cài, những gì cần tìm và cần chốt trước khi chạy: xem [pd45_chip/README.md](pd45_chip/README.md). Script chưa chạy lần nào trên Genus/Innovus thật.

Chạy trên server:

    cd GEMM_OPT/GEMM_V2_1/pd45_chip
    vi config.sh                 # PDK_DIR, GPDK_KIT, CORES ...
    ./run_chip.sh check          # tới khi CHECK_ENV fail=0
    nohup ./run_chip.sh > run.log 2>&1 &

Những gì khác V2.2 và chỗ đã sửa: bảng đầu `pd45_chip/PLAN.md`.
