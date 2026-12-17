# FPGA dual-mode implementation report

Workspace `D:\CuocthiTKVM\CHUNG_KET`, branch `feat/fpga-backend`. V2.1 là cấu hình chính. MEM_OPT là cấu hình dự phòng. Chọn mode trước khi chạy tiến trình. Mỗi tiến trình dùng một mode, một registry và một lease độc quyền. Chưa xác nhận inference hoặc tốc độ trên KV260.

## Source

Đã kiểm tra diff ban đầu. Ba file tích hợp ggml/CMakeLists.txt, ggml/src/CMakeLists.txt và ggml/src/ggml-backend-reg.cpp đã có thay đổi, header và thư mục backend đã là untracked. Giữ nguyên các điểm đăng ký. Không sửa RTL, binary cũ, KV260_DMA_V21, REFERENCE_REPO hay kernel CPU. Không chạy Vivado, tải model, commit hoặc push.

- `llama.cpp-fpga/ggml/src/ggml-fpga/` gồm CMakeLists.txt, fpga-internal.h, ggml-fpga.cpp, fpga-linux.cpp, fpga-uapi.h, fpga-cache.cpp, fpga-pack.cpp, fpga-mem-opt.cpp mới và README.md.
- `KV260_DMA_MEM_OPT/` gồm driver, Makefile và DTSI riêng. `KV260_DMA_V21_DUAL/` giữ ABI cũ và loại bỏ thử ghi TILE_CONFIG khi nạp. Bản V2.1 gốc giữ nguyên ở `KV260_DMA_V21/`.
- `fpga-tests/` gồm host.cpp (return rõ ràng), mem-opt.cpp, check-mem-rtl.py, verify-shifts.py, package-dual.py, test_metrics.py, board.cpp, benchmark.py, build-board.sh, cross-dual.sh, dual-{host,module,arm,tools,harness}.ps1. Dùng lại phases.cpp, cpu.cpp, test_metrics.py và probe.py.

## ABI và giới hạn

Đối chiếu `GEMM_V1_MEM_OPT/GEMM_V1_MEM_OPT/` với rtl, axi_ip, golden_model, vivado/block_design/GEMM_DSP_BD.tcl và MEM_OPT_RESULTS/{SUPPORTED_WORKLOADS,VERIFICATION_REPORT,FINAL_AUDIT,PERFORMANCE_COMPARISON}.md. Đối chiếu phần mềm `REFERENCE_REPO/llama.cpp/ggml/src/ggml-cpu/FPGA_GEMM/FPGA_GEMM.cpp`. V2.1 đối chiếu bằng KV260_DMA_V21/verify_sources.py trên BD hiện có trong GEMM_final_DSP và IP tương ứng. Không suy ra identity từ địa chỉ.

| Thuộc tính | MEM_OPT | V2.1 |
|---|---|---|
| GEMM, DMA0/1/2 | 0xA0000000, 0xA0010000, 0xA0020000, 0xA0030000 | cùng địa chỉ |
| MMIO | 4 KiB GEMM, 64 KiB mỗi DMA | 64 KiB mỗi vùng |
| 0x00, 04, 08, 0C | SHIFT/status, M, K/32, N/32 | K_CHUNKS, CONTROL, STATUS, TILE_CONFIG |
| Job | M 2..128, N 32/64/96/128, K theo capacity | M,N 32/64/96/128, K 64..8192 bước 64 |
| Bộ nhớ logical RTL | 104 KiB gồm feeder | 96 KiB main |
| Coherent staging F/W/Y | 16/16/16 KiB | 8/8/64 KiB |
| Device và ABI | gemm_dma_buf_mem_opt 0x47010102 | gemm_dma_buf_v21 0x47210201 |
| K | cộng partial INT8 trên CPU sau rescale | ping-pong, cộng INT32 trong IP |

Staging làm tròn theo trang. Không dùng allocation 64+400+64 MiB trong DRIVER_REFERENCE/kernel_for_dma_buf.c. Driver kiểm tra resource, owner, địa chỉ 32 bit, DMA status, độ dài thực nhận và completion. Không dùng /dev/mem. Hết hạn 5 giây mỗi job hoặc lỗi DMA làm hỏng request. Không dùng lại kết quả dở dang. Nếu job đã arm bị mất, quarantine giữ vùng nhớ đến khi reset board. Retry bằng context CPU mới. Fallback scheduler trước dispatch áp dụng khi device không có, decode, type, precision, buffer, layout hoặc shape không hỗ trợ.

