# PE row trên Cadence: baseline và các thí nghiệm tối ưu

Gói này chạy `ProcessingElementRow` (32 PE, macro được dùng lại 32 lần trong chip) từ RTL tới signoff
bằng Genus + Innovus. Có một baseline và các thí nghiệm, mỗi thí nghiệm bật đúng một kỹ thuật.
Mọi kết quả gom về một bảng: diện tích, timing, công suất, pJ/MAC và % thay đổi so với baseline.

RTL là PE row của **GEMM32 V2.1** (`rtl/PE.v`, `rtl/PE_row.v`), không phải row_v1. Khác row_v1:
PE 2 nhịp, 74 flop, có reset bất đồng bộ `i_rst_n` (`RST_PORT` trong `env*.tcl`), không có chuỗi dịch weight. Define `MAC_MODEL=1` để Genus tổng hợp
phép nhân thường. Các mục bên dưới so với row_v1 chỉ nói về **flow và ràng buộc**, không nói về RTL.
Số liệu cũ của row_v1 không dùng làm mốc cho RTL này: chạy lại `base` trước.

## Chọn PDK

| PDK | File env | Có gì | Chạy |
|---|---|---|---|
| tsmc18 (180 nm, lab) | `env.tcl` | lib slow/fast, LEF, QRC | `./run_exp.sh base` |
| GPDK045 (45 nm) | `env_gpdk045.tcl` | lib slow/typical/fast, một file LEF; QRC lấy từ gói gpdk045_v_6_0 nếu đặt `GPDK_KIT`; không GDS/CDL | `PDK=gpdk045 ./run_exp.sh base` |

- Kết quả hai PDK để riêng: `runs/tsmc18/<exp>` và `runs/gpdk045/<exp>`. Bảng `results/summary.md` có cột `pdk`, và % luôn so với `base` của cùng PDK.
- Bộ GPDK045 trên server chỉ chạy được tới route, timing và công suất, vì không có RC chính xác và không có deck signoff. Số của nó dùng để so xu hướng giữa các thí nghiệm.
- Đổi PDK thường đổi luôn chu kỳ, nên nhớ chạy lại `./sim/run_sim.sh` với đúng `CLK_PERIOD`.

## Base = flow OpenLane của row_v1, chép sang Innovus

Thí nghiệm `base` giữ đúng các lựa chọn của flow OpenLane đã làm ra row_v1 trên SKY130. Nhờ vậy, mọi thay đổi ở
các thí nghiệm khác so được với chính cách bạn đang làm. Khác biệt chỉ còn ở công cụ và thư viện (tsmc18 thay cho
sky130).

| Bước | OpenLane (row_v1) | Innovus trong gói |
|---|---|---|
| RTL | `PE_row.v`, `PE.v`, `GEMM_DP_RESET=0` | RTL V2.1, `MAC_MODEL=1` |
| Synthesis | Yosys + ABC | Genus `syn_generic` / `syn_map` / `syn_opt` |
| Clock | `CLOCK_PERIOD 10` | `CLK_PERIOD 10.0` |
| SDC | IO_PCT 0,2; uncertainty 0,25 ns; clock transition 0,15 ns; derate ±5 %; max fanout 10; tải 33,442 fF; driving cell `inv_2` | giống hệt, trừ biên hold sau CTS là 0,10 ns; driving cell `INVX2` |
| Khung | macro dài dẹt (cao 133,28 um, rộng khoảng 3 510 um), util 0,55 | `ASPECT 0.038`, `UTIL_BASE 0.55` |
| Chân | `pin_order.cfg`: psum/weight theo từng cột ở trên và dưới, thẳng hàng; điều khiển bên trái; met2/met3 | cùng thứ tự theo cột; `Metal2` trên/dưới, `Metal3` bên trái |
| Nguồn | không ring; sọc met4 dọc rộng 1,6, cách 1,7, bước 153,6, lệch 16,32; rail met1 | không ring; sọc `Metal4` cùng kích thước; rail theo hàng cell |
| Lớp route | `RT_MAX_LAYER met4` | `ROUTE_TOP_LAYER Metal4` |
| Placement | `PL_TARGET_DENSITY 0.60`, resizer sửa DRV và timing | `place_global_max_density 0.60`, `place_opt_design` |
| CTS | TritonCTS, skew mục tiêu 200 ps | `ccopt_design -cts`, `cts_target_skew 0.2` |
| Sửa timing | resizer, margin setup 0,05 ns / hold 0,1 ns | `opt_design`, `opt_setup_target_slack 0.05`, `opt_hold_target_slack 0.1` |
| Antenna | diode ở cổng vào, heuristic diode, `GRT_ANT_ITERS 30` | NanoRoute tự nhảy lớp và chèn diode (`route_design_antenna_diode_insertion`) |
| Route | TritonRoute | NanoRoute `route_design` + `opt_design -post_route` |
| Lấp chỗ trống | decap + fill | `FILL64..FILL1` (tsmc18 của lab không có decap) |
| RC | OpenRCX | QRC (`t018s6mm.tch`, như lab) |
| STA | OpenSTA nhiều corner, không crosstalk | time_design / Tempus, OCV + CPPR, có crosstalk |
| DRC/LVS/antenna | Magic, Netgen, ARC | `check_drc`, `check_process_antenna` (Pegasus/PVS nếu server có) |

