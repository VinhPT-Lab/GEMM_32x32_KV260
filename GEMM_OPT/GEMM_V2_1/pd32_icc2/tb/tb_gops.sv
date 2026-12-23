`timescale 1ns/1ps
// GOPS qua cong 32 bit cua gemm_io: nguon luon san du lieu, dau ra luon nhan. So moi INT32 voi tich that.
module tb_gops;
 reg clk=0,rst_n=0; always #5 clk=~clk;
 reg [31:0] d=0; reg v=0,l=0; reg [1:0] s=0;
 wire rdy,ov,os,ol,irq; wire [15:0] od;
 gemm_io dut(clk,rst_n,d,v,s,l,rdy,od,ov,os,ol,1'b1,irq);
 byte X[0:127][0:4863],W[0:63][0:4863]; int gold[0:127][0:63];
 int M,K,N,errors=0,cnt=0,t_first=0,t_in=0,cyc=0,t0; reg [15:0] lo; reg fin=0; reg [255:0] bt;
 always @(posedge clk) cyc<=cyc+1;
 task automatic push(input [1:0] sel,input [31:0] data,input last);
  begin d=data;s=sel;l=last;v=1; @(posedge clk); while(!rdy) @(posedge clk); @(negedge clk); v=0; end
 endtask
 always @(posedge clk) if(ov && !os) begin
  if(cnt==0) t_first=cyc;
  if(cnt%2==0) lo=od;
  else begin
   automatic int e=cnt/2; automatic int g=e/(M*32); automatic int r=(e/32)%M; automatic int n=g*32+e%32;
   if($signed({od,lo})!==gold[r][n]) errors++;
   if(ol!==(e==M*N-1)) errors++;
  end
  cnt=cnt+1; if(cnt==2*M*N) fin=1;
 end
 initial begin
  if(!$value$plusargs("M=%d",M)||!$value$plusargs("K=%d",K)||!$value$plusargs("N=%d",N)) $finish;
  foreach(X[r,i]) X[r][i]=$urandom; foreach(W[n,i]) W[n][i]=$urandom;
  for(int r=0;r<M;r++) for(int n=0;n<N;n++) begin automatic int sum=0; for(int i=0;i<K;i++) sum+=X[r][i]*W[n][i]; gold[r][n]=sum; end
  repeat(5) @(negedge clk); rst_n=1; repeat(5) @(negedge clk); t0=cyc;
  push(2,{3'b0,5'd12,8'b0,16'(N*256+M)},0); push(2,{3'b0,5'd0,8'b0,16'(K/64)},0); push(2,{3'b0,5'd4,8'b0,16'd1},0);
  for(int q=0;q<K/64;q++) begin
   for(int b=0;b<2;b++) for(int r=0;r<M;r++) begin
    for(int k=0;k<32;k++) bt[k*8+:8]=X[r][q*64+b*32+k];
    for(int z=0;z<8;z++) push(0,bt[z*32+:32],z==7 && b==1 && r==M-1); end
   for(int b=0;b<2;b++) for(int g=0;g<N/32;g++) for(int i=0;i<32;i++) begin
    for(int k=0;k<32;k++) bt[k*8+:8]=W[g*32+k][q*64+b*32+i];
    for(int z=0;z<8;z++) push(1,bt[z*32+:32],z==7 && b==1 && g==N/32-1 && i==31); end
  end
  t_in=cyc-t0; wait(fin); @(negedge clk);
  $display("KQ M=%0d K=%0d N=%0d cycles=%0d nap=%0d ra=%0d errors=%0d GOPS=%0.2f",M,K,N,cyc-t0,t_in,cyc-t_first,errors,2.0*M*K*N/(cyc-t0)*0.1); $finish;
 end
 initial begin #20000000 $display("KQ HET GIO M=%0d K=%0d N=%0d cnt=%0d",M,K,N,cnt); $finish; end
endmodule
