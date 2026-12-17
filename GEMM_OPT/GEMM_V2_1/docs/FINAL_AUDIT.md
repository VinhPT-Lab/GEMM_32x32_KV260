# Kết luận GEMM V2.1

**Đạt regression AXI và synthesis OOC trên KV260.** Source riêng sẵn sàng để đóng gói IP mới. Chưa tạo IP catalog, sửa BD, chạy place/route hoặc đo trên KV260.

## Phạm vi

- Chỉ bốn file RTL khác V2 theo đối chiếu byte. Control_register_file.v thêm TILE_CONFIG, GEMM_top.v nối cấu hình, tile.sv điều khiển lịch và địa chỉ, reader.sv kết thúc output theo tile. Xem [changelog](RTL_CHANGELOG.md).
- [Kiến trúc](ARCHITECTURE_V2_1.md) giữ 96 KiB và array 32×32. M,N độc lập 32/64/96/128. K=64×Q, Q=1..128. Ghi offset 0x0C = (N << 8) | M trước START. Reset 0x8080. Shadow ghi lúc busy chỉ tác động job sau.
- [ABI](SOFTWARE_INTERFACE.md) dùng 64M và 64N byte mỗi chunk, 4MN byte mỗi job. Hai TLAST input độc lập. Backend plan đã cập nhật padding, cache 256 MiB và ngưỡng M≥32. Decode M=1 vẫn trên CPU. Chưa sửa llama.cpp.
- [Verification](VERIFICATION_REPORT.md) ghi nhận 38 lượt job V2.1 qua năm suite và 6 lượt V2 tham chiếu, không mismatch. Có UNISIM, SRAM thay thế và wrapper board. Các suite có lặp shape.
- [Hiệu năng](PERFORMANCE_COMPARISON.md) tính cả cấu hình. Tại K=896,N=128, speedup lần lượt 1,656× / 1,359× / 1,152× / 0,99987× khi M tăng từ 32 đến 128. Tile đầy giữ nguyên stream, thêm 4 chu kỳ ghi cấu hình. 32×64×32 đạt 8,293× và 128×896×32 đạt 3,893× trong XSim.

## Tài nguyên

Vivado 2022.2, xck26-sfvc784-2LV-c, pl_clk 10,416 ns. V2 tham chiếu lấy từ GEMM_final_DSP_V2/reports trước bản AXI cuối. V2.1 là GEMM_top gồm AXI, không gồm wrapper board, DMA hay PS. Chênh lệch không thể quy toàn bộ cho tile động.

| Chỉ số | V2 cũ | V2.1 OOC | Chênh |
|---|---:|---:|---:|
| BRAM tile | 22,5 | 22,5 | 0 |
| DSP | 1024 | 1024 | 0 |
| LUT | 14413 | 14273 | −140 |
| FF | 40026 | 40063 | +37 |
| WNS (ns) | +7,447 | +7,324 | −0,123 |

Hai input mỗi RAM dùng 4 RAMB36, accumulator dùng 14 RAMB36 + 1 RAMB18. Không có distributed RAM. 940 LUT memory là shift register. Đếm 48 instance macro 32×512 trong simulation SKY130. Chưa kiểm tra với macro vật lý. Xem reports/{synthesis.log,utilization.rpt,hierarchy.rpt,timing.rpt}.

WHS +0,103 ns, TNS=0, không có endpoint nội bộ thiếu ràng buộc. OOC chỉ đặt clock, 633 input và 297 output thiếu delay. WNS là ước lượng sau synthesis. Vivado dùng Tcl Store cài đặt do thiếu quyền ghi local. Có cảnh báo cổng PROT và TSTRB không dùng trong adapter. GEMM_top kiểm tra qualifier trực tiếp tại ffull/wfull.

## Bàn giao

GEMM_V2_1_sources.zip chứa 14 file rtl và board/kv260_gemm.v, đã kiểm tra CRC và nội dung. Manifest reports/sources.sha256. Chọn top kv260_gemm cho TKEEP và VLNV mới. Không ghi đè IP V2. Cần xác nhận timing sau route, mapping register, reset đồng bộ, driver và DMA trên board trước triển khai. Tốc độ thực phụ thuộc cả rearm DMA, packing và cache.
