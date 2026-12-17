# GEMM V2.1

Source đóng gói riêng gồm rtl/*.v, rtl/*.sv và board/kv260_gemm.v. Top KV260 là kv260_gemm với TKEEP. GEMM_top bên trong dùng TSTRB. Dùng SystemVerilog cho .sv. Đặt VLNV mới khi đóng gói, ví dụ GEMM_V2_1. Không đưa tb, build, reports hay clock.xdc OOC vào IP. Không định nghĩa MAC_MODEL hoặc SKY130 khi synthesize FPGA.

Xem docs/FINAL_AUDIT.md và docs/SOFTWARE_INTERFACE.md. Chạy từ thư mục này với Vivado 2022.2 trên PATH, XILINX_VIVADO đặt theo bản cài, Python 3 và NumPy.

~~~text
python verify.py mac
python verify.py dsp
python verify.py sky
python verify.py board
python verify.py perf
python verify.py v2
python compare.py
~~~

Chế độ v2 chỉ đọc ../GEMM_final_DSP_V2/rtl. Mỗi lần chạy tạo build/<mode> riêng và chép log cùng CSV sang reports khi thành công. Synthesis riêng GEMM_top trên xck26-sfvc784-2LV-c dùng vivado -mode batch -source ../synth.tcl từ build sau khi tạo reports. Không chạy implementation hoặc tạo IP trong các lệnh trên.
