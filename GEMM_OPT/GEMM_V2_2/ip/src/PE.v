`timescale 1ns / 1ps
// Weight-stationary PE, one register stage per row: psum_out <= psum_in + feature*weight.
// No datapath reset: a result is only committed after its own weights and features were loaded.
// MAC_MODEL (simulation, Genus) and SKY130 use plain Verilog, the FPGA build maps
// weight/feature/psum registers into DSP48E2 BREG/AREG/PREG.
module ProcessingElement
#(
    parameter P_DATA_WIDTH = 8,
    parameter P_ROW_INDEX_WIDTH = 5
)
(
    input                                                   i_clk,
    input                                                   i_weight_load,
    input signed [P_DATA_WIDTH-1:0]                           i_feature_value,
    input signed [P_DATA_WIDTH-1:0]                           i_weight_value,
    input signed [2*P_DATA_WIDTH+P_ROW_INDEX_WIDTH-1:0]            i_partial_sum,
    output reg signed [P_DATA_WIDTH-1:0]                      o_feature_value,
    output signed [2*P_DATA_WIDTH+P_ROW_INDEX_WIDTH-1:0]           o_partial_sum
);
localparam integer LP_PSUM_WIDTH = 2*P_DATA_WIDTH + P_ROW_INDEX_WIDTH;

always @(posedge i_clk) o_feature_value <= i_feature_value;

`ifdef MAC_MODEL
localparam USE_MODEL=1;
`elsif SKY130
localparam USE_MODEL=1;
`else
localparam USE_MODEL=0;
`endif
generate if(USE_MODEL) begin: portable
 reg signed [P_DATA_WIDTH-1:0] r_weight_value;
 reg signed [LP_PSUM_WIDTH-1:0] r_partial_sum;
 always @(posedge i_clk) begin
  if(i_weight_load) r_weight_value <= i_weight_value;
  r_partial_sum <= i_partial_sum + o_feature_value*r_weight_value;
 end
 assign o_partial_sum = r_partial_sum;
end else begin: fpga
 wire signed [29:0] w_dsp_a = i_feature_value;
 wire signed [17:0] w_dsp_b = i_weight_value;
 wire signed [47:0] w_dsp_c = i_partial_sum;
 wire [47:0] w_dsp_p;
 assign o_partial_sum = w_dsp_p[LP_PSUM_WIDTH-1:0];
 // P <= C + A2*B2. OPMODE: W=0, Z=C, X/Y=multiplier. A2 duplicates o_feature_value.
 DSP48E2 #(
    .AREG(1), .ACASCREG(1), .BREG(1), .BCASCREG(1),
    .CREG(0), .DREG(0), .ADREG(0), .MREG(0), .PREG(1),
    .ALUMODEREG(0), .OPMODEREG(0), .INMODEREG(0),
    .CARRYINREG(0), .CARRYINSELREG(0),
    .AMULTSEL("A"), .BMULTSEL("B"),
    .USE_MULT("MULTIPLY"), .USE_SIMD("ONE48")
 ) u_dsp_mac (
    .CLK(i_clk), .A(w_dsp_a), .B(w_dsp_b), .C(w_dsp_c),
    .D(27'b0), .ACIN(30'b0), .BCIN(18'b0), .PCIN(48'b0),
    .OPMODE(9'b000110101), .ALUMODE(4'b0000), .INMODE(5'b00000),
    .CARRYIN(1'b0), .CARRYINSEL(3'b000),
    .CARRYCASCIN(1'b0), .MULTSIGNIN(1'b0),
    .CEA1(1'b0), .CEA2(1'b1), .CEB1(1'b0), .CEB2(i_weight_load),
    .CEC(1'b0), .CED(1'b0), .CEAD(1'b0), .CEM(1'b0), .CEP(1'b1),
    .CEALUMODE(1'b0), .CECTRL(1'b0), .CEINMODE(1'b0), .CECARRYIN(1'b0),
    .RSTA(1'b0), .RSTB(1'b0), .RSTC(1'b0), .RSTD(1'b0),
    .RSTM(1'b0), .RSTP(1'b0), .RSTCTRL(1'b0), .RSTALUMODE(1'b0),
    .RSTINMODE(1'b0), .RSTALLCARRYIN(1'b0),
    .P(w_dsp_p), .ACOUT(), .BCOUT(), .PCOUT(),
    .CARRYOUT(), .CARRYCASCOUT(), .MULTSIGNOUT(),
    .OVERFLOW(), .UNDERFLOW(), .PATTERNDETECT(), .PATTERNBDETECT(), .XOROUT()
 );
end endgenerate
endmodule
