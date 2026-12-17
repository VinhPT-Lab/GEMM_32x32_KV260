`timescale 1ns/1ps
module regression;
reg clk=0,rst=0;
always #5 clk=~clk;
reg [4:0] a;
reg [31:0] data;
reg av=0,dv=0,ar=0;
wire awr,dwr,bv,arr,rv_lite;
wire [31:0] status;
reg [255:0] f,w;
reg fv=0,wv=0,fl=0,wl=0,rr=0;
wire fr,wr,rv,rl;
wire [255:0] result;
wire [31:0] st;
reg [31:0] fs='1;
reg [3:0] mask=4'hf;
reg br=1,read_ready=1;
wire [1:0] bresp,rresp;
integer tick=0,start_tick,config_tick,first_tick,last_tick,start_count=0;
always @(posedge clk) begin
 tick=tick+1;
 if(rst && dut.start) begin start_tick=tick;start_count=start_count+1;end
 if(rst && bv && bresp!==0) $fatal(1,"BRESP");
 if(rst && rv_lite && rresp!==0) $fatal(1,"RRESP");
end
GEMM_top dut(clk,rst,a,3'b0,av,awr,data,mask,dv,dwr,bresp,bv,br,
 a,3'b0,ar,arr,status,rresp,rv_lite,read_ready,
 fr,f,fs,fl,fv,wr,w,32'hffffffff,wl,wv,rv,result,st,rl,rr);
task automatic write_reg(input [4:0] addr,input [31:0] value);
 begin
  @(negedge clk); a=addr;data=value;av=1; do @(posedge clk); while(!awr);
  @(negedge clk);av=0;dv=1; do @(posedge clk); while(!dwr);
  @(negedge clk);dv=0;
  wait(bv);@(negedge clk);
 end
endtask
`ifdef BOARD
task automatic check_config(input [31:0] expected);
 begin
  @(negedge clk);a=12;ar=1; do @(posedge clk); while(!arr);
  @(negedge clk);ar=0;
  if(!rv_lite || status!==expected) $fatal(1,"config %h want %h",status,expected);
 end
endtask
always @(posedge clk) if(rst && dut.busy) begin
 if(dut.core.feature_ram.re && dut.core.feature_ram.ra[7:0]>=2*dut.core.m)
  $fatal(1,"feature bounds");
 if(dut.core.weight_ram.re && dut.core.weight_ram.ra[7:0]>=2*dut.core.n)
  $fatal(1,"weight bounds");
 if(dut.core.accumulator.re && dut.core.accumulator.ra>=dut.core.m*dut.core.n/32)
  $fatal(1,"accumulator read bounds");
 if(dut.core.accumulator.we && dut.core.accumulator.wa>=dut.core.m*dut.core.n/32)
  $fatal(1,"accumulator write bounds");
