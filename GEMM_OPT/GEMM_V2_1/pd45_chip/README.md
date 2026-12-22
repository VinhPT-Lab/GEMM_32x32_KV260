# GEMM32 V2.1, chip 45nm bằng Genus + Innovus

Gói này chạy chip GEMM32 (mảng 32x32 PE, có ring pad) từ RTL tới signoff trên GPDK045, clock 100 MHz.
Chỉ cần sửa một file là `config.sh`, rồi chạy một lệnh là `./run_chip.sh`.

**Trạng thái:** script mới được chạy thử bằng tool giả, chưa chạy lần nào trên Genus/Innovus thật. Lần chạy đầu có thể gặp lệnh lệch phiên bản.
SRAM là khối giả định (mục 4), nên diện tích và timing của SRAM là ước lượng.

## 1. Cần tìm trên server

Đăng nhập server, nạp môi trường Cadence của trường, rồi tìm lần lượt. Bốn dòng đầu là bắt buộc.

| Cần tìm | Cách tìm | Ghi vào đâu | Không có thì |
|---|---|---|---|
| Genus, Innovus | `which genus innovus` | Không cần ghi, chỉ cần có trong PATH | Không chạy được |
| License | Lệnh nạp môi trường của trường đặt sẵn | Không cần ghi | Hỏi người quản lý server |
| Python 3.6 trở lên | `python3 --version` | Không cần ghi | Không chạy được |
| LEF và 3 file LIB của gsclib045 | `find / -name "gsclib045*.lef" 2>/dev/null` | `PDK_DIR`. Thư mục này phải có `gsclib045.lef` và `timing/slow.lib`, `typical.lib`, `fast.lib`. Tên khác thì sửa `STD_LEF`, `LIB_SS`, `LIB_TT`, `LIB_FF` | Không chạy được |
| QRC của GPDK045 (tính RC dây) | `find / -name qrcTechFile 2>/dev/null` | `GPDK_KIT` = thư mục chứa `qrc/rcworst`, `qrc/typical`, `qrc/rcbest` | Vẫn chạy, RC lấy từ LEF, kém chính xác hơn |
| LEF của pad thật | `find / -iname "*giolib045*.lef" 2>/dev/null` | `GIO_LEF` | Vẫn chạy, dùng pad giả định 60 x 150 um |
| Bộ sinh SRAM 45nm | `find / -iname "*memory*compiler*" 2>/dev/null` | Báo người giữ flow, phải sửa thêm script | Vẫn chạy, dùng SRAM giả định |
| Số nhân, RAM, đĩa trống | `nproc; free -g; df -h .` | `CORES` | Nên có ít nhất 8 GB RAM và 20 GB đĩa trống |

`./run_chip.sh check` tự kiểm lại các mục này, trừ bộ sinh SRAM, và in `FAIL` ở mục còn thiếu.

## 2. Cần chốt trước khi chạy

Cột giữa là giá trị đang đặt. Nếu đồng ý thì để nguyên.

| Cần chốt | Đang đặt | Đổi thì được gì, mất gì |
|---|---|---|
| Clock | 10 ns (100 MHz), `CLK_PERIOD` | Nhanh hơn thì cell to lên và khó sạch timing hơn |
| Corner | Setup ở SS 125 °C, hold ở FF −40 °C | Xem mục 3 |
| Mật độ của một hàng PE | Thử 55%, hỏng thì 45%, `ROW_UTILS` | Ưu tiên chạy sạch, xem mục 7. Mật độ cao hơn thì die nhỏ hơn nhưng khó sạch hơn |
| Mật độ cell mức chip | 60%, `CFG(std_util)` trong `scripts/chip_cfg.tcl` | 40% còn lại dành cho cây clock, sửa hold và ECO |
| Mật độ bit của SRAM | Theo OpenRAM: 3,15 và 3,72 um²/bit, `SRAM_UM2_PER_BIT` | Đặt 1.20 để xem cận dưới, gần mức SRAM thương mại. Đây chỉ là giả định |
| Pad | 60 pad tín hiệu, 24 pad nguồn | Có `GIO_LEF` thì kích thước pad là thật |
| Giới hạn của chip | N = 32 hoặc 64, K tối đa 8.192 | Muốn N lớn hơn phải đổi RTL và SRAM |

Row và chip phải dùng chung bộ thư viện, chung clock. `config.sh` đã lo việc này.

## 3. Corner

| Corner | Dùng để | Bật ở bước nào |
|---|---|---|
| SS, 125 °C, rcworst | Setup | Mọi bước, và là điều kiện đạt |
| FF, −40 °C, rcbest | Hold | Mọi bước, và là điều kiện đạt |
| TT, 25 °C, typical | Báo công suất, xuất SDF | Chỉ bước signoff |

