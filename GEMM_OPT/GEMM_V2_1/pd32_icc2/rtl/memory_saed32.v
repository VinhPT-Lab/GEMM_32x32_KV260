`timescale 1ns/1ps
// 32nm (SAED32), big SRAM set: takes the place of pd45_chip/rtl/memory.sv. Same ports and behaviour:
// 1-cycle read, read data held while re=0 (a macro with CSB=1 keeps its output, and the bank select is
// only updated on a read). W must be a multiple of the macro width.
//  - feature (AW=9)   : SRAMLP1RW256x128, 1 port, one bank per ping-pong half
//  - weight (WIDE=1)  : SRAMLP1RW64x128,  1 port
//  - accumulator      : SRAMLP2RW128x32,  2 ports (it commits and fetches in the same cycle)
// Pins from saed32sram.lef. Sleep pins LS/DS/SD tied 0 (normal mode); VDDL is tied to VDD in ICC2.
// Assumption (check on the real SAED32 model): write on the rising CE edge when CSB=0, WEB=0;
// read when CSB=0, WEB=1; O driven while OEB=0; O unchanged while CSB=1.
// 1 port is enough: the tile writes ping-pong half lb and reads half cb (the address MSB), and lb!=cb
// whenever both are active. If they ever meet, the write wins and simulation prints SRAM_CONFLICT.
// A 1-port macro loses the held word when its own half is written while re=0. The tile never needs it:
// each word is used one cycle after its read, and a half is refilled only after its chunk is done.
// 2 ports: port 1 reads, port 2 writes. Do not swap them: in saed32sram.lef pin O2[2] of
// SRAMLP2RW128x32 also carries shapes that belong to O1[10] and O1[16], so O2 stays unconnected.
module memory #(parameter W=256, parameter AW=9, parameter WIDE=0)(
 input wire clk,we,input wire [AW-1:0] wa,input wire [W-1:0] din,
 input wire re,input wire [AW-1:0] ra,output wire [W-1:0] dout);
 localparam P1 = AW==9 || WIDE!=0;             // 1 port
 localparam LA = AW==9 ? 8 : WIDE!=0 ? 6 : 7;  // address bits of one macro
 localparam MW = P1 ? 128 : 32;                // data bits of one macro
 localparam NB = 1<<(AW-LA);
 wire [W-1:0] q [0:NB-1];
 reg [AW-LA-1:0] rsel;
 always @(posedge clk) if(re) rsel<=ra[AW-1:LA];
 assign dout=q[rsel];
 // synthesis translate_off
 always @(posedge clk) if(P1 && we && re && wa[AW-1:LA]==ra[AW-1:LA]) $display("SRAM_CONFLICT %m t=%0t",$time);
 // synthesis translate_on
 genvar b,h;
 generate for(b=0;b<NB;b=b+1) begin: bank
  wire w=we && wa[AW-1:LA]==b, r=re && ra[AW-1:LA]==b;
  wire [LA-1:0] a=w?wa[LA-1:0]:ra[LA-1:0];
  for(h=0;h<W/MW;h=h+1) begin: part
   if(AW==9) begin: f
    SRAMLP1RW256x128 m(.CE(clk),.CSB(!(w||r)),.WEB(!w),.OEB(1'b0),.A(a),.I(din[h*MW+:MW]),.O(q[b][h*MW+:MW]),
     .LS(1'b0),.DS(1'b0),.SD(1'b0));
   end else if(WIDE!=0) begin: g
    SRAMLP1RW64x128 m(.CE(clk),.CSB(!(w||r)),.WEB(!w),.OEB(1'b0),.A(a),.I(din[h*MW+:MW]),.O(q[b][h*MW+:MW]),
     .LS(1'b0),.DS(1'b0),.SD(1'b0));
   end else begin: d
    SRAMLP2RW128x32 m(
     .CE1(clk),.CSB1(!r),.WEB1(1'b1),.OEB1(1'b0),.A1(ra[LA-1:0]),.I1({MW{1'b0}}),.O1(q[b][h*MW+:MW]),
     .CE2(clk),.CSB2(!w),.WEB2(1'b0),.OEB2(1'b1),.A2(wa[LA-1:0]),.I2(din[h*MW+:MW]),.O2(),
     .LS1(1'b0),.LS2(1'b0),.DS1(1'b0),.DS2(1'b0),.SD(1'b0));
   end
  end
 end endgenerate
endmodule
