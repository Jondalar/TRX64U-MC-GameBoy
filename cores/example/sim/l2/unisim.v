// SPDX-License-Identifier: GPL-3.0-or-later
// EXAMPLE - owned by this core. Copy, rename and change it to what your core needs; it is not part of the host contract.
//
// Bench models of the two Xilinx primitives a core's own clock module uses (an MMCME2_ADV and a BUFG), for the layer2 bench (l2.sh). The
// example takes mclk from the host and has no clock module, so nothing here is instantiated by it: a core that makes its own clock keeps the
// file and the bench builds it. Not the vendor's models: only what such a clock module relies on.
//   MMCME2_ADV: CLKOUT0 = CLKIN1 x CLKFBOUT_MULT_F / DIVCLK_DIVIDE / CLKOUT0_DIVIDE_F, rounded to a whole number of CLKIN1 half periods per
//               CLKOUT0 half period. LOCKED goes high LOCK_CYCLES CLKIN1 clocks after RST falls and low with RST, as the real one does (its
//               lock takes far longer: the bench only needs the order). CLKOUT0 stands still while RST is high. Only CLKOUT0 runs.
//   BUFG: a wire.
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
    localparam integer HALF = $rtoi(DIVCLK_DIVIDE * CLKOUT0_DIVIDE_F / CLKFBOUT_MULT_F / 2.0 + 0.5);
    localparam integer LOCK_CYCLES = 200;
    integer n = 0, lock_n = 0;
    always @(posedge CLKIN1 or posedge RST) begin
        if (RST) begin
            n <= 0; lock_n <= 0; LOCKED <= 1'b0; CLKOUT0 <= 1'b0;
        end else begin
            if (lock_n < LOCK_CYCLES) lock_n <= lock_n + 1; else LOCKED <= 1'b1;
            if (n == HALF - 1) begin n <= 0; CLKOUT0 <= ~CLKOUT0; end else n <= n + 1;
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