MEM_OPT có SHIFT[9:0], software dùng 0..31. Không đặt clear bit 16. Kiểm tra busy/done/idle bit 24/25/26 và clear error 28. Ghi cấu hình lúc idle, readback, giữ đến hết job. Arm S2MM trước, rồi MM2S feature và weight. Một packet mỗi kênh, byte hợp lệ toàn beat 32 byte, TLAST ở beat cuối. Row-major X[M,K], W[K,N], Y[M,N]. RTL đọc X tại row*B+k_block, feeder weight tại row_in_block*C+n_block, result nội bộ tại n_block*M+row rồi xuất row trước. Xác minh trên dây vẫn cần board.

Đặt B=Kpad/32 và C=Npad/32. Trường M/B/C rộng 9/5/5 bit. M*B, 32*B*C, M*C đều <=512. Feeder M và 32*C đều <=128. Kmax = 32*min(31,floor(512/M),floor(16/C)). Với M,N thuộc 32/64/96/128, Kmax lần lượt là 512/256/160/128 theo max(M,N). M=1 sai và lặp TLAST trong báo cáo RTL nên luôn bị loại. Cả hai backend chỉ offload MUL_MAT dense 2D với M logical >=32, K<=8192, F32 input/output, W Q4_K, Q5_K, Q6_K, Q4_0 hoặc Q8_0 đúng block.

Planner MEM_OPT duyệt bước M từ min(M,128) xuống 32 và bốn bước N. Ưu tiên ít job nhất rồi ít byte DMA nhất trong tập lưới đều. Pad N,K đến bội 32 bằng 0. Tail M=1 đệm thành 2. Ví dụ 128x8192x128 dùng 64 job nếu cho phép 16 KiB. Không áp trần 896. Tcl có 3 DMA simple 256 bit, không khai báo chiều rộng BTT. Tham số driver btt_bits phải là giá trị nhỏ nhất đã xác minh từ ba cấu hình DMA triển khai. Không có tham số thì driver từ chối nạp. 14 bit chỉ cho phép 16.352 byte nguyên beat, từ 15 bit cho phép 16.384 byte. Cả planner và kernel đều áp giới hạn. Chưa xác nhận BTT của bitstream thực.

## Số học và cache

Cùng max(abs(row))/127 trên toàn K cho mỗi hàng X và kênh W sau dequant GGUF, hàng zero dùng 1. Làm tròn input half away from zero. Khác baseline V1 có thể scale W theo lát K, vì vậy phải hiệu chuẩn lại bảng. V2.1 dùng layout chunk/beat hiện có và nhân INT32 với sx*sw. MEM_OPT tính q=clip(floor(acc/2^shift + 0.5),-128,127). Mỗi lát cộng q*2^shift*sx*sw vào F32. Đây là phép xấp xỉ mất thông tin.

Mặc định dùng shift nhỏ nhất để 127*max_c(sum(abs(Wq[:,c])))/2^shift <=120 cho từng lát, cache cùng panel. GGML_FPGA_EXACT_SHIFT=1 tính lại dot trên CPU cho calibration. GGML_FPGA_VERIFY=1 so từng byte và đếm clipping từ accumulator CPU. Tắt cả hai khi đo tốc độ. Endpoint 127 hoặc -128 riêng lẻ không chứng minh clipping. Bảng TSV theo schema V1, khóa tensor name, qtype, M32_PLUS, K,N,k0,K_tile,n0,N_tile. Giữ shift lớn nhất của khóa trùng. Thiếu khóa dùng cận an toàn. Dùng một bảng cho một GGUF và cấu hình tile cụ thể. Kiểm tra table_hits, table_misses, clipped/checked trên prompt giữ riêng.

