// SPDX-License-Identifier: GPL-3.0-or-later
// The Game Boy Advance core's own registers, page 0 offsets 0x100-0x13F of the app's window (0x101A0000, app/gateware.toml block "gba"),
// beside rtl/ddt_regs.v (which reads 0 there). Same bus timing as ddt_regs: the read data is registered one clock after `re`; the
// caller ORs `rdata` with ddt_regs' and takes ddt_regs' `ack`. Written for this core, after ../../gameboy/rtl/gb_regs.v.
//
//   100 CTRL       RW  b0 run (0: the machine is held in reset; the app sets it when BIOS and cartridge image are in place),
//                      b1 cartridge clock, b2 GPIO port, b3 EEPROM size found by the game's first access, b4 the larger size (Flash
//                      128 KiB, EEPROM 8 KiB), b6:5 save type (0 none, 1 SRAM, 2 Flash, 3 EEPROM) - Game Bub's EmulatedCartridge.Config;
//                      b7 the save type from the game: an EEPROM or no save turns SRAM at the game's first SRAM access (TrxGba saveDetect)
//   101 SAVE_FOUND R   the save type in use (TrxGba saveFound): b7 the game switched to SRAM, b6:5 type, b4 size, b3 EEPROM size
//                      found, b2 the game wrote the EEPROM first (no switch any more)
//   102 PAD        RW  the app's USB pad, 1 = pressed: b0 A, b1 B, b2 Select, b3 Start, b4 Up, b5 Down, b6 Left, b7 Right, b8 L, b9 R
//   104 ROM_LAST   RW  the cartridge image's size in bytes - 1 (25 bit; Game Bub's romSize: b24 tells a 32 MiB image, whose EEPROM sits
//                      at 0x0DFFFF00, from a smaller one, whose EEPROM is the whole 0x0D000000 range)
//   108 CACHE      W   b0 = 1: forget every cached line (after a new image); R b0 busy (the sweep is running)
//   10C ROM_MISSES R   ROM lines the machine waited for since power-up
//   110 EW_MISSES  R   EWRAM lines the machine waited for since power-up
//   114 STALLS     R   machine clocks held for the outside memories since power-up
//   118 SAVE_WRITES R  writes to the save memory since power-up (the app saves when this moves)
//   11C BIOS_ADDR  RW  14 bit, the next BIOS byte BIOS_DATA writes
//   11E BIOS_DATA  W   writes the byte at BIOS_ADDR, then BIOS_ADDR + 1
//   120 RTC        R   the cartridge clock's register RTC_CMD b0 selects (Game Bub's Rtc.scala): 0 the date (BCD: b3:0 year ones,
//                      b7:4 year tens, b11:8 month ones, b12 month tens, b19:16 day ones, b21:20 day tens, b26:24 weekday),
//                      1 status b31:24 and time (BCD: b5:0 hour, b7 PM, b14:8 minute, b22:16 second)
//   124 RTC_W      RW  the value RTC_CMD b1 writes into the selected register
//   128 RTC_CMD    RW  b0 the register (0 date, 1 status and time); W b1 = 1: write RTC_W into it
//   12C FRAMES     R   pictures the machine finished since power-up
//   130 LAG_MAX    R   16 bit: the most machine clocks the pacing owed since the machine's reset (TrxGba lagMax; 16383 is its cap)
//   134 AU_UNDER   R   16 bit: the sound FIFO ran empty while playing (rtl/gba_aufifo.v; once per Freeze and menu, else never)
//   136 AU_OVER    R   16 bit: a sample found the sound FIFO full and was dropped (never while the pacing holds)
//   138 AU_LEVEL   R   8 bit: the sample pairs in the sound FIFO now (64 after it filled, 128 at most)
`timescale 1ns / 1ps
module gba_regs (
    input  wire         clk,                    // cpu_clk
    input  wire         we,
    input  wire         re,
    input  wire [16:0]  addr,
    input  wire [7:0]   wdata,
    output wire [7:0]   rdata,
    // to the machine (quasi-static: the app writes them while the machine is held in reset)
    output reg          run = 1'b0,
    output reg          has_rtc = 1'b0,
    output reg          has_gpio = 1'b0,
    output reg          bk_auto = 1'b0,
    output reg          bk_size = 1'b0,
    output reg  [1:0]   bk_type = 2'd0,
    output reg          bk_detect = 1'b0,       // the save type from the game's first access (TrxGba saveDetect)
    output reg  [9:0]   pad = 10'd0,
    output reg  [24:0]  rom_last = 25'd0,
    output reg          flush_tgl = 1'b0,       // toggles on a CACHE write with b0
    input  wire         cache_busy,             // other clock: synchronised here
    input  wire [31:0]  rom_misses,             // other clocks: a value counts when two samples in a row agree
    input  wire [31:0]  ew_misses,
    input  wire [31:0]  stalls,
    input  wire [31:0]  save_writes,
    input  wire [31:0]  frames,
    input  wire [7:0]   save_found,             // other clock: TrxGba saveFound
    input  wire [13:0]  lag_max,                // other clocks, as the counters: TrxGba lagMax (gba_clk), the sound FIFO's figures (mclk)
    input  wire [15:0]  au_under,
    input  wire [15:0]  au_over,
    input  wire [7:0]   au_level,
    output reg          bios_we = 1'b0,
    output reg  [13:0]  bios_addr = 14'd0,
    output reg  [7:0]   bios_data = 8'd0,
    input  wire [31:0]  rtc_rd,
    output reg  [31:0]  rtc_wr = 32'd0,
    output reg          rtc_sel = 1'b0,
    output reg          rtc_we_tgl = 1'b0       // toggles on an RTC_CMD write with b1
);
    wire        page0 = ~addr[16] & (addr[15:12] == 4'h0);
    wire [11:0] off = addr[11:0];
    reg  [5:0]  pad_hi = 6'd0;                  // PAD b15:10, ROM_LAST b31:25, BIOS_ADDR b15:14: written and read back, no function
    reg  [6:0]  rom_last_hi = 7'd0;
    reg  [1:0]  bios_addr_hi = 2'd0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] busy_s = 2'b11;
    // busy from the CACHE write on: the cache's own busy arrives a few clocks later through two clock crossings, and an app that
    // reads in between must not see 0 (the l2 bench with the host's register stages read 0, then 1)
    reg        fl_pend = 1'b0;
    reg [31:0] m_a = 0, m_b = 0, m_q = 0, e_a = 0, e_b = 0, e_q = 0, s_a = 0, s_b = 0, s_q = 0, w_a = 0, w_b = 0, w_q = 0,
               f_a = 0, f_b = 0, f_q = 0, r_a = 0, r_b = 0, r_q = 0;
    reg [7:0]  d_a = 0, d_b = 0, d_q = 0, v_a = 0, v_b = 0, v_q = 0;
    reg [13:0] l_a = 0, l_b = 0, l_q = 0;
    reg [15:0] u_a = 0, u_b = 0, u_q = 0, o_a = 0, o_b = 0, o_q = 0;
    reg [7:0]  q = 8'd0;
    assign rdata = q;
    always @(posedge clk) begin
        busy_s <= {busy_s[0], cache_busy};
        if (busy_s[1]) fl_pend <= 1'b0;
        m_a <= rom_misses;  m_b <= m_a; if (m_a == m_b) m_q <= m_b;
        e_a <= ew_misses;   e_b <= e_a; if (e_a == e_b) e_q <= e_b;
        s_a <= stalls;      s_b <= s_a; if (s_a == s_b) s_q <= s_b;
        w_a <= save_writes; w_b <= w_a; if (w_a == w_b) w_q <= w_b;
        f_a <= frames;      f_b <= f_a; if (f_a == f_b) f_q <= f_b;
        r_a <= rtc_rd;      r_b <= r_a; if (r_a == r_b) r_q <= r_b;
        d_a <= save_found;  d_b <= d_a; if (d_a == d_b) d_q <= d_b;
        l_a <= lag_max;     l_b <= l_a; if (l_a == l_b) l_q <= l_b;
        u_a <= au_under;    u_b <= u_a; if (u_a == u_b) u_q <= u_b;
        o_a <= au_over;     o_b <= o_a; if (o_a == o_b) o_q <= o_b;
        v_a <= au_level;    v_b <= v_a; if (v_a == v_b) v_q <= v_b;
        if (bios_we) bios_addr <= bios_addr + 14'd1;
        bios_we <= 1'b0;
        if (we && page0) begin
            case (off)
                12'h100: {bk_detect, bk_type, bk_size, bk_auto, has_gpio, has_rtc, run} <= wdata;
                12'h101: ;
                12'h102: pad[7:0] <= wdata;
                12'h103: {pad_hi, pad[9:8]} <= wdata;
                12'h104: rom_last[7:0] <= wdata;
                12'h105: rom_last[15:8] <= wdata;
                12'h106: rom_last[23:16] <= wdata;
                12'h107: {rom_last_hi, rom_last[24]} <= wdata;
                12'h108: if (wdata[0]) begin flush_tgl <= ~flush_tgl; fl_pend <= 1'b1; end
                12'h11C: bios_addr[7:0] <= wdata;
                12'h11D: {bios_addr_hi, bios_addr[13:8]} <= wdata;
                12'h11E: begin bios_we <= 1'b1; bios_data <= wdata; end
                12'h124: rtc_wr[7:0] <= wdata;
                12'h125: rtc_wr[15:8] <= wdata;
                12'h126: rtc_wr[23:16] <= wdata;
                12'h127: rtc_wr[31:24] <= wdata;
                12'h128: begin rtc_sel <= wdata[0]; if (wdata[1]) rtc_we_tgl <= ~rtc_we_tgl; end
                default: ;
            endcase
        end
        if (re) begin
            q <= 8'h00;
            if (page0) begin
                case (off)
                    12'h100: q <= {bk_detect, bk_type, bk_size, bk_auto, has_gpio, has_rtc, run};
                    12'h101: q <= d_q;
                    12'h102: q <= pad[7:0];
                    12'h103: q <= {pad_hi, pad[9:8]};
                    12'h104: q <= rom_last[7:0];
                    12'h105: q <= rom_last[15:8];
                    12'h106: q <= rom_last[23:16];
                    12'h107: q <= {rom_last_hi, rom_last[24]};
                    12'h108: q <= {7'd0, busy_s[1] | fl_pend};
                    12'h10C: q <= m_q[7:0];
                    12'h10D: q <= m_q[15:8];
                    12'h10E: q <= m_q[23:16];
                    12'h10F: q <= m_q[31:24];
                    12'h110: q <= e_q[7:0];
                    12'h111: q <= e_q[15:8];
                    12'h112: q <= e_q[23:16];
                    12'h113: q <= e_q[31:24];
                    12'h114: q <= s_q[7:0];
                    12'h115: q <= s_q[15:8];
                    12'h116: q <= s_q[23:16];
                    12'h117: q <= s_q[31:24];
                    12'h118: q <= w_q[7:0];
                    12'h119: q <= w_q[15:8];
                    12'h11A: q <= w_q[23:16];
                    12'h11B: q <= w_q[31:24];
                    12'h11C: q <= bios_addr[7:0];
                    12'h11D: q <= {bios_addr_hi, bios_addr[13:8]};
                    12'h120: q <= r_q[7:0];
                    12'h121: q <= r_q[15:8];
                    12'h122: q <= r_q[23:16];
                    12'h123: q <= r_q[31:24];
                    12'h124: q <= rtc_wr[7:0];
                    12'h125: q <= rtc_wr[15:8];
                    12'h126: q <= rtc_wr[23:16];
                    12'h127: q <= rtc_wr[31:24];
                    12'h128: q <= {7'd0, rtc_sel};
                    12'h12C: q <= f_q[7:0];
                    12'h12D: q <= f_q[15:8];
                    12'h12E: q <= f_q[23:16];
                    12'h12F: q <= f_q[31:24];
                    12'h130: q <= l_q[7:0];
                    12'h131: q <= {2'd0, l_q[13:8]};
                    12'h134: q <= u_q[7:0];
                    12'h135: q <= u_q[15:8];
                    12'h136: q <= o_q[7:0];
                    12'h137: q <= o_q[15:8];
                    12'h138: q <= v_q;
                    default: q <= 8'h00;
                endcase
            end
        end
    end
endmodule
