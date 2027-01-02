// SPDX-License-Identifier: GPL-3.0-or-later
// The N64 with everything it needs but clocks, DDR3 pins and a picture: MiSTer's
// console (rtl/n64top.vhd), its memories (n64_mem.v), and a serial port.
//
// Serial, 8N1. Until a cartridge has come it says "N64 ready" twice a second.
// A cartridge is "N64R", its size and the sum of its bytes, 32 bits each, low
// byte first, and its bytes. "N64 rom ok" starts it, "N64 rom bad" waits again.
// What the program prints to the debug window at 13FF0000 then goes out; a "?"
// asks for a line of counters: "N64ST", RDRAM reads and writes, cartridge
// reads, fields of picture and the last RDRAM byte read from, 32 bits each. "J" and
// four bytes are the first controller: A B Z start and the cross up down left right,
// high bit first; 0 0 L R and C up down left right; the stick's x and y, signed. A Wii Classic
// Controller on the USB-A port is the same controller: the buttons of both count, and its stick while the other's rests.
// Before the cartridge may come its settings: "N64C", what it saves in (n64_save.v, 0 for nothing), which button is which, 8 bytes
// (wii_pad.v), and a byte that makes the sum of the ten 0: "N64 set ok" or "N64 set bad". With something to save in, what was saved is
// asked for after "N64 rom ok", and "N64 save ok" starts the game. While it runs "V" asks for it back: "N64 save no" if the game
// has written nothing since, else "N64 save is", the blocks, "N64 save end". HOME and - held say "N64 home" twice a second.
// Or the cartridge comes from the SD card, a file that begins with "N64R" and the rest: n64_card.v has what is said for that.
`default_nettype none
module n64_sys #(parameter PIF = "pif.hex", parameter integer BAUD_DIV = 10) (
    input  wire         clk1x, clk93, clk2x, clkvid, sys_clk,
    input  wire         up,                             // sys_clk: clocks and DDR3 are ready
    input  wire         rx,
    output reg          tx = 1'b1,
    output wire         sd_clk, sd_cmd_o, sd_cmd_oe, input wire sd_cmd_i, input wire [3:0] sd_dat_i,     // the SD card, read only: n64_card.v
    input  wire         scl_in, sda_in, output wire scl_low, sda_low,       // the USB-A port's I2C bus: wii_pad.v
    input  wire         pclk, prst,
    output wire         x_valid, input wire x_ready, output wire x_we, output wire [24:0] x_addr,
    output wire [255:0] x_wdata, output wire [31:0] x_wmask, input wire x_rvalid, input wire [255:0] x_rdata,
    output wire         hsync, vsync, hblank, vblank, vce, output wire [23:0] rgb,
`ifdef FULL_CPU
`elsif SIM
    input  wire         u_have, u_we, input wire [24:0] u_adr, output wire u_take, u_got,
`endif
    input  wire         pix, output wire o_de, o_hs, o_vs, output wire [23:0] o_rgb,        // for the HDMI port, 25 MHz
    output wire         snd,                            // pix: a sample more, of 48,000 a second
    output wire [15:0]  left, right
);
    // ---- receive a byte
    (* async_reg = "true" *) reg [2:0] rs = 3'b111;
    reg [7:0] rdiv = 8'd0, rsh = 8'd0, rbyte = 8'd0;
    reg [3:0] rbit = 4'd0;
    reg       rgot = 1'b0;
    always @(posedge sys_clk) begin
        rs <= {rs[1:0], rx};
        rgot <= 1'b0;
        if (rbit == 4'd0) begin
            if (rs[2] && !rs[1]) begin rbit <= 4'd10; rdiv <= BAUD_DIV / 2 - 1; end
        end else if (rdiv != 8'd0) rdiv <= rdiv - 1'b1;
        else begin
            rdiv <= BAUD_DIV - 1;
            rbit <= rbit - 1'b1;
            if (rbit == 4'd10 && rs[1]) rbit <= 4'd0;   // no start bit after all
            else if (rbit == 4'd1) begin rgot <= rs[1]; rbyte <= rsh; end
            else rsh <= {rs[1], rsh[7:1]};
        end
    end

    // ---- the cartridge
    localparam [2:0] L_WAIT = 0, L_HEAD = 1, L_DATA = 2, L_TAIL = 3, L_RUN = 4, L_SAVE = 5, L_SET = 6;
    reg  [2:0]  ls = L_WAIT;
    reg  [31:0] magic = 32'd0, size = 32'd0, want = 32'd0, sum = 32'd0, n = 32'd0;
    reg  [2:0]  hn = 3'd0;
    reg  [63:0] word = 64'd0, wdata_l = 64'd0;
    reg  [23:0] waddr_l = 24'd0;
    reg         w_tog = 1'b0;
    reg  [24:0] quiet = 25'd0;
    reg  [3:0]  say = 4'd0;                             // 1 ready, 2 ok, 3 bad, 4 and 5 the settings, 6 to 9 what is saved, 10 HOME and -, 11 to 13 the card
    reg  [2:0]  kind = 3'd0;                            // savemem's SAVETYPE
    reg  [63:0] map = 64'h81C0D264752BF39F;             // wii_pad.v
    reg  [71:0] set = 72'd0;
    reg  [3:0]  setn = 4'd0;
    reg         s_in = 1'b0, s_out = 1'b0, s_on = 1'b0; // n64_save.v
    wire        s_busy, s_done, home;
    reg  [24:0] home_n = 25'd0;
    (* async_reg = "true" *) reg [1:0] changed = 2'd0;
    wire        pending;
    reg         ask = 1'b0;
    reg  [2:0]  jn = 3'd0;
    reg  [31:0] jsh = 32'd0, pad_l = 32'd0;
    reg         pad_t = 1'b0;
    // the cartridge's bytes, from the serial port or the card
    wire        c_mine, c_have, c_on, c_ok, c_bad;
    wire [7:0]  c_byte;
    wire        lgot = c_mine ? c_have : rgot;
    wire [7:0]  lbyte = c_mine ? c_byte : rbyte;
    wire        loading = ls == L_HEAD || ls == L_DATA;
    n64_card card (.clk(sys_clk), .got(rgot), .byte_in(rbyte), .listen(up && ls == L_WAIT), .live(ls == L_WAIT || loading), .drop(!up || say == 4'd3),
        .mine(c_mine), .have(c_have), .byte_out(c_byte), .on(c_on), .ok(c_ok), .bad(c_bad),
        .sd_clk(sd_clk), .cmd_o(sd_cmd_o), .cmd_oe(sd_cmd_oe), .cmd_i(sd_cmd_i), .dat_i(sd_dat_i));
    always @(posedge sys_clk) begin
        say <= c_on ? 4'd11 : c_ok && loading ? 4'd12 : c_bad ? 4'd13 : 4'd0;
        ask <= 1'b0; s_in <= 1'b0; s_out <= 1'b0;
        changed <= {changed[0], pending};
        home_n <= !home ? 25'd0 : home_n == 25'd25_000_000 ? 25'd1 : home_n + 1'b1;
        quiet <= quiet + 1'b1;
        if (ls != L_RUN) jn <= 3'd0;
        if (!up) begin ls <= L_WAIT; quiet <= 25'd0; end
        else case (ls)
            L_WAIT: begin
                if (lgot) magic <= {lbyte, magic[31:8]};
                if (magic == 32'h5234364e) begin ls <= L_HEAD; hn <= 3'd0; magic <= 32'd0; end
                if (magic == 32'h4334364e) begin ls <= L_SET; setn <= 4'd0; sum <= 32'd0; quiet <= 25'd0; magic <= 32'd0; end
                if (quiet == 25'd25_000_000) begin quiet <= 25'd0; say <= 4'd1; end
            end
            L_SET: if (setn == 4'd10) begin
                    if (sum[7:0] == 8'd0) begin kind <= set[2:0]; map <= set[71:8]; say <= 4'd4; end else say <= 4'd5;
                    ls <= L_WAIT; quiet <= 25'd0;
                end else if (rgot) begin
                    setn <= setn + 1'b1; sum <= sum + rbyte; quiet <= 25'd0;
                    if (setn != 4'd9) set <= {rbyte, set[71:8]};
                end else if (quiet == 25'd25_000_000) begin say <= 4'd5; ls <= L_WAIT; quiet <= 25'd0; end
            L_HEAD: if (c_bad) ls <= L_WAIT;
              else if (lgot) begin
                if (!hn[2]) size <= {lbyte, size[31:8]}; else want <= {lbyte, want[31:8]};
                hn <= hn + 1'b1;
                n <= 32'd0; sum <= 32'd0;
                if (hn == 3'd7) ls <= L_DATA;
            end
            L_DATA: if (n == size) begin ls <= L_TAIL; quiet <= 25'd0; end
                else if (c_bad) begin ls <= L_WAIT; quiet <= 25'd0; end
                else if (lgot) begin
                    n <= n + 1'b1; sum <= sum + lbyte; quiet <= 25'd0;
                    word <= {lbyte, word[63:8]};
                    if (n[2:0] == 3'd7) begin
                        wdata_l <= {lbyte, word[63:8]};
                        waddr_l <= 24'h200000 + n[26:3];        // MiSTer keeps it at 16 MiB
                        w_tog <= ~w_tog;
                    end
                end else if (quiet == 25'd25_000_000) begin say <= 4'd3; ls <= L_WAIT; end
            L_TAIL: if (quiet[7]) begin
                say <= sum == want ? 4'd2 : 4'd3;
                ls <= sum != want ? L_WAIT : kind != 3'd0 ? L_SAVE : L_RUN;
                quiet <= 25'd0; s_on <= 1'b0;
            end
            // the console waits, but its memory and savemem work
            L_SAVE: begin
                if (!s_on && quiet[9]) begin s_in <= 1'b1; s_on <= 1'b1; end
                if (s_done) begin say <= 4'd6; ls <= L_RUN; end
            end
            L_RUN: if (s_done) say <= 4'd9;
                else if (!s_busy && home_n == 25'd50_000) say <= 4'd10;
                else if (rgot && !s_busy) begin
                if (jn != 3'd0) begin
                    jn <= jn - 1'b1; jsh <= {jsh[23:0], rbyte};
                    if (jn == 3'd1) pad_l <= {jsh[23:0], rbyte};
                end else if (rbyte == "J") jn <= 3'd4;
                else if (rbyte == "?") ask <= 1'b1;
                else if (rbyte == "V") begin if (kind != 3'd0 && changed[1]) begin say <= 4'd8; s_out <= 1'b1; end else say <= 4'd7; end
            end
            default: ls <= L_WAIT;
        endcase
    end
    (* async_reg = "true" *) reg [1:0] w_s = 2'd0, run_1 = 2'd0, run_2 = 2'd0, hold_2 = 2'd3;
    reg        w_was = 1'b0, load_we = 1'b0;
    always @(posedge clk2x) begin
        w_s <= {w_s[0], w_tog};
        w_was <= w_s[1];
        load_we <= w_s[1] != w_was;
        run_2 <= {run_2[0], ls == L_RUN || ls == L_SAVE};
        // MiSTer's console clears its RDRAM and then starts its CPU, once, also in reset: not before all is there
        hold_2 <= {hold_2[0], ls != L_RUN};
    end

    wire [31:0] wii;
    wii_pad #(`ifdef SIM .AGAIN(400), .WAKE(100), .SET(100) `endif) wiipad (.clk(sys_clk), .scl_in(scl_in), .sda_in(sda_in), .scl_low(scl_low), .sda_low(sda_low), .map(map), .pad(wii), .home(home), .here());
    reg  [7:0]  beat = 8'd0;                            // both together, every 5 us
    reg  [31:0] pad_b = 32'd0;
    always @(posedge sys_clk) begin beat <= beat + 1'b1; if (beat == 0) begin pad_b <= {pad_l[31:16] | wii[31:16], pad_l[15:0] != 0 ? pad_l[15:0] : wii[15:0]}; pad_t <= !pad_t; end end
    (* async_reg = "true" *) reg [2:0] pad_s = 3'd0;
    reg  [31:0] pad = 32'd0;                            // held long before pad_t says so
    always @(posedge clk1x) begin pad_s <= {pad_s[1:0], pad_t}; if (pad_s[2] != pad_s[1]) pad <= pad_b; end

    // ---- what the cartridge saves
    wire        s_have, s_load, s_save, s_ack, s_write, s_rd, s_wr;
    reg         s_take = 1'b0, srst = 1'b1;
    wire [7:0]  s_byte, s_addr;
    wire [15:0] s_data, s_q;
    (* async_reg = "true" *) reg srst_1 = 1'b1;
    always @(posedge clk1x) begin srst_1 <= !(ls == L_RUN || ls == L_SAVE); srst <= srst_1; end
    n64_save #(`ifdef SIM .SILENT(20000) `endif) keep (.clk(sys_clk), .kind(kind), .go_in(s_in), .go_out(s_out), .got(rgot), .byte_in(rbyte), .have(s_have), .byte_out(s_byte), .take(s_take), .busy(s_busy), .done(s_done),
        .clk1x(clk1x), .load(s_load), .save(s_save), .ack(s_ack), .write(s_write), .addr(s_addr), .data(s_data), .rd(s_rd), .wr(s_wr), .q(s_q));

    // ---- the PIF's ROM, written into the console before it starts
    reg  [31:0] pif [0:511];
    initial $readmemh(PIF, pif);
    reg  [12:0] pn = 13'd0;
    reg  [31:0] pif_q = 32'd0;
    reg  [10:0] pif_a = 11'd0;
    reg         pif_we = 1'b0, rst1 = 1'b1;
    always @(posedge clk1x) begin
        run_1 <= {run_1[0], ls == L_RUN};
        if (!run_1[1]) pn <= 13'd0; else if (!pn[12]) pn <= pn + 1'b1;
        pif_q <= pif[pn[8:0]]; pif_a <= pn[10:0]; pif_we <= run_1[1] && pn < 13'd2048;
        rst1 <= !pn[12];
    end

    wire        dd_busy, dd_we, dd_rd, dd_ready, sd_ena, sd_rnw, sd_did, sd_done;
    wire [7:0]  dd_n, dd_be; wire dd_line;
    wire [28:0] dd_a;
    wire [63:0] dd_in, dd_out;
    wire [26:0] sd_a;
    wire [3:0]  sd_be;
    wire [31:0] sd_w, sd_r;
    wire [9:0]  isv_a;
    wire        isv_we;
    wire [31:0] isv_w;
    reg  [31:0] isv_q = 32'd0;
    wire         fb_room, fb_put, fb_have, fb_take, n9_room, n9_put, n9_have, n9c_wr, n9c_near, n9c_empty, n9z_wr, n9z_near, n9z_empty;
    wire [17:0]  fb_adr, n9_adr;
    wire [255:0] fb_data;
    wire [7:0]   n9_count;
    wire [31:0]  n9_data;
    wire [53:0]  n9c_din;
    wire [49:0]  n9z_din;
    wire         m_ras, m_cas, m_we, m_oe;
    wire [1:0]   m_ba, m_dqm;
    wire [12:0]  m_a;
    wire [15:0]  m_out, m_in;
    n64_nine #(.INIT(100)) nine (.clk1x(clk1x), .r_room(n9_room), .r_put(n9_put), .r_adr(n9_adr), .r_count(n9_count), .r_have(n9_have), .r_data(n9_data),
        .c_din(n9c_din), .c_wr(n9c_wr), .c_nearfull(n9c_near), .c_empty(n9c_empty), .z_din(n9z_din), .z_wr(n9z_wr), .z_nearfull(n9z_near), .z_empty(n9z_empty),
        .sclk(pclk), .srst(prst), .s_ras_n(m_ras), .s_cas_n(m_cas), .s_we_n(m_we), .s_ba(m_ba), .s_a(m_a), .s_dqm(m_dqm), .s_dq_o(m_out), .s_dq_oe(m_oe), .s_dq_i(m_in));
    sdram_chip chip (.clk(pclk), .ras_n(m_ras), .cas_n(m_cas), .we_n(m_we), .ba(m_ba), .a(m_a), .dqm(m_dqm), .dq_i(m_out), .dq_oe(m_oe), .dq_o(m_in));
    // the CPU's own way to the memory: study/full/'s. The simulation of study/rdp/ only takes its time
`ifdef FULL_CPU
    wire         u_have, u_we, u_take, u_got;
    wire [24:0]  u_adr;
    wire [255:0] u_dat;
    wire [31:0]  u_msk;
    wire         fence, nt_room, nt_put;
    wire [19:0]  nt_d;
`else
`ifndef SIM
    wire         u_have = 1'b0, u_we = 1'b0, u_take, u_got;
    wire [24:0]  u_adr = 25'd0;
`endif
    wire [255:0] u_dat = 256'd0;
    wire [31:0]  u_msk = 32'd0;
    wire         fence = 1'b0, nt_room = 1'b1, nt_put;
    wire [19:0]  nt_d;
`endif
    wire [15:0]  ai_l, ai_r; wire ai_t;                 // the sound at the game's own rate
    n64top n64 (
`ifdef FULL_CPU
        .u_clk(pclk), .u_rst(prst), .u_have(u_have), .u_we(u_we), .u_adr(u_adr), .u_dat(u_dat), .u_msk(u_msk), .u_take(u_take), .u_got(u_got), .u_q(x_rdata),
        .fence(fence), .nt_room(nt_room), .nt_put(nt_put), .nt_d(nt_d),
`endif
        .clk1x(clk1x), .clk93(clk93), .clk2x(clk2x), .clkvid(clkvid), .reset(rst1), .softreset(1'b0), .pause(1'b0),
        .errorCodesOn(1'b0), .fpscountOn(1'b0), .REGION(2'd0), .FIXEDBLANKS(1'b1), .CROPVERTICAL(2'd0),
        .VI_BILINEAROFF(1'b1), .VI_DEBLUR(1'b0), .VI_GAMMAOFF(1'b0), .VI_DEDITHEROFF(1'b1), .VI_DEDITHERFORCE(1'b0),
        .VI_AAOFF(1'b1), .VI_DIVOTOFF(1'b1), .VI_NOISEOFF(1'b0), .VI_7BITPERCOLOR(1'b0), .VI_DIRECTFBMODE(1'b0),
        .CICTYPE(4'd0), .RAMSIZE8(1'b1), .FASTRAM(1'b0), .FASTROM(1'b0), .INSTRCACHEON(1'b1), .DATACACHEON(1'b1),
        .DATACACHESLOW(4'd0), .DATACACHEFORCEWEB(1'b0), .DATACACHETLBON(1'b1), .RANDOMMISS(4'd0),
        .DISABLE_BOOTCOUNT(1'b0), .DISABLE_DTLBMINI(1'b0), .DDR3SLOW(4'd0), .DISABLEFILTER(1'b0), .DISABLEDITHER(1'b0),
        .DISABLELOD(1'b1), .write9(1'b1), .read9(1'b1), .wait9(1'b1), .writeZ(1'b1), .readZ(1'b1),
        .increaseSSHeaderCount(1'b0), .save_state(1'b0), .load_state(1'b0), .savestate_number(2'd0),
        .pifrom_wraddress(pif_a), .pifrom_wrdata(pif_q), .pifrom_wren(pif_we),
        .ddr3_BUSY(dd_busy), .ddr3_DOUT(dd_out), .ddr3_DOUT_READY(dd_ready), .ddr3_BURSTCNT(dd_n), .ddr3_ADDR(dd_a),
        .ddr3_DIN(dd_in), .ddr3_BE(dd_be), .ddr3_LINE(dd_line), .ddr3_WE(dd_we), .ddr3_RD(dd_rd),
        .cartAvailable(1'b1), .romcopy_start(1'b0), .romcopy_size(size[26:0]), .ddDiskAvailable(1'b0),
        .ddIplAvailable(1'b0), .ddDevMode(1'b0), .hpsRTC(65'd0),
        .fb_room(fb_room), .fb_put(fb_put), .fb_adr(fb_adr), .fb_have(fb_have), .fb_data(fb_data), .fb_take(fb_take),
        .n9_room(n9_room), .n9_put(n9_put), .n9_adr(n9_adr), .n9_count(n9_count), .n9_have(n9_have), .n9_data(n9_data),
        .n9c_Din(n9c_din), .n9c_Wr(n9c_wr), .n9c_nearfull(n9c_near), .n9c_empty(n9c_empty),
        .n9z_Din(n9z_din), .n9z_Wr(n9z_wr), .n9z_nearfull(n9z_near), .n9z_empty(n9z_empty),
        .sdram_ena(sd_ena), .sdram_rnw(sd_rnw), .sdram_Adr(sd_a), .sdram_be(sd_be), .sdram_dataWrite(sd_w),
        .sdram_reqprocessed(sd_did), .sdram_done(sd_done), .sdram_dataRead(sd_r),
        .isv_addr(isv_a), .isv_write(isv_we), .isv_dataWrite(isv_w), .isv_dataRead(isv_q),
        .PADTYPE0(3'd0), .PADTYPE1(3'd1), .PADTYPE2(3'd1), .PADTYPE3(3'd1), .MOUSETYPE(3'd0), .PADDPADSWAP(1'b0),
        .pad_A({3'd0, pad[31]}), .pad_B({3'd0, pad[30]}), .pad_Z({3'd0, pad[29]}), .pad_START({3'd0, pad[28]}),
        .pad_DPAD_UP({3'd0, pad[27]}), .pad_DPAD_DOWN({3'd0, pad[26]}), .pad_DPAD_LEFT({3'd0, pad[25]}), .pad_DPAD_RIGHT({3'd0, pad[24]}),
        .pad_L({3'd0, pad[21]}), .pad_R({3'd0, pad[20]}), .pad_C_UP({3'd0, pad[19]}), .pad_C_DOWN({3'd0, pad[18]}),
        .pad_C_LEFT({3'd0, pad[17]}), .pad_C_RIGHT({3'd0, pad[16]}), .pad_0_analog_h(pad[15:8]), .pad_0_analog_v(pad[7:0]), .pad_1_analog_h(8'd0),
        .pad_1_analog_v(8'd0), .pad_2_analog_h(8'd0), .pad_2_analog_v(8'd0), .pad_3_analog_h(8'd0), .pad_3_analog_v(8'd0),
        .MouseEvent(1'b0), .MouseLeft(1'b0), .MouseRight(1'b0), .MouseMiddle(1'b0), .MouseX(9'd0), .MouseY(9'd0),
        .KeyboardPS2Key(11'd0), .PIFCOMPARE(1'b0), .toPad_readySNAC(1'b0), .toPIF_timeoutSNAC(1'b0),
        .toPIF_enaSNAC(1'b0), .toPIF_dataSNAC(8'd0), .DISABLE_AI(1'b0), .DISABLE_AI_IRQ(1'b0),
        .sound_out_left(ai_l), .sound_out_right(ai_r), .sound_tick(ai_t), .SAVETYPE(kind), .CONTROLLERPAK(1'b0), .TRANSFERPAK(1'b0),
        .save_reset(srst), .save(s_save), .load(s_load), .mounted(1'b1), .changePending(pending), .save_rd(s_rd), .save_wr(s_wr),
        .save_ack(s_ack), .save_write(s_write), .save_addr(s_addr), .save_dataIn(s_data), .save_dataOut(s_q),
        .video_hsync(hsync), .video_vsync(vsync), .video_hblank(hblank), .video_vblank(vblank), .video_ce(vce), .video_interlace(upper),
        .video_r(rgb[23:16]), .video_g(rgb[15:8]), .video_b(rgb[7:0]));

    n64_mem mem (
        .clk1x(clk1x), .clk2x(clk2x), .rst(!run_2[1]),
        .ddr3_busy(dd_busy), .ddr3_burstcnt(dd_n), .ddr3_addr(dd_a[24:0]), .ddr3_din(dd_in), .ddr3_be(dd_be), .ddr3_line(dd_line),
        .ddr3_we(dd_we), .ddr3_rd(dd_rd), .hold(hold_2[1]), .ddr3_dout(dd_out), .ddr3_dout_ready(dd_ready),
        .sdram_ena(sd_ena), .sdram_rnw(sd_rnw), .sdram_adr(sd_a), .sdram_be(sd_be), .sdram_datawrite(sd_w),
        .sdram_reqprocessed(sd_did), .sdram_done(sd_done), .sdram_dataread(sd_r),
        .fb_room(fb_room), .fb_put(fb_put), .fb_adr(fb_adr), .fb_have(fb_have), .fb_data(fb_data), .fb_take(fb_take),
        .load_we(load_we), .load_addr(waddr_l), .load_data(wdata_l), .load_ready(),
        .p_have(p_have), .p_we(p_we), .p_adr(p_adr), .p_sel(p_sel), .p_dat(p_dat), .p_take(p_take), .p_got(p_got),
        .u_have(u_have), .u_we(u_we), .u_adr(u_adr), .u_dat(u_dat), .u_msk(u_msk), .u_take(u_take), .u_got(u_got),
        .fence(fence), .nt_room(nt_room), .nt_put(nt_put), .nt_d(nt_d),
        .pclk(pclk), .prst(prst), .x_valid(x_valid), .x_ready(x_ready), .x_we(x_we), .x_addr(x_addr),
        .x_wdata(x_wdata), .x_wmask(x_wmask), .x_rvalid(x_rvalid), .x_rdata(x_rdata));

    // ---- the picture, by way of the DDR3 to the HDMI port
    wire         upper;                                 // of an interlaced picture, the field with the upper lines
    wire         p_have, p_we, p_take, p_got;
    wire [24:0]  p_adr;
    wire [1:0]   p_sel;
    wire [63:0]  p_dat;
`ifdef SIM
    reg          pic_off = 1'b0;                        // the player's, to see what the picture costs
`else
    wire         pic_off = 1'b0;
`endif
    n64_snd sound (.clk(clkvid), .tick(ai_t), .l(ai_l), .r(ai_r), .pix(pix), .left(left), .right(right), .snd(snd));
    n64_pic pic (.clk(clkvid), .hblank(hblank), .vblank(vblank), .ce(vce && !pic_off), .rgb(rgb), .upper(upper), .pclk(pclk), .prst(prst),
        .p_have(p_have), .p_we(p_we), .p_adr(p_adr), .p_sel(p_sel), .p_dat(p_dat), .p_take(p_take), .p_got(p_got), .p_data(x_rdata),
        .pix(pix), .o_rgb(o_rgb), .o_de(o_de), .o_hs(o_hs), .o_vs(o_vs));

    // ---- the debug window: its words, and a byte a clock of them to the serial
    // port's queue once their length is written, faster than the program can
    // write the next ones
    reg  [31:0] isv [0:255];
    reg  [31:0] cp_q = 32'd0;
    reg  [9:0]  cp_n = 10'd0, cp_left = 10'd0;
    reg  [1:0]  cp_b = 2'd0;
    reg         cp_v = 1'b0;
    always @(posedge clk1x) begin
        if (isv_we) isv[isv_a[9:2]] <= isv_w;
        isv_q <= isv[isv_a[9:2]];
    end
    always @(posedge clk1x) begin
        cp_q <= isv[8'd8 + cp_n[9:2]];
        cp_b <= cp_n[1:0];
        cp_v <= cp_left != 10'd0;
        if (isv_we && isv_a[9:2] == 8'd5) begin cp_n <= 10'd0; cp_left <= isv_w > 32'd512 ? 10'd512 : isv_w[9:0]; end
        else if (cp_left != 10'd0) begin cp_n <= cp_n + 1'b1; cp_left <= cp_left - 1'b1; end
    end
    reg  [7:0]  q [0:16383];
    reg  [14:0] qw = 15'd0, qwg = 15'd0, qr = 15'd0;
    reg         qv = 1'b0;
    reg  [7:0]  qd = 8'd0;
    always @(posedge clk1x) begin
        qv <= cp_v; qd <= cp_q[31 - 8*cp_b -: 8];
        if (qv) begin q[qw[13:0]] <= qd; qw <= qw + 1'b1; end
        qwg <= qw ^ (qw >> 1);
    end

    // ---- the counters, copied whole while a request stands
    reg  [31:0] c_dr = 0, c_dw = 0, c_sr = 0, c_f = 0;
    reg  [31:0] c_la = 0;
    reg         vs_1 = 1'b0;
    always @(posedge clk2x) begin
        if (dd_rd && !dd_busy) begin c_dr <= c_dr + 1'b1; c_la <= {4'd0, dd_a[24:0], 3'd0}; end
        if (dd_we && !dd_busy) c_dw <= c_dw + 1'b1;
    end
    always @(posedge clk1x) begin
        if (sd_ena && sd_rnw) c_sr <= c_sr + 1'b1;
        vs_1 <= vsync;
        if (vsync && !vs_1) c_f <= c_f + 1'b1;
    end
    reg  [159:0] st = 160'd0;       // read twice a request apart in time: not one instant, and may tear

    // ---- send
    reg  [9:0]   tsh = 10'h3ff;
    reg  [3:0]   tbit = 4'd0;
    reg  [7:0]   tdiv = 8'd0;
    (* async_reg = "true" *) reg [14:0] qg1 = 15'd0, qg2 = 15'd0;
    reg  [7:0]   q_q = 8'd0;
    reg  [1:0]   qrd = 2'd0;
    reg  [6:0]   mn = 7'd0;         // characters of a message still to go
    reg          mk = 1'b0;         // not the counters' line
    reg  [3:0]   told = 4'd0;       // what is still to say
    reg  [111:0] msg = 112'd0;
    wire         idle = tbit == 4'd0;
    function automatic [7:0] hex(input [3:0] h); hex = h < 10 ? 8'h30 + h : 8'h57 + h; endfunction
    always @(posedge sys_clk) begin
        qg1 <= qwg; qg2 <= qg1;
        q_q <= q[qr[13:0]];
        qrd <= {qrd[0], 1'b1};
        tx <= tsh[0];
        s_take <= 1'b0;
        if (!idle) begin
            if (tdiv == BAUD_DIV - 1) begin tdiv <= 8'd0; tsh <= {1'b1, tsh[9:1]}; tbit <= tbit - 1'b1; end
            else tdiv <= tdiv + 1'b1;
        end else if (mn != 7'd0) begin
            tsh <= {1'b1, mn > 7'd42 || mk ? msg[111:104] : mn > 7'd2 ? hex(st[159:156]) : mn == 7'd2 ? 8'h0d : 8'h0a, 1'b0};
            msg <= msg << 8;
            if (mn <= 7'd42) st <= st << 4;
            tbit <= 4'd10; mn <= mn - 1'b1;
        end else if (s_have && !s_take && told == 4'd0) begin
            tsh <= {1'b1, s_byte, 1'b0}; tbit <= 4'd10; s_take <= 1'b1;
        end else if (qg2 != (qr ^ (qr >> 1)) && qrd[1] && !s_busy) begin
            tsh <= {1'b1, q_q, 1'b0}; tbit <= 4'd10;
            qr <= qr + 1'b1; qrd <= 2'd0;
        end
        if (mn == 7'd0) case (1'b1)
            told != 4'd0: begin
                mk <= 1'b1; mn <= 7'd14; told <= 4'd0;
                case (told)
                    4'd1: msg <= "N64 ready   \r\n"; 4'd2: msg <= "N64 rom ok  \r\n"; 4'd3: msg <= "N64 rom bad \r\n"; 4'd4: msg <= "N64 set ok  \r\n"; 4'd5: msg <= "N64 set bad \r\n";
                    4'd6: msg <= "N64 save ok \r\n"; 4'd7: msg <= "N64 save no \r\n"; 4'd8: msg <= "N64 save is \r\n"; 4'd9: msg <= "N64 save end\r\n"; 4'd11: msg <= "N64 card on \r\n"; 4'd12: msg <= "N64 card ok \r\n"; 4'd13: msg <= "N64 card bad\r\n"; default: msg <= "N64 home    \r\n";
                endcase
            end
            ask: begin mk <= 1'b0; mn <= 7'd48; msg <= {"N64ST ", 64'd0}; st <= {c_dr, c_dw, c_sr, c_f, c_la}; end
            default: ;
        endcase
        if (say != 4'd0) told <= say;
    end
endmodule
`default_nettype wire
