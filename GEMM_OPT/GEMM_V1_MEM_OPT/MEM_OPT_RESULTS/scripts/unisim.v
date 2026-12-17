`timescale 1ns/1ps
// Simulation adapter, one registered multiply. Not an XCI or synthesis input.
module mult_IP(input CLK,input signed [7:0] A,B,output [15:0] P);
wire [47:0] product;
assign P=product[15:0];
DSP48E2 #(.AREG(0), .ACASCREG(0), .BREG(0), .BCASCREG(0), .MREG(1), .PREG(0),
 .INMODEREG(0), .ALUMODEREG(0), .OPMODEREG(0), .CARRYINSELREG(0), .CARRYINREG(0),
 .ADREG(0), .DREG(0), .CREG(0)) dsp(
 .A({{22{A[7]}},A}), .B({{10{B[7]}},B}), .CLK(CLK), .P(product), .CEM(1'b1),
 .OPMODE(9'b000000101), .ALUMODE(4'b0), .INMODE(5'b0), .C(48'b0), .D(27'b0),
 .ACIN(30'b0),.BCIN(18'b0),.PCIN(48'b0),.MULTSIGNIN(1'b0),.CARRYCASCIN(1'b0),
 .CARRYIN(1'b0),.CARRYINSEL(3'b0),.CEA1(1'b0),.CEA2(1'b0),.CEB1(1'b0),.CEB2(1'b0),
 .CEAD(1'b0),.CEALUMODE(1'b0),.CEC(1'b0),.CECARRYIN(1'b0),.CECTRL(1'b0),
 .CED(1'b0),.CEINMODE(1'b0),.CEP(1'b0),.RSTA(1'b0),.RSTALLCARRYIN(1'b0),
 .RSTALUMODE(1'b0),.RSTB(1'b0),.RSTC(1'b0),.RSTCTRL(1'b0),.RSTD(1'b0),
 .RSTINMODE(1'b0),.RSTM(1'b0),.RSTP(1'b0));
endmodule
module glbl; wire GSR=1'b0; endmodule