Cache trong context backend sống qua graph_compute, hủy khi free. Key gồm mode, format/quantization revision 1, tensor, buffer, data, offset, type, shape, strides và panel. Snapshot byte nguồn được so sánh trước hit nên tái sử dụng địa chỉ với nội dung khác sẽ miss. Không dereference pointer cũ. Không cho phép sửa weight đồng thời. Mục cũ có thể chiếm ngân sách đến lúc trim/free. Chỉ admit WEIGHTS, tính snapshot, metadata và page rounding trong ngân sách mặc định 256 MiB mỗi context, đặt GGML_FPGA_CACHE_MIB=0 để tắt. Cache tạm trong test V2.1 không cần snapshot. Cả hai mode tái sử dụng X đã pack qua panel N khi M vừa một tile. Dùng trực tiếp output mapping sau barrier.

## Kiểm thử

| Mục | Trạng thái |
|---|---|
| V2.1 host.cpp | PASS 31 trường hợp, cả 5 dtype, tail, timeout, lỗi transport, cache, không đổi tolerance |
| CPU F32, metrics fixtures, kiểm tra source V2.1 | PASS |
| Module Windows ABI 3 | PASS zero device với off, mem_opt, v21, unknown khi không có driver |
| Golden gốc V1 | PASS 8192/8192 phần tử trong hai ma trận đi kèm |
| check-mem-rtl.py | PASS 57.344 mẫu shift 0/1/2/5/8/13/31 so với Python V1, 0 mismatch. Đọc 19 record identical có sẵn, không chạy lại simulator |
| MEM_OPT mock | PASS capacity, 14/15 bit, tail, padding, ordering, repeated jobs, lỗi DMA giả, cache mutation/isolation, 5 dtype, 6 K lớn. Không chứng minh timing RTL hay sai mode trên board |
| ARMv8-A GCC 11.2 Windows cross | PASS ggml-fpga và ggml-base, sysroot Xilinx glibc 2.34 |
| ELF AArch64 | PASS build llama-cli, llama-bench, llama-perplexity, fpga-board, fpga-phases, test-backend-ops. nm xác nhận một registry và hai đường thực thi trong cả sáu. Chạy trên ARM64 NOT RUN |
| WSL Ubuntu 22.04 GCC 11 glibc 2.35 | BLOCKED, wsl -l -v và wsl -d Ubuntu trả Access is denied |
| Kernel modules, identity thực, DMA, timeout thực, TLAST trên board | BLOCKED thiếu kernel build/board và xác nhận image, BTT |
| Inference Qwen2.5-0.5B-Instruct, Gemma 3 1B, Llama 3.2 1B, PPL và năng lượng | NOT RUN |

Q8_0, M=33, N=35, seed 42. So với dot F32 trên weight GGUF dequant sau khi cộng các lát. Mỗi hàng dưới đây có 0 mismatch INT8, 0 clipping trong fixture và output khớp golden partial. Cột exact cũng là kết quả đọc lại TSV trên chính fixture calibration. Chưa đo khả năng tổng quát hóa.

| K | L2 tương đối bound | NMSE bound | max abs bound | L2 tương đối exact | NMSE exact | max abs exact |
|---:|---:|---:|---:|---:|---:|---:|
|896|0.107664|0.0115915|3.06562|0.0149006|0.000222028|0.452417|
|1152|0.106958|0.0114400|3.92100|0.0142529|0.000203144|0.483230|
|2048|0.106761|0.0113979|4.97076|0.0143865|0.000206971|0.726749|
|4864|0.110588|0.0122297|7.74563|0.0149051|0.000222162|1.21575|
|6912|0.111436|0.0124179|10.4537|0.0145780|0.000212519|1.26176|
|8192|0.101589|0.0103203|10.6464|0.0140235|0.000196659|1.97090|

Cận mặc định có sai số đáng kể. Không coi đây là PASS ngưỡng NMSE 5e-4 của board.cpp. Test mock kiểm tra tái dựng theo V1. Không áp kết luận bit-exact full-K INT32.

## Lệnh build và kiểm tra

Từ thư mục workspace trong PowerShell. Script host sử dụng compiler, compat.hpp và lib CPU/base đã có ở fpga-build/on, dl2. Các script tạo tên mới riêng. dual-arm.ps1 chứa đầy đủ cờ CMake cho thư viện, dual-tools.ps1 cho ứng dụng.

