// SPDX-License-Identifier: GPL-3.0-or-later
// The Game Boy Advance's picture as the dot stream of blocks/ddt/ddt_pixw.v. Written for this core, after ../../gameboy/rtl/gb_video.v.
//
// Game Bub's PPU gives a pixel strobe (`valid`, 240 a line, a pixel every 4 clocks while the machine runs) and hblank/vblank as levels
// (hblank from tick 1007 of 1232, vblank on lines 160-227). ddt_pixw moves only on `dotst`, starts a row at a dot without hblank after
// one with it, and a frame at a dot without vblank after one with it; every dot without hblank inside a row is a pixel. So the stream here
// has two kinds of dot: a pixel (hblank 0, vblank 0) and an event on a rising edge of hblank or vblank (hblank 1, vblank = the level). An
// event and a pixel in the same clock: the pixel goes first, the event one clock later.
//
// While the machine is held in reset (no cartridge yet, a new one loading) the screen is one frame of `blank`, drawn at once; the picture
// comes back with the first vblank after the machine runs. Colour: the PPU's 15-bit BGR as RGB565, the green's low bit copied.
`timescale 1ns / 1ps
module gba_video (
    input  wire         clk,                    // the machine's clock
    input  wire         rst,
    input  wire         machine_rst,            // the machine is held in reset
    input  wire         enable,                 // the machine's clock enable
    input  wire         valid,
    input  wire [14:0]  pixel,
    input  wire         hblank,
    input  wire         vblank,
    input  wire [15:0]  blank,                  // quasi-static
    output reg          dotst = 1'b0,
    output reg  [15:0]  rgb565 = 16'd0,
    output reg          hb = 1'b1,
    output reg          vb = 1'b1
);
    wire [4:0] r = pixel[4:0], g = pixel[9:5], b = pixel[14:10];
    wire [15:0] colour = {r, g, g[4], b};

    reg  hb_d = 1'b0, vb_d = 1'b0;
    reg  pend = 1'b0, pend_v = 1'b0;            // an edge event waits behind a pixel
    reg  disp_off = 1'b1;
    reg  off_start = 1'b1, off_done = 1'b0, off_ph = 1'b0;
    reg  [7:0] vx = 8'd0, vy = 8'd0;

    always @(posedge clk) begin
        dotst <= 1'b0;
        hb_d <= hblank; vb_d <= vblank;
        if (disp_off) begin
            // one frame of `blank`, a dot every other clock: an event with vblank, 160 rows of 240 pixels and an event each, an event
            // with vblank at the end
            off_ph <= ~off_ph;
            if (off_ph && !off_done) begin
                dotst <= 1'b1;
                rgb565 <= blank;
                if (off_start) begin
                    hb <= 1'b1; vb <= 1'b1; off_start <= 1'b0;
                end else if (vy == 8'd160) begin
                    hb <= 1'b1; vb <= 1'b1; off_done <= 1'b1;
                end else if (vx == 8'd240) begin
                    hb <= 1'b1; vb <= 1'b0; vx <= 8'd0; vy <= vy + 8'd1;
                end else begin
                    hb <= 1'b0; vb <= 1'b0; vx <= vx + 8'd1;
                end
            end
            // back to the picture at the first vblank of a running machine (at a frame's end: the next pixel starts frame and row)
            if (!machine_rst && enable && vblank && off_done) begin
                disp_off <= 1'b0;
                pend <= 1'b0;
            end
        end else if (machine_rst) begin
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
