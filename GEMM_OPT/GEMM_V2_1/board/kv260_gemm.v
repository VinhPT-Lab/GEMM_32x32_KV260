`timescale 1ns / 1ps

module kv260_gemm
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
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF S_AXI:feature_axis:weight_axis:result_axis, ASSOCIATED_RESET S_AXI_ARESETN" *)
    input wire  S_AXI_ACLK,
    input wire  S_AXI_ARESETN,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWADDR" *)
    input wire [P_AXI_LITE_ADDR_WIDTH-1:0] S_AXI_AWADDR,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWPROT" *)
    input wire [2:0] S_AXI_AWPROT,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWVALID" *)
    input wire S_AXI_AWVALID,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWREADY" *)
    output wire S_AXI_AWREADY,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WDATA" *)
    input wire [P_AXI_LITE_DATA_WIDTH-1:0] S_AXI_WDATA,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WSTRB" *)
    input wire [(P_AXI_LITE_DATA_WIDTH/8)-1:0] S_AXI_WSTRB,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WVALID" *)
    input wire S_AXI_WVALID,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WREADY" *)
    output wire S_AXI_WREADY,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BRESP" *)
    output wire [1:0] S_AXI_BRESP,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BVALID" *)
    output wire S_AXI_BVALID,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BREADY" *)
    input wire S_AXI_BREADY,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARADDR" *)
    input wire [P_AXI_LITE_ADDR_WIDTH-1:0] S_AXI_ARADDR,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARPROT" *)
    input wire [2:0] S_AXI_ARPROT,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARVALID" *)
    input wire S_AXI_ARVALID,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARREADY" *)
    output wire S_AXI_ARREADY,

    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RDATA" *)
    output wire [P_AXI_LITE_DATA_WIDTH-1:0] S_AXI_RDATA,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RRESP" *)
    output wire [1:0] S_AXI_RRESP,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RVALID" *)
    output wire S_AXI_RVALID,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RREADY" *)
    input wire S_AXI_RREADY,

    //----------------------------------
    // Feature AXIS Slave
    //----------------------------------
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 feature_axis TREADY" *)
    output wire         feature_axis_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 feature_axis TDATA" *)
    input  wire [P_ARRAY_SIZE*P_DATA_WIDTH-1:0] feature_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 feature_axis TKEEP" *)
    input  wire [(P_ARRAY_SIZE*P_DATA_WIDTH/8)-1:0]  feature_axis_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 feature_axis TLAST" *)
    input  wire         feature_axis_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 feature_axis TVALID" *)
    input  wire         feature_axis_tvalid,

    //----------------------------------
    // Weight AXIS Slave
    //----------------------------------
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 weight_axis TREADY" *)
    output wire         weight_axis_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 weight_axis TDATA" *)
    input  wire [P_ARRAY_SIZE*P_DATA_WIDTH-1:0] weight_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 weight_axis TKEEP" *)
    input  wire [(P_ARRAY_SIZE*P_DATA_WIDTH/8)-1:0]  weight_axis_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 weight_axis TLAST" *)
    input  wire         weight_axis_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 weight_axis TVALID" *)
    input  wire         weight_axis_tvalid,

    //----------------------------------
    // Result AXIS Master
    //----------------------------------
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 result_axis TVALID" *)
    output wire         result_axis_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 result_axis TDATA" *)
    output wire [P_ARRAY_SIZE*P_DATA_WIDTH-1:0] result_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 result_axis TKEEP" *)
    output wire [(P_ARRAY_SIZE*P_DATA_WIDTH/8)-1:0]  result_axis_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 result_axis TLAST" *)
    output wire         result_axis_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 result_axis TREADY" *)
    input  wire         result_axis_tready
);
GEMM_top accelerator(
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
    .S_AXI_RREADY(S_AXI_RREADY),
    .feature_axis_tready(feature_axis_tready),
    .feature_axis_tdata(feature_axis_tdata),
    .feature_axis_tstrb(feature_axis_tkeep),
    .feature_axis_tlast(feature_axis_tlast),
    .feature_axis_tvalid(feature_axis_tvalid),
    .weight_axis_tready(weight_axis_tready),
    .weight_axis_tdata(weight_axis_tdata),
    .weight_axis_tstrb(weight_axis_tkeep),
    .weight_axis_tlast(weight_axis_tlast),
    .weight_axis_tvalid(weight_axis_tvalid),
    .result_axis_tvalid(result_axis_tvalid),
    .result_axis_tdata(result_axis_tdata),
    .result_axis_tstrb(result_axis_tkeep),
    .result_axis_tlast(result_axis_tlast),
    .result_axis_tready(result_axis_tready)
);
endmodule
