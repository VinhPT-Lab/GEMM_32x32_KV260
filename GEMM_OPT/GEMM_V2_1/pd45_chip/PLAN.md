# Kế hoạch và quyết định thiết kế, chip GEMM32 V2.1 45nm

Cài và chạy: xem [README.md](README.md). File này giữ lý do của từng lựa chọn.

Cùng flow, cùng cổng chặn, cùng ring pad với bản V2.2 (`GEMM32_V2_2/pd45_chip`); chỉ RTL là V2.1 (`GEMM_OPT/GEMM_V2_1`).
Khác V2.2, đã tính sẵn trong flow:

| | V2.1 | V2.2 | Chỗ sửa |
|---|---|---|---|
| PE | 2 nhịp, 74 flop, có reset bất đồng bộ `i_rst_n` | 1 nhịp, 37 flop, không reset | `innovus/env*.tcl`: `RST_PORT i_rst_n` (false path); `innovus/sim/tb_pe_row.v`: mô hình 2 nhịp + reset |
| Lệch feature giữa các hàng | 2i: 7.936 flop | i: 3.968 flop | `chip_cfg.tcl`: `CFG(chan)` 80 um (V2.2: 40) |
| Accumulator | 32 bit x 32 cột = 16 RAM 64x256 | 26 bit = 13 RAM | `chip_cfg.tcl`: `CFG(acc_rams)` 16; `plan.tcl`, `gen.py`, `chip_syn.tcl` đọc số này |
| K lớn nhất | 128 chunk = 8.192 | 31 chunk = 1.984 | tb_chip thêm job K=4096 |
| Bản ASIC | N chỉ 32 hoặc 64 (RAM weight và accumulator sâu 256), như V2.2 | giống | `rtl/tile.sv` |
| Row trong mảng | `PE_array.v` bỏ `#(...)` khi gọi row (row là macro cứng; giá trị bằng mặc định) | không có tham số | `rtl/PE_array.v` |

Mục tiêu theo thứ tự: chạy sạch timing/DRC/antenna/DRV, có I/O ring, rồi mới tới diện tích nhỏ. Thời gian chạy không quan trọng.
Clock 10 ns = 100 MHz, như bản V2.2 để so cùng điều kiện.
Mọi bước nối nhau bằng **cổng chặn**: bước nào không đạt thì dừng ngay, in lý do, không chạy tiếp trên kết quả hỏng.

## 1. Chuẩn bị (5 phút)

Chép cả thư mục `GEMM32_V2_1` lên server, giữ nguyên `innovus/` và `pd45_chip/` cạnh nhau.
Chép thêm `gpdk045_v_6_0.tar.gz` (409 MB, không có trên GitHub).

    cd GEMM32_V2_1/pd45_chip
    chmod +x run_chip.sh
    find / -iname "*giolib045*.lef" 2>/dev/null     # có pad thật thì ghi đường dẫn vào GIO_LEF
    find / \( -iname "*sram*.lib" -o -iname "*memory*compiler*" \) 2>/dev/null | head   # có SRAM thật thì báo tôi
    grep -c "^MACRO DECAP" /data/loadtest-eda-design/INNOVUS/DESIGN/GPDK/LIBS/GPDK045/gsclib045.lef   # 0 = không có decap
    tar xzf gpdk045_v_6_0.tar.gz -C ~/                # bộ GPDK045 đầy đủ: lấy QRC (khoảng 1,3 GB sau giải nén)
    export GPDK_KIT=~/gpdk045_v_6_0                  # hoặc ghi vào config.sh; trống thì RC lấy từ LEF như cũ
    vi config.sh                                    # chỉ file này: PDK_DIR, GIO_LEF, CORES, GPDK_KIT

## 2. Chạy

    ./run_chip.sh check              # vài giây, không cần license: tool, license, LEF/lib, QRC, CRLF, đĩa, CORES
                                     # FAIL thì sửa config.sh (hoặc module load) rồi chạy lại tới khi fail=0
    ./run_chip.sh preflight          # vài giây: có đủ tool, file, lệnh Innovus không
    nohup ./run_chip.sh > run.log 2>&1 &
    tail -f run.log

