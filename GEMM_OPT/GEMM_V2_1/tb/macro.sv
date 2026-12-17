`timescale 1ns/1ps
// Test substitute only. Invalidate idle outputs like an OpenRAM model.
module sky130_sram_2kbyte_1rw1r_32x512_8(
 input wire clk0,csb0,web0,input wire [3:0] wmask0,input wire [8:0] addr0,
 input wire [31:0] din0,output wire [31:0] dout0,
 input wire clk1,csb1,input wire [8:0] addr1,output reg [31:0] dout1);
 reg [31:0] mem[0:511];
 assign dout0='x;
 initial $display("MACRO %m");
 always @(posedge clk0) if(!csb0 && !web0 && &wmask0) mem[addr0]<=din0;
 always @(posedge clk1) dout1<=csb1 ? 'x : mem[addr1];
endmodule

