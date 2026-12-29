// SPDX-License-Identifier: GPL-3.0-or-later
// core.v behind shift registers, for its speed alone
module harness(input clk, din, output reg dout);
 reg [146:0] sr, ir; reg r1, r2; always @(posedge clk) begin sr<={sr[145:0],din}; ir<=sr; r1<=ir[146]; r2<=r1; end
 wire a,b,c,d,e; wire [31:0] ma,sa,cp; wire [63:0] sd,cd; wire [7:0] be; wire [4:0] rd;
 core u(.clk(clk),.rst(r2),.m_req(a),.m_addr(ma),.m_i(b),.m_v(ir[0]),.m_d(ir[64:1]),.s_we(c),.s_addr(sa),.s_d(sd),.s_be(be),.map_on(ir[65]),.iv(ir[85:66]),.ip(ir[105:86]),.dv(ir[125:106]),.dp(ir[145:126]),.c_v(d),.c_we(e),.c_pc(cp),.c_rd(rd),.c_d(cd));
 reg [245:0] o; reg [30:0] o2; reg [3:0] o3; integer i;
 always @(posedge clk) begin o<={a,b,c,d,e,ma,sa,cp,sd,cd,be,rd}; for(i=0;i<31;i=i+1) o2[i]<=^((o>>(8*i))&8'hff); for(i=0;i<4;i=i+1) o3[i]<=^((o2>>(8*i))&8'hff); dout<=^o3; end
endmodule
