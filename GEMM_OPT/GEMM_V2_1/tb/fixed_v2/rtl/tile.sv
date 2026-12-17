`timescale 1ns/1ps
module tile(
 input wire clk,rst_n,start,clear,input wire [31:0] chunks,
 output reg busy,done,error,
 input wire [255:0] f,w,input wire fv,wv,fl,wl,ffull,wfull,
 output wire fr,wr,output wire [255:0] result,output wire rv,rl,input wire rr);
 localparam integer TILE_M=128,TILE_K=64,TILE_N=128;
 localparam [1:0] EMPTY=0,LOADING=1,READY=2,COMPUTING=3;
 reg [1:0] bank[0:1];
 reg [7:0] total,loaded,completed;
 reg [8:0] fc,wc;
 wire lb=loaded[0], cb=completed[0];
 wire load=busy && loaded<total && (bank[lb]==EMPTY || bank[lb]==LOADING);
 assign fr=load && fc<256;
 assign wr=load && wc<256;
 wire fa=fr && fv, wa=wr && wv;
 wire bad=(fa && (!ffull || fl!=(fc==255))) || (wa && (!wfull || wl!=(wc==255)));
 wire [8:0] fn=fc+fa, wn=wc+wa;
 reg [7:0] step;
 reg [2:0] block_id;
 wire compute=busy && bank[cb]==COMPUTING;
 wire end_block=compute && step==255;
 wire end_chunk=end_block && block_id==7;
 wire launch=busy && completed<total && bank[cb]==READY;
 wire [255:0] features,weights;
 memory feature_ram(clk,fa,{lb,fc[7:0]},f,compute && step>=32 && step<160,
                    {cb,block_id[2],step[6:0]-7'd32},features);
 memory weight_ram(clk,wa,{lb,wc[7:0]},w,compute && step<32,
                   {cb,block_id,step[4:0]},weights);
 wire [31:0] row_load=(compute && step>=1 && step<=32) ? (32'b1 << (step-1'b1)) : 0;
 wire [671:0] sums;
 ProcessingElementArray mesh(clk,rst_n,row_load,features,weights,sums);
 // Read old word one edge before aligned output is committed.
 wire commit=compute && step>=128;
 wire fetch=compute && step>=127 && step<255 && (completed!=0 || block_id[2]);
 wire [8:0] write_addr={block_id[1:0],step[6:0]};
 wire [8:0] fetch_addr={block_id[1:0],step[6:0]+7'd1};
 wire [1023:0] old_word,next_word;
 for(genvar i=0;i<32;i=i+1) begin: lanes
  wire signed [31:0] delta=$signed(sums[i*21+:21]);
  assign next_word[i*32+:32]=delta+((completed==0 && !block_id[2]) ? 32'd0 : old_word[i*32+:32]);
 end
 reg send;
 wire rd;
 wire [8:0] addr;
 memory #(1024) accumulator(clk,commit,write_addr,next_word,fetch || rd,
                            rd ? addr : fetch_addr,old_word);
 reader serializer(clk,rst_n,send,rd,addr,old_word,rv,rr,result,rl);
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin
   busy<=0; done<=0; error<=0; send<=0;
   total<=0; loaded<=0; completed<=0; fc<=0; wc<=0;
   bank[0]<=EMPTY; bank[1]<=EMPTY; step<=0; block_id<=0;
  end else begin
   send<=0;
   if(!busy) begin
    if(clear) begin done<=0; error<=0; end
    if(start) begin
     done<=0; error<=chunks==0 || chunks>128;
     busy<=chunks!=0 && chunks<=128;
     total<=chunks[7:0]; loaded<=0; completed<=0; fc<=0; wc<=0;
     bank[0]<=EMPTY; bank[1]<=EMPTY; step<=0; block_id<=0;
    end
   end else if(bad) begin
    error<=1; busy<=0; bank[0]<=EMPTY; bank[1]<=EMPTY;
   end else begin
    if(start) error<=1;
    if(fa || wa) begin
     if(fn==256 && wn==256) begin
      bank[lb]<=READY; loaded<=loaded+1'b1; fc<=0; wc<=0;
     end else begin bank[lb]<=LOADING; fc<=fn; wc<=wn; end
    end
    if(launch) bank[cb]<=COMPUTING;
    if(compute) begin
     step<=step+1'b1;
     if(end_block) block_id<=block_id+1'b1;
     if(end_chunk) begin
      bank[cb]<=EMPTY; completed<=completed+1'b1;
      if(completed+1'b1==total) send<=1;
     end
    end
    if(rv && rr && rl) begin busy<=0; done<=1; end
   end
  end
 end
endmodule

