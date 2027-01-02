// SPDX-License-Identifier: GPL-3.0-or-later
// The game straight from the SD card, in the place of the serial port. The card is the FPGA's as long as the BL616 leaves its
// switch alone (EspressoTang's BRD-001). Serial: "N64D", the first sector and how many, 32 bits each, low byte first, and a byte that
// makes the sum of the nine 0. "N64 card on" says it was understood, "N64 card ok" that the next run of sectors may be told,
// "N64 card bad" that something was wrong: then the game can still come over the serial port. The sectors' bytes go the way of
// the serial port's, so the file begins with "N64R".
//
// It only ever reads: the commands are those below, and DAT is never driven. SDHC or later, 4 lines, 25 MHz, which is default
// speed: each bit is taken a whole period after the edge that launched it, as EspressoTang's BRD-002 has tried it.
`default_nettype none
module n64_card #(parameter integer SLOW = 6) (     // the first commands at clk / 2^(SLOW + 1), 391 kHz
    input  wire         clk,                            // 50 MHz
    input  wire         got, input wire [7:0] byte_in,  // from the serial port
    input  wire         listen,                         // a game may begin
    input  wire         live,                           // it is not whole yet
    input  wire         drop,                           // it was wrong
    output reg          mine = 1'b0,                    // the game comes from here, and what the serial port says is not part of it
    output reg          have = 1'b0, output reg [7:0] byte_out = 8'd0,
    output reg          on = 1'b0, output reg ok = 1'b0, output reg bad = 1'b0,
    output reg          sd_clk = 1'b0, output reg cmd_o = 1'b1, output reg cmd_oe = 1'b0,
    input  wire         cmd_i, input wire [3:0] dat_i
);
    // ---- what is asked for
    reg  [31:0] magic = 32'd0, first = 32'd0, count = 32'd0;
    reg  [3:0]  mn = 4'd0;
    reg  [7:0]  sum = 8'd0;
    reg         go = 1'b0, wrong = 1'b0;

    // ---- the clock. `fall` is the clock edge at which sd_clk falls; what the card had sent until then is in ci and di a clock later: `take`
    reg         run = 1'b0, fast = 1'b0, take = 1'b0;
    reg  [SLOW-1:0] div = 0;
    reg         ci = 1'b1;
    reg  [3:0]  di = 4'hf;
    wire        half = fast || div == 0;
    wire        fall = run && sd_clk && half;
    always @(posedge clk) begin
        div <= div + 1'b1;
        if (!run) sd_clk <= 1'b0; else if (half) sd_clk <= !sd_clk;
        ci <= cmd_i; di <= dat_i; take <= fall;
    end

    // ---- the commands in their order; 10 and 11 again for each run of sectors
    reg  [3:0]  step = 4'd0;
    reg  [15:0] rca = 16'd0;
    reg  [37:0] cmd;                                    // number, argument
    always @* case (step)
        4'd0: cmd = {6'd0, 32'd0};
        4'd1: cmd = {6'd8, 32'h0000_01aa};
        4'd2: cmd = {6'd55, 32'd0};
        4'd3: cmd = {6'd41, 32'h40ff_8000};
        4'd4: cmd = {6'd2, 32'd0};
        4'd5: cmd = {6'd3, 32'd0};
        4'd6: cmd = {6'd7, rca, 16'd0};
        4'd7: cmd = {6'd55, rca, 16'd0};
        4'd8: cmd = {6'd6, 32'd2};
        4'd10: cmd = {6'd18, first};
        default: cmd = {6'd12, 32'd0};
    endcase
    function automatic [6:0] crc7(input [6:0] c, input b); crc7 = {c[5:0], 1'b0} ^ ((c[6] ^ b) ? 7'h09 : 7'h00); endfunction
    function automatic [15:0] crc16(input [15:0] c, input b); crc16 = {c[14:0], 1'b0} ^ ((c[15] ^ b) ? 16'h1021 : 16'h0000); endfunction
    localparam [2:0] OFF = 0, WARM = 1, NEXT = 2, SEND = 3, RESP = 4, BUSY = 5, DATA = 6, TRAIL = 7;
    reg  [2:0]  st = OFF;
    reg         up = 1'b0;                              // the card has been started
    reg  [7:0]  n = 8'd0;
    reg  [39:0] out = 40'd0;
    reg  [6:0]  crc = 7'd0;
    reg  [39:0] resp = 40'd0;                           // number and argument, at the end
    reg         ron = 1'b0;
    reg  [26:0] timer = 27'd0;                          // 1.3 s
    wire [7:0]  rlen = step == 4'd4 ? 8'd136 : 8'd48;

    // ---- the data
    localparam [1:0] D_OFF = 0, D_START = 1, D_BITS = 2, D_CRC = 3;
    reg  [1:0]  d = D_OFF;
    reg  [9:0]  dn = 10'd0;
    reg  [31:0] left = 32'd0;
    reg         dbad = 1'b0;
    reg  [15:0] c0 = 16'd0, c1 = 16'd0, c2 = 16'd0, c3 = 16'd0;

    always @(posedge clk) begin
        on <= 1'b0; ok <= 1'b0; bad <= 1'b0; have <= 1'b0; go <= 1'b0; wrong <= 1'b0; dbad <= 1'b0;
        // ---- the serial port
        if (mn != 4'd0) begin
            if (got) begin
                mn <= mn - 1'b1; sum <= sum + byte_in;
                if (mn > 4'd5) first <= {byte_in, first[31:8]}; else if (mn > 4'd1) count <= {byte_in, count[31:8]};
                else if (sum + byte_in == 8'd0 && count != 32'd0) begin go <= 1'b1; on <= 1'b1; end
                else wrong <= 1'b1;
            end
        end else if (got && (listen || mine) && st == OFF) begin
            magic <= {byte_in, magic[31:8]};
            if ({byte_in, magic[31:8]} == 32'h4434364e) begin mn <= 4'd9; sum <= 8'd0; mine <= 1'b1; magic <= 32'd0; end
        end

        // ---- the commands
        timer <= timer + 1'b1;
        case (st)
            OFF: begin
                run <= 1'b0; timer <= 27'd0; n <= 8'd80;
                if (go) begin run <= 1'b1; step <= up ? 4'd10 : 4'd0; st <= up ? NEXT : WARM; end
                else if (!live && mn == 4'd0) begin mine <= 1'b0; up <= 1'b0; fast <= 1'b0; end
            end
            WARM: if (fall) begin n <= n - 1'b1; if (n == 8'd1) st <= NEXT; end
            NEXT: begin
                out <= {2'b01, cmd}; crc <= 7'd0; n <= 8'd0; st <= SEND; ron <= 1'b0;
                if (step > 4'd3) timer <= 27'd0;
                left <= count;
            end
            SEND: if (fall) begin
                n <= n + 1'b1;
                if (n < 8'd40) begin cmd_oe <= 1'b1; cmd_o <= out[39]; out <= out << 1; crc <= crc7(crc, out[39]); end
                else if (n < 8'd47) begin cmd_o <= crc[6]; crc <= crc << 1; end
                else if (n == 8'd47) cmd_o <= 1'b1;
                else begin
                    cmd_oe <= 1'b0; n <= 8'd0; crc <= 7'd0; st <= step == 4'd0 ? TRAIL : RESP;
                    if (step == 4'd10) d <= D_START;
                end
            end
            RESP: if (take) begin
                n <= n + 1'b1;
                if (!ron && ci) begin if (n == 8'd200) wrong <= 1'b1; end
                else begin
                    ron <= 1'b1; if (!ron) n <= 8'd1;
                    resp <= {resp[38:0], ci}; crc <= crc7(crc, ci);
                    // all but the end bit are in, and their sum with them; 41 has none, 2 another one
                    if (ron && n == rlen - 1'b1) begin
                        n <= 8'd0; st <= step == 4'd6 || step == 4'd11 ? BUSY : step == 4'd10 ? DATA : TRAIL;
                        if (crc != 7'd0 && step != 4'd3 && step != 4'd4) wrong <= 1'b1;
                        if (step == 4'd1 && resp[18:7] != 12'h1aa) wrong <= 1'b1;
                        if (step == 4'd5) rca <= resp[38:23];
                        if (step == 4'd3 && resp[38] && !resp[37]) wrong <= 1'b1;       // sectors by their bytes: too old
                    end
                end
            end
            BUSY: if (take) begin if (n != 8'd4) n <= n + 1'b1; else if (di[0]) begin n <= 8'd0; st <= TRAIL; end end
            DATA: if (d == D_OFF) begin n <= 8'd0; st <= TRAIL; end
            TRAIL: if (fall) begin
                n <= n + 1'b1;
                if (n == 8'd9) begin
                    st <= NEXT; step <= step == 4'd3 && !resp[39] ? 4'd2 : step == 4'd8 ? 4'd10 : step + 1'b1;
                    if (step == 4'd8) fast <= 1'b1;
                    if (step == 4'd11) begin st <= OFF; run <= 1'b0; ok <= 1'b1; up <= 1'b1; end
                end
            end
        endcase

        // ---- a block: 1024 times four bits, each line's own check, an end bit
        if (take) case (d)
            D_START: begin dn <= 10'd0; {c0, c1, c2, c3} <= 64'd0; if (!di[0]) begin d <= D_BITS; timer <= 27'd0; end end
            D_BITS: begin
                dn <= dn + 1'b1; byte_out <= {byte_out[3:0], di}; have <= dn[0];
                if (&dn) d <= D_CRC;
            end
            D_CRC: begin
                dn <= dn + 1'b1;
                if (dn[4]) begin
                    dbad <= {c0, c1, c2, c3} != 64'd0 || di != 4'hf;
                    left <= left - 1'b1; d <= left == 32'd1 ? D_OFF : D_START;
                end
            end
            default: ;
        endcase
        if (take && d != D_START && !(d == D_CRC && dn[4])) begin c0 <= crc16(c0, di[0]); c1 <= crc16(c1, di[1]); c2 <= crc16(c2, di[2]); c3 <= crc16(c3, di[3]); end

        if (wrong || dbad || timer[26] || drop) begin
            bad <= mine && !drop;
            st <= OFF; run <= 1'b0; up <= 1'b0; fast <= 1'b0; mine <= 1'b0; d <= D_OFF; cmd_oe <= 1'b0; cmd_o <= 1'b1; mn <= 4'd0; go <= 1'b0;
        end
    end
endmodule
`default_nettype wire
