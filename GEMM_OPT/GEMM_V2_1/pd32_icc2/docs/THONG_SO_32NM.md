# Bảng thông số GEMM32 V2.1, bản 32nm

Lõi `gemm_io`, 76 SRAM, thư viện SAED32, Fusion Compiler W-2024.09, cập nhật 23/12/2026. Mỗi số ghi rõ là **đo** (đọc từ tool), **đặt** (giá trị cài trong flow), **tính** (suy ra từ số khác) hay **ước tính**.

## 1. Tóm tắt
| Thông số | Giá trị | Loại |
|---|---|---|
| Cổng signoff của flow | **PASS** | đo |
| Tần số | 100 MHz (chu kỳ 10 ns) | đặt |
| Die | 2157,9 × 2157,5 µm = 4,656 mm² | đo |
| Mảng tính | 32 × 32 = 1.024 PE, INT8 × INT8 | thiết kế |
| Thông lượng đỉnh | 102,4 GMAC/s = 204,8 GOPS | tính: 1.024 PE × 100 MHz × 2 |
| Mật độ đỉnh | 44,0 GOPS/mm² | tính: 204,8 / 4,656 |
| SRAM | 76 khối, 56 KiB | đo / tính |
| Thông lượng thực tế, model Qwen2.5-0.5B | 12,7 tới 28,5 GOPS | mô phỏng RTL, xem mục 1b |
| Công suất | 104 mW | tool ước lượng, không dùng hoạt động thật, xem mục 6b |

Thông lượng đỉnh chưa tính thời gian nạp dữ liệu, nên không dùng làm tốc độ chạy thật.

## 1b. Thông lượng thực tế (mô phỏng RTL)
XSim, RTL của bản 76 SRAM, 100 MHz, nguồn luôn có sẵn dữ liệu và đầu ra luôn nhận. Thời gian tính từ lúc ghi cấu hình tới từ kết quả cuối. Mọi phần tử INT32 đều khớp với tích tính trực tiếp.

| M × K × N | Chu kỳ | Thời gian | GOPS | So với đỉnh |
|---|---:|---:|---:|---:|
| 128 × 4864 × 64 | 280.076 | 2,80 ms | **28,45** | 13,9% |
| 128 × 896 × 64 | 65.804 | 0,66 ms | 22,31 | 10,9% |
| 64 × 896 × 64 | 41.228 | 0,41 ms | 17,80 | 8,7% |
| 128 × 4864 × 32 | 227.596 | 2,28 ms | 17,51 | 8,5% |
| 128 × 896 × 32 | 49.036 | 0,49 ms | 14,97 | 7,3% |
| 32 × 4864 × 64 | 136.076 | 1,36 ms | 14,64 | 7,2% |
| 32 × 896 × 64 | 28.940 | 0,29 ms | 12,68 | 6,2% |

Nút thắt là cổng vào ra, không phải mảng tính. Một beat 32 byte vào qua bus 32 bit mất 9 chu kỳ, và kết quả ra qua bus 16 bit. Với M = 128, N = 64, nạp một chunk mất 3.456 chu kỳ trong khi tính chỉ mất 1.024 chu kỳ. Cùng RTL lõi với đường AXI 256 bit, mô phỏng ở 96 MHz đạt 90,91 GOPS với phép 128 × 896 × 128. Bản ASIC chỉ nhận N tới 64 nên hai số này không cùng một phép nhân.

Đây là tốc độ của từng phép nhân. Tốc độ sinh token còn phụ thuộc phần mềm và bộ nhớ ngoài, chưa đo. Testbench: `tb/tb_gops.sv`.

![Lõi 76 SRAM](chip_76sram.png)

Ảnh vẽ từ DEF sau đi dây, không thể hiện dây kim loại và filler.

## 2. Thiết kế
| Thông số | Giá trị |
|---|---|
| Dữ liệu vào / tích lũy | INT8 / INT32 |
| Model đích | Qwen2.5-0.5B-Instruct (hidden 896, FFN 4864, 24 lớp) |
| K lớn nhất | 8.192 (128 chunk, mỗi chunk 64); model cần 4.864 |
| N mỗi job trên bản ASIC | 32 hoặc 64 |
| Cổng tín hiệu | 60 chân: 39 vào, 21 ra |
| Bus vào | `in_data` 32 bit, `in_sel` 2 bit, `in_valid`, `in_last`, `in_ready` |
| Bus ra | `out_data` 16 bit, `out_valid`, `out_sel`, `out_last`, `out_ready` |
| Còn lại | `clk`, `rst_n_async`, `irq` |

## 3. SRAM
| Dùng cho | Macro | Số khối | Dung lượng |
|---|---|---:|---:|
| Feature | `SRAM1RW256x128`, 1 cổng | 4 | 16 KiB |
| Weight | `SRAM1RW64x128`, 1 cổng | 8 | 8 KiB |
| Accumulator | `SRAM2RW128x32`, 2 cổng | 64 | 32 KiB |
| Tổng | | 76 | 56 KiB |

