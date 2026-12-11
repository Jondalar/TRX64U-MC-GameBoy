// SPDX-License-Identifier: CERN-OHL-S-2.0
// Bench models of the two Xilinx primitives the cores' clock modules use (rtl/gb_clk.v, ../../gba/rtl/gba_clk.v), for the layer2 bench
// (sim/run.sh l2). Not the vendor's models: only what the cores rely on.
//   MMCME2_ADV: CLKOUT0 = CLKIN1 x CLKFBOUT_MULT_F / DIVCLK_DIVIDE / CLKOUT0_DIVIDE_F, rounded to a whole number of CLKIN1 half periods per
//               CLKOUT0 half period (gb_clk: 100 MHz / 12 = 8.33 MHz for 8.3886; gba_clk: 100 MHz / 6 = 16.67 MHz for 16.777). LOCKED goes
//               high LOCK_CYCLES CLKIN1 clocks after RST falls and low with RST, as the real one does (its lock takes far longer: the bench
//               only needs the order). CLKOUT0 stands still while RST is high.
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
