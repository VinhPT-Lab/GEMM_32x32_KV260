# Thay đổi so với V2

| File | Thay đổi |
|---|---|
| rtl/Control_register_file.v | Thanh ghi shadow TILE_CONFIG RW tại 0x0C, reset 0x8080, byte enable |
| rtl/GEMM_top.v | Nối bus cấu hình nội bộ 16 bit, giữ cổng ngoài |
| rtl/tile.sv | Kiểm tra START, snapshot, giới hạn beat độc lập, TLAST, đổi nhóm N, độ dài block, địa chỉ compact, giới hạn output |
| rtl/reader.sv | So sánh beat cuối theo tile, giữ cơ chế stall V2 |
| tb/golden.py, tb/regression.sv, verify.py | Vector theo shape, so sánh mọi beat, kiểm tra protocol và cycle, chạy riêng V2 có pad |
| synth.tcl | Project OOC riêng, giới hạn hai thread |
| ../FPGA_BACKEND_PLAN.md | Giao diện DMA V2.1, cache và policy prefill |

Giữ nguyên memory.sv, PE.v, PE_row.v, PE_array.v, các adapter AXI-Stream và board/kv260_gemm.v. Adapter chỉ chuyển handshake và qualifier. Bộ đếm packet nằm ở tile và reader. Không thêm cổng, RAM, DMA hoặc output ping-pong.
