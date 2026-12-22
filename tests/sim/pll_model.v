// SPDX-License-Identifier: GPL-3.0-or-later
// T301 S7: the PLLE2_BASE model of cores/example/sim/l2/unisim.v. 100 MHz in, x10 / 1 -> 1 GHz VCO as the real one would have, CLKOUT0 = /10 (100 MHz),
// CLKOUT1 = /20 (50 MHz), CLKOUT2 = /40 (25 MHz): counts the rising edges of each in a window of 4000 ns after LOCKED. Run by tests/sim/pll_model.sh.
`timescale 1ns / 1ps
module pll_model;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1;
    wire c0, c1, c2, locked;
    PLLE2_BASE #(.CLKIN1_PERIOD(10.0), .CLKFBOUT_MULT(10), .DIVCLK_DIVIDE(1), .CLKOUT0_DIVIDE(10), .CLKOUT1_DIVIDE(20), .CLKOUT2_DIVIDE(40))
        pll (.CLKIN1(clk), .CLKFBIN(1'b0), .PWRDWN(1'b0), .RST(rst), .CLKFBOUT(), .CLKOUT0(c0), .CLKOUT1(c1), .CLKOUT2(c2),
             .CLKOUT3(), .CLKOUT4(), .CLKOUT5(), .LOCKED(locked));
    integer n0 = 0, n1 = 0, n2 = 0, early = 0;
    reg count = 0;
    always @(posedge c0) if (count) n0 = n0 + 1;
    always @(posedge c1) if (count) n1 = n1 + 1;
    always @(posedge c2) if (count) n2 = n2 + 1;
    initial begin #100000 $display("FAIL pll_model: no LOCKED in 100 us"); $finish; end
    initial begin
        #100 rst = 0;
        if (locked) early = 1;
        wait (locked);
        count = 1; #4000 count = 0;
        // CLKOUT0 = CLKIN1 x 10 / 1 / 10 = 100 MHz: 400 edges in 4000 ns; the others 200 and 100
        if (!early && n0 >= 398 && n0 <= 402 && n1 >= 198 && n1 <= 202 && n2 >= 98 && n2 <= 102) $display("PASS pll_model n0=%0d n1=%0d n2=%0d", n0, n1, n2);
        else $display("FAIL pll_model early=%0d n0=%0d n1=%0d n2=%0d", early, n0, n1, n2);
        $finish;
    end
endmodule