Trước đây TT cũng được tối ưu ở mọi bước, nên tool phải tính 4 lượt timing. Bây giờ còn 2 lượt.
Timing TT vẫn được ghi trong `summary.txt` để tham khảo, nhưng không chặn flow.
Đổi lại, hold ở SS và setup ở FF không được kiểm. Nếu nộp chip đi sản xuất thì phải thêm corner theo yêu cầu của nhà máy.

## 4. SRAM

Chip dùng 24 khối SRAM: 4 khối 64x512 cho feature, 4 khối 64x256 cho weight, 16 khối 64x256 cho accumulator.

- Bước `abstract` tự sinh LEF và LIB của các khối này vào `runs/abstract/`. Không có GDS, nên không xuất được layout đầy đủ của chip.
- Diện tích lấy theo macro do OpenRAM sinh trên FreePDK45: 64x512 là 416 x 248 um, 64x256 là 254 x 240 um. Hình dạng được tính lại để khớp floorplan.
- Timing là giả định: 1,2 ns từ clock tới ngõ ra ở SS.
- Macro OpenRAM thật không cắm thẳng vào đây được, vì FreePDK45 và GPDK045 khác luật và khác tên lớp kim loại.

## 5. Chạy

Hai thư mục `innovus` và `pd45_chip` phải nằm cạnh nhau.

```bash
mkdir -p /tmp/gemm45_$USER
curl -fsSL https://github.com/VinhPT-Lab/GEMM_32x32_KV260/archive/refs/heads/gemm-opt.tar.gz | tar xz -C /tmp/gemm45_$USER --strip-components=3 --wildcards '*/GEMM_OPT/GEMM_V2_1/pd45_chip/*' '*/GEMM_OPT/GEMM_V2_1/innovus/*'
cd /tmp/gemm45_$USER/pd45_chip
chmod +x run_chip.sh
vi config.sh
```

Kiểm môi trường trước:

```bash
./run_chip.sh check        # phải ra CHECK_ENV fail=0
./run_chip.sh preflight    # phải ra PREFLIGHT_OK
```

Chạy hết:

```bash
bash -c 'nohup ./run_chip.sh > run.log 2>&1 &'
tail -f run.log
```

`/tmp` có thể bị dọn khi máy khởi động lại, nên chép `runs/` về thư mục nhà khi chạy xong.

| Muốn | Lệnh |
|---|---|
| Xem floorplan và ring pad trước | `env TO=02 ./run_chip.sh abstract row syn pnr`, rồi mở `runs/chip/rpt/plan.svg` |
| Chạy tiếp chip từ bước 05 | `env FROM=05 ./run_chip.sh pnr` |
| Chỉ chạy lại tổng hợp và P&R chip | `./run_chip.sh syn pnr report` |

## 6. Đọc kết quả

Mỗi bước in một dòng `GATE <bước>: PASS` hoặc `FAIL` kèm số đo. Bước nào FAIL thì flow dừng ở đó.

```bash
grep -hE '^(GATE|ERROR_STOP|!!|== row|CHECK_ENV|PREFLIGHT_OK)' run.log
cat runs/chip/summary.txt
```

Đạt khi `GATE 09_signoff: PASS`: setup SS và hold FF không âm, DRC, antenna, connectivity và DRV đều bằng 0.

Gửi lại cho người giữ flow: `run.log`, `runs/row/chosen.txt`, `runs/chip/gate/`, `runs/chip/summary.txt`, `runs/chip/rpt/plan.svg`, `runs/log/warnings_try.txt`.
File cuối liệt kê các lệnh Innovus không nhận. Không gửi file thư viện hay PDK ra ngoài server.

## 7. Sạch rồi mới ép die nhỏ

Mặc định bắt đầu ở 55% vì đây là mức có bằng chứng gần nhất: cùng RTL của hàng PE này đã sạch timing và DRC ở khoảng 53% với OpenROAD trên Nangate45.
Bằng chứng đó chỉ ở corner TT và khác thư viện, nên chưa bảo đảm GPDK045 cũng sạch.

| Mật độ hàng PE | Hàng PE rộng (ước lượng) | Die (ước lượng) |
|---|---|---|
| 45% | 2.590 um | 6,8 mm² |
| 55% (mặc định) | 2.120 um | 6,1 mm² |
| 75% | 1.560 um | 5,3 mm² |
| 85% | 1.370 um | 5,0 mm² |

Khi `GATE 09_signoff: PASS`, chép `runs/` sang chỗ khác để giữ bản sạch, rồi thử die nhỏ hơn:

```bash
bash -c 'ROW_UTILS="75 65 55" nohup ./run_chip.sh > run_nho.log 2>&1 &'
```

Lý do của từng lựa chọn, bảng từng bước và floorplan ước lượng nằm trong [PLAN.md](PLAN.md).
