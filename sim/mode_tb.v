// SPDX-License-Identifier: GPL-3.0-or-later
// The mode's way into PCLK in wr_core.v, its bits up to a PCLK apart, OLD as it was:
// Run: iverilog -g2012 -P mode_tb.OLD=1 -o m sim/mode_tb.v && vvp -n m, and with OLD=0.
// how often the state entered was not the mode's, with nothing left to notice.
module mode_tb;
    parameter OLD = 0;
    reg pclk = 0; always #6.4 pclk = ~pclk;
    reg [2:0] req = 0, late = 0, p1 = 0, p2 = 0, p = 0, mode = 0, next = 0, state = 0;
    integer i, k, stuck = 0, seed = 1; reg go = 0;
    genvar b; generate for (b = 0; b < 3; b = b + 1) always @(req[b]) late[b] <= #($urandom % 12) req[b]; endgenerate
    always @(posedge pclk) begin
        p1 <= late; p2 <= p1;
        if (OLD) p <= p1; else if (p1 == p2) p <= p2;
        next <= p; go <= p != 0;
        if (state == 0) begin if (go) begin mode <= p; state <= next; end end
        else if (mode != p) begin state <= 0; mode <= 0; end
    end
    initial begin
        for (i = 0; i < 20000; i = i + 1) begin
            k = 1 + $urandom % 6; req = k; #(200 + $urandom % 20);
            if (state != k) stuck = stuck + 1;
            req = 0; #(200 + $urandom % 20);
        end
        $display("OLD=%0d: %0d of 20000 mode changes ended in another state", OLD, stuck); $finish;
    end
endmodule
