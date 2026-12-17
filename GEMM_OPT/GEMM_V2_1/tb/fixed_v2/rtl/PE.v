`timescale 1ns / 1ps

module ProcessingElement
#(
    parameter P_DATA_WIDTH = 8,           
    parameter P_ARRAY_ROWS = 32,             
    parameter P_ARRAY_COLS = 32,              
    parameter P_ROW_INDEX_WIDTH = 5
)
(
    input                                                   i_clk,
    input                                                   i_weight_load,      
    input                                                   i_rst_n,      
    input signed [P_DATA_WIDTH-1:0]                           i_feature_value,
    input signed [P_DATA_WIDTH-1:0]                           i_weight_value,
    input signed [2*P_DATA_WIDTH+P_ROW_INDEX_WIDTH-1:0]            i_partial_sum,   
    output reg signed [P_DATA_WIDTH-1:0]                      o_feature_value,
    output reg signed [2*P_DATA_WIDTH+P_ROW_INDEX_WIDTH-1:0]       o_partial_sum    
);
localparam integer LP_PSUM_WIDTH       = 2*P_DATA_WIDTH + P_ROW_INDEX_WIDTH;
localparam integer LP_MULT_LATENCY     = 1;
localparam integer LP_PE_TOTAL_LATENCY = LP_MULT_LATENCY + 1;

reg signed [P_DATA_WIDTH-1:0] r_weight_value;
reg signed [LP_PSUM_WIDTH-1:0] r_partial_sum_d1;
// Keep the original one-cycle product pipeline and delayed C aligned.
// DSP48E2 computes M + C exactly once: W=0, Z=C, X/Y=multiplier.
// MREG=1 has no reset, just like mult_IP. The existing asynchronous
// partial-sum and output resets remain in fabric (DSP resets are synchronous).
wire signed [47:0] w_mac_result;
wire signed [29:0] w_dsp_a = $signed(i_feature_value);
wire signed [17:0] w_dsp_b = $signed(r_weight_value);
wire signed [47:0] w_dsp_c = $signed(r_partial_sum_d1);

`ifdef MAC_MODEL
localparam USE_MODEL=1;
`elsif SKY130
localparam USE_MODEL=1;
`else
localparam USE_MODEL=0;
`endif
generate if(USE_MODEL) begin: portable
 reg signed [15:0] product;
 always @(posedge i_clk) product <= i_feature_value*r_weight_value;
 assign w_mac_result=$signed(product)+w_dsp_c;
end else begin: fpga
DSP48E2 #(
    .AREG(0), .ACASCREG(0), .BREG(0), .BCASCREG(0),
    .CREG(0), .DREG(0), .ADREG(0), .MREG(1), .PREG(0),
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
    .CEA1(1'b0), .CEA2(1'b0), .CEB1(1'b0), .CEB2(1'b0),
    .CEC(1'b0), .CED(1'b0), .CEAD(1'b0), .CEM(1'b1), .CEP(1'b0),
    .CEALUMODE(1'b0), .CECTRL(1'b0), .CEINMODE(1'b0), .CECARRYIN(1'b0),
    .RSTA(1'b0), .RSTB(1'b0), .RSTC(1'b0), .RSTD(1'b0),
    .RSTM(1'b0), .RSTP(1'b0), .RSTCTRL(1'b0), .RSTALUMODE(1'b0),
    .RSTINMODE(1'b0), .RSTALLCARRYIN(1'b0),
    .P(w_mac_result), .ACOUT(), .BCOUT(), .PCOUT(),
    .CARRYOUT(), .CARRYCASCOUT(), .MULTSIGNOUT(),
    .OVERFLOW(), .UNDERFLOW(), .PATTERNDETECT(), .PATTERNBDETECT(), .XOROUT()
);

end endgenerate
always @(posedge i_clk or negedge i_rst_n) begin
    if(~i_rst_n)begin
        o_partial_sum <= 0;
        r_weight_value <= 0;
        o_feature_value <= 0;
        r_partial_sum_d1 <= 0;
    end
    else begin
        if(i_weight_load) 
            r_weight_value <=i_weight_value;
        r_partial_sum_d1 <= i_partial_sum;
        // Preserve the original modulo LP_PSUM_WIDTH arithmetic (no saturation).
        o_partial_sum <= w_mac_result[LP_PSUM_WIDTH-1:0];
        o_feature_value <= i_feature_value;
    end
end
endmodule
