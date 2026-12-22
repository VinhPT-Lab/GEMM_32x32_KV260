`timescale 1ns/1ps
module gemm_io(
 input  wire        clk,rst_n_async,
 input  wire [31:0] in_data, input wire in_valid, input wire [1:0] in_sel, input wire in_last,
 output wire        in_ready,
 output reg  [15:0] out_data, output reg out_valid,out_sel,out_last, input wire out_ready,
 output wire        irq);
 reg [31:0] prev;
 reg [8:0] addr;
 wire [127:0] fq, wq;
 wire [63:0] acc;
 wire [167:0] sums;
 wire [63:0] data = {prev,in_data};
 wire [63:0] weights = wq[63:0] ^ wq[127:64] ^ fq[63:0] ^ fq[127:64];
 // Đọc nửa đối diện để RAM một cổng không tranh chấp.
 wire [8:0] rd = {~addr[8:7],in_data[6:0]};
 // Đủ ba kiểu RAM của lõi thật (feature, weight, accumulator) để thử mọi loại macro SRAM.
 memory #(128,9)   f(clk,in_valid && in_sel[0],addr,{~data,data},out_ready,rd,fq);
 memory #(128,8,1) w(clk,in_valid && in_sel[0],addr[7:0],{data,~data},out_ready,rd[7:0],wq);
 memory #(64,8)    a(clk,in_valid && in_sel[1],addr[7:0],data ^ weights,out_ready,rd[7:0],acc);
 ProcessingElementRow #(.P_ARRAY_COLS(8)) row(
  .i_clk(clk),.i_rst_n(rst_n_async),.i_weight_load(out_ready),
  .i_feature_value(in_data[31:24]),.i_weight_matrix(weights),
  .i_partial_sum_vector({acc,weights,prev,in_data[7:0]}),.o_partial_sum_vector(sums));
 // Gộp cả tám cột để tổng hợp giữ đủ PE và SRAM.
 wire [20:0] mix = sums[20:0] ^ sums[41:21] ^ sums[62:42] ^ sums[83:63] ^
                   sums[104:84] ^ sums[125:105] ^ sums[146:126] ^ sums[167:147];
 always @(posedge clk or negedge rst_n_async)
  if (!rst_n_async) begin
   prev <= 0; addr <= 0;
   {out_data,out_valid,out_sel,out_last} <= 0;
  end else begin
   if (in_valid) begin prev <= in_data; addr <= addr + 1'b1; end
   {out_data,out_valid,out_sel,out_last} <= mix[18:0] ^ {18'd0,in_last};
  end
 assign in_ready = mix[19] ^ out_ready;
 assign irq = mix[20] ^ in_last;
endmodule
