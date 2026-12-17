`timescale 1ns / 1ps

module GEMM_top
#(
    parameter integer P_AXI_LITE_DATA_WIDTH = 32,
    parameter integer P_AXI_LITE_ADDR_WIDTH = 5,
    parameter integer P_ARRAY_SIZE = 32,
    parameter integer P_DATA_WIDTH = 8
)
(
    //----------------------------------
    // AXI-Lite Control
    //----------------------------------
    input wire  S_AXI_ACLK,
    input wire  S_AXI_ARESETN,

    input wire [P_AXI_LITE_ADDR_WIDTH-1:0] S_AXI_AWADDR,
    input wire [2:0] S_AXI_AWPROT,
    input wire S_AXI_AWVALID,
    output wire S_AXI_AWREADY,

    input wire [P_AXI_LITE_DATA_WIDTH-1:0] S_AXI_WDATA,
    input wire [(P_AXI_LITE_DATA_WIDTH/8)-1:0] S_AXI_WSTRB,
    input wire S_AXI_WVALID,
    output wire S_AXI_WREADY,

    output wire [1:0] S_AXI_BRESP,
    output wire S_AXI_BVALID,
    input wire S_AXI_BREADY,

    input wire [P_AXI_LITE_ADDR_WIDTH-1:0] S_AXI_ARADDR,
    input wire [2:0] S_AXI_ARPROT,
    input wire S_AXI_ARVALID,
    output wire S_AXI_ARREADY,

    output wire [P_AXI_LITE_DATA_WIDTH-1:0] S_AXI_RDATA,
    output wire [1:0] S_AXI_RRESP,
    output wire S_AXI_RVALID,
    input wire S_AXI_RREADY,

    //----------------------------------
    // Feature AXIS Slave
    //----------------------------------
    output wire         feature_axis_tready,
    input  wire [P_ARRAY_SIZE*P_DATA_WIDTH-1:0] feature_axis_tdata,
    input  wire [(P_ARRAY_SIZE*P_DATA_WIDTH/8)-1:0]  feature_axis_tstrb,
    input  wire         feature_axis_tlast,
    input  wire         feature_axis_tvalid,

    //----------------------------------
    // Weight AXIS Slave
    //----------------------------------
    output wire         weight_axis_tready,
    input  wire [P_ARRAY_SIZE*P_DATA_WIDTH-1:0] weight_axis_tdata,
    input  wire [(P_ARRAY_SIZE*P_DATA_WIDTH/8)-1:0]  weight_axis_tstrb,
    input  wire         weight_axis_tlast,
    input  wire         weight_axis_tvalid,

    //----------------------------------
    // Result AXIS Master
    //----------------------------------
    output wire         result_axis_tvalid,
    output wire [P_ARRAY_SIZE*P_DATA_WIDTH-1:0] result_axis_tdata,
    output wire [(P_ARRAY_SIZE*P_DATA_WIDTH/8)-1:0]  result_axis_tstrb,
    output wire         result_axis_tlast,
    input  wire         result_axis_tready
);
// AXI-Lite Control Registers
//=====================================================

wire [31:0] chunks;
wire [15:0] cfg_tile;
wire start, clear, busy, done, error;

ControlRegisterFile #(
    .P_AXI_LITE_DATA_WIDTH(P_AXI_LITE_DATA_WIDTH),
    .P_AXI_LITE_ADDR_WIDTH(P_AXI_LITE_ADDR_WIDTH)
)
u_control_registers
(
     .o_cfg_chunks(chunks), .o_cfg_tile(cfg_tile),
    .o_job_start(start),
    .o_job_clear(clear),
    .i_job_busy(busy),
    .i_job_done(done),
    .i_job_error(error),

    .S_AXI_ACLK(S_AXI_ACLK),
    .S_AXI_ARESETN(S_AXI_ARESETN),

    .S_AXI_AWADDR(S_AXI_AWADDR),
    .S_AXI_AWPROT(S_AXI_AWPROT),
    .S_AXI_AWVALID(S_AXI_AWVALID),
    .S_AXI_AWREADY(S_AXI_AWREADY),

    .S_AXI_WDATA(S_AXI_WDATA),
    .S_AXI_WSTRB(S_AXI_WSTRB),
    .S_AXI_WVALID(S_AXI_WVALID),
    .S_AXI_WREADY(S_AXI_WREADY),

    .S_AXI_BRESP(S_AXI_BRESP),
    .S_AXI_BVALID(S_AXI_BVALID),
    .S_AXI_BREADY(S_AXI_BREADY),

    .S_AXI_ARADDR(S_AXI_ARADDR),
    .S_AXI_ARPROT(S_AXI_ARPROT),
    .S_AXI_ARVALID(S_AXI_ARVALID),
    .S_AXI_ARREADY(S_AXI_ARREADY),

    .S_AXI_RDATA(S_AXI_RDATA),
    .S_AXI_RRESP(S_AXI_RRESP),
    .S_AXI_RVALID(S_AXI_RVALID),
    .S_AXI_RREADY(S_AXI_RREADY)
);


//=====================================================
// AXIS Signals
//=====================================================

wire [P_ARRAY_SIZE*P_DATA_WIDTH-1:0] w_feature_stream_data;
wire         w_feature_stream_valid;
wire         w_feature_stream_last;
wire         w_feature_stream_ready;

wire [P_ARRAY_SIZE*P_DATA_WIDTH-1:0] w_weight_stream_data;
wire         w_weight_stream_valid;
wire         w_weight_stream_last;
wire         w_weight_stream_ready;

wire [P_ARRAY_SIZE*P_DATA_WIDTH-1:0] w_result_stream_data;
wire         w_result_stream_valid;
wire         w_result_stream_last;
wire         w_result_stream_ready;

FeatureStreamSlave #(
    .P_FEATURE_AXIS_DATA_WIDTH(P_ARRAY_SIZE*P_DATA_WIDTH)
)
u_feature_stream_slave
(
    .o_feature_stream_data(w_feature_stream_data),
    .o_feature_stream_valid(w_feature_stream_valid),
    .o_feature_stream_last(w_feature_stream_last),
    .i_feature_stream_ready(w_feature_stream_ready),

    .feature_axis_aclk(S_AXI_ACLK),
    .feature_axis_aresetn(S_AXI_ARESETN),
    .feature_axis_tready(feature_axis_tready),
    .feature_axis_tdata(feature_axis_tdata),
    .feature_axis_tstrb(feature_axis_tstrb),
    .feature_axis_tlast(feature_axis_tlast),
    .feature_axis_tvalid(feature_axis_tvalid)
);


//=====================================================
// Weight AXIS
//=====================================================

WeightStreamSlave #(
    .P_WEIGHT_AXIS_DATA_WIDTH(P_ARRAY_SIZE*P_DATA_WIDTH)
)
u_weight_stream_slave
(
    .o_weight_stream_data(w_weight_stream_data),
    .o_weight_stream_valid(w_weight_stream_valid),
    .o_weight_stream_last(w_weight_stream_last),
    .i_weight_stream_ready(w_weight_stream_ready),

    .weight_axis_aclk(S_AXI_ACLK),
    .weight_axis_aresetn(S_AXI_ARESETN),
    .weight_axis_tready(weight_axis_tready),
    .weight_axis_tdata(weight_axis_tdata),
    .weight_axis_tstrb(weight_axis_tstrb),
    .weight_axis_tlast(weight_axis_tlast),
    .weight_axis_tvalid(weight_axis_tvalid)
);


//=====================================================
// GEMM Core
//=====================================================

tile core (
    .clk(S_AXI_ACLK), .rst_n(S_AXI_ARESETN),
    .start(start), .clear(clear), .chunks(chunks), .cfg_tile(cfg_tile),
    .busy(busy), .done(done), .error(error),
    .f(w_feature_stream_data), .fv(w_feature_stream_valid),
    .fl(w_feature_stream_last), .fr(w_feature_stream_ready),
    .ffull(&feature_axis_tstrb),
    .w(w_weight_stream_data), .wv(w_weight_stream_valid),
    .wl(w_weight_stream_last), .wr(w_weight_stream_ready),
    .wfull(&weight_axis_tstrb),
    .result(w_result_stream_data), .rv(w_result_stream_valid),
    .rl(w_result_stream_last), .rr(w_result_stream_ready)
);

ResultStreamMaster #(
    .P_RESULT_AXIS_DATA_WIDTH(P_ARRAY_SIZE*P_DATA_WIDTH)
)
u_result_stream_master
(
    .i_result_stream_data(w_result_stream_data),
    .i_result_stream_valid(w_result_stream_valid),
    .i_result_stream_last(w_result_stream_last),
    .o_result_stream_ready(w_result_stream_ready),

    .result_axis_aclk(S_AXI_ACLK),
    .result_axis_aresetn(S_AXI_ARESETN),

    .result_axis_tvalid(result_axis_tvalid),
    .result_axis_tdata(result_axis_tdata),
    .result_axis_tstrb(result_axis_tstrb),
    .result_axis_tlast(result_axis_tlast),
    .result_axis_tready(result_axis_tready)
);

endmodule