end
`endif
task automatic check_status(input [31:0] expected);
 begin
  @(negedge clk);a=8;ar=1; do @(posedge clk); while(!arr);
  @(negedge clk);ar=0;
  if(!rv_lite || status!==expected) $fatal(1,"status %h want %h",status,expected);
 end
endtask
reg [255:0] A[0:32767],B[0:32767],C[0:2047];
integer fd,logfd,tracefd,c,j,i,x,y,n,cycles,compute,overlap,stall,outcy,drain,weights,loadcy,limit;
integer m,cols,af,bw,oc,stress;
integer gapf,gapw,last_stalls;
reg takef,takew,held;
reg [256:0] prev;
task automatic job;
 begin
  if($fscanf(fd,"%d %d %d %d",m,c,cols,stress)!=4) $fatal(1,"input");
  af=2*m;bw=2*cols;oc=m*cols/8;
  for(i=0;i<c*af;i=i+1) if($fscanf(fd,"%h",A[i])!=1) $fatal;
  for(i=0;i<c*bw;i=i+1) if($fscanf(fd,"%h",B[i])!=1) $fatal;
  for(i=0;i<oc;i=i+1) if($fscanf(fd,"%h",C[i])!=1) $fatal;
  config_tick=tick;
  if(stress!=2 && stress!=3) write_reg(12,cols*256+m);
  write_reg(0,c);write_reg(4,1);
  first_tick=tick+1;
  if(dut.core.total!==c || !dut.busy) $fatal(1,"start/count");
  if(start_tick!=first_tick-1) $fatal(1,"unexpected start delay");
`ifndef BASELINE
  if(stress==1 && j==1) begin
   write_reg(12,16'h6040);write_reg(0,128);
   if(dut.core.total!==c || dut.core.m!==m || dut.core.n!==cols) $fatal(1,"snapshot");
   first_tick=tick;
  end
`endif
  x=0;y=0;n=0;cycles=0;compute=0;overlap=0;stall=0;outcy=0;drain=0;weights=0;loadcy=0;
  held=0; gapf=0;gapw=0;last_stalls=0;
  while(n<oc) begin
   if(!fv && x<c*af && (stress!=1 || ($urandom%5!=0 && (j!=1 || cycles>60)))) begin
    fv=1;f=A[x];fl=(x%af==af-1);
   end
   if(!wv && y<c*bw && (stress!=1 || ($urandom%4!=0 && (j!=2 || cycles>3000)))) begin
    wv=1;w=B[y];wl=(y%bw==bw-1);
   end
   rr=(stress!=1 || $urandom%4!=0);
`ifdef DIRECTED
   if(stress==1 && j==1 && n==oc-1 && last_stalls<6) rr=0;
`endif
   @(posedge clk);
   cycles=cycles+1;
   if(cycles>c*6000+10000) $fatal(1,"timeout");
   if(^({fr,wr,rv,rl})===1'bx) $fatal(1,"unknown");
   if(j==1) $fdisplay(tracefd,"%0d,%0d,%0d,%b,%b,%b,%b,%b",cycles,x,y,dut.core.bank[0],dut.core.bank[1],dut.core.fa,dut.core.wa,dut.core.compute);
   if(dut.core.compute) begin
    compute=compute+1;
    if(dut.core.step<32) weights=weights+1;
    if(dut.core.step>=32+m) drain=drain+1;
    if((fr && fv)||(wr && wv)) begin
     if(dut.core.lb==dut.core.cb) $fatal(1,"ownership");
     overlap=overlap+1;
    end
   end else if(!rv && dut.core.completed<c) stall=stall+1;
   if((fr && fv)||(wr && wv)) loadcy=loadcy+1;
   if(held && (!rv || prev!=={rl,result})) $fatal(1,"stall instability");
   held=rv && !rr;prev={rl,result};
   if(rv) begin
    outcy=outcy+1;
    if(!dut.busy || dut.done || fr || wr) $fatal(1,"output ownership");
    if(rl && !rr) last_stalls=last_stalls+1;
    if(dut.core.completed!=c || result!==C[n] || rl!==(n==oc-1) || st!=='1)
     $fatal(1,"job %d beat %d got %h want %h last %b",j,n,result,C[n],rl);
    if(rr)begin
     n=n+1;
    end
   end
   takef=fv && fr;takew=wv && wr;
   if(takef) x=x+1; else if(fr) gapf=gapf+1;
   if(wv && wr) y=y+1; else if(wr) gapw=gapw+1;
   @(negedge clk);
   if(takef) fv=0;
   if(takew) wv=0;
  end
  if(x!=c*af || y!=c*bw || rv || (c>1 && !overlap)) $fatal(1,"counts");
  last_tick=tick;
  if(compute!=c*2*(cols/32)*(128+m)) $fatal(1,"compute");
  if(stress!=1 && last_tick-first_tick+1!=cycles) $fatal(1,"cycle counter");
  $display("AXI K=%0d config=%0d launch_gap=%0d stream=%0d total=%0d",64*c,
           start_tick-config_tick,first_tick-start_tick-1,cycles,last_tick-config_tick);
`ifdef DIRECTED
  if(stress==1 && j==1 && last_stalls<6) $fatal(1,"missing final stall coverage");
  $display("Boundary stalls=%0d",last_stalls);
`endif
  check_status(2);
  $fdisplay(logfd,"%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",j,c,cycles,x,y,loadcy,compute,weights,drain,stall,outcy,overlap);
  $fflush(logfd);
  $display("PASS job=%0d chunks=%0d cycles=%0d overlap=%0d",j,c,cycles,overlap);
 end
endtask
`ifdef DIRECTED
`include "protocol.sv"
`endif
initial begin
 fd=$fopen("vectors.txt","r");
 logfd=$fopen("cycles.csv","w");
 tracefd=$fopen("wave.csv","w");
 $fdisplay(tracefd,"cycle,fcount,wcount,bank0,bank1,fa,wa,compute");
 $fdisplay(logfd,"job,chunks,cycles,feature,weight,load,compute,weight_read,drain,wait_cycles,output_cycles,overlap");
 if(!$value$plusargs("jobs=%d",limit)) limit=14;
 #40 rst=1;
`ifdef BOARD
 check_config(16'h8080);
 mask=13;write_reg(12,32'hffff0020);check_config(16'h8020);
 mask=2;write_reg(12,16'h6000);check_config(16'h6020);
 mask=15;write_reg(12,16'h8080);
`endif
`ifdef DIRECTED
 extra_checks();
 write_reg(0,1);
 write_reg(12,16'h8000);write_reg(4,1);check_status(4);
 write_reg(12,16'h2180);write_reg(4,1);check_status(4);
 write_reg(12,16'h8020);write_reg(4,1);fv=1;
 repeat(64) @(negedge clk);fv=0;check_status(4);
 write_reg(12,16'h2080);write_reg(4,1);wv=1;
 repeat(64) @(negedge clk);wv=0;check_status(4);
 write_reg(12,16'h8080);
`endif
 write_reg(0,0);write_reg(4,1);check_status(4);
 write_reg(0,129);write_reg(4,1);check_status(4);
 write_reg(4,2);check_status(0);
 write_reg(0,1);write_reg(4,1);fv=1;fl=1;
 @(negedge clk);fv=0;fl=0;check_status(4);
 write_reg(4,1);fv=1;fs=0;
 @(negedge clk);fv=0;fs='1;check_status(4);
 write_reg(4,1);fv=1; repeat(256) @(negedge clk);fv=0;check_status(4);
 write_reg(4,1);fv=1;wv=1;repeat(255) @(negedge clk);
 fl=1;wl=1;@(negedge clk);fl=0;wl=0;
 repeat(100) begin @(negedge clk);if(fr || wr) $fatal(1,"extra accepted");end
 fv=0;wv=0;rst=0;repeat(3) @(negedge clk);rst=1;check_status(0);
 for(j=0;j<limit;j=j+1) job();
 $display("REGRESSION PASS");$finish;
end
initial #40000000 $fatal(1,"watchdog");
endmodule



