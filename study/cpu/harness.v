// SPDX-License-Identifier: GPL-3.0-or-later
// cpu.v behind shift registers, for its speed alone
module harness(input clk, din, output reg dout);
 parameter SB = 12;
 reg [349:0] sr, ir; reg r1, r2; always @(posedge clk) begin sr<={sr[348:0],din}; ir<=sr; r1<=ir[349]; r2<=r1; end
 wire [17:0] ca; wire [255:0] cd; wire [31:0] cm, tp, id; wire [63:0] td; wire [4:0] tr; wire [28:2] ia; wire [3:0] ib; wire a,b,c,d,e,f,g,h;
 cpu #(.SB(SB)) u(.clk(clk),.rst(r2),.cnt(ir[340]),.ip(ir[339:335]),.c_v(a),.c_we(b),.c_a(ca),.c_d(cd),.c_m(cm),.c_r(ir[0]),.m_v(ir[1]),.m_d(ir[257:2]),.m_r(c),.iv_v(ir[258]),.iv_a(ir[276:259]),.iv_rdy(d),
  .io_v(g),.io_we(h),.io_a(ia),.io_d(id),.io_be(ib),.io_r(ir[277]),.io_rv(ir[278]),.io_q(ir[310:279]),.t_v(e),.t_we(f),.t_pc(tp),.t_rd(tr),.t_d(td));
 reg [479:0] o; reg [59:0] o2; reg [7:0] o3; integer i;
 always @(posedge clk) begin o<={a,b,c,d,e,f,g,h,ca,cd,cm,tp,tr,td,ia,id,ib}; for(i=0;i<60;i=i+1) o2[i]<=^((o>>(8*i))&8'hff); for(i=0;i<8;i=i+1) o3[i]<=^((o2>>(8*i))&8'hff); dout<=^o3; end
endmodule
