`timescale 1 ns / 1 ps

module FeatureAxisFullBeatSlave #
(
    parameter integer P_STREAM_DATA_WIDTH = 256
)
(
    output wire [P_STREAM_DATA_WIDTH-1:0] o_feature_stream_data,
    output wire         o_feature_stream_valid,
    output wire         o_feature_stream_last,
    input  wire         i_feature_stream_ready,

    input wire  S_AXIS_ACLK,
    input wire  S_AXIS_ARESETN,
    output wire S_AXIS_TREADY,
    input wire [P_STREAM_DATA_WIDTH-1:0] S_AXIS_TDATA,
    input wire [(P_STREAM_DATA_WIDTH/8)-1:0] S_AXIS_TSTRB,
    input wire         S_AXIS_TLAST,
    input wire         S_AXIS_TVALID
);

// The tile checks the original TSTRB at handshake, including malformed beats.
assign o_feature_stream_data  = S_AXIS_TDATA;
assign o_feature_stream_valid = S_AXIS_TVALID;
assign o_feature_stream_last  = S_AXIS_TLAST;

assign S_AXIS_TREADY = i_feature_stream_ready;

endmodule
