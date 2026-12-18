`timescale 1ns / 1ps
// One row of the array. This is also the block hardened on its own in innovus/.
module ProcessingElementRow
#(
    parameter P_ARRAY_COLS = 32,
    parameter P_DATA_WIDTH = 8,
    parameter P_ROW_INDEX_WIDTH = 5
)
(
    input                                               i_clk,
    input                                               i_weight_load,
    input [P_DATA_WIDTH-1:0]                              i_feature_value,
    input [P_ARRAY_COLS*(P_ROW_INDEX_WIDTH+P_DATA_WIDTH*2)-1:0]     i_partial_sum_vector,
    input [P_ARRAY_COLS*P_DATA_WIDTH-1:0] i_weight_matrix,
    output [P_ARRAY_COLS*(P_ROW_INDEX_WIDTH+P_DATA_WIDTH*2)-1:0]    o_partial_sum_vector
);
localparam integer LP_PSW = P_ROW_INDEX_WIDTH + 2*P_DATA_WIDTH;
wire [P_DATA_WIDTH-1:0] w_feature_lane [P_ARRAY_COLS:0];
assign w_feature_lane[0]=i_feature_value;

genvar i;
generate
    for(i=0;i<P_ARRAY_COLS;i=i+1)begin:g_pe_column
        ProcessingElement#(
            .P_DATA_WIDTH(P_DATA_WIDTH),
            .P_ROW_INDEX_WIDTH(P_ROW_INDEX_WIDTH)
        )
        u_processing_element(
            .i_clk(i_clk),
            .i_weight_load(i_weight_load),
            .i_feature_value(w_feature_lane[i]),
            .i_weight_value(i_weight_matrix[P_DATA_WIDTH*i +: P_DATA_WIDTH]),
            .i_partial_sum(i_partial_sum_vector[LP_PSW*i +: LP_PSW]),
            .o_feature_value(w_feature_lane[i+1]),
            .o_partial_sum(o_partial_sum_vector[LP_PSW*i +: LP_PSW])
        );
    end
endgenerate
endmodule
