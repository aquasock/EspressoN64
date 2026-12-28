// SPDX-License-Identifier: GPL-3.0-or-later
(* techmap_celltype="$mul" *) module _80_mul(A,B,Y);
parameter A_SIGNED=0,B_SIGNED=0,A_WIDTH=1,B_WIDTH=1,Y_WIDTH=1; input [A_WIDTH-1:0] A; input [B_WIDTH-1:0] B; output [Y_WIDTH-1:0] Y;
localparam AS=A_WIDTH+!A_SIGNED, BS=B_WIDTH+!B_SIGNED; // as signed numbers
wire _TECHMAP_FAIL_ = !((AS<=27&&BS<=36)||(BS<=27&&AS<=36)) || A_WIDTH<=2 || B_WIDTH<=2;
localparam X=(AS<=27&&BS<=36);
wire [35:0] ea={{36{A_SIGNED?A[A_WIDTH-1]:1'b0}},A}, eb={{36{B_SIGNED?B[B_WIDTH-1]:1'b0}},B}; wire [62:0] p;
MULT27X36 #(.P_SEL(1'b0)) m(.DOUT(p),.A(X?ea[26:0]:eb[26:0]),.B(X?eb:ea),.D(26'b0),.CLK(2'b0),.CE(2'b11),.RESET(2'b0),.PSEL(1'b0),.PADDSUB(1'b0));
assign Y={{Y_WIDTH{p[62]}},p}; endmodule
