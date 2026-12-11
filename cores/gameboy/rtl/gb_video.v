// SPDX-License-Identifier: GPL-3.0-or-later
// The Game Boy's picture as the dot stream of blocks/ddt/ddt_pixw.v. Written for this core.
//
// Game Bub's PPU gives a pixel strobe (`valid`, 160 a line, not at fixed dot positions) and hblank/vblank as levels. ddt_pixw moves only on
// `dotst`, starts a row at a dot without hblank after one with it, and a frame at a dot without vblank after one with it; every dot
// without hblank inside a row is a pixel. So the stream here has two kinds of dot: a pixel (hblank 0, vblank 0) and an event on a rising
// edge of hblank or vblank (hblank 1, vblank = the level). The first pixel of line 0 then starts frame and row, every other first pixel
// a row. An event and a pixel in the same clock: the pixel goes first, the event one clock later.
//
// LCD off: as Game Bub's HandheldGameboy.scala, one frame of the off colour (white in colour mode, `off_colour` in black-and-white mode)
// is drawn at once, and the picture comes back after the next vblank with the LCD on. While the machine is held in reset the LCD
// counts as off, so the screen is the off colour until a game runs.
//
// Colour mode: 15-bit BGR from the PPU, raw or corrected. The correction is higan's (byuu), also Gambatte's: R = 26r + 4g + 2b,
// G = 24g + 8b, B = 6r + 4g + 22b, each limited to 960 and divided by 4, on the 5-bit components; shifts and adds, no table.
// Black-and-white mode: `dmg_pal` holds the RGB565 colour of each {isBg, palette, shade}.
`timescale 1ns / 1ps
module gb_video (
    input  wire         clk,                    // the machine's clock
    input  wire         rst,
    input  wire         machine_rst,            // the machine is held in reset: the LCD counts as off
    input  wire         enable,                 // the machine's clock enable
    input  wire         valid,
    input  wire [14:0]  pixel,
    input  wire         hblank,
    input  wire         vblank,
    input  wire         lcd_on,
    input  wire [3:0]   dmg_color,              // {isBg, palette, shade}
    input  wire         cgb,                    // quasi-static
    input  wire         correct,                // quasi-static (other clock: a change shows from the next pixels on)
    input  wire [255:0] dmg_pal,                // quasi-static
    input  wire [15:0]  off_colour,             // quasi-static
    output reg          dotst = 1'b0,
    output reg  [15:0]  rgb565 = 16'd0,
    output reg          hb = 1'b1,
    output reg          vb = 1'b1
);
    // ---- the colour of a pixel (combinational)
    wire [4:0] r = pixel[4:0], g = pixel[9:5], b = pixel[14:10];
    wire [10:0] cr = {r, 4'd0} + {r, 3'd0} + {r, 1'b0} + {g, 2'd0} + {b, 1'b0};        // 26r + 4g + 2b
    wire [10:0] cg = {g, 4'd0} + {g, 3'd0} + {b, 3'd0};                                // 24g + 8b
    wire [10:0] cb = {r, 2'd0} + {r, 1'b0} + {g, 2'd0} + {b, 4'd0} + {b, 2'd0} + {b, 1'b0}; // 6r + 4g + 22b
    wire [7:0] r8 = (cr > 11'd960) ? 8'd240 : cr[9:2];
    wire [7:0] g8 = (cg > 11'd960) ? 8'd240 : cg[9:2];
    wire [7:0] b8 = (cb > 11'd960) ? 8'd240 : cb[9:2];
    wire [15:0] c_raw = {r, g, g[4], b};
    wire [15:0] c_cor = {r8[7:3], g8[7:2], b8[7:3]};
    wire [15:0] c_dmg = dmg_pal[16 * dmg_color +: 16];
    wire [15:0] colour = cgb ? (correct ? c_cor : c_raw) : c_dmg;
    wire [15:0] blank = cgb ? 16'hFFFF : off_colour;

    // ---- the stream
    wire lcd = lcd_on & ~machine_rst;
    reg  hb_d = 1'b0, vb_d = 1'b0;
    reg  pend = 1'b0, pend_v = 1'b0;            // an edge event waits behind a pixel
    reg  disp_off = 1'b1;
    reg  off_start = 1'b1, off_done = 1'b0, off_ph = 1'b0;
    reg  [7:0] vx = 8'd0, vy = 8'd0;

    always @(posedge clk) begin
        dotst <= 1'b0;
        hb_d <= hblank; vb_d <= vblank;
        if (disp_off) begin
            // one frame of the off colour, a dot every other clock: an event with vblank, 144 rows of 160 pixels and an event each,
            // an event with vblank at the end
            off_ph <= ~off_ph;
            if (off_ph && !off_done) begin
                dotst <= 1'b1;
                rgb565 <= blank;
                if (off_start) begin
                    hb <= 1'b1; vb <= 1'b1; off_start <= 1'b0;
                end else if (vy == 8'd144) begin
                    hb <= 1'b1; vb <= 1'b1; off_done <= 1'b1;
                end else if (vx == 8'd160) begin
                    hb <= 1'b1; vb <= 1'b0; vx <= 8'd0; vy <= vy + 8'd1;
                end else begin
                    hb <= 1'b0; vb <= 1'b0; vx <= vx + 8'd1;
                end
            end
            // the picture comes back after the next vblank with the LCD on (at a frame's end: the next pixel starts frame and row)
            if (lcd && vblank && off_done) begin
                disp_off <= 1'b0;
                pend <= 1'b0;
            end
        end else if ((enable || machine_rst) && !lcd) begin
            disp_off <= 1'b1; off_start <= 1'b1; off_done <= 1'b0; vx <= 8'd0; vy <= 8'd0;
        end else begin
            if (valid && enable) begin
                dotst <= 1'b1; hb <= 1'b0; vb <= 1'b0; rgb565 <= colour;
                if ((hblank && !hb_d) || (vblank && !vb_d)) begin pend <= 1'b1; pend_v <= vblank; end
            end else if (pend || (hblank && !hb_d) || (vblank && !vb_d)) begin
                dotst <= 1'b1; hb <= 1'b1; vb <= pend ? (pend_v | vblank) : vblank;
                pend <= 1'b0;
            end
        end
        if (rst) begin
            disp_off <= 1'b1; off_start <= 1'b1; off_done <= 1'b0; vx <= 8'd0; vy <= 8'd0; pend <= 1'b0; dotst <= 1'b0;
        end
    end
endmodule
