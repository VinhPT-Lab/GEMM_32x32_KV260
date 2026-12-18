`timescale 1ns / 1ps
// ---------------------------------------------------------------------------
// tb_pe_row.v - testbench tạo activity cho ProcessingElementRow, có tự so psum với mô hình.
// Mô phỏng row đúng như khi nằm trong mảng 32x32:
//   - feature đi vào từ trái mỗi chu kỳ, psum từ row phía trên đi xuống;
//   - bus weight đổi mỗi chu kỳ trong N chu kỳ nạp của tile (32 hàng nạp lần lượt),
//     hàng này chỉ chốt ở một chu kỳ i_weight_load.
// Cửa sổ đo = toàn bộ phần tính (N_TILES x TILE_M chu kỳ), mỗi chu kỳ 32 MAC.
// Tham số đổi bằng +define+ / -D (xem run_sim.sh).
// ---------------------------------------------------------------------------
`ifndef CLK_PERIOD_NS
`define CLK_PERIOD_NS 10.0
`endif
`ifndef N_TILES
`define N_TILES 16
`endif
`ifndef TILE_M
`define TILE_M 64          // số chu kỳ tính mỗi tile (phải >= GEMM_N)
`endif
`ifndef WOVERLAP
`define WOVERLAP 1         // 1: nạp weight mới mỗi tile; 0: một tile cố định
`endif
`ifndef DATA_MODE
`define DATA_MODE 0        // 0: INT8 ngẫu nhiên đều; 1: gần activation thật (30% số 0, |x|<8)
`endif
`ifndef SEED
`define SEED 12345
`endif
`ifndef VCD_FILE
`define VCD_FILE "out/pe_row.vcd"
`endif

module tb;
localparam integer N   = 32;
localparam integer DW  = 8;
localparam integer RIW = 5;
localparam integer PSW = RIW + 2*DW;

reg                 clk = 1'b0;
reg                 load = 1'b0;
reg                 rst_n = 1'b0;   // V2.1: PE có reset bất đồng bộ
reg  [N*DW-1:0]     w_in = 0;
reg  [DW-1:0]       f_in = 0;
reg  [N*PSW-1:0]    ps_in = 0;
wire [N*PSW-1:0]    ps_out;

always #(`CLK_PERIOD_NS/2.0) clk = ~clk;

ProcessingElementRow dut (
    .i_clk                (clk),
    .i_rst_n              (rst_n),
    .i_weight_load        (load),
    .i_weight_matrix      (w_in),
    .i_feature_value      (f_in),
    .i_partial_sum_vector (ps_in),
    .o_partial_sum_vector (ps_out)
);

// Mô hình đối chứng V2.1 (PE 2 nhịp): tích và psum vào chốt 1 nhịp, rồi cộng vào thanh ghi ra.
// Feature vào PE j là feature trễ j nhịp (PE 0 lấy thẳng f_in).
reg  signed [DW-1:0]  wm [0:N-1];
reg  signed [DW-1:0]  fo [0:N-1];       // o_feature_value của PE j
reg  signed [2*DW-1:0] xm [0:N-1];      // tích sau 1 nhịp
reg  signed [PSW-1:0] dm [0:N-1];       // psum vào trễ 1 nhịp
reg  signed [PSW-1:0] pm [0:N-1];
reg                   checking = 1'b0;
integer q;
always @(posedge clk) begin
    for (q = 0; q < N; q = q + 1) begin
        if (checking && ps_out[PSW*q +: PSW] !== pm[q]) begin
            $display("TB FAIL: cot %0d", q);
            $finish;
        end
        xm[q] <= ((q == 0) ? $signed(f_in) : fo[q-1]) * wm[q];
        dm[q] <= $signed(ps_in[PSW*q +: PSW]);
        pm[q] <= dm[q] + xm[q];
        if (load) wm[q] <= w_in[DW*q +: DW];
        fo[q] <= (q == 0) ? f_in : fo[q-1];
    end
end

integer seed = `SEED;
integer r, j, c, m, t;
integer total_cycles;
real    t_start, t_end;
integer fd;

task gen_weights;
    begin
        for (j = 0; j < N; j = j + 1) begin
            r = $random(seed);
            w_in[DW*j +: DW] = r[DW-1:0];
        end
    end
endtask

task gen_feature;
    begin
        r = $random(seed);
        if (`DATA_MODE == 1) begin
            if ((r & 32'h3ff) < 307) f_in = 0;                 // ~30% số 0
            else                     f_in = {{4{r[11]}}, r[11:8]};  // |x| < 8
        end else
            f_in = r[DW-1:0];
    end
endtask

// psum từ row phía trên: tổng của các tích phía trên, biên độ vừa phải
task gen_psum;
    begin
        for (j = 0; j < N; j = j + 1) begin
            r = $random(seed);
            if (`DATA_MODE == 1)
                ps_in[PSW*j +: PSW] = {{(PSW-12){r[11]}}, r[11:0]};
            else
                ps_in[PSW*j +: PSW] = {{(PSW-16){r[15]}}, r[15:0]};
        end
    end
endtask

initial begin
    total_cycles = `N_TILES * `TILE_M;
    // tile đầu: nạp weight ngoài cửa sổ đo
    repeat (2) @(negedge clk);
    rst_n = 1'b1;
    repeat (3) @(negedge clk);
    gen_weights;
    load = 1'b1;
    @(negedge clk);
    load = 1'b0;
    repeat (N+2) begin
        @(negedge clk);
        gen_feature;
        gen_psum;
    end
    checking = 1'b1;

    // ---- cửa sổ đo: chỉ phần tính ----
    t_start = $realtime;
`ifdef XCELIUM
    $set_toggle_region(tb.dut);
    $toggle_start;
`endif
    $dumpfile(`VCD_FILE);
    $dumpvars(0, tb.dut);

    for (c = 0; c < total_cycles; c = c + 1) begin
        @(negedge clk);
        m = c % `TILE_M;
        t = c / `TILE_M;
        gen_feature;
        gen_psum;
        if ((`WOVERLAP != 0) && (t > 0) && (m < N)) gen_weights;
        load = (`WOVERLAP != 0) && (t > 0) && (m == 0);
    end
    @(negedge clk);
    t_end = $realtime;

`ifdef XCELIUM
    $toggle_stop;
    $toggle_report("out/pe_row.saif", 1.0e-12, "tb.dut");
`endif
    $dumpflush;
    fd = $fopen("out/window.txt", "w");
    $fdisplay(fd, "start_ns=%0.3f", t_start);
    $fdisplay(fd, "end_ns=%0.3f", t_end);
    $fdisplay(fd, "cycles=%0d", total_cycles);
    $fdisplay(fd, "macs=%0d", total_cycles * N);
    $fdisplay(fd, "clk_period_ns=%0.4f", `CLK_PERIOD_NS);
    $fclose(fd);
    $display("TB DONE: %0d chu ky tinh, %0d MAC, cua so %0.1f..%0.1f ns",
             total_cycles, total_cycles*N, t_start, t_end);
    $finish;
end

endmodule
