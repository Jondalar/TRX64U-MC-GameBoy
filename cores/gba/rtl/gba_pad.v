// SPDX-License-Identifier: GPL-3.0-or-later
// The Game Boy Advance's ten buttons (spec D6). Sources, OR-ed: the app's USB pad (gba_regs PAD, written by the app on every report), and
// the C64's own hardware as the fallback: a joystick in either port gives the D-pad and A, Space = B, key A = L, key S = R, F3 = Select,
// F1 = Start. The joystick and key lines are contract lines (contract/layer2_ports.txt) on sys_clk; the keys are the matrix,
// keys[col*8 + row] = 1 while the key is down, col the CIA port A line, row port B (F1 4, F3 5, A 10, S 13, Space 60; F1, F3 and Space
// as MultiCore's cores/nes/trx/nes_pad.v, which plays on the board). Written for this core, after ../../gameboy/rtl/gb_pad.v.
`timescale 1ns / 1ps
module gba_pad (
    input  wire        clk,                     // the machine's clock
    input  wire [4:0]  joy1,                    // up, down, left, right, fire (1 = pressed), sys_clk
    input  wire [4:0]  joy2,
    input  wire [63:0] keys,                    // sys_clk
    input  wire [9:0]  app,                     // b0 A, b1 B, b2 Select, b3 Start, b4 Up, b5 Down, b6 Left, b7 Right, b8 L, b9 R; cpu_clk
    output wire        a,
    output wire        b,
    output wire        select,
    output wire        start,
    output wire        up,
    output wire        down,
    output wire        left,
    output wire        right,
    output wire        l,
    output wire        r
);
    localparam integer K_F1 = 4, K_F3 = 5, K_A = 10, K_S = 13, K_SPACE = 60;
    wire [4:0] j = joy1 | joy2;
    // in the order of `app`
    wire [9:0] raw = app | {keys[K_S], keys[K_A], j[3], j[2], j[1], j[0], keys[K_F1], keys[K_F3], keys[K_SPACE], j[4]};
    // buttons only: two flip-flops each; a bit a clock late is invisible to a machine that reads its buttons once a frame
    (* ASYNC_REG = "TRUE" *) reg [9:0] s1 = 10'd0, s2 = 10'd0;
    always @(posedge clk) begin
        s1 <= raw;
        s2 <= s1;
    end
    assign {r, l, right, left, down, up, start, select, b, a} = s2;
endmodule