`./run_chip.sh` chạy lần lượt `check preflight abstract row syn pnr report`. Chạy lại một phần:

| Muốn | Lệnh |
|---|---|
| Một hoặc vài bước | `./run_chip.sh syn pnr` |
| Innovus chip từ bước 05 (đọc db của 04) | `FROM=05 ./run_chip.sh pnr` |
| Chỉ xem floorplan + ring pad | `TO=02 ./run_chip.sh pnr`, mở `runs/chip/rpt/plan.svg` |
| Thang mật độ row khác | `ROW_UTILS="88 85" ./run_chip.sh row` |
| Độ nhạy SRAM (chạy thêm sau lần chính) | `SRAM_UM2_PER_BIT=1.20 ./run_chip.sh abstract syn pnr report` (chép `runs/chip` ra chỗ khác trước) |

Mức row nào đã chạy và đạt thì lần sau không chạy lại. Mức chạy lại thì kết quả cũ của mức đó bị xoá trước.
Log cũ của mỗi tool chuyển vào `log/old/<giờ>/`; cổng chặn từ bước `FROM` trở đi bị xoá trước khi chạy, nên report chỉ có kết quả của lần chạy này.
Lỗi Tcl giữa một bước in `ERROR_STOP: bước ...` và dừng flow, không treo ở dấu nhắc Innovus.

## 3. Các bước và cổng chặn

| Bước | Làm gì | Đạt khi | Không đạt thì |
|---|---|---|---|
| check | `tools/check_env.sh`: tool trong PATH, python3 >= 3.6, license, PDK_DIR/LEF/3 lib (đủ lớp, cell FILL/TIE...), QRC, GIO_LEF, thử gen.py, CRLF, ghi được runs/, đĩa, CORES | In `CHECK_ENV fail=0` | Gửi toàn bộ chữ in ra |
| preflight | Kiểm genus/innovus/python3, LEF, 3 lib, tên lệnh Innovus | In `PREFLIGHT_OK` | Gửi `runs/log/preflight.log` |
| abstract | `abstract/gen.py` đọc LEF/lib thật, sinh LEF+LIB cho SRAM, pad, `tech.tcl` (site, lớp, filler, ICG...) | Có `runs/abstract/tech.tcl` | Lỗi đơn vị lib: gen.py cần 1ns/1pF |
| row | Cứng hoá `ProcessingElementRow`, thử mật độ 55% rồi 45% (`ROW_UTILS`), lấy mức **đầu tiên** sạch | `tools/row_ok.py`: setup SS và hold FF >= 0, DRC 0, antenna 0, có LEF + 3 lib | Hết thang: gửi dòng `ROW FAIL` của từng mức |
| syn | Sinh lại abstract với hình RAM khớp row (log in `== RAM shapes: ...`), rồi Genus chip: pad + gemm_io + GEMM_top, row/RAM/pad là macro | 32 row, 21 RAM, 60 pad, không có instance thiếu định nghĩa | `runs/chip/rpt/syn_unresolved.rpt` |
| pnr 02 | Floorplan theo `scripts/plan.tcl`, ring pad, đặt macro, chặn cell trong mảng | Mọi macro và pad `fixed`; mật độ cell mức chip `std_util` <= 0,62 | `ERROR_STOP` ghi rõ tên pad/RAM không tìm thấy |
| pnr 03 | Ring M10/M11, dây M5 ngang qua row/RAM, M4 trong vùng cell, M10 dọc | Chạy xong | `rpt/power_conn.rpt` |
| pnr 04 | place_opt, tie cell; 256 dây weight đi lớp M7–M9, rộng gấp đôi | setup SS > -0,5 ns | Gửi `rpt/place` |
| pnr 05 | CTS, hold 0,10 ns | setup SS > -0,3 ns | Gửi `rpt/cts*` |
| pnr 06 | Route có SI, opt sau route | Chạy xong (in số DRV) | `rpt/drv_route.rpt` |
| pnr 07 | **ECO** tối đa 5 vòng: opt setup/hold, sửa DRV mọi vòng còn vi phạm, `route_eco -fix_drc` | timing >= 0, DRC 0, antenna 0, DRV 0 | Sửa `CFG(eco_rounds)` trong `scripts/chip_cfg.tcl`, `FROM=07` |
| pnr 08 | Via nhiều lỗ + giãn dây, rồi filler + decap; hỏng thì gỡ filler, ECO lại, lấp lại | timing >= 0, DRC 0 | `FROM=08` |
| pnr 09 | Signoff setup SS + hold FF; bật thêm TT để báo công suất; netlist, SDF, DEF | timing >= 0, DRC/antenna/connectivity/DRV 0 | `runs/chip/summary.txt` |