Hai chỗ không chép y hệt được:
- **Diode đặt sẵn trên mọi cổng vào.** OL làm việc này để dây của mạch cha cắm vào không gây antenna. Ở đây để
  NanoRoute tự xử lý antenna khi route.
- **Thư viện.** tsmc18 không có decap, không có cell clock gating tích hợp, và không có corner typical.

Các bước chip finishing của lab 10 (via nhiều lỗ, giãn dây, làm to dây, metal fill) **OpenLane không có**.
Chúng được chạy giống nhau ở mọi thí nghiệm, sau bước route. Bảng kết quả có số ở cả hai mốc:
- `route`: tương đương điểm cuối của OpenLane;
- `signoff`: sau finishing.

## Cấu trúc

| Đường dẫn | Là gì |
|---|---|
| `env.tcl` | **Chỗ duy nhất phải điền**: đường dẫn lib, LEF, QRC, tên cell, lớp kim loại |
| `sim/tb_pe_row.v`, `sim/run_sim.sh` | Testbench tạo activity (VCD, và SAIF nếu dùng xrun) |
| `scripts/exp.tcl` | Danh sách thí nghiệm và công tắc của từng cái |
| `scripts/genus/syn.tcl` | Synthesis |
| `scripts/innovus/01..08_*.tcl` | init, floorplan, powerplan, place, CTS, route, finishing (lab 10), signoff |
| `scripts/innovus/metrics.tcl` | Đo số sau mỗi bước (giống `create_snapshot`/`report_metric`) |
| `scripts/voltus/ir.tcl` | Khung phân tích IR cho thí nghiệm `decapir` (giai đoạn 2) |
| `user/` | Chỗ để lệnh riêng theo lab nếu lệnh mặc định lệch version |
| `run_exp.sh`, `run_all.sh` | Chạy một hoặc nhiều thí nghiệm |
| `tools/collect_metrics.py` | Gom bảng `results/summary.md` |

## Chạy

1. Chép cả thư mục lên server, rồi điền `env.tcl`. Tối thiểu cần có:
   - `LIB_TT` (nên có cả `LIB_SS`, `LIB_FF`);
   - `TECH_LEF` và `CELL_LEFS`;
   - QRC hoặc captable;
   - `FILLER_CELLS`;
   - các lớp kim loại cho chân, ring và sọc nguồn.
2. Tạo activity, cùng chu kỳ với lần chạy:
   ```
   CLK_PERIOD=10.0 ./sim/run_sim.sh
   ```
3. Chạy baseline:
   ```
   CLK_PERIOD=10.0 ./run_exp.sh base
   ```
   Xem `runs/base/log/warnings_try_skip.txt`. Mỗi dòng `WARNING_TRY` là một lệnh không chạy được trên
   version của server: sửa lệnh đó theo lab, hoặc chép lệnh đúng vào `user/` (xem `user/README.md`).
4. Chọn chu kỳ. Nếu baseline âm slack thì tăng `CLK_PERIOD`; nếu dư nhiều thì giảm. Lấy mức baseline vừa đủ
   dương. **Đổi chu kỳ thì chạy lại bước 2.** Từ đây giữ nguyên chu kỳ cho mọi thí nghiệm.
5. Chạy các thí nghiệm (lần lượt, một job một lúc):
   ```
   CLK_PERIOD=<chu kỳ đã chọn> ./run_all.sh
   ```
