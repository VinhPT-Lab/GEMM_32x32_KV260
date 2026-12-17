`timescale 1ns/1ps
module memory #(parameter W=256)(
 input wire clk,we,input wire [8:0] wa,input wire [W-1:0] din,
 input wire re,input wire [8:0] ra,output wire [W-1:0] dout);
`ifdef SKY130
 wire [W-1:0] raw;
 for(genvar i=0;i<W/32;i=i+1) begin: slices
  sky130_sram_2kbyte_1rw1r_32x512_8 ram(
   .clk0(clk),.csb0(!we),.web0(1'b0),.wmask0(4'hf),.addr0(wa),
   .din0(din[i*32+:32]),.dout0(),.clk1(clk),.csb1(!re),
   .addr1(ra),.dout1(raw[i*32+:32]));
 end
 // The OpenRAM model may invalidate dout on an idle cycle.
 if(W==1024) begin: hold_output
  reg fetched;
  reg [W-1:0] held;
  always @(posedge clk) begin
   fetched<=re;
   if(fetched) held<=raw;
  end
  assign dout=fetched ? raw : held;
 end else assign dout=raw;
`else
 (* ram_style="block" *) reg [W-1:0] mem [0:511];
 reg [W-1:0] q;
 always @(posedge clk) begin
  if(we) mem[wa]<=din;
  if(re) q<=mem[ra];
 end
 assign dout=q;
`endif
`ifndef SYNTHESIS
 always @(posedge clk) if(we && re && wa==ra) $fatal(1,"RAM collision");
`endif
endmodule

