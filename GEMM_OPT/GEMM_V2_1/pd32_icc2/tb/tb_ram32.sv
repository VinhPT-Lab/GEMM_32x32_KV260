`timescale 1ns/1ps
// Wrapper check: the three V2.1 RAM slices against plain 1-cycle RAMs, random writes/reads with REN gaps.
// The SRAM modules here are behavioural models of the ASSUMED macro behaviour (see the wrapper header).
// The 1-port model is pessimistic: its output turns X after a write, so any reliance on it shows up.
// Run: xvlog -sv tb_ram32.sv ../rtl/gemm_ram_saed32.v && xelab tb_ram32 && xsim tb_ram32 -R
module SRAMLP2RW128x16(input CE1,CSB1,WEB1,OEB1,input [6:0] A1,input [15:0] I1,output [15:0] O1,
                       input CE2,CSB2,WEB2,OEB2,input [6:0] A2,input [15:0] I2,output [15:0] O2,
                       input LS1,LS2,DS1,DS2,SD);
 reg [15:0] mem[0:127]; reg [15:0] d1,d2;
 always @(posedge CE1) if(LS1|LS2|DS1|DS2|SD) begin $display("TB FAIL: SRAM sleep pin set %m"); $finish; end
 always @(posedge CE1) if(!CSB1) begin if(!WEB1) mem[A1]<=I1; else d1<=mem[A1]; end
 always @(posedge CE2) if(!CSB2) begin if(!WEB2) mem[A2]<=I2; else d2<=mem[A2]; end
 assign O1=OEB1?16'bz:d1; assign O2=OEB2?16'bz:d2;
endmodule

module SRAMLP1RW64x32(input CE,CSB,WEB,OEB,input [5:0] A,input [31:0] I,output [31:0] O,input LS,DS,SD);
 reg [31:0] mem[0:63]; reg [31:0] d;
 always @(posedge CE) if(LS|DS|SD) begin $display("TB FAIL: SRAM sleep pin set %m"); $finish; end
 always @(posedge CE) if(!CSB) begin if(!WEB) begin mem[A]<=I; d<=32'bx; end else d<=mem[A]; end
 assign O=OEB?32'bz:d;
endmodule

module tb_ram32;
 reg clk=0; always #5 clk=~clk;
 integer errs=0;
 // feature 64x512 (1 port), weight 64x256W (1 port), accumulator 64x256 (2 ports)
 reg we,re,wa2; reg [8:0] wa,ra,wb; reg [63:0] din;
 wire [63:0] q9,qw,qa; reg [63:0] r9,rw,ra2; reg v9,vw; reg [2:0] s9; reg [1:0] sw;
 reg [63:0] m9[0:511]; reg [63:0] mw[0:255]; reg [63:0] ma[0:255];
 GEMM_RAM_64X512  d9(clk,we,wa,din,re,ra,q9);
 GEMM_RAM_64X256W dw(clk,we,wa[7:0],din,re,ra[7:0],qw);
 GEMM_RAM_64X256  da(clk,wa2,wb[7:0],din,re,ra[7:0],qa);
 always @(posedge clk) begin
  if(we) begin m9[wa]<=din; mw[wa[7:0]]<=din; end
  if(wa2) ma[wb[7:0]]<=din;
  if(re) begin r9<=m9[ra]; rw<=mw[ra[7:0]]; ra2<=ma[ra[7:0]]; v9<=1; vw<=1; s9<=ra[8:6]; sw<=ra[7:6]; end
  // a 1-port macro loses its held output when written; the tile never needs it after that
  if(we && !re && wa[8:6]==s9) v9<=0;
  if(we && !re && wa[7:6]==sw) vw<=0;
 end
 integer i,n=0,n1=0;
 initial begin
  we=0; re=0; wa2=0; wa=0; ra=0; wb=0; din=0; v9=0; vw=0;
  for(i=0;i<512;i=i+1) begin @(negedge clk); we=1; wa2=1; wa=i; wb=i; din={$random,$random}; end
  @(negedge clk); we=0; wa2=0;
  for(i=0;i<8000;i=i+1) begin
   @(negedge clk);
   if(n>0) begin
    if(v9 && q9!==r9) begin errs=errs+1; if(errs<5) $display("FAIL 512 t=%0t q=%h ref=%h",$time,q9,r9); end
    if(vw && qw!==rw) begin errs=errs+1; if(errs<5) $display("FAIL 256W t=%0t q=%h ref=%h",$time,qw,rw); end
    if(qa!==ra2) begin errs=errs+1; if(errs<5) $display("FAIL 256 t=%0t q=%h ref=%h",$time,qa,ra2); end
    n1=n1+v9+vw;
   end
   re=($random%3)!=0; ra=$random; n=n+re;
   we=($random%3)==0; wa=$random; din={$random,$random};
   wa2=($random%3)==0; wb=$random;
   // tile rule: a write in the same cycle as a read goes to the other ping-pong half (lb != cb)
   if(we && re) begin wa[8]=~ra[8]; wa[7]=~ra[7]; end
   if(wa2 && re && wb[7:0]==ra[7:0]) wa2=0;  // accumulator never writes and reads one address in a cycle
  end
  if(errs==0) $display("TB_RAM32 PASS: %0d reads (2-port) + %0d checks (1-port)", n, n1);
  else $display("TB_RAM32 FAIL: %0d mismatches", errs);
  $finish;
 end
endmodule
