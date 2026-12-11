// SPDX-License-Identifier: GPL-3.0-or-later
// The BIOS: 16 KiB of block RAM the app fills with the user's own BIOS file (spec D2: no BIOS is built in). The machine reads a 32-bit
// word one clock after `rd` (Game Bub's Bios.scala, which also keeps the BIOS's read lock); the app writes it a byte at a time through
// gba_regs BIOS_ADDR / BIOS_DATA on cpu_clk while the machine is held in reset. Written for this core.
`timescale 1ns / 1ps
module gba_bios (
    input  wire        clk,                     // the machine's clock
    input  wire        rd,
    input  wire [11:0] addr,                    // word
    output reg  [31:0] q = 32'd0,
    input  wire        wclk,                    // cpu_clk
    input  wire        we,
    input  wire [13:0] waddr,                   // byte
    input  wire [7:0]  wdata
);
    (* ram_style = "block" *) reg [31:0] mem [0:4095];
    integer i;
    initial for (i = 0; i < 4096; i = i + 1) mem[i] = 32'd0;
    always @(posedge clk) if (rd) q <= mem[addr];
    // byte write enables with constant indices (the block RAM's own byte enables; a part select at a variable position does not map)
    wire [3:0]  be = we ? 4'd1 << waddr[1:0] : 4'd0;
    integer     b;
    always @(posedge wclk)
        for (b = 0; b < 4; b = b + 1)
            if (be[b]) mem[waddr[13:2]][8 * b +: 8] <= wdata;
endmodule
