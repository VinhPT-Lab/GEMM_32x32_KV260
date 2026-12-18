`timescale 1ns/1ps
// Drives the chip only through its 60 pads and compares every INT32 with a direct matrix product.
module tb_chip;
 reg clk=0,rst_n=0; always #5 clk=~clk;
 reg [31:0] d=0; reg v=0,l=0; reg [1:0] s=0; reg ordy=0;
 wire rdy,ov,os,ol,irq; wire [15:0] od;
 gemm_chip dut(clk,rst_n,d,v,s,l,rdy,od,ov,os,ol,ordy,irq);
 reg signed [7:0] X[0:127][0:4095],W[0:63][0:4095];
 integer gold[0:127][0:63];
 integer sum,xs,ws,M,K,N,q,b,r,i,lane,n,g,h,errors=0,stall,worst,t0,regs; reg [31:0] word; reg [255:0] bt;
 task automatic push(input [1:0] sel,input [31:0] data,input last);
  begin
   while(stall && $urandom%4==0) @(negedge clk);
   d=data;s=sel;l=last;v=1; @(posedge clk); while(!rdy) @(posedge clk); @(negedge clk); v=0;
  end
 endtask
 task automatic beat(input [1:0] sel,input [255:0] data,input last);
  for(int z=0;z<8;z++) push(sel,data[z*32+:32],last && z==7);
 endtask
 task automatic wreg(input [4:0] a,input [15:0] x); push(2,{3'b0,a,8'b0,x},0); endtask
 task automatic get(output [15:0] x,output sel,output last);
  begin
   @(negedge clk); ordy=1; while(stall && $urandom%4==0) begin ordy=0; @(negedge clk); ordy=1; end
   @(posedge clk); while(!ov) @(posedge clk); x=od;sel=os;last=ol; @(negedge clk); ordy=0;
  end
 endtask
 task automatic status(input [31:0] want);
  reg [15:0] lo,hi; reg sl,la;
  begin push(2,32'h88000000,0); get(lo,sl,la); get(hi,sl,la);
   if({hi,lo}!==want || !sl || !la) begin $display("TB FAIL: status %h want %h",{hi,lo},want); $finish; end end
 endtask
 task automatic job(input integer mm,kk,nn,st,ww);
  reg [15:0] lo,hi; reg sl,la;
  begin
   M=mm;K=kk;N=nn;stall=st;worst=ww;
   for(r=0;r<M;r++) for(i=0;i<K;i++) X[r][i]=worst?-128:$urandom;
   for(n=0;n<N;n++) for(i=0;i<K;i++) W[n][i]=worst?-128:$urandom;
   for(r=0;r<M;r++) for(n=0;n<N;n++) begin sum=0; for(i=0;i<K;i++) begin xs=X[r][i]; ws=W[n][i]; sum=sum+xs*ws; end gold[r][n]=sum; end
   wreg(12,N*256+M); wreg(0,K/64); wreg(4,1); t0=$time;
   fork
    for(q=0;q<K/64;q++) begin
     for(b=0;b<2;b++) for(r=0;r<M;r++) begin
      for(lane=0;lane<32;lane++) bt[lane*8+:8]=X[r][q*64+b*32+lane]; beat(0,bt,b==1 && r==M-1); end
     for(b=0;b<2;b++) for(g=0;g<N/32;g++) for(i=0;i<32;i++) begin
      for(lane=0;lane<32;lane++) bt[lane*8+:8]=W[g*32+lane][q*64+b*32+i]; beat(1,bt,b==1 && g==N/32-1 && i==31); end
    end
    begin: rx
     integer gg,rr,nn2;
     for(gg=0;gg<N/32;gg++) for(rr=0;rr<M;rr++) for(nn2=0;nn2<32;nn2++) begin
      get(lo,sl,la); get(hi,sl,la);
      if($signed({hi,lo})!==gold[rr][gg*32+nn2] || sl || la!==(gg==N/32-1 && rr==M-1 && nn2==31)) begin
       errors++; if(errors<4) $display("TB FAIL: [%0d][%0d] got %0d want %0d last %b",rr,gg*32+nn2,$signed({hi,lo}),gold[rr][gg*32+nn2],la); end
     end
    end
   join
   if(!irq) begin errors++; $display("TB FAIL: irq"); end
   status(2);
   $display("JOB M=%0d K=%0d N=%0d stall=%0d worst=%0d cycles=%0d errors=%0d",M,K,N,st,ww,($time-t0)/10,errors);
  end
 endtask
 initial begin
  repeat(5) @(negedge clk); rst_n=1; repeat(5) @(negedge clk); stall=0;
  wreg(12,16'h8080); wreg(0,1); wreg(4,1); status(4);   // N=128 is refused in the ASIC build
  wreg(4,2); status(0);
  job(32,64,32,0,0); job(64,128,64,1,0); job(96,192,32,1,0); job(128,192,64,0,0); job(32,1984,32,0,1);
  job(32,4096,32,0,1); // V2.1: 64 chunk, cộng dồn 32 bit (V2.2 26 bit chỉ tới 31 chunk)
  if(errors==0) $display("TB PASS"); $finish;
 end
 initial begin #100000000 $display("TB FAIL: timeout"); $finish; end
endmodule