## 4. Gửi lại cho tôi sau khi chạy

- `run.log` (hoặc 40 dòng cuối)
- `runs/row/chosen.txt`, `runs/row/macro.txt`
- `runs/chip/gate/*.txt`, `runs/chip/summary.txt`, `runs/chip/rpt/plan.svg`
- Các dòng có `IMPEXT` hoặc `RC corner` trong log Innovus chip và row: QRC có nạp và map lớp được không
- `runs/chip/rpt/drv_*.rpt` nếu `drv` khác 0
- `runs/log/warnings_try.txt`: lệnh lệch cú pháp so với bản Innovus trên server (đã bỏ qua, cần sửa cho lần sau)

## 5. Quyết định đã chốt

| Bước | Chọn | Lý do | Ràng buộc với bước khác |
|---|---|---|---|
| Giao tiếp ngoài chip | Một AXI4-Stream 32 bit vào + TDEST (`in_sel`), một AXIS 16 bit ra, lệnh AXI-Lite đi qua TDEST=2 | 60 pad tín hiệu. AXI gốc ra pad cần ~970 pad, die ~400 mm² | Host cần bộ chuyển DMA -> word + TDEST; nghẽn IO |
| Phân cấp | 1 PE row cứng, dùng lại 32 lần | Như bản SKY130; row nhỏ thì ép mật độ được cao | Row xong mới ghép chip |
| Corner | Tối ưu setup ở SS, hold ở FF; TT chỉ bật ở signoff | Còn 2 lượt timing thay vì 4 | Chip cần lib TT của row nên row cũng bật TT ở signoff |
| Clock | 10 ns cho row và chip | Row cũ dư 4,32 ns: tool dùng cell nhỏ | Ép nhanh hơn sẽ làm to cell |
| Buffer | N tối đa 64 | SRAM 84 -> 50 KiB, chậm khoảng 1% với DMA lý tưởng | Phần mềm chia tile N <= 64 |
| SRAM | 4 macro 64x512 (feature), 16 macro 64x256 (accumulator), 4 macro 64x256W (weight: cùng RAM, lật MX cho chân quay xuống mảng). Hình của cả 3 loại tính lại ở đầu bước syn từ row đã chọn (`abstract/gen.py`, `fit_shapes`) | Ít macro, chân cùng một cạnh. Không còn góc trống: RAM weight phủ đúng đỉnh mảng (mỗi RAM trên 8 cột PE nó cấp), cột RAM feature cao tới đỉnh RAM weight, hàng RAM accumulator rộng tới mép phải mảng | Abstract theo mật độ OpenRAM: 3,15 / 3,72 um²/bit |
| Clock gating | Bật ở row và chip | -2,6% core, -4,7% pJ/MAC (báo cáo 2/12) | Tên ICG lấy tự động từ LEF |
| Mật độ row | Thử 55%, hỏng thì 45% | Ưu tiên chạy sạch trước: cùng row này đã sạch ở 53% với OpenROAD trên Nangate45 (chỉ corner TT). Sạch rồi mới thử `ROW_UTILS="75 65 55"` để die nhỏ hơn | Dày quá thì không còn chỗ cho ECO |
| Mật độ cell mức chip | 60% (`CFG(std_util)`): dải cell dưới mảng tự nới theo lượng cell Genus báo; 40% còn lại cho buffer CTS, sửa hold, ECO, decap, filler. Không chừa khe riêng giữa macro: halo 4 um quanh mỗi macro đã chặn cell | Khe hẹp giữa hai macro mà có cell thì nghẽn dây | `plan.tcl` tính lại mật độ từ toạ độ đã đặt, vượt 0,72 thì dừng |
| Lever diện tích | Genus effort high, area recovery, area reclaim sau route (bảo toàn hold/setup), place cong effort high | Mỗi lệnh lệch version chỉ bị bỏ qua, có ghi log | |
| act, useful skew | Tắt | Ở 45nm act +1,7% core; useful skew 0% diện tích và +1,3% năng lượng | |
| MBFF, đa Vt | Không | GPDK045 không có cell | |
| Kim loại | Row dùng M1-M4, chip từ M5 trở lên | Dây weight chạy đè qua row | Row không được dùng M5 |
| Hình row | Cao đúng 19 hàng cell, lề 0, 32 cột rộng bằng nhau | Rail trên/dưới khác net; xếp ở hàng chẵn, khe 1 hàng thì hai row không chập rail | `plan.tcl` dừng nếu số hàng chẵn |
| Chân row | psum vào (trên) và ra (dưới) cùng x, weight ở trên, Metal4, trên track | Row trên nối row dưới bằng đoạn M4 thẳng 1,71 um | Sọc nguồn M4 mỗi 4 cột, chân nằm sau sọc |
| Trong mảng | Chặn cell, cắt hàng cell | Khe 1 hàng không có nguồn tốt | Thanh ghi lệch pha nằm ở kênh trái và dải dưới |
| RC dây | QRC rcworst/typical/rcbest của gpdk045_v_6_0 cho cả row và chip | Timing sau route sát thực tế hơn RC trong LEF | Row và chip phải cùng bộ QRC; thiếu file thì về RC trong LEF |
| Dây weight | 256 dây đi M7–M9, rộng và giãn gấp đôi | Dài khoảng 1,1 mm qua mảng không đặt được buffer | Chỉ ở mức chip; row vẫn chỉ dùng M1–M4 |
| Decap | Lượt riêng **trước** filler, ở cả row và chip: mọi khe trống vừa decap đều thành decap | Tụ nguồn không tốn thêm diện tích; chung một lệnh thì FILL to có thể chiếm khe trước | Không có Voltus/PGV cho macro nên không đặt decap theo IR; số decap ghi trong `summary.txt` |
| Metal fill | Không chèn trong row; chip chưa chèn (chưa có GDS) | Fill trong row đè lên dây M5+ của chip | Khi có GDS thì fill ở mức chip |
| ECO | Sau route tối đa 5 vòng, sau filler thêm 1 vòng | Sửa DRC, DRV, hold còn sót | Không sửa row ở mức chip |

