`timescale 1ns/1ps
module tile(
 input wire clk,rst_n,start,clear,input wire [31:0] chunks,input wire [15:0] cfg_tile,
 output reg busy,done,error,
 input wire [255:0] f,w,input wire fv,wv,fl,wl,ffull,wfull,
 output wire fr,wr,output wire [255:0] result,output wire rv,rl,input wire rr);
 // Sized for Qwen3-100M / SmolLM2-135M: largest K is FFN=1536, 24 chunks of 64.
 // 26-bit accumulator lanes hold 31 chunks at worst case: 31*64*128*128 < 2^25.
 localparam ACC=26, MAX_CHUNKS=31;
 // Cycle (from block start) at which row 0 of the result is written: 31 feature read,
 // 1 RAM, 31 row skew, 2 PE, 31 column skew.
 localparam [7:0] LAT=96;
 function automatic valid_dim(input [7:0] d);
  valid_dim=(d==32 || d==64 || d==96 || d==128);
 endfunction
 // ASIC build: N<=64 halves the weight and accumulator RAMs (about 1% more cycles).
 wire legal=valid_dim(cfg_tile[7:0]) && (cfg_tile[15:8]==32 || cfg_tile[15:8]==64) &&
            chunks!=0 && chunks<=MAX_CHUNKS;
 reg [7:0] m,n;
 wire [8:0] fbeats={m,1'b0}, wbeats={n,1'b0};
 // 128 beats per 32x32 sub-tile. Subtract in units of sub-tiles.
 wire [4:0] tiles=m[7:5]*n[7:5];
 wire [10:0] final_beat={tiles[3:0]-4'd1,7'h7f};
 localparam [1:0] EMPTY=0,LOADING=1,READY=2,COMPUTING=3;
 reg [1:0] bank[0:1];
 reg [4:0] total,loaded,completed;
 reg [8:0] fc,wc;
 wire lb=loaded[0], cb=completed[0];
 wire load=busy && loaded<total && (bank[lb]==EMPTY || bank[lb]==LOADING);
 assign fr=load && fc<fbeats;
 assign wr=load && wc<wbeats;
 wire fa=fr && fv, wa=wr && wv;
 wire bad=(fa && (!ffull || fl!=(fc==fbeats-1))) || (wa && (!wfull || wl!=(wc==wbeats-1)));
 wire [8:0] fn=fc+fa, wn=wc+wa;
 reg [7:0] step;
 reg [2:0] block_id;
 wire compute=busy && bank[cb]==COMPUTING;
 wire end_block=compute && step==m+LAT-8'd1;
 wire last_group=block_id[1:0]==(n[6:5]-2'd1);
 wire end_chunk=end_block && last_group && block_id[2];
 // Compact addresses inside each fixed 256-word input bank.
 wire [7:0] fbase=block_id[2] ? m : 0;
 wire [7:0] wbase=block_id[2] ? n : 0;
 wire [3:0] row_groups=block_id[1:0]*m[7:5];
 wire [8:0] abase={row_groups,5'b0};
 wire launch=busy && completed<total && bank[cb]==READY;
 wire [255:0] features,weights;
 memory feature_ram(clk,fa,{lb,fc[7:0]},f,compute && step>=31 && step<m+8'd31,
                    {cb,fbase+step-8'd31},features);
 wire [7:0] wr_index=wbase+{1'b0,block_id[1:0],step[4:0]};
 memory #(256,8,1) weight_ram(clk,wa,{lb,wc[6:0]},w,compute && step<32,
                   {cb,wr_index[6:0]},weights);
 wire [31:0] row_load=(compute && step>=1 && step<=32) ? (32'b1 << (step-1'b1)) : 0;
 wire [671:0] sums;
 ProcessingElementArray mesh(clk,row_load,features,weights,sums);
 // Read old word one edge before aligned output is committed.
 wire commit=compute && step>=LAT;
 wire fetch=compute && step>=LAT-8'd1 && !end_block && (completed!=0 || block_id[2]);
 wire [6:0] commit_row=step-LAT;
 wire [8:0] write_addr=abase+{2'b0,commit_row};
 wire [8:0] fetch_addr=abase+{2'b0,commit_row+7'd1};
 wire [32*ACC-1:0] old_word,next_word;
 wire [1023:0] result_word;
 for(genvar i=0;i<32;i=i+1) begin: lanes
  wire signed [ACC-1:0] delta=$signed(sums[i*21+:21]);
  wire signed [ACC-1:0] old=$signed(old_word[i*ACC+:ACC]);
  assign next_word[i*ACC+:ACC]=delta+((completed==0 && !block_id[2]) ? 0 : old);
  assign result_word[i*32+:32]={{(32-ACC){old[ACC-1]}},old};
 end
 reg send;
 wire rd;
 wire [8:0] addr;
 wire [8:0] acc_ra=rd ? addr : fetch_addr;
 memory #(32*ACC,8) accumulator(clk,commit,write_addr[7:0],next_word,fetch || rd,
                            acc_ra[7:0],old_word);
 reader serializer(clk,rst_n,send,final_beat,rd,addr,result_word,rv,rr,result,rl);
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin
   busy<=0; done<=0; error<=0; send<=0;
   m<=128; n<=128; total<=0; loaded<=0; completed<=0; fc<=0; wc<=0;
   bank[0]<=EMPTY; bank[1]<=EMPTY; step<=0; block_id<=0;
  end else begin
   send<=0;
   if(!busy) begin
    if(clear) begin done<=0; error<=0; end
    if(start) begin
     done<=0; error<=!legal;
     m<=cfg_tile[7:0]; n<=cfg_tile[15:8];
     busy<=legal;
     total<=chunks[4:0]; loaded<=0; completed<=0; fc<=0; wc<=0;
     bank[0]<=EMPTY; bank[1]<=EMPTY; step<=0; block_id<=0;
    end
   end else if(bad) begin
    error<=1; busy<=0; bank[0]<=EMPTY; bank[1]<=EMPTY;
   end else begin
    if(start) error<=1;
    if(fa || wa) begin
     if(fn==fbeats && wn==wbeats) begin
      bank[lb]<=READY; loaded<=loaded+1'b1; fc<=0; wc<=0;
     end else begin bank[lb]<=LOADING; fc<=fn; wc<=wn; end
    end
    if(launch) bank[cb]<=COMPUTING;
    if(compute) begin
     step<=step+1'b1;
     if(end_block) begin
      step<=0;
      block_id<=last_group ? {~block_id[2],2'b00} : block_id+1'b1;
     end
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

