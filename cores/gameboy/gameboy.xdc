# The Game Boy core's clock (rtl/gb_clk.v, the MMCM gb_mmcm from cpu_clk): every path into and out of it is synchronised (gb_regs,
# gb_pad, gb_cartmem's toggles, the frame writer's line toggle, the audio toggle), so it is asynchronous to every other clock.
set_clock_groups -asynchronous -group [get_clocks -of_objects [get_pins -hier -filter {NAME =~ *gb_mmcm/CLKOUT0}]]
