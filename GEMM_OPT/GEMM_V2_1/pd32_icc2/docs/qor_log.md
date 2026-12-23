# Nhật ký thay đổi và QoR (pd32_icc2, lõi gemm_io, SAED32, FC W-2024.09, 100 MHz)

Mỗi lần đổi: đổi gì, ở bước nào, QoR trước / sau, nguyên nhân gốc. Số chi tiết: `runs/qor.csv` trên máy chạy.

## 01 synth
| Ngày | Thay đổi | QoR | Ghi chú |
|---|---|---|---|
| 2026-12-21 | FC `compile_fusion -to logic_opto`, 4 góc ở PnR | 251.186 cell, 3,87 mm² trước tối ưu; WNS −9706 ns | WNS vô nghĩa: logic_opto chưa chèn buffer (fanout 5367 ns trên `rsel_reg[0]/QN`). Không chặn ở synth |
| 2026-12-22 | 76 SRAM (`lib/sram`), cùng cách tổng hợp | 249.322 cell, 3,19 mm² (cell chuẩn 1,32 + SRAM 1,87); WNS −5827 ns | Diện tích −18%, gần như toàn bộ nhờ SRAM. WNS vẫn vô nghĩa vì chưa chèn buffer |

## 02 floorplan (fp + pwr)
| Ngày | Thay đổi | floating SRAM (VDD+VSS) | DRC lưới nguồn | PGR-599 | Nguyên nhân gốc |
|---|---|---|---|---|---|
| 2026-12-21 | lưới M8/M9 pitch 30, nối thẳng chân SRAM | 172+22 = 194 | 4.862.476 | 19.189 | rail M1 vẽ đè SRAM; chân SRAM là ô 0,3 µm trên M5, chồng via từ M8/M9 lỗi |
| 2026-12-21 | theo `pns.tcl` lab: M7/M8, dải M2, ring M5/M6 quanh SRAM, scattered_pin M5/M4, rail chặn qua SRAM, keepout 2 → 3 µm | 84+29 = 113 | 5.067.474 | 17.492 | DRC gần như toàn bộ là CO/M1 của cell chuẩn chưa đặt, chồng ở gốc toạ độ (không phải lưới) |
| 2026-12-21 | `check_pg_drc -ignore_std_cells` | 113 | 81.378 | 17.492 | M2..M5 (11.648 / 8.768 / 9.624 / 41.613) trùng khít lần đầu dù lưới khác hẳn: có thể lỗi sẵn trong frame SRAM |
| 2026-12-22 | cấm xoay SRAM 90°; thử lần lượt 5 cách nối chân; DRC chỉ tính phần tăng thêm | chưa chạy | chưa chạy | chưa chạy | log 21/12: cả 224 SRAM đều có chân lỗi; 2/2 SRAM xem được toạ độ có chân xếp thành cột dọc, bước 0,9 µm, tức bị xoay 90°. Chân M5 ở mép trên phải ra bằng M4 dọc; xoay rồi thì phải ra bằng chính M5 nên vướng khoảng cách. Script mẫu cùng macro để 40/40 SRAM ở R0. Chưa chứng minh mọi chân lỗi đều thuộc SRAM bị xoay |
| 2026-12-22 | 224 SRAM nhỏ → 76 SRAM to (`SRAM_SET=big`), NDM tự tạo từ LEF + `.db` của EDK | chưa chạy | chưa chạy | chưa chạy | 224 con chiếm 2,55 mm², con nào cũng phải nối nguồn riêng. 76 con còn 1,98 mm² (−22%), die ước tính 5,64 → 4,82 mm² (−15%) |
| 2026-12-22 | bộ `big` lấy SRAM từ `lib/sram` thay `lib/sram_lp`, lõi chạy 0,95 V (ss) / 1,16 V (ff) | chưa chạy | chưa chạy | chưa chạy | `.db` của `sram_lp` thiếu chân ngủ SD/DS/LS mà LEF có: `icc2_lm_shell` báo NDM-031, không tạo được NDM. `lib/sram` không có chân ngủ và VDDL, tạo được NDM; SRAM 1,98 → 1,87 mm², die ước tính 4,82 → 4,65 mm². Đổi lại, công suất không so trực tiếp với bộ 224 được |
| 2026-12-22 | **chạy thật bản 76 SRAM**, chọn cách nối `m56` | **0** | **0** | 11.703 | SRAM không xoay và ít chân hơn nên nối được. Còn 1.186 đoạn dây treo, xem dòng dưới. PGR-599 còn nhiều vì một phần chân trong mỗi SRAM chưa nối, SRAM vẫn có nguồn qua các chân khác; sụt áp chưa phân tích |
| 2026-12-22 | gỡ rail M1 cụt + cấm đặt cell ở đó; thêm luật via nối lưới M7/M8 vào vòng lõi | 0 | 0 | 11.700 | Bản 76 SRAM: dây treo 1.186 → 0, cấm đặt cell 0,024 mm². Bản thử nhỏ: 380 → 0. Hai nguyên nhân: rail trong khe hẹp không có dải M2 đi qua; vòng lõi M8/M9 rời hẳn khỏi lưới vì luật via riêng không nêu tên nó. Gate `pwr` giờ chặn cả dây treo |

