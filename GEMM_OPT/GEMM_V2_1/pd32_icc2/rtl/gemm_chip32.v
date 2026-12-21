`timescale 1ns/1ps
// Vòng pad SAED32 wire-bond (CHIP=1) quanh gemm_io. Cell và chân theo EDK io_std/lef/saed32_io_wb_all.lef:
//   I1025_*  : PADIO -> DOUT, R_EN=1 bật bộ nhận.     D8I1025_*: DIN -> PADIO, EN=1 bật bộ phát 8 mA.
//   _EW cho cạnh trái/phải, _NS cho trên/dưới: khớp PAD_SIDES trong scripts/common.tcl (icc2_pnr.tcl kiểm lại).
// Pad nguồn (VDD/VSS/IOVDD/IOVSS), góc và filler chỉ là cell vật lý: icc2_pnr.tcl thêm lúc floorplan.
// Tên cổng giống hệt gemm_io nên SDC (gen_sdc) dùng chung.
module gemm_chip(
 input wire clk,rst_n_async, input wire [31:0] in_data, input wire in_valid, input wire [1:0] in_sel,
 input wire in_last, output wire in_ready,
 output wire [15:0] out_data, output wire out_valid,out_sel,out_last, input wire out_ready,
 output wire irq);
 wire c_clk,c_rst,c_in_valid,c_in_last,c_out_ready,c_in_ready,c_out_valid,c_out_sel,c_out_last,c_irq;
 wire [31:0] c_in_data; wire [1:0] c_in_sel; wire [15:0] c_out_data;
 genvar i;
 generate
  for(i=0;i<15;i=i+1)  begin: g_left  I1025_EW p(.PADIO(in_data[i]),.R_EN(1'b1),.DOUT(c_in_data[i])); end
  for(i=15;i<30;i=i+1) begin: g_top   I1025_NS p(.PADIO(in_data[i]),.R_EN(1'b1),.DOUT(c_in_data[i])); end
  for(i=30;i<32;i=i+1) begin: g_right I1025_EW p(.PADIO(in_data[i]),.R_EN(1'b1),.DOUT(c_in_data[i])); end
  for(i=0;i<2;i=i+1)   begin: g_sel   I1025_EW p(.PADIO(in_sel[i]),.R_EN(1'b1),.DOUT(c_in_sel[i])); end
  for(i=0;i<15;i=i+1)  begin: g_bot   D8I1025_NS p(.DIN(c_out_data[i]),.EN(1'b1),.PADIO(out_data[i])); end
 endgenerate
 // cạnh phải, còn lại
 I1025_EW   p_in_valid (.PADIO(in_valid),.R_EN(1'b1),.DOUT(c_in_valid));
 I1025_EW   p_in_last  (.PADIO(in_last),.R_EN(1'b1),.DOUT(c_in_last));
 I1025_EW   p_clk      (.PADIO(clk),.R_EN(1'b1),.DOUT(c_clk));
 I1025_EW   p_rst      (.PADIO(rst_n_async),.R_EN(1'b1),.DOUT(c_rst));
 I1025_EW   p_out_ready(.PADIO(out_ready),.R_EN(1'b1),.DOUT(c_out_ready));
 D8I1025_EW p_in_ready (.DIN(c_in_ready),.EN(1'b1),.PADIO(in_ready));
 D8I1025_EW p_out_valid(.DIN(c_out_valid),.EN(1'b1),.PADIO(out_valid));
 D8I1025_EW p_out_sel  (.DIN(c_out_sel),.EN(1'b1),.PADIO(out_sel));
 D8I1025_EW p_out_last (.DIN(c_out_last),.EN(1'b1),.PADIO(out_last));
 D8I1025_EW p_irq      (.DIN(c_irq),.EN(1'b1),.PADIO(irq));
 D8I1025_EW p_out_d15  (.DIN(c_out_data[15]),.EN(1'b1),.PADIO(out_data[15]));
 gemm_io io(.clk(c_clk),.rst_n_async(c_rst),.in_data(c_in_data),.in_valid(c_in_valid),
  .in_sel(c_in_sel),.in_last(c_in_last),.in_ready(c_in_ready),.out_data(c_out_data),
  .out_valid(c_out_valid),.out_sel(c_out_sel),.out_last(c_out_last),.out_ready(c_out_ready),.irq(c_irq));
endmodule
