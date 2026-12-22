`timescale 1ns/1ps
// Wrapper check: the three V2.1 memories at full width against plain 1-cycle RAMs, random writes/reads
// with REN gaps. Works for both SRAM sets (config.sh SRAM_SET), only the RTL files differ. In tb/:
//  big  : xvlog -sv tb_ram32.sv ../rtl/memory_saed32.v && xelab tb_ram32 && xsim tb_ram32 -R
//  small: xvlog -sv tb_ram32.sv ../../pd45_chip/rtl/memory.sv ../rtl/gemm_ram_saed32.v && (same)
// The SRAM modules here are behavioural models of the ASSUMED macro behaviour (see the wrapper header).
// They are pessimistic, so any reliance on these cases shows up as X: a port that writes loses its
// output, and a read of the address that the other port writes in the same cycle returns X.
module sram1 #(parameter LA=6,parameter W=32)(input CE,CSB,WEB,OEB,input [LA-1:0] A,input [W-1:0] I,output [W-1:0] O,input LS,DS,SD);
 reg [W-1:0] mem[0:(1<<LA)-1]; reg [W-1:0] d;
 always @(posedge CE) if(LS|DS|SD) begin $display("TB FAIL: SRAM sleep pin set %m"); $finish; end
 always @(posedge CE) if(!CSB) begin if(!WEB) begin mem[A]<=I; d<={W{1'bx}}; end else d<=mem[A]; end
 assign O=OEB?{W{1'bz}}:d;
endmodule
module sram2 #(parameter LA=7,parameter W=16)(input CE1,CSB1,WEB1,OEB1,input [LA-1:0] A1,input [W-1:0] I1,output [W-1:0] O1,
                       input CE2,CSB2,WEB2,OEB2,input [LA-1:0] A2,input [W-1:0] I2,output [W-1:0] O2,input LS1,LS2,DS1,DS2,SD);
 reg [W-1:0] mem[0:(1<<LA)-1]; reg [W-1:0] d1,d2;
 wire hit=!CSB1 && !CSB2 && A1==A2;
 always @(posedge CE1) if(LS1|LS2|DS1|DS2|SD) begin $display("TB FAIL: SRAM sleep pin set %m"); $finish; end
 always @(posedge CE1) if(!CSB1) begin if(!WEB1) begin mem[A1]<=I1; d1<={W{1'bx}}; end else d1<=(hit && !WEB2)?{W{1'bx}}:mem[A1]; end
 always @(posedge CE2) if(!CSB2) begin if(!WEB2) begin mem[A2]<=I2; d2<={W{1'bx}}; end else d2<=(hit && !WEB1)?{W{1'bx}}:mem[A2]; end
 assign O1=OEB1?{W{1'bz}}:d1; assign O2=OEB2?{W{1'bz}}:d2;
endmodule
module SRAMLP1RW64x32(input CE,CSB,WEB,OEB,input [5:0] A,input [31:0] I,output [31:0] O,input LS,DS,SD);
 sram1 #(6,32) s(CE,CSB,WEB,OEB,A,I,O,LS,DS,SD);
endmodule
module SRAMLP1RW64x128(input CE,CSB,WEB,OEB,input [5:0] A,input [127:0] I,output [127:0] O,input LS,DS,SD);
 sram1 #(6,128) s(CE,CSB,WEB,OEB,A,I,O,LS,DS,SD);
endmodule
module SRAMLP1RW256x128(input CE,CSB,WEB,OEB,input [7:0] A,input [127:0] I,output [127:0] O,input LS,DS,SD);
 sram1 #(8,128) s(CE,CSB,WEB,OEB,A,I,O,LS,DS,SD);
endmodule
module SRAMLP2RW128x16(input CE1,CSB1,WEB1,OEB1,input [6:0] A1,input [15:0] I1,output [15:0] O1,
                       input CE2,CSB2,WEB2,OEB2,input [6:0] A2,input [15:0] I2,output [15:0] O2,input LS1,LS2,DS1,DS2,SD);
 sram2 #(7,16) s(CE1,CSB1,WEB1,OEB1,A1,I1,O1,CE2,CSB2,WEB2,OEB2,A2,I2,O2,LS1,LS2,DS1,DS2,SD);
endmodule
module SRAMLP2RW128x32(input CE1,CSB1,WEB1,OEB1,input [6:0] A1,input [31:0] I1,output [31:0] O1,
                       input CE2,CSB2,WEB2,OEB2,input [6:0] A2,input [31:0] I2,output [31:0] O2,input LS1,LS2,DS1,DS2,SD);
 sram2 #(7,32) s(CE1,CSB1,WEB1,OEB1,A1,I1,O1,CE2,CSB2,WEB2,OEB2,A2,I2,O2,LS1,LS2,DS1,DS2,SD);
endmodule

module tb_ram32;
 reg clk=0; always #5 clk=~clk;
 integer errs=0;
 // feature 256x512 (1 port), weight 256x256 WIDE (1 port), accumulator 1024x256 (2 ports)
 reg we,re,wa2; reg [8:0] wa,ra,wb; reg [1023:0] din;
 wire [255:0] qf,qw; wire [1023:0] qa; reg [255:0] rf,rw; reg [1023:0] rc; reg vf,vw,hf,hw;
 reg [255:0] mf[0:511]; reg [255:0] mw[0:255]; reg [1023:0] ma[0:255];
 memory #(256,9)   df(clk,we,wa,din[255:0],re,ra,qf);
 memory #(256,8,1) dw(clk,we,wa[7:0],din[255:0],re,ra[7:0],qw);
 memory #(1024,8)  da(clk,wa2,wb[7:0],din,re,ra[7:0],qa);
 always @(posedge clk) begin
  if(we) begin mf[wa]<=din[255:0]; mw[wa[7:0]]<=din[255:0]; end
  if(wa2) ma[wb[7:0]]<=din;
  if(re) begin rf<=mf[ra]; rw<=mw[ra[7:0]]; rc<=ma[ra[7:0]]; vf<=1; vw<=1; hf<=ra[8]; hw<=ra[7]; end
  // a 1-port macro loses its held output when written; the tile never needs a half after handing it back
  if(we && !re && wa[8]==hf) vf<=0;
  if(we && !re && wa[7]==hw) vw<=0;
 end
 task automatic rnd; for(int z=0;z<32;z++) din[z*32+:32]=$random; endtask
 integer i,n=0,n1=0;
 initial begin
  we=0; re=0; wa2=0; wa=0; ra=0; wb=0; din=0; vf=0; vw=0;
  for(i=0;i<512;i=i+1) begin @(negedge clk); we=1; wa2=1; wa=i; wb=i; rnd; end
  @(negedge clk); we=0; wa2=0;
  for(i=0;i<8000;i=i+1) begin
   @(negedge clk);
   if(n>0) begin
    if(vf && qf!==rf) begin errs=errs+1; if(errs<5) $display("FAIL feature t=%0t q=%h ref=%h",$time,qf,rf); end
    if(vw && qw!==rw) begin errs=errs+1; if(errs<5) $display("FAIL weight t=%0t q=%h ref=%h",$time,qw,rw); end
    if(qa!==rc) begin errs=errs+1; if(errs<5) $display("FAIL accumulator t=%0t q=%h ref=%h",$time,qa,rc); end
    n1=n1+vf+vw;
   end
   re=($random%3)!=0; ra=$random; n=n+re;
   we=($random%3)==0; wa=$random; rnd;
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
