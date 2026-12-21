# pd32_icc2 — GEMM32 V2.1 trên SAED32 (32nm), Design Compiler + ICC2

Cùng thiết kế với `../pd45_chip` (bản FPGA chạy Qwen2.5-0.5B), chỉ đổi bộ nhớ sang SRAM thật của SAED32.

| | 45nm (`pd45_chip`) | 32nm (`pd32_icc2`) |
|---|---|---|
| Tool | Genus + Innovus | DC + ICC2 |
| RAM | 24 macro abstract (64x256/64x512) | 224 macro SAED32 thật: 96 × `SRAMLP1RW64x32` (feature, weight; 9.528 µm²) + 128 × `SRAMLP2RW128x16` (accumulator; 12.796 µm²) = 2,55 mm² |
| PE row | cứng hoá riêng rồi ghép | phẳng (DC/ICC2 xử lý cả lõi) |
| Pad | có ring pad | không (lab SAED32 không kèm thư viện IO) |

## Chạy
```bash
cd pd32_icc2
./run_icc2.sh check                          # kiểm tool, license, file SAED32 (vài giây)
./run_icc2.sh preflight                      # mở thử DC + ICC2: license, NDM, TLU+ (vài phút)
nohup ./run_icc2.sh > run.log 2>&1 &         # check preflight syn pnr report
tail -f run.log
FROM=cts ./run_icc2.sh pnr                   # chạy lại từ một bước ICC2
```
Bước ICC2: `init fp pwr place cts route finish signoff`. Cổng chặn ở `runs/gate/`, tóm tắt ở `runs/summary.txt`.

## Mức tối ưu (ngang bản 45nm `pd45_chip`, trừ ring pad)
| Bước | Làm gì | Cổng chặn |
|---|---|---|
| init | 4 góc: ss 0,75 V ở 125 °C và −40 °C (setup, −40 °C bắt hiệu ứng đảo nhiệt), ff 0,95 V ở −40 °C và 125 °C (hold); thêm tt nếu đặt `V_TT`; OCV derate 0,95/1,05; CRPR | đủ 224 SRAM |
| fp, pwr | ICC2 tự đặt SRAM, vòng + lưới M8/M9, rail M1 | SRAM khoá đủ; nguồn không hở, không DRC |
| place | dây weight: NDR rộng + giãn ×2, ưu tiên M6..M8; CCD (lệch clock có lợi), tối ưu công suất (đổi sang HVT, thu nhỏ cell còn dư slack), thu hồi diện tích | setup ss > −0,5 ns |
| cts | skew mục tiêu 0,15 ns; CCD + công suất + sửa hold mức cao; sau CTS hạ biên hold 0,25 → 0,10 ns | setup ss > −0,3 ns |
| route | SI (né nhiễu xuyên âm), antenna (có `ANT_RULES`), CCD + công suất trong route_opt, lặp ECO tới khi sạch | timing mọi góc + DRC + antenna + DRV |
| finish | giãn + nới dây (như `wire_opt` bản 45nm), decap rồi filler; còn lỗi timing/DRC thì gỡ filler, sửa, lấp lại | timing + DRC + antenna |
| signoff | đo lại có SI; LVS, nguồn; báo cáo 3 góc; netlist, netlist PG, DEF, SPEF, SDF từng góc, SDC, GDS nếu có | tất cả ở trên + LVS |

Góc SRAM đủ, không cần làm abstract: NDM SRAM của lab (`saed32_sram_lp.ndm`) có timing thật 8 góc (ss 0,75/0,95 V, ff 0,95/1,16 V, mỗi mức ở 125 °C và −40 °C); 4 góc flow dùng đều nằm trong đó. Không có tt nên góc tt mặc định tắt. NDM trường có tt thì đặt `V_TT=0.85` (chỉ báo cáo, không chặn). Số `-1` trong tóm tắt = tool in báo cáo khác mẫu, không đọc được số: mở `runs/rpt/` xem tay.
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
| Nguồn | lưới VDD/VSS kéo tới vòng pad (`stop: pad_ring`); cổng chặn chỉ trên VDD/VSS, VDDIO/VSSIO báo cáo riêng (`rpt/*_io.rpt`) |

