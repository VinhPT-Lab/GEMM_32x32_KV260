// Included in regression.sv only for the directed protocol run.
task automatic extra_checks;
 integer k;
 begin
  lite_checks();
  // Malformed weight packet, followed by an incomplete packet that waits.
  write_reg(0,1);write_reg(4,1);wv=1;wl=1;
  @(negedge clk);wv=0;wl=0;check_status(4);
  write_reg(4,1);wv=1;repeat(256) @(negedge clk);wv=0;check_status(4);
  write_reg(4,1);fv=1;repeat(10) @(negedge clk);fv=0;
  repeat(70) @(negedge clk);
  check_status(1);
  rst=0;repeat(2) @(negedge clk);rst=1;
  // W before AW, then rewrite the shadow count after starting.
  @(negedge clk);data=1;dv=1;
  @(negedge clk);dv=0;
  repeat(5) @(negedge clk);
  a=0;av=1;@(negedge clk);av=0;wait(bv);
  write_reg(4,1);write_reg(0,128);write_reg(4,2);check_status(1);
  if(dut.core.total!==1) $fatal(1,"changed count");
  write_reg(4,1);check_status(5);
  // Send an all-zero job. Hold first output, then reset during stall.
  f=0;w=0;fv=1;wv=1;rr=0;
  for(k=0;k<256;k=k+1) begin
   fl=k==255;wl=fl;@(posedge clk);
   if(!fr || !wr) $fatal(1,"ready");
   @(negedge clk);
  end
  fv=0;wv=0;fl=0;wl=0;wait(rv);
  repeat(40) begin
   @(negedge clk);
   if(rv!==1 || result!==0 || rl!==0) $fatal(1,"held first word");
  end
  rst=0;repeat(3) @(negedge clk);
  if({rv,rl,fr,wr}!==4'b0) $fatal(1,"reset");
  rst=1;check_status(0);
  $display("DIRECTED PASS");
 end
endtask
task automatic lite_checks;
 integer before_start;
 begin
  // Simultaneous AW/W, then a masked write. Read back under R backpressure.
  @(negedge clk);a=0;data=32'h11223344;av=1;dv=1;
  @(posedge clk);if(!awr || !dwr)$fatal(1,"combined handshakes");
  @(negedge clk);av=0;dv=0;
  wait(bv);@(negedge clk);mask=4'b0101;
  write_reg(0,32'haabbccdd);mask=0;write_reg(0,0);
  @(negedge clk);a=0;ar=1;read_ready=0;
  do @(posedge clk);while(!arr);
  @(negedge clk);a=8; // next AR held until the first R has been consumed
  repeat(5) begin
   @(posedge clk);
   if(arr || !rv_lite || status!==32'h11bb33dd)$fatal(1,"R hold or byte masks");
  end
  @(negedge clk);read_ready=1;
  do @(posedge clk);while(!arr);
  @(negedge clk);ar=0;
  if(!rv_lite || status!==0)$fatal(1,"queued AR");
  mask=4'hf;write_reg(0,1);
  before_start=start_count;
  mask=4'b1110;write_reg(4,1);check_status(0);
  if(start_count!=before_start)$fatal(1,"masked start");
  // Command cannot pulse again while its response is stalled.
  mask=1;br=0;write_reg(4,1);
  repeat(6) begin
   @(posedge clk);
   if(!bv || awr || dwr || !dut.busy || dut.error)$fatal(1,"B hold");
  end
  if(start_count!=before_start+1)$fatal(1,"start count");
  @(negedge clk);br=1;mask=4'hf;rst=0;
  repeat(3) @(negedge clk);rst=1;check_status(0);
  // A reset drops an unmatched AW.
  @(negedge clk);a=4;av=1;
  @(posedge clk);if(!awr)$fatal(1,"AW");
  @(negedge clk);av=0;rst=0;
  repeat(2) @(negedge clk);rst=1;
  $display("LITE PASS");
 end
endtask