~~~powershell
powershell -ExecutionPolicy Bypass -File fpga-tests/dual-host.ps1
powershell -ExecutionPolicy Bypass -File fpga-tests/dual-host.ps1 fpga-tests/cpu.cpp dual-cpu
powershell -ExecutionPolicy Bypass -File fpga-tests/dual-host.ps1 fpga-tests/mem-opt.cpp dual-mem
powershell -ExecutionPolicy Bypass -File fpga-tests/dual-module.ps1
python fpga-tests/test_metrics.py
python KV260_DMA_V21/verify_sources.py
python GEMM_V1_MEM_OPT/GEMM_V1_MEM_OPT/golden_model/compare_gemm_txt.py
python fpga-tests/check-mem-rtl.py fpga-build/dual-mem.exe
python fpga-tests/verify-shifts.py fpga-build/dual-mem.exe
powershell -ExecutionPolicy Bypass -File fpga-tests/dual-arm.ps1
powershell -ExecutionPolicy Bypass -File fpga-tests/dual-tools.ps1
wsl -d Ubuntu -- bash /mnt/d/CuocthiTKVM/CHUNG_KET/fpga-tests/cross-dual.sh
~~~

WSL cần cross sysroot Jammy, aarch64-linux-gnu-gcc-11 và g++-11. Output fpga-build/dual-jammy/bin. Nếu build native trên KV260 dùng `GGML_FPGA_MODE=off bash fpga-tests/build-board.sh ../fpga-build/dual-native`. Không dùng lại thư mục build gốc.

## Điều kiện triển khai KV260

Hai IP không có immutable image ID. Driver kiểm tra DT, MMIO và trạng thái. Built-in transport còn kiểm tra FPGA manager operating, record thường /run/ggml-fpga.image do root sở hữu và cấm group/other ghi, ABI ioctl, loại node, size, align, overlap, lease và idle. Record là một dòng `mode sha256` kết thúc LF. Loader tin cậy phải xóa record trước khi đổi image và tạo lại sau khi xác thực, nạp thành công và kiểm tra DT. GGML_FPGA_IMAGE_SHA256 lấy độc lập từ manifest đã duyệt. Đây là xác nhận từ loader, không phải readback từ silicon. Record cũ với overlay đổi bên ngoài loader vẫn là rủi ro. Không tự tạo record từ biến môi trường. Không đổi overlay khi còn process hoặc driver sở hữu tài nguyên. Chưa có tích hợp loader thực tế trong workspace. Adapter thay thế GGML_FPGA_DRIVER chỉ cho V2.1, chịu trách nhiệm tự kiểm tra identity.

Chỉ dùng một bộ DT và driver trong mỗi lần boot. Tắt các node DMA trùng và driver legacy. Sau khi xác minh image, clock, DMA 32-bit simple mode và các vùng địa chỉ, chạy nhóm lệnh tương ứng trên board với kernel headers khớp, từ workspace. Không chạy cả hai nhóm trong cùng phiên.

~~~bash
# V2.1, DT KV260_DMA_V21/gemm-v21.dtsi
make -C KV260_DMA_V21_DUAL module
sudo insmod KV260_DMA_V21_DUAL/gemm_v21_dual.ko
export GGML_FPGA_MODE=v21 GGML_FPGA_IMAGE_SHA256="$V21_SHA256"
~~~

~~~bash
# MEM_OPT, DT KV260_DMA_MEM_OPT/gemm-mem-opt.dtsi
make -C KV260_DMA_MEM_OPT module
sudo insmod KV260_DMA_MEM_OPT/gemm_mem_opt.ko btt_bits="${MIN_VERIFIED_BTT_BITS:?}"
export GGML_FPGA_MODE=mem_opt GGML_FPGA_IMAGE_SHA256="$MEM_SHA256"
~~~

Sau khi chọn đúng phiên, dùng cùng bộ binary và đường dẫn GGUF cục bộ. Thay BIN theo build. Dùng tài khoản được cấp quyền node 0600. Không cấp quyền /dev/mem.

