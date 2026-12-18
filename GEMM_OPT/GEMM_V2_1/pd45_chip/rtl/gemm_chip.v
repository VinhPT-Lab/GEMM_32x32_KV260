`timescale 1ns/1ps
// Pad ring. Cell and pin names follow Cadence giolib045 (PADDI: PAD->Y, PADDO: A->PAD).
// Power, corner and filler pads are physical only and are added in Innovus.
module gemm_chip(
 input wire clk,rst_n, input wire [31:0] in_data, input wire in_valid, input wire [1:0] in_sel,
 input wire in_last, output wire in_ready,
 output wire [15:0] out_data, output wire out_valid,out_sel,out_last, input wire out_ready,
 output wire irq);
 wire c_clk,c_rst_n,c_in_valid,c_in_last,c_in_ready,c_out_valid,c_out_sel,c_out_last,c_out_ready,c_irq;
 wire [31:0] c_in_data; wire [1:0] c_in_sel; wire [15:0] c_out_data;
 PADDI p_clk(.PAD(clk),.Y(c_clk));
 PADDI p_rst_n(.PAD(rst_n),.Y(c_rst_n));
 PADDI p_in_valid(.PAD(in_valid),.Y(c_in_valid));
 PADDI p_in_last(.PAD(in_last),.Y(c_in_last));
 PADDI p_out_ready(.PAD(out_ready),.Y(c_out_ready));
 PADDO p_in_ready(.A(c_in_ready),.PAD(in_ready));
 PADDO p_out_valid(.A(c_out_valid),.PAD(out_valid));
 PADDO p_out_sel(.A(c_out_sel),.PAD(out_sel));
 PADDO p_out_last(.A(c_out_last),.PAD(out_last));
 PADDO p_irq(.A(c_irq),.PAD(irq));
 genvar i;
 generate
  for(i=0;i<32;i=i+1) begin: g_in  PADDI p(.PAD(in_data[i]),.Y(c_in_data[i])); end
  for(i=0;i<2;i=i+1)  begin: g_sel PADDI p(.PAD(in_sel[i]),.Y(c_in_sel[i])); end
  for(i=0;i<16;i=i+1) begin: g_out PADDO p(.A(c_out_data[i]),.PAD(out_data[i])); end
 endgenerate
 gemm_io io(.clk(c_clk),.rst_n_async(c_rst_n),.in_data(c_in_data),.in_valid(c_in_valid),
  .in_sel(c_in_sel),.in_last(c_in_last),.in_ready(c_in_ready),.out_data(c_out_data),
  .out_valid(c_out_valid),.out_sel(c_out_sel),.out_last(c_out_last),.out_ready(c_out_ready),.irq(c_irq));
endmodule
