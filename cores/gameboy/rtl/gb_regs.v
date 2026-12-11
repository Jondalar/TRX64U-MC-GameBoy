// SPDX-License-Identifier: GPL-3.0-or-later
// The Game Boy core's own registers, page 0 offsets 0x100-0x17F of the app's window (0x101A0000, app/gateware.toml block "gb"), beside
// rtl/ddt_regs.v (which reads 0 there). Same bus timing as ddt_regs: the read data is registered one clock after `re`; the caller
// ORs `rdata` with ddt_regs' and takes ddt_regs' `ack`. Written for this core.
//
//   100 CTRL      RW  b0 run (0: the machine is held in reset; the app sets it after the cartridge image is in the DDR2),
//                     b1 Game Boy Color mode, b2 cartridge RAM, b3 cartridge clock (MBC3), b6:4 mapper (0 none, 1 MBC1, 2 MBC2, 3 MBC3, 4 MBC5)
//   101 VIDEO     RW  b0 colour correction of Game Boy Color colours (1, the default) or the raw colours (0)
//   102 PAD       RW  the app's USB pad, 1 = pressed: b0 A, b1 B, b2 Select, b3 Start, b4 Up, b5 Down, b6 Left, b7 Right (the SDK's pad library
//                     writes 16 bits, 102 then 103; 103 holds no button and is ignored)
//   104 ROM_BASE  RW  DDR2 byte address of the ROM image (16-byte aligned), default 0x01000000
//   108 ROM_MASK  RW  ROM image size - 1 (a power of two - 1, 23 bits), default 0x7FFF
//   10C RAM_BASE  RW  DDR2 byte address of the cartridge RAM image, default 0x01800000
//   110 RAM_MASK  RW  cartridge RAM size - 1 (17 bits), default 0x1FFF
//   114 CACHE     W   b0 = 1: forget every cached line (after a new image); R b0 busy (the sweep is running)
//   118 MISSES    R   cache lines fetched from the DDR2 since power-up
//   11C RAM_WRITES R  cartridge RAM writes since power-up (the app saves the RAM when this moves)
//   120 STALLS    R   machine clocks held for the cartridge memory since power-up
//   124 BOOT_ADDR RW  12 bit, the next boot ROM byte BOOT_DATA writes (0-255 DMG, 256-2559 CGB)
//   126 BOOT_DATA W   writes the byte at BOOT_ADDR, then BOOT_ADDR + 1
//   128 RTC       R   the MBC3 clock selected by RTC_CMD b0: 128 seconds, 129 minutes, 12A hours, 12B days[7:0], 12C b0 days[8], b6 halt,
//                     b7 day overflow
//   130 RTC_W     RW  the same five bytes, the state RTC_CMD b1 writes
//   135 RTC_CMD   RW  b0 latched state (1) or running state (0); W b1 = 1: copy RTC_W into the selected state
//   136 PC        R   the CPU's program counter (16 bit, for diagnosis)
//   140 DMG_PAL   RW  16 x RGB565 (little endian), the colour of {isBg, palette, shade}; shade 3 is white (Game Bub's dmgColor)
//   160 OFF_COLOUR RW RGB565, the black-and-white LCD's colour while it is off
`timescale 1ns / 1ps
module gb_regs (
    input  wire         clk,                    // cpu_clk
    input  wire         we,
    input  wire         re,
    input  wire [16:0]  addr,
    input  wire [7:0]   wdata,
    output wire [7:0]   rdata,
    // to the machine (quasi-static: the app writes them while the machine is held in reset)
    output reg          run = 1'b0,
    output reg          cgb = 1'b0,
    output reg          has_ram = 1'b0,
    output reg          has_rtc = 1'b0,
    output reg  [2:0]   mbc = 3'd0,
    output reg          correct = 1'b1,
    output reg  [7:0]   pad = 8'd0,
    output reg  [31:0]  rom_base = 32'h01000000,
    output reg  [22:0]  rom_mask = 23'h7FFF,
    output reg  [31:0]  ram_base = 32'h01800000,
    output reg  [16:0]  ram_mask = 17'h1FFF,
    output reg          flush_tgl = 1'b0,       // toggles on a CACHE write with b0
    input  wire         cache_busy,             // other clock: synchronised here
    input  wire [31:0]  misses,                 // other clocks: a value counts when two samples in a row agree
    input  wire [31:0]  ram_writes,
    input  wire [31:0]  stalls,
    input  wire [15:0]  pc,
    output reg          boot_we = 1'b0,
    output reg  [11:0]  boot_addr = 12'd0,
    output reg  [7:0]   boot_data = 8'd0,
    input  wire [39:0]  rtc_rd,                 // {b7 overflow, b6 halt, 5'b0, days[8], days[7:0], hours, minutes, seconds} as RTC above
    output reg  [39:0]  rtc_wr = 40'd0,
    output reg          rtc_latch = 1'b0,
    output reg          rtc_we_tgl = 1'b0,      // toggles on an RTC_CMD write with b1
    output wire [255:0] dmg_pal,                // entry i at [16*i +: 16]
    output reg  [15:0]  off_colour = 16'hFFFF
);
    wire        page0 = ~addr[16] & (addr[15:12] == 4'h0);
    reg  [7:0]  pad_hi = 8'd0, rom_mask_hi = 8'd0, ram_mask_hi = 8'd0;   // written and read back, no function (the registers are 16 / 32 bits wide)
    wire [11:0] off = addr[11:0];

    // the grey palette as the reset value: shade 0 black, 1 0x52AA, 2 0xAD55, 3 white, the same for background and both sprite palettes
    localparam [63:0] GREY4 = 64'hFFFF_AD55_52AA_0000;
    reg [255:0] pal = {GREY4, GREY4, GREY4, GREY4};
    assign dmg_pal = pal;

    // other clocks to this one
    (* ASYNC_REG = "TRUE" *) reg [1:0] busy_s = 2'b11;
    // busy from the CACHE write on: the cache's own busy arrives a few clocks later through two clock crossings, and an app that
    // reads in between must not see 0 (the l2 bench with the host's register stages read 0, then 1)
    reg        fl_pend = 1'b0;
    reg [31:0] m_a = 0, m_b = 0, m_q = 0, w_a = 0, w_b = 0, w_q = 0, s_a = 0, s_b = 0, s_q = 0;
    reg [15:0] p_a = 0, p_b = 0, p_q = 0;
    reg [39:0] r_a = 0, r_b = 0, r_q = 0;
    reg [7:0]  q = 8'd0;
    assign rdata = q;

    always @(posedge clk) begin
        busy_s <= {busy_s[0], cache_busy};
        if (busy_s[1]) fl_pend <= 1'b0;
        m_a <= misses;     m_b <= m_a; if (m_a == m_b) m_q <= m_b;
        w_a <= ram_writes; w_b <= w_a; if (w_a == w_b) w_q <= w_b;
        s_a <= stalls;     s_b <= s_a; if (s_a == s_b) s_q <= s_b;
        p_a <= pc;         p_b <= p_a; if (p_a == p_b) p_q <= p_b;
        r_a <= rtc_rd;     r_b <= r_a; if (r_a == r_b) r_q <= r_b;
        boot_we <= 1'b0;

        if (we && page0 && off[11:5] == 7'h0A)                         // 0x140-0x15F: the palette
            pal[8 * off[4:0] +: 8] <= wdata;
        else if (we && page0) begin
            case (off)
                12'h100: {mbc, has_rtc, has_ram, cgb, run} <= {wdata[6:4], wdata[3], wdata[2], wdata[1], wdata[0]};
                12'h101: correct <= wdata[0];
                12'h102: pad <= wdata;
                12'h103: pad_hi <= wdata;
                12'h104: rom_base[7:0] <= wdata;
                12'h105: rom_base[15:8] <= wdata;
                12'h106: rom_base[23:16] <= wdata;
                12'h107: rom_base[31:24] <= wdata;
                12'h108: rom_mask[7:0] <= wdata;
                12'h109: rom_mask[15:8] <= wdata;
                12'h10A: rom_mask[22:16] <= wdata[6:0];
                12'h10B: rom_mask_hi <= wdata;
                12'h10C: ram_base[7:0] <= wdata;
                12'h10D: ram_base[15:8] <= wdata;
                12'h10E: ram_base[23:16] <= wdata;
                12'h10F: ram_base[31:24] <= wdata;
                12'h110: ram_mask[7:0] <= wdata;
                12'h111: ram_mask[15:8] <= wdata;
                12'h112: ram_mask[16] <= wdata[0];
                12'h113: ram_mask_hi <= wdata;
                12'h114: if (wdata[0]) begin flush_tgl <= ~flush_tgl; fl_pend <= 1'b1; end
                12'h124: boot_addr[7:0] <= wdata;
                12'h125: boot_addr[11:8] <= wdata[3:0];
                12'h126: begin boot_we <= 1'b1; boot_data <= wdata; end
                12'h130: rtc_wr[7:0] <= wdata;
                12'h131: rtc_wr[15:8] <= wdata;
                12'h132: rtc_wr[23:16] <= wdata;
                12'h133: rtc_wr[31:24] <= wdata;
                12'h134: rtc_wr[39:32] <= wdata;
                12'h135: begin rtc_latch <= wdata[0]; if (wdata[1]) rtc_we_tgl <= ~rtc_we_tgl; end
                12'h160: off_colour[7:0] <= wdata;
                12'h161: off_colour[15:8] <= wdata;
                default: ;
            endcase
        end
        if (boot_we) boot_addr <= boot_addr + 12'd1;

        q <= 8'h00;
        if (page0 && off[11:5] == 7'h0A)
            q <= pal[8 * off[4:0] +: 8];
        else if (page0) begin
            case (off)
                12'h100: q <= {1'b0, mbc, has_rtc, has_ram, cgb, run};
                12'h101: q <= {7'd0, correct};
                12'h102: q <= pad;
                12'h103: q <= pad_hi;
                12'h104: q <= rom_base[7:0];
                12'h105: q <= rom_base[15:8];
                12'h106: q <= rom_base[23:16];
                12'h107: q <= rom_base[31:24];
                12'h108: q <= rom_mask[7:0];
                12'h109: q <= rom_mask[15:8];
                12'h10A: q <= {1'b0, rom_mask[22:16]};
                12'h10B: q <= rom_mask_hi;
                12'h10C: q <= ram_base[7:0];
                12'h10D: q <= ram_base[15:8];
                12'h10E: q <= ram_base[23:16];
                12'h10F: q <= ram_base[31:24];
                12'h110: q <= ram_mask[7:0];
                12'h111: q <= ram_mask[15:8];
                12'h112: q <= {7'd0, ram_mask[16]};
                12'h113: q <= ram_mask_hi;
                12'h114: q <= {7'd0, busy_s[1] | fl_pend};
                12'h118: q <= m_q[7:0];
                12'h119: q <= m_q[15:8];
                12'h11A: q <= m_q[23:16];
                12'h11B: q <= m_q[31:24];
                12'h11C: q <= w_q[7:0];
                12'h11D: q <= w_q[15:8];
                12'h11E: q <= w_q[23:16];
                12'h11F: q <= w_q[31:24];
                12'h120: q <= s_q[7:0];
                12'h121: q <= s_q[15:8];
                12'h122: q <= s_q[23:16];
                12'h123: q <= s_q[31:24];
                12'h124: q <= boot_addr[7:0];
                12'h125: q <= {4'd0, boot_addr[11:8]};
                12'h128: q <= r_q[7:0];
                12'h129: q <= r_q[15:8];
                12'h12A: q <= r_q[23:16];
                12'h12B: q <= r_q[31:24];
                12'h12C: q <= r_q[39:32];
                12'h130: q <= rtc_wr[7:0];
                12'h131: q <= rtc_wr[15:8];
                12'h132: q <= rtc_wr[23:16];
                12'h133: q <= rtc_wr[31:24];
                12'h134: q <= rtc_wr[39:32];
                12'h135: q <= {7'd0, rtc_latch};
                12'h136: q <= p_q[7:0];
                12'h137: q <= p_q[15:8];
                12'h160: q <= off_colour[7:0];
                12'h161: q <= off_colour[15:8];
                default: ;
            endcase
        end
    end
endmodule
