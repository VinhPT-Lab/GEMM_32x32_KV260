`timescale 1ns/1ps
// 32nm (SAED32): the 64-bit RAM slices that memory.sv uses. Same behaviour as the 45nm macro:
// 1-cycle read, read data held while REN=0 (a macro with CSB=1 keeps its output, and the bank
// select is only updated on a read). Pins from saed32sram.lef. Sleep pins LS/DS/SD tied 0
// (normal mode); VDDL is tied to VDD in ICC2.
// Assumption (check on the real SAED32 model): write on the rising CE edge when CSB=0, WEB=0;
// read when CSB=0, WEB=1; O driven while OEB=0; O unchanged while CSB=1.
//  - accumulator: SRAMLP2RW128x16 (128x16, 2 ports; it commits and fetches in the same cycle)
//  - feature/weight: SRAMLP1RW64x32 (64x32, 1 port, 25% less area for the same bits)

// 2 ports: port 1 writes, port 2 reads. Depth = 128 * banks, 4 macros side by side per bank.
module gemm_ram_saed32 #(parameter AW=8)(input wire CLK,WEN,input wire [AW-1:0] WA,input wire [63:0] D,
 input wire REN,input wire [AW-1:0] RA,output wire [63:0] Q);
 localparam NB=1<<(AW-7);
 wire [63:0] q [0:NB-1];
 reg [AW-8:0] rsel;
 always @(posedge CLK) if(REN) rsel<=RA[AW-1:7];
 assign Q=q[rsel];
 genvar b,h;
 generate for(b=0;b<NB;b=b+1) begin: bank
  for(h=0;h<4;h=h+1) begin: part
   SRAMLP2RW128x16 m(
    .CE1(CLK),.CSB1(!(WEN && WA[AW-1:7]==b)),.WEB1(1'b0),.OEB1(1'b1),.A1(WA[6:0]),.I1(D[h*16+:16]),.O1(),
    .CE2(CLK),.CSB2(!(REN && RA[AW-1:7]==b)),.WEB2(1'b1),.OEB2(1'b0),.A2(RA[6:0]),.I2(16'd0),.O2(q[b][h*16+:16]),
    .LS1(1'b0),.LS2(1'b0),.DS1(1'b0),.DS2(1'b0),.SD(1'b0));
  end
 end endgenerate
endmodule

// 1 port: depth = 64 * banks, 2 macros side by side per bank. The tile writes ping-pong half lb and
// reads half cb (the address MSB) and lb!=cb whenever both are active, so a write and a read never
// hit the same macro in one cycle. If they ever do, the write wins and simulation prints SRAM_CONFLICT.
module gemm_ram_1rw #(parameter AW=9)(input wire CLK,WEN,input wire [AW-1:0] WA,input wire [63:0] D,
 input wire REN,input wire [AW-1:0] RA,output wire [63:0] Q);
 localparam NB=1<<(AW-6);
 wire [63:0] q [0:NB-1];
 reg [AW-7:0] rsel;
 always @(posedge CLK) if(REN) rsel<=RA[AW-1:6];
 assign Q=q[rsel];
 // synthesis translate_off
 always @(posedge CLK) if(WEN && REN && WA[AW-1:6]==RA[AW-1:6]) $display("SRAM_CONFLICT %m t=%0t",$time);
 // synthesis translate_on
 genvar b,h;
 generate for(b=0;b<NB;b=b+1) begin: bank
  wire w=WEN && WA[AW-1:6]==b, r=REN && RA[AW-1:6]==b;
  for(h=0;h<2;h=h+1) begin: part
   SRAMLP1RW64x32 m(.CE(CLK),.CSB(!(w||r)),.WEB(!w),.OEB(1'b0),.A(w?WA[5:0]:RA[5:0]),
    .I(D[h*32+:32]),.O(q[b][h*32+:32]),.LS(1'b0),.DS(1'b0),.SD(1'b0));
  end
 end endgenerate
endmodule

module GEMM_RAM_64X512 (input wire CLK,WEN,input wire [8:0] WA,input wire [63:0] D,input wire REN,input wire [8:0] RA,output wire [63:0] Q);
 gemm_ram_1rw #(9) r(CLK,WEN,WA,D,REN,RA,Q);
endmodule
module GEMM_RAM_64X256 (input wire CLK,WEN,input wire [7:0] WA,input wire [63:0] D,input wire REN,input wire [7:0] RA,output wire [63:0] Q);
 gemm_ram_saed32 #(8) r(CLK,WEN,WA,D,REN,RA,Q);
endmodule
module GEMM_RAM_64X256W(input wire CLK,WEN,input wire [7:0] WA,input wire [63:0] D,input wire REN,input wire [7:0] RA,output wire [63:0] Q);
 gemm_ram_1rw #(8) r(CLK,WEN,WA,D,REN,RA,Q);
endmodule