## Bản thử nhỏ `smoke` trên tool thật (2026-12-22, 10 SRAM, 2.697 cell, 0,63 mm²)
Mọi bước chạy tới cuối (`SMOKE_OK`): setup +3,35 ns, hold +0,0005 ns, DRC 0, antenna 0. Signoff FAIL ở ba mục dưới. Cột "sau sửa" đo trên tool thật ở bước place, sau khi lấp filler.
| Lỗi | Trước | Sau sửa | Nguyên nhân gốc | Sửa |
|---|---|---|---|---|
| DRV (4 góc) | 1.972 chân SRAM + 4 chân khác ở place | 0 + 4 | `lib/sram` cho mỗi chân ra tải tối đa rất nhỏ, dây ra dài tới 718 µm; `place_opt` không tự sửa (còn 1.952) | đặt sẵn một buffer cạnh mỗi chân ra SRAM trước `place_opt`. Đổi lại thêm một cell mỗi chân và trễ của buffer đó |
| Cell treo nguồn, LVS | 182 cell; LVS 372 | 0 cell, 0 dây treo, LVS 0 | filler nằm trên rail cụt; vòng lõi rời lưới | hai cách sửa ở mục 02 |
| Decap | 0 cell | vẫn 0 | thư viện ghi `DCAP` là `end_cap`, `create_stdcell_fillers` chỉ nhận `filler` và FC không cho đổi (ATTR-25) | chưa có cách: flow bỏ bước decap, in cảnh báo, chỉ lấp SHFILL |

Chạy lại trọn sau khi sửa (cùng ngày): dây treo 372 → 0, cell treo nguồn 182 → 0, **LVS 372 → 0**, setup +3,34 ns, hold +0,0005 ns. Signoff còn FAIL vì DRV và 1 DRC. Đo tiếp từ block `route`, DRV đếm mỗi lỗi một lần, cộng 4 góc (gate trước đó đếm đôi vì báo cáo in một dòng cho dây, một dòng cho chân):
| Thử | DRV | Vượt nặng nhất | DRC | Kết luận |
|---|---|---|---|---|
| block `route` | 29 | 0,07 fF | 0 | `route_opt` sửa tới sát giới hạn rồi dừng, đo lại thì lố |
| + giãn dây (`spread_wires`) | 71 | 1,62 fF | 0 | bỏ |
| + nới dây (`widen_wires`) | 471 | 6,69 fF | 0 | bỏ |
| `route_opt` với tải tính dư 2% | 1 | 0,00 fF | 0 | dùng cách này, tính dư ở mọi lượt `route_opt` sau route, trả về 1,0 trước khi đo |
| `route_opt` với tải tính dư 3% | 3 | 0,20 fF | 0 | không tốt hơn 2% |
| lấp SHFILL | không đổi | không đổi | 1 (`Diff net spacing`) | filler nằm quá gần dây đã đi |
| lấp SHFILL rồi `route_detail` | không đổi | không đổi | 0 | sửa dây sau khi lấp, không phải trước |