~~~bash
export BIN="$PWD/fpga-build/dual-tools/bin"
export LD_LIBRARY_PATH="$BIN:${LD_LIBRARY_PATH:-}"
export GGML_FPGA_CACHE_MIB=256 GGML_FPGA_PROFILE=1
: "${MODEL:?}" "${PROMPT:?}" "${CORPUS:?}"
run_model() {
    "$BIN/llama-cli" -m "$MODEL" -ngl 0 --no-repack -t 4 -c 1024 -b 512 -ub 512 -n 32 --seed 42 -f "$PROMPT" --single-turn
}
GGML_FPGA_MODE=off run_model
if [ "$GGML_FPGA_MODE" = v21 ]; then
    "$BIN/fpga-board"
    GGML_FPGA_MODE=v21 run_model
elif [ "$GGML_FPGA_MODE" = mem_opt ]; then
    GGML_FPGA_VERIFY=1 GGML_FPGA_EXACT_SHIFT=1 "$BIN/fpga-board"
    GGML_FPGA_MODE=mem_opt run_model
fi
~~~

Với MEM_OPT, hiệu chuẩn riêng từng GGUF, dùng prompt calibration khác prompt đánh giá, dài ít nhất 512 token. Chạy từ shell đã chọn MEM_OPT. Ghi đè bảng chỉ trong thư mục calibration mới.

~~~bash
mkdir -p "$CAL_DIR"
GGML_FPGA_PROFILE=1 GGML_FPGA_EXACT_SHIFT=1 GGML_FPGA_VERIFY=1 \
    "$BIN/fpga-phases" "$MODEL" "$CAL_PROMPT" 512 1 4 1 1 1 "$CAL_DIR/logits.f32" 2>"$CAL_DIR/cal.log"
sed -n 's/^FPGA_SHIFT //p' "$CAL_DIR/cal.log" > "$CAL_DIR/shifts.tsv"
test -s "$CAL_DIR/shifts.tsv" && export GGML_FPGA_SHIFT_TABLE="$CAL_DIR/shifts.tsv"
unset GGML_FPGA_VERIFY GGML_FPGA_EXACT_SHIFT
~~~

## Hai phép đo độc lập

Dùng từng mode với CPU baseline trong cùng lần gọi benchmark.py. Mỗi lần chạy đặt MODEL, TAG và bảng riêng tương ứng Qwen2.5-0.5B-Instruct, Gemma 3 1B hoặc Llama 3.2 1B. Prompt phải đủ 512 token ở cả ba tokenizer. Không thay GGUF, context, batch, threads, prompt hoặc corpus trong cặp. Tránh --bench khi chỉ muốn kiểm tra nhanh. Thêm --power "$POWER" nếu có INA260 đã xác nhận đo toàn board.

~~~bash
python3 fpga-tests/benchmark.py --mode "$GGML_FPGA_MODE" --bin "$BIN" \
    --model "$MODEL" --prompt "$PROMPT" --corpus "$CORPUS" --threads 4 \
    --decode 32 --repeats 2 --cache 256 --bench --out "runs/$TAG-$GGML_FPGA_MODE"
~~~

fpga-board đo một lượt CPU và scheduler trên cùng phép nhân, kiểm tra route M=1 và M>=32, giữ ngưỡng NMSE 5e-4. Kết quả này gồm overhead scheduler. Khi bật VERIFY hoặc EXACT_SHIFT không dùng để kết luận tốc độ. fpga-phases chọn greedy xác định, context 552 với decode 32, batch=microbatch=M ở 32/64/96/128/256/512, cùng số thread. PPL dùng context 512. So sánh logits ở phase profile. Cần profile có đúng mode và jobs>0, không suy ra offload từ CLI chạy thành công.

CSV/JSON gồm runs, profile, samples, PPL và cấu hình. TTFT, prefill/decode, latency và speedup theo lượt ghép cặp. CPU busy toàn hệ thống và từng core, nhiệt độ, tần số, peak RSS và power lấy mẫu khi có sensor. Năng lượng tích phân theo thời gian, thiếu dữ liệu để trống. Thời gian backend dùng ns. job là thời gian quan sát từ host gồm DMA và poll, không có bộ đếm chu kỳ riêng trong IP. Không cộng các timer lồng nhau. Traffic, MAC vật lý, số transaction tính từ lệnh hoàn thành và kích thước đã lập trình. GOPS, bandwidth và coverage là đại lượng suy ra. Chưa có số đo board hoặc kết luận speedup.


