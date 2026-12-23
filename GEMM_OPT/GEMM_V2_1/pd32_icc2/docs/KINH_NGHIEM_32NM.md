# Kinh nghiệm chạy GEMM32 V2.1 trên SAED32 32nm

Bản 76 SRAM, lõi `gemm_io`, 100 MHz, Fusion Compiler W-2024.09, cập nhật 23/12/2026. Số nào không ghi là ước tính thì đều đo trên tool thật. Nhật ký từng lần đổi: [qor_log.md](qor_log.md).

## 1. Kết quả tới lúc ghi
| Chỉ số | Sau lần chạy trọn đầu tiên (22/12) | Signoff cuối (23/12, sau lượt 5) |
|---|---|---|
| Setup xấu nhất | +0,0095 ns | +0,1116 ns |
| Hold xấu nhất | −0,00008 ns | −0,00008 ns (làm tròn tới 1 ps là 0) |
| DRC trong tool | 3 | 0 |
| Antenna | 0 | 0 |
| DRV (cộng 4 góc) | 790 | 0 |
| LVS trong tool | 7 | 0 |
| Cell hoặc SRAM treo nguồn | 0 | 0 |
| Cổng signoff của flow | FAIL | **PASS** |

| Góc | Loại | Slack xấu nhất |
|---|---|---|
| ss 0,95 V, 125 °C | setup | +1,786 ns |
| ss 0,95 V, −40 °C | setup | +0,112 ns |
| ff 1,16 V, −40 °C | hold | −0,00008 ns |
| ff 1,16 V, 125 °C | hold | +0,00023 ns |

Die 4,656 mm², 835.002 cell tính cả filler. Hold gần như không còn dư: cổng signoff cho qua vì làm tròn tới 1 ps. DRC và LVS ở đây là phép kiểm có sẵn trong Fusion Compiler, chưa phải bộ luật signoff riêng.

## 2. Kỹ thuật đã dùng
| Kỹ thuật | Kết quả đo được | Cái giá |
|---|---|---|
| Thay 224 SRAM nhỏ bằng 76 SRAM lớn | SRAM 2,55 → 1,87 mm²; tổng cell trước tối ưu 3,87 → 3,19 mm² | phải tự tạo NDM từ LEF và `.db`; SRAM chỉ cho tải rất nhỏ ở mỗi chân ra |
| Cấm xoay SRAM 90°, nối chân nguồn theo cách `m56` | SRAM treo nguồn 113 → 0, DRC lưới nguồn 0 (đo cùng lúc với việc đổi sang 76 SRAM) | tool ít lựa chọn vị trí hơn |
| Gỡ rail M1 cụt, thêm luật via cho vòng lõi | dây nguồn treo 1.186 → 0 | cấm đặt cell trên 0,024 mm² |
| Đặt sẵn một buffer cạnh mỗi chân ra SRAM | chân SRAM quá tải 1.972 → 0 (bản thử 10 SRAM) | thêm một cell và một phần trễ ở mỗi chân |
| `route_opt` với tải tính dư 2% | DRV 29 → 1 (bản thử 10 SRAM) | dư 3% không tốt hơn: còn 3 |
| Dây weight rộng và giãn gấp đôi, ưu tiên M6 tới M8 | chưa đo riêng | tốn đường dây lớp trên |
| Clock lệch có lợi (CCD), đổi cell sang HVT | chưa đo riêng | thời gian chạy dài hơn |
| Đổi cổng yếu sang cỡ lớn hơn cùng họ | phần lớn mức giảm DRV 790 → 32 sau 2 vòng | cổng lớn hơn |
| Mỗi nhánh dài một buffer riêng | DRV 8 → 4, đổi cỡ thêm 2 cổng thì về 0 | 14 buffer |
| Lấp filler rồi mới sửa DRC bằng router | DRC 1 → 0 (bản thử 10 SRAM) | thêm một lượt `route_detail` |

## 3. Cách đã thử và bỏ
| Cách | Vì sao bỏ |
|---|---|
| Giãn dây, nới dây sau route | DRV 29 → 71 → 471 |
| Một buffer đặt ở trọng tâm cụm chân nhận | DRV đứng ở 8 qua 3 vòng: chỉ dời chỗ quá tải sang buffer mới |
| Decap | SAED32 ghi `DCAP` là loại `end_cap`, `create_stdcell_fillers` không nhận |
| SRAM `lib/sram_lp` cho bộ 76 | `.db` thiếu chân ngủ mà LEF có, không tạo được NDM |