Chưa chạy lại trọn flow với các sửa này. Gate setup/hold làm tròn tới 1 ps.

## 03 place, 04 cts, 05 route, 06 signoff (bản 76 SRAM)
| Ngày | Bước | QoR | Ghi chú |
|---|---|---|---|
| 2026-12-22 | place, 100 MHz | setup +2,39 ns (ss 125 °C), **+0,24 ns** (ss −40 °C); 275.985 cell, 3,27 mm²; overflow **1,05%**; DRV 78; cell sai chỗ 0, treo nguồn 0 | `place_opt` 37 phút, 16 luồng, 6,9 GB RAM. Gate FAIL vì overflow vượt ngưỡng 1,0%. Hold −0,28 ns trước CTS, đã gồm biên 0,25 ns. DRV đếm mỗi lỗi một lần (gate in 156) |
| 2026-12-23 | signoff, sau 5 lượt sửa | **PASS**: setup +0,1116 ns, hold −0,00008 ns, DRC 0, antenna 0, DRV 0, LVS 0, treo nguồn 0; die 4,656 mm² | bản chạy trọn 22/12: DRV 790, DRC 3, LVS 7. Hold đạt nhờ làm tròn tới 1 ps |

Cts, route và signoff đã chạy thật ngày 22 và 23/12; số đo và các lượt sửa DRV, DRC, LVS ở [KINH_NGHIEM_32NM.md](KINH_NGHIEM_32NM.md). Lỗi script đã sửa trước khi chạy (2026-12-22, thử bằng tool giả):
| Bước | Lỗi tìm thấy trong script | Sửa |
|---|---|---|
| pwr | 21/12 còn 2.257 + 3.146 đoạn dây nguồn treo; nghi là rail trong khe hẹp giữa hai SRAM, nơi không có dải M2 đi qua | thêm dải M4 trong khe như lab, kiểm cell treo nguồn ngay sau place |
| pwr | không gỡ được dây của cách nối trước thì dừng cả bước dù đã có cách tốt; DRC do ring gây ở mép SRAM bị coi là lỗi có sẵn | giữ cách đang có; tách DRC theo vị trí, chỉ lỗi nằm trọn trong SRAM (M1 tới M5) mới là có sẵn |
| place | `check_legality` đọc sai mẫu, luôn ra −1 | đọc cột cell dời được của dòng TOTAL |
| route | net hở không được cộng vào DRC; `report_constraints -max_fanout` không có trong FC | cộng net hở; bỏ option, đối chiếu `report_qor` |
| finish | decap không bao giờ được chèn (tên `DCAP_RVT` không có số); gỡ filler lỗi xong để lại chỗ hở | sửa hàm xếp cỡ; decap, gỡ lỗi, rồi mới SHFILL |
| signoff | LVS đọc nhầm mẫu (−1), nguồn đếm cả dây treo, antenna mất luật khi mở phiên mới; góc không có path hoặc file xuất hỏng vẫn PASS; sweep signoff đè file chính | sửa mẫu đọc, chỉ đếm cell/SRAM/pad treo, nạp lại luật; chặn khi thiếu path hoặc thiếu file; sweep xuất thư mục riêng |
| mọi bước | gate FAIL là mất kết quả bước đó; chạy lại place rồi gọi signoff, hoặc lưu block hỏng (đầy đĩa), thì dùng nhầm block cũ | lưu block trước khi dừng; block cũ hay lưu hỏng thì báo lỗi |
| fp (`CHIP=1`) | pad nguồn tạo sau khi nối nguồn nên chưa nối VDD/VSS | nối lại sau khi dựng vòng pad |
