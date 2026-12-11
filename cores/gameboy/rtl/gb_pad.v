// SPDX-License-Identifier: GPL-3.0-or-later
// The Game Boy's buttons (spec D8). Sources, OR-ed: the app's USB pad (gb_regs PAD, written by the app on every report), and the C64's own
// hardware as the fallback: a joystick in either port gives the D-pad and A, Space = B, F3 = Select, F1 = Start. The joystick and key lines
// are contract lines (contract/layer2_ports.txt) on sys_clk; the keys are the matrix, keys[col*8 + row] = 1 while the key is down (the same
// indices as MultiCore's cores/nes/trx/nes_pad.v, which plays on the board). Written for this core.
`timescale 1ns / 1ps
module gb_pad (
    input  wire        clk,                     // the machine's clock
    input  wire [4:0]  joy1,                    // up, down, left, right, fire (1 = pressed), sys_clk
    input  wire [4:0]  joy2,
    input  wire [63:0] keys,                    // sys_clk
    input  wire [7:0]  app,                     // b0 A, b1 B, b2 Select, b3 Start, b4 Up, b5 Down, b6 Left, b7 Right; cpu_clk
    output wire        a,
    output wire        b,
    output wire        select,
    output wire        start,
    output wire        up,
    output wire        down,
    output wire        left,
    output wire        right
);
    localparam integer K_F1 = 4, K_F3 = 5, K_SPACE = 60;
    wire [4:0] j = joy1 | joy2;
    // in the order of `app`
    wire [7:0] raw = app | {j[3], j[2], j[1], j[0], keys[K_F1], keys[K_F3], keys[K_SPACE], j[4]};
    // buttons only: two flip-flops each; a bit a clock late is invisible to a machine that reads its buttons once a frame
    (* ASYNC_REG = "TRUE" *) reg [7:0] s1 = 8'd0, s2 = 8'd0;
    always @(posedge clk) begin
        s1 <= raw;
        s2 <= s1;
    end
    assign {right, left, down, up, start, select, b, a} = s2;
endmodule
