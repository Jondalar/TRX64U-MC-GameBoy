// SPDX-License-Identifier: GPL-3.0-or-later
// EXAMPLE - owned by this core. Copy, rename and change it to what your core needs; it is not part of the host contract.
//
// Bench models of the three Xilinx primitives a core's own clock module uses (an MMCME2_ADV, a PLLE2_BASE and a BUFG), for the layer2 bench (l2.sh). The
// example takes mclk from the host and has no clock module, so nothing here is instantiated by it: a core that makes its own clock keeps the
// file and the bench builds it. Not the vendor's models: only what such a clock module relies on.
//   MMCME2_ADV: CLKOUT0 = CLKIN1 x CLKFBOUT_MULT_F / DIVCLK_DIVIDE / CLKOUT0_DIVIDE_F, rounded to a whole number of CLKIN1 periods per
//               CLKOUT0 half period (at least one: a CLKOUT0 faster than CLKIN1 / 2 runs at CLKIN1 / 2). LOCKED goes high LOCK_CYCLES CLKIN1 clocks after RST falls and low with RST, as the real one does (its
//               lock takes far longer: the bench only needs the order). CLKOUT0 stands still while RST is high. Only CLKOUT0 runs.
//   PLLE2_BASE: CLKOUTn = CLKIN1 x CLKFBOUT_MULT / DIVCLK_DIVIDE / CLKOUTn_DIVIDE for n = 0..5, each half period rounded to a whole number of CLKIN1
//               half periods (at least one: an output faster than CLKIN1 runs at CLKIN1's rate, and the model says so at time 0). LOCKED and RST as for the MMCME2_ADV; PWRDWN is not modelled. Duty cycle and phase are not modelled.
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
    localparam integer HALF0 = $rtoi(DIVCLK_DIVIDE * CLKOUT0_DIVIDE_F / CLKFBOUT_MULT_F / 2.0 + 0.5);
    localparam integer HALF = (HALF0 < 1) ? 1 : HALF0;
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

module PLLE2_BASE #(
    parameter BANDWIDTH = "OPTIMIZED",
    parameter real CLKIN1_PERIOD = 0.0,
    parameter integer DIVCLK_DIVIDE = 1,
    parameter integer CLKFBOUT_MULT = 5,
    parameter real CLKFBOUT_PHASE = 0.0,
    parameter integer CLKOUT0_DIVIDE = 1,
    parameter integer CLKOUT1_DIVIDE = 1,
    parameter integer CLKOUT2_DIVIDE = 1,
    parameter integer CLKOUT3_DIVIDE = 1,
    parameter integer CLKOUT4_DIVIDE = 1,
    parameter integer CLKOUT5_DIVIDE = 1,
    parameter real CLKOUT0_DUTY_CYCLE = 0.5,
    parameter real CLKOUT1_DUTY_CYCLE = 0.5,
    parameter real CLKOUT2_DUTY_CYCLE = 0.5,
    parameter real CLKOUT3_DUTY_CYCLE = 0.5,
    parameter real CLKOUT4_DUTY_CYCLE = 0.5,
    parameter real CLKOUT5_DUTY_CYCLE = 0.5,
    parameter real CLKOUT0_PHASE = 0.0,
    parameter real CLKOUT1_PHASE = 0.0,
    parameter real CLKOUT2_PHASE = 0.0,
    parameter real CLKOUT3_PHASE = 0.0,
    parameter real CLKOUT4_PHASE = 0.0,
    parameter real CLKOUT5_PHASE = 0.0,
    parameter real REF_JITTER1 = 0.010,
    parameter STARTUP_WAIT = "FALSE"
) (
    input  wire CLKFBIN, CLKIN1, PWRDWN, RST,
    output wire CLKFBOUT,
    output reg  CLKOUT0 = 1'b0, CLKOUT1 = 1'b0, CLKOUT2 = 1'b0, CLKOUT3 = 1'b0, CLKOUT4 = 1'b0, CLKOUT5 = 1'b0,
    output reg  LOCKED = 1'b0
);
    // CLKIN1 half periods in a half period of CLKOUTn: DIVCLK_DIVIDE x CLKOUTn_DIVIDE / CLKFBOUT_MULT, rounded (half_raw), at least 1 (half)
    function integer half_raw(input integer div);
        half_raw = (2 * DIVCLK_DIVIDE * div + CLKFBOUT_MULT) / (2 * CLKFBOUT_MULT);
    endfunction
    function integer half(input integer div);
        half = (half_raw(div) < 1) ? 1 : half_raw(div);
    endfunction
    initial if (half_raw(CLKOUT0_DIVIDE) < 1 || half_raw(CLKOUT1_DIVIDE) < 1 || half_raw(CLKOUT2_DIVIDE) < 1 || half_raw(CLKOUT3_DIVIDE) < 1
                || half_raw(CLKOUT4_DIVIDE) < 1 || half_raw(CLKOUT5_DIVIDE) < 1)
        $display("PLLE2_BASE %m: an output is faster than CLKIN1; this bench model runs it at CLKIN1's rate");
    localparam integer LOCK_CYCLES = 200;
    integer lock_n = 0, n0 = 0, n1 = 0, n2 = 0, n3 = 0, n4 = 0, n5 = 0;
    assign CLKFBOUT = 1'b0;
    always @(posedge CLKIN1 or negedge CLKIN1 or posedge RST) begin
        if (RST) begin
            lock_n <= 0; LOCKED <= 1'b0;
            n0 <= 0; n1 <= 0; n2 <= 0; n3 <= 0; n4 <= 0; n5 <= 0;
            CLKOUT0 <= 1'b0; CLKOUT1 <= 1'b0; CLKOUT2 <= 1'b0; CLKOUT3 <= 1'b0; CLKOUT4 <= 1'b0; CLKOUT5 <= 1'b0;
        end else begin
            if (CLKIN1 === 1'b1) begin
                if (lock_n < LOCK_CYCLES) lock_n <= lock_n + 1; else LOCKED <= 1'b1;
            end
            if (n0 == half(CLKOUT0_DIVIDE) - 1) begin n0 <= 0; CLKOUT0 <= ~CLKOUT0; end else n0 <= n0 + 1;
            if (n1 == half(CLKOUT1_DIVIDE) - 1) begin n1 <= 0; CLKOUT1 <= ~CLKOUT1; end else n1 <= n1 + 1;
            if (n2 == half(CLKOUT2_DIVIDE) - 1) begin n2 <= 0; CLKOUT2 <= ~CLKOUT2; end else n2 <= n2 + 1;
            if (n3 == half(CLKOUT3_DIVIDE) - 1) begin n3 <= 0; CLKOUT3 <= ~CLKOUT3; end else n3 <= n3 + 1;
            if (n4 == half(CLKOUT4_DIVIDE) - 1) begin n4 <= 0; CLKOUT4 <= ~CLKOUT4; end else n4 <= n4 + 1;
            if (n5 == half(CLKOUT5_DIVIDE) - 1) begin n5 <= 0; CLKOUT5 <= ~CLKOUT5; end else n5 <= n5 + 1;
        end
    end
endmodule
