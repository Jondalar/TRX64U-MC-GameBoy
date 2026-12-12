// SPDX-License-Identifier: CERN-OHL-S-2.0
// Bench models of the two Xilinx primitives the cores' clock modules use (rtl/gb_clk.v, ../../gba/rtl/gba_clk.v), for the layer2 bench
// (sim/run.sh l2). Not the vendor's models: only what the cores rely on.
//   MMCME2_ADV: CLKOUT0 = CLKIN1 x CLKFBOUT_MULT_F / DIVCLK_DIVIDE / CLKOUT0_DIVIDE_F on average: each edge falls on a CLKIN1 edge
//               (jitter of one CLKIN1 period), the half periods summed exactly, so a rate the core derives from it (the GBA's pacing, its
//               sound FIFO against the host's frames) holds as on the board. LOCKED goes
//               high LOCK_CYCLES CLKIN1 clocks after RST falls and low with RST, as the real one does (its lock takes far longer: the bench
//               only needs the order). CLKOUT0 stands still while RST is high.
//   BUFG: a wire.
//   BUFGCE: the edges of I whose clock before had CE high (CE taken while I is low), as the real one gates without glitches.
`timescale 1ns / 1ps
module MMCME2_ADV #(
    parameter BANDWIDTH = "OPTIMIZED",
    parameter COMPENSATION = "ZHOLD",
    parameter real CLKIN1_PERIOD = 10.0,
    parameter integer DIVCLK_DIVIDE = 1,
    parameter real CLKFBOUT_MULT_F = 5.0,
    parameter real CLKFBOUT_PHASE = 0.0,
    parameter real CLKOUT0_DIVIDE_F = 1.0,
    parameter real CLKOUT0_PHASE = 0.0,
    parameter real CLKOUT0_DUTY_CYCLE = 0.5,
    parameter STARTUP_WAIT = "FALSE"
) (
    input  wire CLKIN1, CLKIN2, CLKINSEL, CLKFBIN, RST, PWRDWN,
    output wire CLKFBOUT, CLKFBOUTB,
    output reg  CLKOUT0 = 1'b0,
    output wire CLKOUT0B, CLKOUT1, CLKOUT1B, CLKOUT2, CLKOUT2B, CLKOUT3, CLKOUT3B, CLKOUT4, CLKOUT5, CLKOUT6,
    input  wire [6:0]  DADDR,
    input  wire DCLK, DEN, DWE,
    input  wire [15:0] DI,
    output wire [15:0] DO,
    output wire DRDY,
    input  wire PSCLK, PSEN, PSINCDEC,
    output wire PSDONE,
    output reg  LOCKED = 1'b0,
    output wire CLKINSTOPPED, CLKFBSTOPPED
);
    // CLKIN1 periods per CLKOUT0 half period, in 1/2^16: the phase counts CLKIN1 periods in those units
    localparam integer HALF16 = $rtoi(DIVCLK_DIVIDE * CLKOUT0_DIVIDE_F / CLKFBOUT_MULT_F / 2.0 * 65536.0 + 0.5);
    localparam integer LOCK_CYCLES = 200;
    integer lock_n = 0;
    reg [31:0] ph = 32'd0;
    always @(posedge CLKIN1 or posedge RST) begin
        if (RST) begin
            ph <= 32'd0; lock_n <= 0; LOCKED <= 1'b0; CLKOUT0 <= 1'b0;
        end else begin
            if (lock_n < LOCK_CYCLES) lock_n <= lock_n + 1; else LOCKED <= 1'b1;
            if (ph + 32'd65536 >= HALF16) begin ph <= ph + 32'd65536 - HALF16; CLKOUT0 <= ~CLKOUT0; end
            else ph <= ph + 32'd65536;
        end
    end
    assign CLKFBOUT = 1'b0;  assign CLKFBOUTB = 1'b1;
    assign CLKOUT0B = ~CLKOUT0;
    assign {CLKOUT1, CLKOUT1B, CLKOUT2, CLKOUT2B, CLKOUT3, CLKOUT3B, CLKOUT4, CLKOUT5, CLKOUT6} = 9'd0;
    assign DO = 16'd0;  assign DRDY = 1'b0;  assign PSDONE = 1'b0;
    assign CLKINSTOPPED = 1'b0;  assign CLKFBSTOPPED = 1'b0;
endmodule

module BUFG (input wire I, output wire O);
    assign O = I;
endmodule
module BUFGCE (input wire I, input wire CE, output wire O);
    reg ce_l = 1'b0;
    always @(negedge I) ce_l <= CE;
    assign O = I & ce_l;
endmodule
