// SPDX-License-Identifier: GPL-3.0-or-later
// The core's raw clock: the free fifth MMCM of the XC7A50T (the host uses four) from cpu_clk (100 MHz). 100 MHz x 31.625 / 4 / 42.875 =
// 18.440233 MHz (VCO 790.6 MHz, phase detector 25 MHz), 9.9 % above the Game Boy Advance's 16.777216 MHz: the machine takes only the clocks its
// pacing grants (chisel/src/trx/TrxGba.scala) and catches up with the spare ones after a memory held it (spec docs/specs/gba.md G13).
// chisel/generate.sh reads the three factors from here for the pacing's rate. `aud_clk`: the same clock through a BUFGCE, passing an edge only
// while `aud_ce` is high (layer2: in the clock after the machine advanced), the audio filter's clock. No phase relation to cpu_clk is needed:
// every crossing is synchronised, cores/gba/gba.xdc makes the clock asynchronous to all others. Written for this core.
`timescale 1ns / 1ps
module gba_clk (
    input  wire cpu_clk,
    input  wire rst,                            // resets the MMCM (asynchronous)
    input  wire aud_ce,                         // gba_clk: the next edge reaches aud_clk
    output wire gba_clk,
    output wire aud_clk,
    output wire locked
);
    wire fb, clk0;
    MMCME2_ADV #(
        .BANDWIDTH("OPTIMIZED"),
        .COMPENSATION("INTERNAL"),
        .CLKIN1_PERIOD(10.000),
        .DIVCLK_DIVIDE(4),
        .CLKFBOUT_MULT_F(31.625),
        .CLKFBOUT_PHASE(0.000),
        .CLKOUT0_DIVIDE_F(42.875),
        .CLKOUT0_PHASE(0.000),
        .CLKOUT0_DUTY_CYCLE(0.500),
        .STARTUP_WAIT("FALSE")
    ) gba_mmcm (
        .CLKIN1(cpu_clk), .CLKIN2(1'b0), .CLKINSEL(1'b1),
        .CLKFBIN(fb), .CLKFBOUT(fb), .CLKFBOUTB(),
        .CLKOUT0(clk0), .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(),
        .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .DADDR(7'd0), .DCLK(1'b0), .DEN(1'b0), .DI(16'd0), .DWE(1'b0), .DO(), .DRDY(),
        .PSCLK(1'b0), .PSEN(1'b0), .PSINCDEC(1'b0), .PSDONE(),
        .LOCKED(locked), .CLKINSTOPPED(), .CLKFBSTOPPED(), .PWRDWN(1'b0), .RST(rst)
    );
    BUFG gba_bufg (.I(clk0), .O(gba_clk));
    BUFGCE aud_bufg (.I(clk0), .CE(aud_ce), .O(aud_clk));
endmodule
