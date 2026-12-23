# pd32_icc2 — GEMM32 V2.1 trên SAED32 (32nm), Design Compiler + ICC2

Cùng thiết kế với `../pd45_chip` (bản FPGA chạy Qwen2.5-0.5B), chỉ đổi bộ nhớ sang SRAM thật của SAED32.

| | 45nm (`pd45_chip`) | 32nm (`pd32_icc2`) |
|---|---|---|
| Tool | Genus + Innovus | DC + ICC2 |
| RAM | 24 macro abstract (64x256/64x512) | 76 macro SAED32 thật: 4 × `SRAM1RW256x128` (feature), 8 × `SRAM1RW64x128` (weight), 64 × `SRAM2RW128x32` (accumulator) = 1,87 mm². Bộ cũ 224 macro, 2,55 mm² vẫn chạy được: xem [Bộ SRAM](#bộ-sram) |
| PE row | cứng hoá riêng rồi ghép | phẳng (DC/ICC2 xử lý cả lõi) |
| Pad | có ring pad | có khi đặt `CHIP=1` (pad wire-bond của EDK) |

Máy mới, hoặc lần đầu chạy: làm theo [README_SETUP.md](README_SETUP.md) trước.

## Chạy
```bash
cd pd32_icc2
./run_icc2.sh check                          # kiểm tool, license, file SAED32 (vài giây)
./run_icc2.sh preflight                      # mở thử FC/DC + ICC2: license, NDM, TLU+ (vài phút)
nohup ./run_icc2.sh > run.log 2>&1 &         # cả chuỗi: check sramlib preflight padlib synth .. signoff
tail -F runs/log/icc2.log                    # log đầy đủ theo thời gian thực (run.log chỉ có dòng chính)
```

### Bộ SRAM
| `SRAM_SET` | Feature | Weight | Accumulator (2 cổng) | Macro | Diện tích SRAM | Die ước tính |
|---|---|---|---|---|---|---|
| `big` (mặc định) | 4 × `SRAM1RW256x128` | 8 × `SRAM1RW64x128` | 64 × `SRAM2RW128x32` | 76 | 1,87 mm² | 4,65 mm² |
| `small` | 64 × `SRAMLP1RW64x32` | 32 × `SRAMLP1RW64x32` | 128 × `SRAMLP2RW128x16` | 224 | 2,55 mm² | 5,64 mm² |

`big` cần EDK `lib/sram` (LEF và `.db`): tự tìm trong `~/PDK_SYNOPSYS/*/*/SAED32_EDK/`, để chỗ khác thì đặt `EDK_SRAM`. Lần chạy đầu, bước `sramlib` dùng `icc2_lm_shell` tạo `runs_lib/saed32_sram_big.ndm`; các lần sau và cả `smoke`, `CHIP=1` dùng lại file này. Máy không có EDK thì đặt `SRAM_SET=small`, SRAM lấy thẳng từ NDM của lab. Đổi bộ thì phải chạy lại từ `synth`. `lib/sram` chỉ có góc 0,95 V (ss) và 1,16 V (ff), nên với bộ `big` cả lõi chạy ở hai mức này; bộ `small` chạy 0,75 / 0,95 V. Vì vậy công suất và timing của hai bộ không so trực tiếp với nhau được. Không dùng `lib/sram_lp` cho bộ `big`: `.db` của nó thiếu các chân ngủ `SD`, `DS`, `LS` mà LEF có, `icc2_lm_shell` báo NDM-031 rồi dừng.

### Từng bước
Mỗi bước đọc checkpoint của bước trước, ghi checkpoint của nó, in 1 dòng `QOR`, thêm 1 hàng vào `runs/qor.csv`, rồi qua gate. Gate FAIL thì block vẫn được lưu rồi mới dừng: sửa xong chạy lại bước đó, hoặc gọi bước sau để đi tiếp (script in sẵn lệnh). `GATE_STOP=0`: chỉ báo, không dừng.

| Lệnh | Bước ICC2 bên trong | Đọc | Ghi |
|---|---|---|---|
| `./run_icc2.sh sramlib` | không (`icc2_lm_shell`) | LEF, `.db` SRAM của EDK | `runs_lib/saed32_sram_big.ndm` |
| `./run_icc2.sh smoke` | synth đến signoff, 10 SRAM | `rtl/smoke_core.v` và RTL RAM, PE | `runs_smoke/smoke.txt` |
| `./run_icc2.sh synth` | FC/DC | RTL | `runs/out/<top>.v`, `.sdc` |
| `./run_icc2.sh floorplan` | init, fp, pwr | netlist | block `<top>_init`, `_fp`, `_pwr` |
| `./run_icc2.sh place` | place | `<top>_pwr` | `<top>_place` |
| `./run_icc2.sh cts` | cts | `<top>_place` | `<top>_cts` |
| `./run_icc2.sh route` | route, finish | `<top>_cts` | `<top>_route`, `_finish` |
| `./run_icc2.sh signoff` | signoff | `<top>_finish` | `<top>_signoff`, `runs/out/` (.v, .def, SPEF, SDF, GDS) |
| `./run_icc2.sh all --from place --to route` | nhiều bước, một phiên tool | | |

`<top>` = `gemm_io` (lõi, `runs/`) hoặc `gemm_chip` (`CHIP=1`, `runs_chip/`). Block nằm trong `runs/gemm.nlib`. Cách cũ vẫn chạy: `FROM=pwr TO=pwr ./run_icc2.sh pnr`.

Report mỗi bước ở `runs/reports/<bước>/`: `util.rpt` (utilization, số cell), `timing_setup.rpt` / `timing_hold.rpt` (10 path xấu nhất), `congestion.rpt` (place, cts), `warnings.txt` (mã cảnh báo nhiều nhất, Error, lệnh lệch version), cộng report riêng của bước (`pwr_drc.rpt`, `route_check_*.rpt`, `signoff_*`…). Dòng QoR, ví dụ:
```
QOR place [PASS] wns=-0.12  tns=-3.40  nvp=41  whs=0.02  util=0.68  cells=251186  overflow=0.3   (tag=main)
```
`tns`/`nvp` đếm ở góc setup chính, tối đa `QOR_MAX_PATHS` path (vượt thì ghi `>=N`). Đặt `LABEL=keepout4` để đánh dấu hàng trong `qor.csv`.

### Dò lệnh lỗi trước khi chạy bản lớn
```bash
export SYN=fc PNR_SHELL=fc_shell        # csh: setenv SYN fc ; setenv PNR_SHELL fc_shell
./run_icc2.sh preflight
./run_icc2.sh smoke
```
**preflight** quét mọi lệnh, option, app option trong script rồi hỏi `help` của chính tool. Thiếu lệnh bắt buộc, NDM hay TLU+ (`PREFLIGHT_MISSING_MUST`, `PREFLIGHT_FAIL`) thì dừng. `PREFLIGHT_BAD_OPT`, `PREFLIGHT_BAD_APPOPT` chỉ là cảnh báo: chữ trong `help` có thể khác mẫu.

**smoke** chạy thật từ synth tới signoff trên thiết kế tí hon (`rtl/smoke_core.v`: 10 SRAM đủ 3 loại + một hàng 8 PE) với đúng script của bản lớn. Kết quả ở `runs_smoke/`, bảng cuối ở `runs_smoke/smoke.txt`:
- `SMOKE_OK`: mọi bước chạy tới cuối. Đọc thêm cột GATE và các dòng `Error` / `WARNING_TRY` in bên dưới.
- `SMOKE_FAIL n bước hỏng`: có bước dừng giữa chừng (`ERROR_STOP`); các bước sau vẫn được chạy thử để dò hết lỗi trong một lần.

Full chip: `CHIP=1 ./run_icc2.sh smoke` (kết quả `runs_smoke_chip/`, `PAD_OFFSET` mặc định 450 µm vì lõi thử nhỏ).

### Gate (ngưỡng trong `config.sh`)
| Bước | Chặn khi | Biến |
|---|---|---|
| synth | WNS < ngưỡng (mặc định không chặn: `logic_opto` chưa chèn buffer, WNS vô nghĩa) | `GATE_SYN_WNS_MIN` |
| fp | Thiếu SRAM đã khoá, có SRAM xoay 90°, utilization > ngưỡng hoặc pad sai | `GATE_FP_UTIL_MAX=0.80` |
| pwr | SRAM/pad chưa nối nguồn, còn dây nguồn treo, hoặc DRC mới vượt ngưỡng | `GATE_PWR_FLOAT_MAX=0`, `GATE_PWR_DRC_MAX=0` |
| place | cell sai chỗ; cell nằm trên rail không có nguồn; setup ss ≤ ngưỡng; overflow global route > ngưỡng | `GATE_PLACE_WNS_MIN=-0.5`, `GATE_CONG_MAX=1.0` (%) |
| cts | setup ss ≤ ngưỡng | `GATE_CTS_WNS_MIN=-0.3` |
| route, finish, signoff | setup/hold dưới ngưỡng; DRC > ngưỡng; antenna; DRV; (signoff) LVS, nguồn | `GATE_WNS_MIN=0`, `GATE_WHS_MIN=0`, `GATE_DRC_MAX=0` |

Số đo không đọc được (`-1`, tool in báo cáo khác mẫu) không chặn, xem tay report của bước. Riêng signoff thì chặn và ghi rõ số nào không đọc được, file nào chưa xuất được.

**Bước pwr.** Chân nguồn SRAM là các ô 0,3 µm trên M5 ở mép trên. Script thử lần lượt các cách nối chân vào ring M5/M6 quanh SRAM (`PG_PIN_RECIPE`), dừng ở cách đầu tiên sạch, không có thì giữ cách ít SRAM treo nhất, rồi ít DRC mới, rồi ít chân lỗi. Mỗi cách in một dòng `PWR cách …`, log riêng ở `reports/pwr/pwr_<cách>.log`. `m56_force` (bỏ kiểm DRC khi vẽ) chỉ được chọn khi `check_pg_drc` đo lại không thấy DRC mới, còn không thì chỉ để xem cái gì cản. Nối xong, rail M1 nào không chạm lưới thì bị gỡ và chỗ đó cấm đặt cell (`PWR rail cụt`).
DRC tính theo phần **tăng thêm** của từng loại so với trước khi vẽ (`pwr_drc_base.rpt`), vì frame SRAM có sẵn lỗi. Vẽ lưới xong mà số lỗi tăng thì in `PWR CẢNH BÁO` và tách theo vị trí: lỗi nằm trọn trong SRAM, lớp M1 tới M5, coi như có sẵn; còn lại tính cho lưới. Gate FAIL thì `reports/pwr/pg_probe.txt` có hình, via, vùng cấm quanh 1 chân VSS + 1 chân VDD lỗi và vị trí DRC từng loại.

### Knob theo bước
Đặt trong `config.sh` hoặc trước lệnh (`CORE_UTIL=0.65 ./run_icc2.sh floorplan`). Đổi `CLK_PERIOD`, `CORNERS`, `V_SS`/`V_FF`/`V_TT` thì chạy lại từ `floorplan` (clock và góc lưu trong block). Chạy lại một bước thì các bước sau nó cũng phải chạy lại, script không cho dùng block cũ.

| Bước | Knob | Ảnh hưởng | Mặc định | Nên thử |
|---|---|---|---|---|
| synth | `CLK_UNC` | biên setup: cao thì tool cố hơn (cell to hơn, diện tích tăng) | 0.25 ns | 0.15 / 0.25 / 0.35 |
| synth | `SYN_TO` | `logic_opto` nhanh, chưa buffer; `initial_opto` có buffer, timing tin được, lâu hơn | logic_opto | initial_opto khi cần đánh giá timing ở synth |
| synth, PnR | `VT_DONT_USE` | cấm loại ngưỡng: bỏ LVT giảm rò, chậm hơn | trống | `*/*_LVT` |
| synth, PnR | `OPT_POWER` | đổi sang HVT, thu nhỏ cell khi dư slack: giảm công suất, chạy lâu hơn | 1 | 0 / 1 |
| synth | `IO_DELAY_FRAC` | phần chu kỳ cho input/output delay | 0.30 | 0.2 / 0.3 |
| floorplan | `CORE_UTIL` | mật độ lõi: thấp thì dễ route, die to hơn | 0.70 | 0.65 / 0.70 / 0.75 |
| floorplan | `SRAM_KEEPOUT` | khoảng trống quanh SRAM (ring nguồn M5/M6 cần ~2,4 µm) | 3 µm | 3 / 4 / 5 |
| floorplan | `SRAM_ORIENT` | hướng SRAM được phép (không xoay 90°: sai hướng poly, chân nguồn không ra được) | `"R0 R180 MX MY"` | `R0` |
| floorplan | `PG_PIN_RECIPE` | cách nối chân nguồn SRAM: `m54`/`m56` lên bằng M4/M6, `_via` bỏ kiểm DRC ở via, `_w025` dây 0,25 µm | trống (tự thử) | tên cách đã sạch, để khỏi thử lại |
| floorplan | `PG_CHANNEL` | dải M4 trong khe giữa các SRAM để rail M1 ở đó có nguồn; tự gỡ nếu sinh DRC | 1 | 0 / 1 |
| floorplan | `PAD_OFFSET` (CHIP) | khoảng pad tới lõi | 340 µm | 340 / 360 |
| place | `PLACE_EFFORT` | mức tối ưu placement và giảm nghẽn | high | medium / high |
| place | `PLACE_MAX_UTIL` | mật độ tối đa vùng nghẽn | 0.85 | 0.75 / 0.85 |
| place | `MAX_NET_LEN` | dây dài hơn bị chèn buffer | 400 µm | 300 / 400 / 600 |
| place, route | `NDR_WEIGHT` | dây weight rộng + giãn ×2 trên M6..M8: ít nhiễu/trễ, tốn track | 1 | 0 / 1 |
| place, route | `MAX_LAYER` | lớp tín hiệu cao nhất | M8 | M7 / M8 |
| cts | `CTS_SKEW` | lệch clock mục tiêu: thấp thì cây clock nhiều buffer hơn | 0.15 ns | 0.10 / 0.15 / 0.20 |
| cts | `CTS_MAX_FANOUT` | fanout tối đa của buffer clock | 24 | 16 / 24 / 32 |
| cts | `CTS_MAXTRAN` | slew tối đa trên cây clock | theo thư viện | 0.15 / 0.20 / 0.30 |
| cts | `CTS_HOLD_UNC` | biên hold sau CTS | 0.10 ns | 0.05 / 0.10 |
| route | `ECO_ROUNDS` | số vòng route_opt + sửa DRC sau route | 3 | 2 / 3 / 5 |
| route | `ROUTE_ITERS` | vòng detail route tối đa | 40 | 40 / 60 |
| route | `REDUNDANT_VIA` | via đôi: bền hơn, có thể thêm DRC | medium | low / medium / high |
| signoff | `CORNERS` | số góc STA | 4 góc | `"ss125 ffm40"` khi thử nhanh |

### Sweep một knob
```bash
nohup tools/sweep.sh floorplan CORE_UTIL 0.65 0.70 0.75 > sweep.log 2>&1 &
tools/sweep.sh place PLACE_EFFORT medium high
```
Mỗi giá trị mở cùng checkpoint của bước trước (chuỗi chính), lưu block `<top>_<bước>_sw<giờ>_<KNOB>_<giá trị>`, report `runs/reports/<bước>_sw…/`, một hàng `qor.csv`. Chuỗi chính không bị đè. Cuối in bảng so sánh. Chạy lần lượt (15 GB RAM). Chọn xong: sửa giá trị trong `config.sh`, chạy lại bước đó (`./run_icc2.sh <bước>`) để ghi checkpoint chính. Sweep `floorplan` bắt đầu từ `fp` (giữ `init`).

Lịch sử thay đổi và QoR trước/sau: [docs/qor_log.md](docs/qor_log.md).

## Mức tối ưu (ngang bản 45nm `pd45_chip`, trừ ring pad)
| Bước | Làm gì | Cổng chặn |
|---|---|---|
| init | 4 góc: ss 0,95 V ở 125 °C và −40 °C (setup, −40 °C bắt hiệu ứng đảo nhiệt), ff 1,16 V ở −40 °C và 125 °C (hold); bộ `small`: 0,75 / 0,95 V; thêm tt nếu đặt `V_TT`; OCV derate 0,95/1,05; CRPR | đủ SRAM (76, bộ `small` 224) |
| fp, pwr | ICC2 tự đặt SRAM (keepout `SRAM_KEEPOUT`); vòng lõi M8/M9, lưới M7/M8, dải M2, ring M5/M6 quanh từng SRAM, rail M1 không đi qua SRAM, dải M4 trong khe giữa các SRAM (theo `pns.tcl` lab ICC2) | SRAM khoá đủ; nguồn không hở, không dây treo, không DRC |
| place | một buffer cạnh mỗi chân ra SRAM (`lib/sram` chỉ cho tải rất nhỏ); dây weight: NDR rộng + giãn ×2, ưu tiên M6..M8; CCD (lệch clock có lợi), tối ưu công suất (đổi sang HVT, thu nhỏ cell còn dư slack), thu hồi diện tích | setup ss > −0,5 ns |
| cts | skew mục tiêu 0,15 ns; CCD + công suất + sửa hold mức cao; sau CTS hạ biên hold 0,25 → 0,10 ns | setup ss > −0,3 ns |
| route | SI (né nhiễu xuyên âm), antenna (có `ANT_RULES`), CCD + công suất trong route_opt (tải tính dư 2% để DRV không dừng sát giới hạn), lặp ECO tới khi sạch; dây còn quá tải thì đổi cổng lớn hơn, cổng đã lớn nhất thì mỗi nhánh dài một buffer riêng | timing mọi góc + DRC + antenna + DRV |
| finish | dọn DRV còn sót như ở route, rồi lấp filler, router sửa DRC do filler gây ra; không giãn / nới dây vì làm tăng DRV; decap chỉ chèn khi thư viện ghi `DCAP` là loại filler, SAED32 thì không; còn lỗi timing/DRC thì gỡ filler, sửa, lấp lại | timing + DRC + antenna |
| signoff | đo lại có SI; LVS, nguồn; báo cáo 3 góc; netlist, netlist PG, DEF, SPEF, SDF từng góc, SDC, GDS nếu có | tất cả ở trên + LVS |

Góc SRAM đủ, không cần làm abstract: NDM tự tạo (bộ `big`, từ 4 file `.db` của EDK) có timing thật 4 góc (ss 0,95 V, ff 1,16 V, mỗi mức ở 125 °C và −40 °C), NDM của lab (`small`) có 8 góc; 4 góc flow dùng đều nằm trong đó. Cả hai không có tt nên góc tt mặc định tắt. NDM có tt thì đặt `V_TT=0.85` (chỉ báo cáo, không chặn). Số `-1` trong tóm tắt = tool in báo cáo khác mẫu, không đọc được số: mở `runs/reports/<bước>/` xem tay.
Nút chỉnh trong `config.sh`: `CORNERS` (mặc định 4 góc; `CORNERS="ss125 ffm40"` chạy nhanh hơn), `OPT_POWER=0` (tắt tối ưu công suất nếu chạy quá lâu), `V_TT` (mặc định `none`), `ANT_RULES`/`ANT_CELL`, `ECO_ROUNDS`, `NDR_WEIGHT=0` (tắt NDR nếu nghẽn), `CORE_UTIL`. Không có license DC Ultra thì `dc_syn` tự lùi về `compile -map_effort high`.

Máy không bật được DC (`Fatal: Design Compiler is not enabled. (DCSH-1)`): `SYN=fc ./run_icc2.sh` tổng hợp bằng Fusion Compiler (`scripts/fc_syn.tcl`, SRAM lấy thẳng từ NDM nên có timing thật), ra cùng netlist cho ICC2. Không có license ICC2 thì thêm `PNR_SHELL=fc_shell`. `GDS_STD`/`GDS_SRAM` nhận nhiều file cách nhau dấu cách (EDK để 1 GDS mỗi macro SRAM).

Khảo sát server cho bản full chip (có vòng pad), chỉ đọc, vài phút: `bash tools/find_on_server.sh` → ra `find_report.txt` (tool, license, thư viện SAED32 và các góc, pad IO kèm kích thước và chân, file công nghệ, deck DRC/LVS).

## Bản full chip có vòng pad (`CHIP=1`)
`CHIP=1 SYN=fc PNR_SHELL=fc_shell ./run_icc2.sh`: top `gemm_chip` (`rtl/gemm_chip32.v`) bọc `gemm_io` bằng pad wire-bond SAED32 của EDK (`lib/io_std`). Kết quả riêng trong `runs_chip/`, bản lõi trong `runs/` giữ nguyên.

| Phần | Cách làm |
|---|---|
| NDM pad | bước `padlib`: `icc2_lm_shell` đọc `saed32_io_wb_all.lef` + 4 `.db` (`ss0p95v`/`ff1p16v` × 125/−40 °C) → `runs_chip/lib/saed32_io_wb.ndm` |
| Pad | 39 vào `I1025_*`, 21 ra `D8I1025_*` (8 mA), mỗi cạnh thêm `VDD`/`VSS` (lõi) và `IOVDD`/`IOVSS`; 19 pad/cạnh xếp sát nhau ở giữa, 4 `CORNER`, filler `FILLER*` nếu tool nhận |
| Điện áp | lõi 0,95 V (ss) / 1,16 V (ff) vì thư viện pad chỉ có các góc này; VDDIO 2,25 / 2,75 V |
| Floorplan | lõi cách mép die `PAD_OFFSET=340` µm (pad 300 + 40 cho ring nguồn); hướng pad kiểm bằng vị trí chân PADIO so với chân vào lõi, sai thì lật cả cạnh, vẫn sai thì cổng chặn `fp` dừng |
| Nguồn | lưới VDD/VSS kéo tới vòng pad (`stop: pad_ring`); cổng chặn chỉ trên VDD/VSS, VDDIO/VSSIO báo cáo riêng (`reports/pwr/*_io.rpt`) |

Cách thứ hai, dựng vòng pad quanh lõi đã signoff, không phải chạy lại lõi (đã chạy trên Fusion Compiler thật, 23/12):
1. Chép thư viện thiết kế của lõi thành `runs_chip/pad.nlib`, sửa `BLOCK_LOI` ở đầu `tools/pad/xep_pad.tcl`.
2. Tự lập `tools/pad/pad_rieng.tcl` theo LEF của pad: bề ngang filler và vị trí thanh nguồn trong pad. Mẫu ở đầu hai script; số thật không đưa vào repo.
3. Trong môi trường của `config.sh` với `CHIP=1`: `fc_shell -f tools/pad/xep_pad.tcl`, rồi `fc_shell -f tools/pad/noi_pad.tcl`. Kết quả là block `thu_pad2`; phần chưa sạch ở `docs/THONG_SO_32NM.md` mục 9.

Vẽ ảnh dây từ DEF: `tools/ve_day/` (cách chạy ở đầu file).

Thứ tự pad từng cạnh ở `PAD_SIDES` (`scripts/common.tcl`); đổi cạnh của một cổng thì sửa cả biến thể `_EW`/`_NS` trong `rtl/gemm_chip32.v` (ICC2 báo lỗi nếu lệch). `EDK_IO` trống thì tự tìm `~/PDK_SYNOPSYS/*/*/SAED32_EDK/lib/io_std`. Chưa có: GDS của pad, bond pad/bump.

## Cần sửa
Chỉ `config.sh`. Đặt `SAED_REF` = thư mục gốc SAED32, nhận hai kiểu:
- bộ lab ICC2 `ref/` (có `CLIBs/`, `DBs/`, `tech/`): đủ hết;
- repo Gitee `yanfuti/yanfuti_icc2_block` thư mục `library/` (có `ndm/`, `tech/icc2`, `tech/tluplus`): đủ cho ICC2 nhưng **không có `.db`**, phải tự đặt `DB_SS`, `DB_SRAM` cho DC.

Bộ SRAM `big` cần thêm `EDK_SRAM` = thư mục `lib/sram` của EDK, nếu script không tự tìm thấy.

## Đã kiểm
- Lớp bọc RAM của cả hai bộ (`rtl/memory_saed32.v` cho `big`, `rtl/gemm_ram_saed32.v` cho `small`; chân theo `saed32sram.lef`, chân ngủ LS/DS/SD của bộ `small` buộc 0) so với RAM chuẩn: `tb/tb_ram32.sv` PASS; bỏ luật lb≠cb thì tb báo `SRAM_CONFLICT` và FAIL (đã thử). Cả chip `pd45_chip/tb/tb_chip.sv` với bộ `big`: TB PASS, 6 job không sai số nào, không có `SRAM_CONFLICT`. Số macro đếm bằng Yosys: 76 và 224, bản `smoke` 10 và 56.
- Cú pháp Tcl/bash; `check_env.sh` dò đúng file (cả TLU nominal, luật antenna) trên cây SAED32 giả.
- `run_icc2.sh preflight syn pnr report` chạy trọn (rc=0) với `dc_shell`/`icc2_shell` giả chạy script thật; DC không ra netlist và cổng cts FAIL đều dừng đúng. Cả 8 bước ICC2, DC và 2 preflight chạy trọn trong tclsh với lệnh Synopsys giả: luồng không lỗi Tcl; cổng chặn đúng khi thiếu macro, setup âm sau CTS, còn DRV, còn DRC; chạy lại `FROM=cts` và `V_TT=none` đều được; preflight báo FAIL khi NDM thiếu SRAM.
- Ước lượng diện tích: `python tools/est_area.py [CORE_UTIL]` lấy cell chuẩn từ lần tổng hợp FC 21/12 (1,32 mm², trước tối ưu) và SRAM theo LEF → die ~4,65 mm² ở 0,70 (bộ `small`: 5,64 mm²), hình `docs/floorplan_32nm_est.svg`. Báo cáo `docs/BaoCao_PD32_V2_1.docx` viết cho bộ 224 SRAM, cell chuẩn suy từ số FPGA nên die ghi 5,36 mm².

## Giả định chưa kiểm
- Hành vi SRAM SAED32 (ghi khi CSB=0,WEB=0; giữ O khi CSB=1) lấy theo mô hình tự viết trong `tb/tb_ram32.sv`. EDK có model Verilog thật (trong thư mục `verilog` của `lib/sram`, `lib/sram_lp`): nên chạy lại tb với nó.
- Góc SRAM: 4 góc mặc định có trong `saed32_sram_lp.ndm` bản Gitee (đã đọc); NDM của lab chưa so. NDM cell chuẩn của trường chưa xem: thiếu góc nào thì ICC2 lấy góc gần nhất, xem `runs/reports/init/init_pvt.rpt`. Đổi áp bằng `V_SS`, `V_FF`.
- Delay cổng vào/ra dùng chung một số (`IO_DELAY_FRAC`) cho cả setup lẫn hold, như bản 45nm: chưa phản ánh giao tiếp thật bên ngoài chip.
- Bộ `small` mà không có `.db` SRAM: DC coi SRAM là hộp đen (`rtl/sram_bbox.v`), timing tới/từ SRAM chỉ được tối ưu ở ICC2.
- Bộ `big`: bảng timing của SRAM chỉ đo tới một mức tải nhỏ, tải lớn hơn là ngoại suy; timing bản lớn chưa biết tới khi chạy place.
- Không có decap và chưa phân tích sụt áp.
- Đã chạy trên Fusion Compiler W-2024.09 thật (22/12/2026, bộ 76 SRAM): sramlib, preflight, synth, init, fp, pwr đạt; `smoke` chạy đủ mọi bước nhưng signoff còn FAIL, script đã sửa và từng phần sửa đã thử riêng trên tool thật, chưa chạy lại trọn (số ở `docs/qor_log.md`). Bản lớn đã qua place với setup dương, overflow 1,05% (ngưỡng 1,0%). Từ cts tới signoff đã chạy thật (22 và 23/12, kết quả và các lượt sửa ở `docs/KINH_NGHIEM_32NM.md`, bảng thông số ở `docs/THONG_SO_32NM.md`); `CHIP=1` và nhánh DC/ICC2 mới chạy với tool giả: lệnh lệch version in `WARNING_TRY`, lệnh bắt buộc lỗi thì dừng có `ERROR_STOP`. Vì vậy chạy `smoke` trước bản lớn.

## Lấy thư viện (đã tìm trên Gitee/GitHub, 12/2026)
| File | Nguồn |
|---|---|
| NDM (cell + 6 SRAM), `saed32sram.lef` (37 SRAM), tech `.tf`, TLU+ Cmax/Cmin + map, StarRC nxtgrd | Gitee `yanfuti/yanfuti_icc2_block` → `library/` |
| `.db`/`.lib`/`.v` cell chuẩn rvt/hvt/lvt, góc ss0p75v125c | GitHub `Anilesh-Benjamin/saed32nm_edk` |
| `.db` SRAM, GDS, model Verilog SRAM, bộ luật DRC/LVS | **không có công khai** — chỉ có trong SAED32 EDK của trường |
Các file SAED32 chỉ dùng cho học tập; không đưa vào repo của nhóm.
