`timescale 1ns/1ps
// Simulation models of the abstract macros. Not synthesised.
module PADDI(input wire PAD,output wire Y); assign Y=PAD; endmodule
module PADDO(input wire A,output wire PAD); assign PAD=A; endmodule
module gemm_ram_model #(parameter AW=9)(input wire CLK,WEN,input wire [AW-1:0] WA,input wire [63:0] D,
 input wire REN,input wire [AW-1:0] RA,output reg [63:0] Q);
 reg [63:0] mem[0:(1<<AW)-1];
 always @(posedge CLK) begin
  if(WEN) mem[WA]<=D;
  if(REN) Q<=mem[RA];
  if(WEN && REN && WA==RA) begin $display("TB FAIL: RAM collision %m"); $finish; end
 end
endmodule
module GEMM_RAM_64X512(input wire CLK,WEN,input wire [8:0] WA,input wire [63:0] D,input wire REN,input wire [8:0] RA,output wire [63:0] Q);
 gemm_ram_model #(9) m(CLK,WEN,WA,D,REN,RA,Q);
endmodule
module GEMM_RAM_64X256(input wire CLK,WEN,input wire [7:0] WA,input wire [63:0] D,input wire REN,input wire [7:0] RA,output wire [63:0] Q);
 gemm_ram_model #(8) m(CLK,WEN,WA,D,REN,RA,Q);
endmodule
module GEMM_RAM_64X256W(input wire CLK,WEN,input wire [7:0] WA,input wire [63:0] D,input wire REN,input wire [7:0] RA,output wire [63:0] Q);
 gemm_ram_model #(8) m(CLK,WEN,WA,D,REN,RA,Q);
endmodule
