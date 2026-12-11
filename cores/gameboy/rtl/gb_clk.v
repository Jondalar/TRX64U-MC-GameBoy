// SPDX-License-Identifier: GPL-3.0-or-later
// The machine's clock: the free fifth MMCM of the XC7A50T (the host uses four) from cpu_clk (100 MHz). 100 MHz x 58.5 / 7 / 99.625 =
// 8.388600 MHz, 0.9 ppm below the Game Boy's 8.388608 MHz (VCO 835.7 MHz, phase detector 14.3 MHz). No phase relation to cpu_clk is
// needed: every crossing is synchronised, cores/gameboy/gameboy.xdc makes the clock asynchronous to all others. Written for this core.
`timescale 1ns / 1ps
module gb_clk (
    input  wire cpu_clk,
    input  wire rst,                            // resets the MMCM (asynchronous)
    output wire gb_clk,
    output wire locked
);
    wire fb, clk0;
    MMCME2_ADV #(
        .BANDWIDTH("OPTIMIZED"),
        .COMPENSATION("INTERNAL"),
        .CLKIN1_PERIOD(10.000),
        .DIVCLK_DIVIDE(7),
        .CLKFBOUT_MULT_F(58.500),
        .CLKFBOUT_PHASE(0.000),
        .CLKOUT0_DIVIDE_F(99.625),
        .CLKOUT0_PHASE(0.000),
        .CLKOUT0_DUTY_CYCLE(0.500),
        .STARTUP_WAIT("FALSE")
    ) gb_mmcm (
        .CLKIN1(cpu_clk), .CLKIN2(1'b0), .CLKINSEL(1'b1),
        .CLKFBIN(fb), .CLKFBOUT(fb), .CLKFBOUTB(),
        .CLKOUT0(clk0), .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(),
        .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .DADDR(7'd0), .DCLK(1'b0), .DEN(1'b0), .DI(16'd0), .DWE(1'b0), .DO(), .DRDY(),
        .PSCLK(1'b0), .PSEN(1'b0), .PSINCDEC(1'b0), .PSDONE(),
        .LOCKED(locked), .CLKINSTOPPED(), .CLKFBSTOPPED(), .PWRDWN(1'b0), .RST(rst)
    );
    BUFG gb_bufg (.I(clk0), .O(gb_clk));
endmodule
