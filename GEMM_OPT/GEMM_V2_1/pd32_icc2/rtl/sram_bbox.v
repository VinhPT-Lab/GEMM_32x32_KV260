// Hộp đen các macro SRAMLP* cho DC khi KHÔNG có .db SRAM (chỉ chân, chân theo saed32sram.lef).
// dc_syn.tcl đọc file này khi DB_SRAM trống, rồi xoá module đang dùng khỏi netlist: ICC2 lấy macro thật từ NDM.
// SRAM_SET=big
module SRAMLP1RW256x128(input CE,CSB,WEB,OEB,input [7:0] A,input [127:0] I,output [127:0] O,input LS,DS,SD);
endmodule
module SRAMLP1RW64x128(input CE,CSB,WEB,OEB,input [5:0] A,input [127:0] I,output [127:0] O,input LS,DS,SD);
endmodule
module SRAMLP2RW128x32(input CE1,CSB1,WEB1,OEB1,input [6:0] A1,input [31:0] I1,output [31:0] O1,
                       input CE2,CSB2,WEB2,OEB2,input [6:0] A2,input [31:0] I2,output [31:0] O2,
                       input LS1,LS2,DS1,DS2,SD);
endmodule
// SRAM_SET=small
module SRAMLP2RW128x16(input CE1,CSB1,WEB1,OEB1,input [6:0] A1,input [15:0] I1,output [15:0] O1,
                       input CE2,CSB2,WEB2,OEB2,input [6:0] A2,input [15:0] I2,output [15:0] O2,
                       input LS1,LS2,DS1,DS2,SD);
endmodule
module SRAMLP1RW64x32(input CE,CSB,WEB,OEB,input [5:0] A,input [31:0] I,output [31:0] O,input LS,DS,SD);
endmodule
