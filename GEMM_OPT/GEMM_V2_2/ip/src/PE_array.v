`timescale 1ns / 1ps
// 32x32 weight-stationary array. Row i sees its feature i cycles after row 0,
// column i is delayed 31-i cycles at the output so all lanes of a word align.
// The delay lines have no reset, so Vivado maps them to SRLs.
module ProcessingElementArray
#(
    parameter integer P_DATA_WIDTH = 8,
    parameter integer P_ARRAY_ROWS = 32,
    parameter integer P_ARRAY_COLS = 32,
    parameter integer P_ROW_INDEX_WIDTH = 5
)
(
    input wire i_clk,
    input wire [P_ARRAY_ROWS-1:0] i_weight_load,
    input wire [P_DATA_WIDTH*P_ARRAY_ROWS-1:0] i_feature_vector,
    input wire [P_ARRAY_COLS*P_DATA_WIDTH-1:0] i_weight_matrix,
    output wire [P_ARRAY_COLS*(P_ROW_INDEX_WIDTH+P_DATA_WIDTH*2)-1:0] o_partial_sum_vector
);
localparam integer LP_PSW = P_ROW_INDEX_WIDTH + 2*P_DATA_WIDTH;
wire [P_ARRAY_COLS*LP_PSW-1:0] w_partial_sum_row_bus [P_ARRAY_ROWS:0];
assign w_partial_sum_row_bus[0] = 0;

genvar i,k;
generate
    for (i=0;i<P_ARRAY_COLS;i=i+1) begin:g_align_output_column
        wire [LP_PSW-1:0] w_tap [P_ARRAY_COLS-1-i:0];
        assign w_tap[0] = w_partial_sum_row_bus[P_ARRAY_ROWS][LP_PSW*i +: LP_PSW];
        for (k=1;k<=P_ARRAY_COLS-1-i;k=k+1) begin:g_output_delay
            reg [LP_PSW-1:0] r_output_delay;
            always @(posedge i_clk) r_output_delay <= w_tap[k-1];
            assign w_tap[k] = r_output_delay;
        end
        assign o_partial_sum_vector[LP_PSW*i +: LP_PSW] = w_tap[P_ARRAY_COLS-1-i];
    end
    for (i=0;i<P_ARRAY_ROWS;i=i+1) begin:g_pe_row
        wire [P_DATA_WIDTH-1:0] w_tap [i:0];
        assign w_tap[0] = i_feature_vector[P_DATA_WIDTH*i +: P_DATA_WIDTH];
        for (k=1;k<=i;k=k+1) begin:g_feature_delay
            reg [P_DATA_WIDTH-1:0] r_feature_delay;
            always @(posedge i_clk) r_feature_delay <= w_tap[k-1];
            assign w_tap[k] = r_feature_delay;
        end
        // No parameter overrides: the row is also used as a hard macro.
        ProcessingElementRow u_processing_element_row
        (
            .i_clk(i_clk),
            .i_weight_load(i_weight_load[i]),
            .i_feature_value(w_tap[i]),
            .i_partial_sum_vector(w_partial_sum_row_bus[i]),
            .i_weight_matrix(i_weight_matrix),
            .o_partial_sum_vector(w_partial_sum_row_bus[i+1])
        );
    end
endgenerate
endmodule
