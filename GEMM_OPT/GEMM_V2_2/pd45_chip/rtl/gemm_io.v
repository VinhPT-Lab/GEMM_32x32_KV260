`timescale 1ns/1ps
// Narrow chip interface in front of the unchanged GEMM_top.
// in_sel 0 = feature beat, 1 = weight beat: 8 words, low word first, in_last on the 8th word of
//            the last beat of a chunk. Send one chunk's features, then its weights.
// in_sel 2 = command: [31] 1=read, [28:24] register address, [15:0] write data.
// Output: 16-bit halfwords, low first. out_sel 0 = result (16 per beat), 1 = register (2 per read).
module gemm_io(
 input  wire        clk,rst_n_async,
 input  wire [31:0] in_data, input wire in_valid, input wire [1:0] in_sel, input wire in_last,
 output wire        in_ready,
 output reg  [15:0] out_data, output reg out_valid,out_sel,out_last, input wire out_ready,
 output wire        irq);
 reg [1:0] rst_sync;
 always @(posedge clk or negedge rst_n_async)
  if(!rst_n_async) rst_sync<=2'b00; else rst_sync<={rst_sync[0],1'b1};
 wire rst_n=rst_sync[1];

 // ---- input: one shared 256-bit beat register
 reg [255:0] beat; reg [2:0] cnt; reg full,to_weight,last;
 wire fready,wready;
 wire drain=full && (to_weight ? wready : fready);
 reg aw_v,w_v,ar_v,rd_busy; reg [4:0] addr; reg [15:0] wdata;
 wire awr,wr,arr,rvalid,bvalid,reg_done; wire [31:0] rdata;
 wire cmd_idle=!aw_v && !w_v && !ar_v && !rd_busy && !bvalid;
 wire is_cmd=in_sel[1];
 // A command waits until every earlier data beat has entered the accelerator.
 assign in_ready=rst_n && (is_cmd ? (cmd_idle && !full) : (!full && cmd_idle));
 wire take=in_valid && in_ready;
 integer k;
 always @(posedge clk)
  if(take && !is_cmd) begin
   for(k=0;k<8;k=k+1) if(cnt==k) beat[k*32 +: 32]<=in_data;
   to_weight<=in_sel[0];
   if(cnt==7) last<=in_last;
  end
 always @(posedge clk or negedge rst_n)
  if(!rst_n) begin cnt<=0; full<=0; aw_v<=0; w_v<=0; ar_v<=0; rd_busy<=0; end
  else begin
   if(drain) full<=0;
   if(take && !is_cmd) begin cnt<=cnt+1'b1; if(cnt==7) full<=1; end
   if(aw_v && awr) aw_v<=0;
   if(w_v && wr) w_v<=0;
   if(ar_v && arr) ar_v<=0;
   if(take && is_cmd) begin
    aw_v<=!in_data[31]; w_v<=!in_data[31]; ar_v<=in_data[31]; rd_busy<=in_data[31];
   end else if(reg_done) rd_busy<=0;
  end
 always @(posedge clk) if(take && is_cmd) begin addr<=in_data[28:24]; wdata<=in_data[15:0]; end

 // ---- output: the result beat stays stable until accepted, so it is muxed, not copied
 wire rv,rl; wire [255:0] result; reg [3:0] hw; reg half;
 wire step=!out_valid || out_ready;
 wire pick_reg=rvalid && hw==0;
 assign reg_done=step && pick_reg && half;
 wire res_done=step && !pick_reg && rv && hw==4'd15;
 always @(posedge clk or negedge rst_n)
  if(!rst_n) begin out_valid<=0; hw<=0; half<=0; end
  else if(step) begin
   out_valid<=pick_reg || rv;
   if(pick_reg) half<=~half; else if(rv) hw<=hw+1'b1;
  end
 always @(posedge clk) if(step) begin
  out_sel<=pick_reg;
  out_data<=pick_reg ? (half ? rdata[31:16] : rdata[15:0]) : result[hw*16 +: 16];
  out_last<=pick_reg ? half : (rl && hw==4'd15);
 end
 reg irq_q; assign irq=irq_q;
 always @(posedge clk or negedge rst_n)
  if(!rst_n) irq_q<=0; else if(res_done && rl) irq_q<=1; else if(take && is_cmd) irq_q<=0;

 GEMM_top gemm(
  .S_AXI_ACLK(clk),.S_AXI_ARESETN(rst_n),
  .S_AXI_AWADDR(addr),.S_AXI_AWPROT(3'b0),.S_AXI_AWVALID(aw_v),.S_AXI_AWREADY(awr),
  .S_AXI_WDATA({16'b0,wdata}),.S_AXI_WSTRB(4'hf),.S_AXI_WVALID(w_v),.S_AXI_WREADY(wr),
  .S_AXI_BRESP(),.S_AXI_BVALID(bvalid),.S_AXI_BREADY(1'b1),
  .S_AXI_ARADDR(addr),.S_AXI_ARPROT(3'b0),.S_AXI_ARVALID(ar_v),.S_AXI_ARREADY(arr),
  .S_AXI_RDATA(rdata),.S_AXI_RRESP(),.S_AXI_RVALID(rvalid),.S_AXI_RREADY(reg_done),
  .feature_axis_tready(fready),.feature_axis_tdata(beat),.feature_axis_tstrb(32'hffffffff),
  .feature_axis_tlast(last),.feature_axis_tvalid(full && !to_weight),
  .weight_axis_tready(wready),.weight_axis_tdata(beat),.weight_axis_tstrb(32'hffffffff),
  .weight_axis_tlast(last),.weight_axis_tvalid(full && to_weight),
  .result_axis_tvalid(rv),.result_axis_tdata(result),.result_axis_tstrb(),
  .result_axis_tlast(rl),.result_axis_tready(res_done));
endmodule
