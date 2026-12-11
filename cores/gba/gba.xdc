# The Game Boy Advance core's clock (rtl/gba_clk.v, the MMCM gba_mmcm from cpu_clk): every path into and out of it is synchronised
# (gba_regs, gba_pad, gba_bios's write port, gba_mem's toggles and FIFO, the frame writer's line toggle, the audio toggle), so it is
# asynchronous to every other clock.
set_clock_groups -asynchronous -group [get_clocks -of_objects [get_pins -hier -filter {NAME =~ *gba_mmcm/CLKOUT0}]]
