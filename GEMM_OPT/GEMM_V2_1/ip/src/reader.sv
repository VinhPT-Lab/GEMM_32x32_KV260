`timescale 1ns/1ps
module reader(input wire clk,rst_n,start,input wire [10:0] final_beat,output wire rd,output wire [8:0] addr,
 input wire [1023:0] word_in,output reg valid,input wire ready,
 output wire [255:0] data,output wire last);
 reg [11:0] beats;
 assign last=valid && beats[10:0]==final_beat;
 assign data=word_in[beats[1:0]*256+:256];
 assign rd=start || (valid && ready && beats[1:0]==3 && !last);
 assign addr=start ? 9'd0 : beats[10:2]+9'd1;
 always @(posedge clk or negedge rst_n)
  if(!rst_n) begin valid<=0; beats<=0; end
  else if(start) begin valid<=1; beats<=0; end
  else if(valid && ready) begin
   beats<=beats+1'b1;
   if(last) valid<=0;
  end
endmodule