Diện tích SRAM 1,868 mm² (đo ở signoff). Tính cả phần làm tròn theo hàng cell thì chiếm 1,889 mm². Kích thước và giới hạn tải của từng macro không ghi ở đây, vì đó là dữ liệu của thư viện.

## 4. Timing ở signoff (đo)
| Góc | Điện áp, nhiệt độ | RC | Kiểm | Slack xấu nhất |
|---|---|---|---|---:|
| ss125 | 0,95 V, 125 °C | Cmax | setup | +1,786 ns |
| ssm40 | 0,95 V, −40 °C | Cmax | setup | **+0,112 ns** |
| ffm40 | 1,16 V, −40 °C | Cmin | hold | **−0,00008 ns** |
| ff125 | 1,16 V, 125 °C | Cmin | hold | +0,00023 ns |

| Nhóm đường (setup) | ss125 | ssm40 |
|---|---:|---:|
| Từ cổng vào tới thanh ghi | +2,63 ns | +1,79 ns |
| Từ thanh ghi ra cổng | +5,36 ns | +5,11 ns |
| Thanh ghi tới thanh ghi, SRAM | +1,79 ns | +0,11 ns |

Đường chậm nhất đi từ thanh ghi chọn bank của accumulator, qua bộ cộng, tới chân ghi của SRAM accumulator. Đường này đã trừ biên 0,25 ns.

Ở góc ffm40 còn 29 đường hold âm, đường xấu nhất −0,00008 ns. Cổng cho qua vì làm tròn tới 1 ps, tức hold gần như không còn dư. Góc ssm40 quyết định tần số: phần dư 0,112 ns ứng với khoảng 101 MHz (tính: 1 / (10 − 0,112) ns). Số này chưa chạy lại ở chu kỳ ngắn hơn.

## 5. Kiểm vật lý ở signoff (đo)
| Mục | Kết quả |
|---|---:|
| DRC trong tool | 0 |
| Antenna | 0 |
| DRV (slew, tải; cộng 4 góc) | 0 |
| LVS trong tool | 0 |
| Cell hoặc SRAM treo nguồn | 0 |

DRC và LVS này là phép kiểm có sẵn trong Fusion Compiler, chưa phải bộ luật signoff riêng.

## 6. Quy mô (đo)
| Thông số | Giá trị |
|---|---:|
| Cell chuẩn | 340.097 |
| Trong đó HVT / RVT / LVT | 333.313 / 6.710 / 74 (98,0% / 2,0% / 0,02%) |
| Trong đó flip-flop | 93.237 |
| Tổng cell, tính cả filler | 835.002 |
| Net | 516.048 |
| Cell tổ hợp / tuần tự | 246.803 / 93.370 |
| Buffer / inverter | 83.014 / 10.084 (0,368 mm²) |
| Trong đó cell trễ `DELLN*`, thường dùng để sửa hold | 45.936 (0,235 mm², bằng 13,6% cell chuẩn) |
| Cell chặn clock (ICG) | 57 |
| Tổng chiều dài dây tín hiệu | 13,06 m |
| Đoạn dây / via | 3.531.683 / 3.538.916 |
| Tỉ lệ via đã tối ưu | 98,9% |
| Decap | 0 |
| Diện tích lõi | 4,553 mm² |
| Diện tích cell chuẩn, không tính filler | 1,727 mm² |
| Diện tích cell tổ hợp / tuần tự | 0,881 / 0,846 mm² |
| Diện tích SRAM | 1,868 mm² |
| Vùng cấm quanh SRAM / vùng cấm đặt cell khác | 0,139 / 0,047 mm² |
| Mật độ cell chuẩn ở signoff (trên phần diện tích đặt được cell) | 67,6% |
| Mật độ lúc floorplan | 51,25% |

| Lớp | M1 | M2 | M3 | M4 | M5 | M6 | M7 | M8 | M9 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Dây (m) | 0,96 | 3,38 | 3,32 | 1,40 | 1,11 | 1,60 | 1,08 | 0,17 | 0,006 |

Mọi số ở mục này đọc từ block cuối, trừ mật độ lúc floorplan.

## 6b. Công suất và cây clock
Báo cáo công suất loại không dùng dạng sóng, góc ss 0,95 V, 125 °C. Ba góc còn lại không bật tính công suất nên không có số.

| Nhóm | Công suất | Tỉ lệ |
|---|---:|---:|
| Cây clock | 59,6 mW | 57,5% |
| Logic tổ hợp | 18,6 mW | 17,9% |
| Thanh ghi | 14,2 mW | 13,7% |
| SRAM | 11,3 mW | 10,9% |
| **Tổng** | **104 mW** | |
| Trong đó động / rò | 69,6 / 34,1 mW | |

Số này thấp hơn thực tế. Tool gần như không cho dữ liệu đổi trạng thái (thanh ghi chỉ có 0,3 mW công suất trong cell), và rò của SRAM được báo là 0. Do đó chưa tính GOPS/W từ số này; cần chạy lại với hoạt động thật từ mô phỏng.