6. Đọc `results/summary.md`. Bảng đầy đủ mọi bước nằm ở `results/metrics_all.csv`.

Muốn dừng giữa chừng để xem: `STOP_AFTER=05 ./run_exp.sh base` (chỉ tới CTS). Db mỗi bước ở `runs/<exp>/db/`.

## Các thí nghiệm

| Tên | Đổi gì so với base | Kỳ vọng |
|---|---|---|
| `base` | Không clock gating, CTS thuần (không useful skew), mật độ 65 %, decap lấp đều chỗ trống | Mốc để so |
| `cg` | Clock gating tự động trong Genus | Chỉ thanh ghi weight có enable (8 / 37 flop mỗi PE, khoảng 22 %). Giảm công suất clock của phần đó và bỏ được mux giữ giá trị |
| `mbff` | Flop nhiều bit | Chỉ có tác dụng nếu thư viện có cell MBFF |
| `mvt` | Thêm lib HVT/LVT, cho đổi Vt theo slack | Giảm leakage; cần `LIB_*_MVT` |
| `cts` | CCOpt đầy đủ (useful skew), cây clock dùng inverter | Giảm công suất clock, timing dư thêm |
| `act` | Genus + Innovus tối ưu công suất theo activity | Giảm công suất động |
| `dens` | Mật độ floorplan 80 % | Giảm diện tích core, dây ngắn hơn |
| `decapir` | Decap chỉ đặt ở điểm nóng IR (giai đoạn 2, xem `scripts/voltus/ir.tcl`) | Bớt decap thừa, bớt rò |
| `combo` | cg + mbff + mvt + cts + act | Kết quả gộp |

## Metric

- **Timing:** WNS setup ở TT và SS, hold ở FF và TT (ns). Phân tích OCV có CPPR; signoff có tính crosstalk.
- **Diện tích:**
  - `area_func` là diện tích cell chức năng (logic + ICG + buffer clock, không tính filler/decap/tap);
  - `area_core` là diện tích core.
- **Cell:** số flop, ICG, buffer clock, decap.
- **Dây:** tổng chiều dài dây tín hiệu.
- **Công suất:** tổng, clock, leakage, ở view TT. Mọi thí nghiệm dùng **cùng một file activity**, chỉ lấy
  cửa sổ tính (`sim/out/window.txt`).
- **Năng lượng:**
  ```
  pJ/MAC = P_tổng[mW] × T[ns] / 32
  ```
  32 MAC mỗi chu kỳ (32 PE).
- **Vật lý:** số marker DRC và antenna sau route, finishing và signoff.

## An toàn cho server

- Mọi thứ ghi ra đều nằm trong thư mục gói: `runs/`, `sim/out/`, `results/` (Genus tự đặt file tạm ở `/tmp` như bình thường).
- Thư viện và PDK chỉ được **đọc** qua đường dẫn trong `env.tcl`, không script nào ghi vào đó.
- Không có lệnh xoá file nào. `delete_markers` chỉ xoá đánh dấu DRC trong bộ nhớ của Innovus.
- Chạy lại một thí nghiệm chỉ ghi đè trong `runs/<tên thí nghiệm>` của chính nó.
- `run_all.sh` chạy lần lượt, mỗi lúc một license Genus hoặc Innovus, dùng `CORES` = 4 nhân.

## Lưu ý

- **Script chưa được chạy thử trên Genus/Innovus thật**, vì phía soạn không có tool. Lệnh viết theo kiểu
  Stylus (common UI). Mọi lệnh không chắc chắn đều bọc `try_cmd`: lỗi thì in `WARNING_TRY` và flow chạy
  tiếp, chứ không dừng. Sau lần chạy đầu, gửi lại `warnings_try_skip.txt` để sửa cho khớp version.
- Activity lấy từ mô phỏng RTL. Tên flop sau synthesis thường giữ nguyên nên khớp được phần lớn. Phần còn
  lại tool tự lan truyền, nên số công suất tuyệt đối là ước lượng. Phần trăm so với base mới là con số
  chính.
- Genus tổng hợp ở corner SS (nếu có lib SS), Innovus báo công suất ở TT. Số công suất của Genus chỉ để
  tham khảo.
- File thư viện, PDK và log có đường dẫn thư viện không đem ra khỏi server. Chỉ cần gửi
  `results/summary.md` và các file `warnings_try_skip.txt`.
