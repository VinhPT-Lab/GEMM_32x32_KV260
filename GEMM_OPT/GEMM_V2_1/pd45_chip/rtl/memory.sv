`timescale 1ns/1ps
// One write port, one read port, built from 64-bit macros. Read data is held while re=0
// (the macro holds it), so no shadow register is needed.
// WIDE=1: same 64x256 RAM, wide and short macro (weight RAMs sit side by side above the array).
module memory #(parameter W=256, parameter AW=9, parameter WIDE=0)(
 input wire clk,we,input wire [AW-1:0] wa,input wire [W-1:0] din,
 input wire re,input wire [AW-1:0] ra,output wire [W-1:0] dout);
 genvar i;
 generate for(i=0;i<W/64;i=i+1) begin: slices
  if(AW==9) begin: d512
   GEMM_RAM_64X512 ram(.CLK(clk),.WEN(we),.WA(wa),.D(din[i*64+:64]),.REN(re),.RA(ra),.Q(dout[i*64+:64]));
  end else if(WIDE) begin: d256w
   GEMM_RAM_64X256W ram(.CLK(clk),.WEN(we),.WA(wa),.D(din[i*64+:64]),.REN(re),.RA(ra),.Q(dout[i*64+:64]));
  end else begin: d256
   GEMM_RAM_64X256 ram(.CLK(clk),.WEN(we),.WA(wa),.D(din[i*64+:64]),.REN(re),.RA(ra),.Q(dout[i*64+:64]));
  end
 end endgenerate
endmodule