| Cây clock | Giá trị |
|---|---:|
| Số điểm nhận | 93.377 |
| Số tầng | 22 |
| Buffer và inverter | 5.902 (0,022 mm²) |
| Chiều dài dây clock | 737,5 mm |

| Góc | Trễ lớn nhất | Độ lệch toàn cục |
|---|---:|---:|
| ssm40 | 1,54 ns | 1,29 ns |
| ss125 | 1,36 ns | 1,12 ns |
| ff125 | 0,53 ns | 0,43 ns |
| ffm40 | 0,44 ns | 0,36 ns |

Độ lệch này lớn hơn mục tiêu 0,15 ns. Flow bật clock lệch có lợi (CCD), nên một phần độ lệch là do tool cố ý tạo ra. Độ lệch lớn thường kéo theo nhiều cell trễ để giữ hold; chưa chạy bản tắt CCD để so.

## 7. Ràng buộc và cài đặt (đặt)
| Bước | Thông số | Giá trị |
|---|---|---|
| Chung | Biên setup | 0,25 ns |
| Chung | Biên hold trước / sau CTS | 0,25 / 0,10 ns |
| Chung | OCV | sớm × 0,95, muộn × 1,05 |
| Chung | Trễ cổng vào, ra | 3,0 ns (30% chu kỳ) |
| Chung | Fanout tối đa | 16 |
| Floorplan | Mật độ mục tiêu | 0,70 |
| Floorplan | Vùng cấm quanh SRAM | 3 µm |
| Floorplan | Hướng SRAM | R0, R180, MX, MY |
| Place | Mức cố gắng / mật độ tối đa | high / 0,85 |
| Place | Dây dài nhất trước khi chèn buffer | 400 µm |
| CTS | Độ lệch clock mục tiêu | 0,15 ns |
| CTS | Fanout tối đa | 24 |
| Route | Lớp cao nhất cho tín hiệu | M8 |
| Route | Dây weight | rộng và giãn gấp đôi |
| Route | Số vòng detail route tối đa | 40 |
| Route | Tải tính dư khi `route_opt` | 2% |
| Cell | Loại ngưỡng được dùng | RVT, HVT, LVT |

## 8. Lưới nguồn (đặt)
| Thành phần | Lớp | Rộng | Bước |
|---|---|---|---|
| Vòng lõi | M9 ngang, M8 dọc | 3 µm, cách 1 µm | |
| Lưới chính | M7 ngang | 1,104 µm | 13,376 µm |
| Lưới chính | M8 dọc | 4,64 µm | 19,456 µm |
| Dải nối xuống cell | M2 dọc | 0,44 + 0,192 + 0,192 µm | 9,728 µm |
| Vòng quanh mỗi SRAM | M5 ngang, M6 dọc | 1 µm | |
| Rail của cell | M1 | theo cell | |

Cách nối chân nguồn SRAM là `m56`. DRC lưới nguồn 0, dây nguồn treo 0 (đo).

## 9. Phần chưa có số
| Mục | Tình trạng |
|---|---|
| Công suất theo hoạt động thật | chưa chạy; số ở mục 6b thấp hơn thực tế |
| Sụt áp (IR drop) | chưa chạy |
| GDS | chưa xuất |
| DRC, LVS bằng bộ luật signoff riêng | chưa chạy |
| Vòng pad | đã xếp quanh lõi: 60 pad tín hiệu, 16 pad nguồn, die 2838,0 × 2837,5 µm = 8,053 mm² (đo). Đã nối nguồn, đã đi dây tới lõi: DRC và antenna trong tool bằng 0, setup +0,097 ns. Chưa sạch: LVS còn 2, DRV còn 93, hold −0,008 ns. Các số ở mục khác là của riêng lõi |

![Lõi và vòng pad, có ghi chú](chip_io_ghi_chu.jpg)

Ảnh vẽ từ tọa độ dây thật (6,93 triệu đoạn dây và via) bằng `tools/ve_day/ve_day.py`. Dây trong lõi lấy từ bản lõi đã qua signoff trong tool, dây nối pad và dải nguồn lấy từ bản có vòng pad. Dây ở ảnh cả chip dày hơn thật, lưới nguồn trong lõi được ẩn. Bản không chữ: [chip_io_goc.jpg](chip_io_goc.jpg).

## 10. So với bản FPGA cùng RTL lõi
| | KV260 (đo, Vivado 2022.2) | 32nm (đo) |
|---|---|---|
| Tần số | 100 MHz | 100 MHz |
| Setup / hold | +2,900 / +0,009 ns | +0,112 / −0,00008 ns |
| Tài nguyên | 24.490 LUT, 55.950 FF, 36 BRAM, 1.024 DSP | 340.097 cell chuẩn, 76 SRAM |
| N mỗi job | theo buffer đầy đủ của FPGA | 32 hoặc 64 |

Bản FPGA tính cả DMA và khối nối với CPU, còn bản 32nm chỉ có lõi và cổng vào ra hẹp. Do đó hai cột không so trực tiếp về diện tích hay công suất được.