## 4. Diễn biến sửa lỗi sau route
| Lượt | Thời gian | Làm gì | DRV | DRC | LVS |
|---|---|---|---|---|---|
| gốc | chạy qua đêm | flow trọn | 790 | 3 | 7 |
| 1 | 44 phút | đổi cỡ cổng, nối lại dây, một lượt `route_opt` | 12 | 0 | 0 |
| 2 | 22 phút | buffer ở trọng tâm | 8 | 0 | 0 |
| 3 | 17 phút | tách từng nhánh | 0 | 0 | 0 |
| 4 | 24 phút | dời buffer clock đè dây nguồn, sửa lại hold | 2 | 0 | 0 |
| 5 | 11 phút | đổi cỡ cổng cuối, có vòng lặp đo lại | 0 | 0 | 0 |

Ở lượt 4, dời một buffer clock làm hold xấu đi 0,0005 ns. Tool sửa hold xong thì sinh ra lỗi DRV mới. Do đó mỗi lần sửa phải đo lại cả timing, DRV và DRC, và lặp tới khi cả ba cùng đạt.

## 5. Bài học
**Về thiết kế**
1. Xem DRV ngay từ bước place. SRAM có giới hạn tải rất thấp, để tới sau route mới sửa thì tốn nhiều lượt.
2. Lỗi tải trên dây dài có nhiều chân nhận: tách từng nhánh, không gom chung một buffer.
3. 142 lỗi "Two cells overlap" của `check_legality` là vùng cấm 3 µm quanh SRAM đè lên nhau, không phải SRAM chồng nhau. Đo trên DEF: 0 cặp chồng thật, khe nhỏ nhất 3,344 µm, đúng 142 cặp có khe dưới 6 µm.
4. Buffer clock bị tool khoá. Muốn dời hoặc đổi cỡ thì phải mở khoá rồi xếp chỗ lại.
5. Lỗi LVS có thể nằm gọn một chỗ: 7 lỗi đều là chập dây trong một ô khoảng 3 × 3 µm.

**Về cách chạy**
1. Chạy bản thử nhỏ trước. Bản 10 SRAM lộ ra lỗi DRV, dây treo và decap trước khi tốn một đêm.
2. Sửa trên bản sao của thư viện thiết kế, giữ nguyên bản gốc.
3. Mỗi lượt lưu ra một tên mới, và kiểm đúng tên trong lệnh lưu. Lượt 4 đã ghi đè lên kết quả lượt 3 vì sửa tên thiếu một chỗ.
4. Một lần Fusion Compiler dùng 12 tới 18 GB RAM. Máy 15 GB không chạy được hai bài cùng lúc.
5. Chạy nền bằng `nohup`, ghi log ra file, xem bằng `tail -F`. `Ctrl+C` khi đó chỉ tắt phần xem.
6. `/tmp` có thể bị xoá khi máy khởi động lại. Xong bài nào thì chép về thư mục nhà bài đó.
7. Đừng tin dòng "đã lưu" hay "xong". Đọc số trong báo cáo, và kiểm file vừa ghi.

## 6. Phần chưa làm
- GDS: cần đường dẫn GDS của cell, SRAM và bảng lớp.
- DRC, LVS bằng bộ luật signoff riêng; sụt áp (IR drop); decap.
- Công suất theo hoạt động thật; số hiện có là loại không dùng dạng sóng.
- Vòng pad: đã dựng quanh lõi có sẵn bằng `tools/pad/`, chạy trên Fusion Compiler thật (23/12). DRC và antenna trong tool bằng 0, còn LVS 2, DRV 93, hold −0,008 ns; filler trong lõi đã gỡ và chưa lấp lại. Đường `CHIP=1` chạy từ đầu thì chưa chạy trên tool thật.
- VDDIO của pad chưa có điện áp riêng: thêm sau bằng UPF bị tool từ chối vì thiết kế đang dùng miền nguồn mặc định. Muốn có thì phải khai miền nguồn từ đầu flow. Timing của pad vì vậy chưa chính xác.
- Cách sửa DRV ở mục 2 mới có trong bản flow trên máy cá nhân: chưa chạy lại trọn từ đầu trên tool thật, chưa đưa vào repo.

## 7. Lưu và mở lại
Trong thư mục `pd32_icc2` trên máy chạy, khi không còn bài nào chạy: `bash tools/luu_ketqua.sh runs_sach` (script này chưa có trong repo). Kết quả nằm ở `~/gemm76_luu`:

| File | Bên trong |
|---|---|
| `chip.svg` | ảnh chip vẽ từ DEF: vị trí thật của SRAM và mật độ cell. Không có dây |
| `ket_qua.tar.gz` | netlist, DEF, SPEF, SDF, SDC, báo cáo, log, script |
| `thu_vien.tar` | block đã đi dây và NDM của SRAM, để mở lại trong Fusion Compiler |

`thu_vien.tar` chứa dữ liệu SAED32, còn log có tên tài khoản và tên máy, nên không đưa hai thứ này lên GitHub. NDM cell chuẩn của trường không nằm trong gói; mở lại chip cần thư viện đó ở đúng đường dẫn cũ.