## 6. Floorplan chip (ước lượng)

![plan](plan_estimate_openram.svg)

Hình trên: SRAM OpenRAM, row giả định 1996,8 um (die 5,91 mm²). Mức 1,20 um²/bit: [plan_estimate.svg](plan_estimate.svg) (4,59 mm²).
Hình thật sau bước 02: `runs/chip/rpt/plan.svg`.

- Trên: 4 RAM weight. Trái: 4 RAM feature + kênh 80 um cho thanh ghi lệch hàng. Giữa: 32 row, row 0 trên cùng.
  Dưới mảng: dải cell lệch cột/cộng dồn. Đáy: 16 RAM accumulator.
- Row V2.1 chưa chạy nên chưa biết rộng bao nhiêu (PE gấp đôi flop nên rộng hơn row V2.2 1203 um). Die theo độ rộng row,
  120.000 um² cell mức chip (tính bằng `plan.tcl`, khe hở giữa các khối <= 10 um, không chồng lấn):

  | Row rộng (um) | 1100,8 | 1500 | 1996,8 | 2400 |
  |---|---:|---:|---:|---:|
  | Die, SRAM OpenRAM (mm²) | 4,65 | 5,19 | 5,91 | 6,51 |
  | Die, SRAM 1,20 um²/bit (mm²) | 3,24 | 3,83 | 4,59 | 5,22 |
  Số thật nằm trong `runs/chip/summary.txt`.
- 60 pad tín hiệu + 24 pad nguồn (8 VDD, 8 VSS, 4 VDDIO, 4 VSSIO) + 4 góc: 21 pad mỗi cạnh.

## 7. Đã kiểm trên máy này (không có Genus/Innovus)

