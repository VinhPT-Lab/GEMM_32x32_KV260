initial begin repeat(40000) @(posedge clk); $fatal(1,"timeout"); end
integer first_in,last_in;
initial first_in=-1;
`define IN dut.u_gemm_accelerator.u_input_buffer
`define OUT dut.u_gemm_accelerator.u_output_buffer
`define FEED dut.u_gemm_accelerator.u_buffer_feeder
reg [9:0] hits=0;
always @(posedge clk) begin
 if (!rst_n && cycle===0 && $time>20 && result_axis_tvalid!==0) $fatal(1,"reset");
 if(rst_n) begin
  if ((feature_axis_tvalid && feature_axis_tready)||(weight_axis_tvalid && weight_axis_tready)) begin
   if(first_in<0) first_in=cycle;
   last_in=cycle;
  end
  if (current_job>=0) $display("TRACE %0d %b %h",cycle,{feature_axis_tvalid,feature_axis_tready,feature_axis_tlast,weight_axis_tvalid,weight_axis_tready,weight_axis_tlast,result_axis_tvalid,result_axis_tready,result_axis_tlast},result_axis_tvalid?result_axis_tdata:256'b0);
  if (`IN.w_accept_feature_word) begin if (`IN.r_feature_write_addr==0) hits[0]=1; if (`IN.r_feature_write_addr==511) hits[1]=1; end
  if (`IN.w_accept_weight_word) begin if (`IN.r_weight_write_addr==0) hits[2]=1; if (`IN.r_weight_write_addr==511) hits[3]=1; end
  if (`OUT.i_partial_valid) begin if (`OUT.r_accum_write_addr==0) hits[4]=1; if (`OUT.r_accum_write_addr==511) hits[5]=1; end
  if (`FEED.w_accept_input_feature) begin if (`FEED.feature_buffer_in_addr==0) hits[6]=1; if (`FEED.feature_buffer_in_addr==127) hits[7]=1; end
  if (`FEED.w_accept_input_weight) begin if (`FEED.weight_buffer_in_addr==0) hits[8]=1; if (`FEED.weight_buffer_in_addr==127) hits[9]=1; end
  if (K<=512 && (`FEED.input_feature_addr>=128 || `FEED.input_weight_addr>=128 || `FEED.feature_buffer_in_addr>=128 || `FEED.weight_buffer_in_addr>=128)) $fatal(1,"feeder address");
  if(result_axis_tvalid && result_axis_tready && result_axis_tlast) begin
   $display("WINDOW %0d %0d %0d HITS %b",first_in,last_in,cycle,hits);
   first_in=-1; hits=0;
  end
 end
end
