`timescale 1ns/1ps
// SIMULATION ONLY. Matches the documented one-cycle signed multiplier.
module mult_IP(input CLK, input signed [7:0] A,B,output reg signed [15:0] P);
always @(posedge CLK) P <= A*B;
endmodule