- RTL chip: testbench chỉ đi qua pad, có stall ngẫu nhiên: 5/5 job khớp từng INT32.
- `gen.py` với LEF/lib giả lập: LIB sinh ra đọc được bằng yosys; sai đơn vị thì dừng.
- `plan.tcl`: không chồng lấn, nằm trong core/die; tự bắt row cao chẵn, macro chồng nhau, vùng cell (sọc M4) đè lên macro hay lên nhau, và mật độ cell vượt mục tiêu.
  Mật độ thử với 60.000 -> 500.000 um² cell: luôn <= 60%, dải dưới mảng tự nới khi nhiều cell.
- Chạy khô `run_chip.sh` bằng genus/innovus giả: đủ các bước; `FROM`/`TO` đúng; cổng FAIL dừng flow; ECO dừng sau 5 vòng.
  Chân row: 1600 chân, psum vào/ra cùng x, không đè sọc nguồn.
- Cổng DRV: giả lập DRV không sửa được thì ECO chạy đủ 5 vòng rồi cổng 07 chặn.
- QRC: có `GPDK_KIT` thì cả row và chip ghi `-qrc_tech` đúng 3 góc; không có thì giữ RC trong LEF; sai đường dẫn thì in WARNING.
- Test âm (lệnh tool giả báo lỗi): lỗi Tcl ở bước 04 thì dừng, xoá cổng 04-09 cũ; Genus chip lỗi thì không dùng netlist cũ;
  row lỗi thì thử mức sau; `FROM=05` thiếu db 04 thì dừng; `TO=02` chỉ còn cổng 02.
- Gói gpdk045_v_6_0: giải nén thử, bản 6.0 của Cadence (09/2019), không có script hay link ra ngoài gói.

## 8. Giới hạn phải ghi trong báo cáo

- Pad (nếu không có giolib045) và SRAM là abstract tự tạo bằng `abstract/gen.py`, không phải IP thật.
  Diện tích SRAM lấy từ OpenRAM 1.2.48 + FreePDK45, macro hai cổng gồm vòng nguồn:
  64x256 = 254 x 240 um (3,72 um²/bit), 64x512 = 416 x 248 um (3,15 um²/bit). Tổng 24 RAM khoảng 1,63 mm² (V2.2: 21 RAM, 1,45 mm²).
  FreePDK45 khác GPDK045 nên đây là ngoại suy; OpenRAM kém đặc hơn SRAM thương mại, nên đây là cận trên.
  Báo kèm mức 1,20 um²/bit làm cận dưới. Hình dạng macro vẫn là giả định, chọn theo floorplan từ row đã chọn (in ra ở dòng `RAM shapes` của bước syn). Trước bước row dùng hình mặc định trong `gen.py`.
  Timing SRAM giữ giả định thận trọng: clk->Q 1,2 ns ở SS. OpenRAM chỉ ra 0,34 ns, vì máy không có SPICE nên đó là mô hình giải tích.
- Bus vào 32 bit là nút thắt: 3.072 chu kỳ nạp cho mỗi 448 chu kỳ tính (M=128, N=64).
- Host phải gửi hết feature của một chunk rồi mới gửi weight của chunk đó.
- RC dây: dùng QRC của gpdk045_v_6_0 (rcworst/typical/rcbest) nếu đặt GPDK_KIT, không thì RC trong LEF.
  Tên lớp trong QRC là metal1_conn..metal11_conn, trong LEF là Metal1..Metal11 (cùng 11 lớp, cùng thứ tự).
  Sau bước 01, tìm IMPEXT trong log: nếu Innovus báo không map được lớp thì gửi tôi dòng đó.
- Bộ gsclib045 không có GDS cell chuẩn: chưa xuất GDS đầy đủ, chưa chạy DRC/LVS bằng PVS (deck có trong gpdk045_v_6_0/pvs).
- Mọi lệnh Innovus/Genus chưa chạy thật trên server: lệnh không bắt buộc sai cú pháp thì bị bỏ qua (`WARNING_TRY`); lệnh bắt buộc có nhiều cách viết thay thế, hết cách thì dừng (`ERROR_STOP`).
