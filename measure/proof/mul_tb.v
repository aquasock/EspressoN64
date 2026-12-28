// SPDX-License-Identifier: GPL-3.0-or-later
module t; reg clk=0; always #5 clk=~clk; reg s; reg [63:0] a,b; wire [127:0] r; cpu_mul u(clk,s,a,b,r); integer i,bad=0; reg [127:0] e[0:2];
function [63:0] rnd(input integer k); case(k&7) 0:rnd=64'h8000000000000000; 1:rnd=64'hffffffffffffffff; 2:rnd=64'h7fffffffffffffff; 3:rnd={32'd0,$random}; default: rnd={$random,$random}; endcase endfunction
initial begin for(i=0;i<200000;i=i+1) begin @(negedge clk); if(i>3 && r!==e[1]) bad=bad+1; e[1]=e[0]; s=$random; a=rnd($random); b=rnd($random); if(s) e[0]=$signed(a)*$signed(b); else e[0]=a*b; end $display("bad %0d of %0d",bad,i); $finish; end endmodule
