// SPDX-License-Identifier: GPL-3.0-or-later
// cpu.v behind shift registers, for its speed alone
module harness(input clk, din, output reg dout);
 parameter SB = 12;
 reg [399:0] sr, ir; reg r1, r2; always @(posedge clk) begin sr<={sr[398:0],din}; ir<=sr; r1<=ir[399]; r2<=r1; end
 wire [17:0] ca; wire [255:0] cd; wire [31:0] cm, tp; wire [63:0] td; wire [4:0] tr; wire a,b,c,d,e,f;
 cpu #(.SB(SB)) u(.clk(clk),.rst(r2),.c_v(a),.c_we(b),.c_a(ca),.c_d(cd),.c_m(cm),.c_r(ir[0]),.m_v(ir[1]),.m_d(ir[257:2]),.m_r(c),.iv_v(ir[258]),.iv_a(ir[276:259]),.iv_rdy(d),.map_on(ir[277]),.iv(ir[297:278]),.ip(ir[317:298]),.dv(ir[337:318]),.dp(ir[357:338]),.t_v(e),.t_we(f),.t_pc(tp),.t_rd(tr),.t_d(td));
 reg [415:0] o; reg [51:0] o2; reg [6:0] o3; integer i;
 always @(posedge clk) begin o<={a,b,c,d,e,f,ca,cd,cm,tp,tr,td}; for(i=0;i<52;i=i+1) o2[i]<=^((o>>(8*i))&8'hff); for(i=0;i<7;i=i+1) o3[i]<=^((o2>>(8*i))&8'hff); dout<=^o3; end
endmodule