Thứ tự pad từng cạnh ở `PAD_SIDES` (`scripts/common.tcl`); đổi cạnh của một cổng thì sửa cả biến thể `_EW`/`_NS` trong `rtl/gemm_chip32.v` (ICC2 báo lỗi nếu lệch). `EDK_IO` trống thì tự tìm `~/PDK_SYNOPSYS/*/*/SAED32_EDK/lib/io_std`. Chưa có: GDS của pad, bond pad/bump.

## Cần sửa
Chỉ `config.sh`. Đặt `SAED_REF` = thư mục gốc SAED32, nhận hai kiểu:
- bộ lab ICC2 `ref/` (có `CLIBs/`, `DBs/`, `tech/`): đủ hết;
- repo Gitee `yanfuti/yanfuti_icc2_block` thư mục `library/` (có `ndm/`, `tech/icc2`, `tech/tluplus`): đủ cho ICC2 nhưng **không có `.db`**, phải tự đặt `DB_SS`, `DB_SRAM` cho DC.

## Đã kiểm
- `rtl/gemm_ram_saed32.v` (chân theo `saed32sram.lef`, chân ngủ LS/DS/SD buộc 0) so với RAM chuẩn: `tb/tb_ram32.sv` PASS; bỏ luật lb≠cb thì tb báo `SRAM_CONFLICT` và FAIL (đã thử). Cả chip `pd45_chip/tb/tb_chip.sv` với RAM 32nm: TB PASS, không có `SRAM_CONFLICT`.
- Cú pháp Tcl/bash; `check_env.sh` dò đúng file (cả TLU nominal, luật antenna) trên cây SAED32 giả.
- `run_icc2.sh preflight syn pnr report` chạy trọn (rc=0) với `dc_shell`/`icc2_shell` giả chạy script thật; DC không ra netlist và cổng cts FAIL đều dừng đúng. Cả 8 bước ICC2, DC và 2 preflight chạy trọn trong tclsh với lệnh Synopsys giả: luồng không lỗi Tcl; cổng chặn đúng khi thiếu macro, setup âm sau CTS, còn DRV, còn DRC; chạy lại `FROM=cts` và `V_TT=none` đều được; preflight báo FAIL khi NDM thiếu SRAM.
- Ước lượng diện tích (chưa chạy tool): `python tools/est_area.py [CORE_UTIL]` → die ~5,36 mm² ở 0,70, hình `docs/floorplan_32nm_est.svg`; báo cáo `docs/BaoCao_PD32_V2_1.docx`.

## Giả định chưa kiểm
- Hành vi SRAM SAED32 (ghi khi CSB=0,WEB=0; giữ O khi CSB=1) lấy theo mô hình tự viết trong `tb/tb_ram32.sv`. Có model Verilog thật của SAED32 thì chạy lại tb với nó.
- Góc SRAM: 4 góc mặc định có trong `saed32_sram_lp.ndm` (đã đọc). NDM cell chuẩn của trường chưa xem: thiếu góc nào thì ICC2 lấy góc gần nhất, xem `runs/rpt/init_pvt.rpt`. Đổi áp bằng `V_SS`, `V_FF`.
- Không có `.db` SRAM công khai: DC coi SRAM là hộp đen (`rtl/sram_bbox.v`), timing tới/từ SRAM chỉ được tối ưu ở ICC2.
- Các lệnh ICC2 chưa chạy trên tool thật: lệnh lệch version in `WARNING_TRY`, lệnh bắt buộc lỗi thì dừng có `ERROR_STOP`.

## Lấy thư viện (đã tìm trên Gitee/GitHub, 12/2026)
| File | Nguồn |
|---|---|
| NDM (cell + 6 SRAM), `saed32sram.lef` (37 SRAM), tech `.tf`, TLU+ Cmax/Cmin + map, StarRC nxtgrd | Gitee `yanfuti/yanfuti_icc2_block` → `library/` |
| `.db`/`.lib`/`.v` cell chuẩn rvt/hvt/lvt, góc ss0p75v125c | GitHub `Anilesh-Benjamin/saed32nm_edk` |
| `.db` SRAM, GDS, model Verilog SRAM, bộ luật DRC/LVS | **không có công khai** — chỉ có trong SAED32 EDK của trường |
Các file SAED32 chỉ dùng cho học tập; không đưa vào repo của nhóm.
