`timescale 1ps/1ps
// Minimal glbl for Icarus. Vivado runs use its own glbl.v.
module glbl;
 reg GSR=1, GTS=0;
 wire PLL_LOCKG=1;
 initial #100 GSR=0;
endmodule
