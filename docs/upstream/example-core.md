# The example core

`cores/example/` is a large core (D10): one full bitstream of the XC7A50T with the MultiCore host top and the core's module. It shows a
test picture on HDMI and on the A/V port, has its own menu app with one page that picks the picture, uses the network and the files on the
USB stick and the SD card through the base, and returns to the host menu. It has no drive, no IEC bus, no cartridge port and no sound.

It also has none of what a console core needs: no audio output, no joystick or keyboard input, no ROM or cartridge loading and no save
file. They are not worked out here. MultiCore's guides describe them: audio, input, storage and the DDR2 window in section 4 of
[multicore/core-guide.md](multicore/core-guide.md), the pad and its settings in [multicore/core-app-guide.md](multicore/core-app-guide.md),
the calls an app can make in the SDK's `api.md` ([core-guide.md](core-guide.md)).

## Files

| File | What it is |
|---|---|
| `core.toml` | id, name, version, the blocks it reads, the host's build switches (`features`, `defs`), its RTL, its icon |
| `layer2_example.v` | the module with exactly the 247 ports of the contract (`blocks/contract/layer2_ports.txt`); the build renames it to `layer2` |
| `rtl/example_regs.v` | the register block at 0x101A0000 (ID, build, IRQ, DDR2 calibration, geometry, CTRL, STATUS, INFO, the frame-buffer registers) |
| `rtl/example_pixw.v` | the frame writer: RGB565 rows of COLS pixels into four buffers of the DDR2 through the host's `e_*` port |
| `rtl/example_dots.v` | the raster of the machine (400 x 312 pixels of two `mclk`) |
| `rtl/example_video.v` | the four test pictures (bars, grid, gradient, moving checkerboard), each with a running white square |
| `rtl/example_clk_load.v` | a flop on each clock port the core does not use (a carry-over from MultiCore's DFX builds, where an unloaded clock port in the partition failed the DRC; harmless in this flat build) |
| `rtl/FROM` | where the first version of these files came from (history) |
| `sim/l2/` | the layer2 bench: `l2.sh`, `tb_l2.cpp`, `unisim.v` (below) |
| `app/sdk.toml` | the app's TOML B: the TOML A, the blocks of the host it uses, the sizes, the library `example` |
| `app/gateware.toml` | the TOML A: the core's register blocks (`ident`, `irq`, `ddr_cal`, `geom`, `machine`, `video`) |
| `app/desc.toml` | the menu record: the core, the frame buffer (`[video]`), Freeze, the setting "Test picture", the tasks "Save picture to file" and "Reset" |
| `app/lib/example.cc` | the core hooks, the operation `example.save` (the picture as a BMP file in the core's folder), the state `example.frames` |
| `app/ue2emu.toml` | the emulator profile of the core lane's round |
| `logo/` | the icon of the host menu (`make_icon.py` writes `icon.rgb565`) |

## Host contract or example

Everything in this folder is the example's own, not the host's: the register block, the frame writer, the raster and the picture are one way to
do it, written for a 352 x 200 RGB565 picture, and a core of your own copies and changes them (`tools/new_core.py` gives it renamed copies).
The host's side is `blocks/` and the contract of [core-guide.md](core-guide.md) (the ports, the register window, the halt rule, "The frame
buffer the host reads"). Every file here starts with the line that says so; the RTL files, `layer2_example.v`, `app/desc.toml` and `app/lib/example.cc` state the example's
fixed assumptions again in their first lines:

| Assumption | Where |
|---|---|
| 352 x 200 pixels: `COLS`/`LINES` of the frame writer, `PIX_W`/`GEOM_LINES` of the register block, `W`/`H` of the picture, `[video] w`/`h` of `app/desc.toml`, `W`/`H` of `app/lib/example.cc` | change all of them together |
| RGB565, 2 bytes a pixel; the row stride is `COLS` x 2 = 704 bytes, packed; `COLS` a multiple of 8 and at most 504 (rows 16-byte aligned) | `rtl/example_pixw.v` (a COLS it cannot lay out stops the elaboration) |
| four buffers, `FB_BASE` 0x01C00000, `FB_STRIDE` 0x00100000 (reset values; the app writes the same values back) | `rtl/example_regs.v`, `app/desc.toml` |
| the raster: 400 x 312 pixels of two `mclk` (49.2 frames a second); the picture is its top left 352 x 200 | `rtl/example_dots.v`, `rtl/example_video.v` |
| the halt line `c64_halt_req \| mc_halt_s[1] \| machine_ctl[1] \| ctrl[1]` and `gate_frz = 1` | `layer2_example.v` (the halt rule: [core-guide.md](core-guide.md)) |

## The layer2 bench

`cores/example/sim/l2/l2.sh` (Verilator 5, a C++ compiler; `nice -n 15`, a minute) builds `layer2_example.v` and its `rtl` as
`tools/build_core.sh --stage-only` stages them for Vivado and runs it with the host's side of its ports as `blocks/host/top.v` gives it:
`app_pause = gate_frz & !machine_ctl[4]` and `c64_halt_req` (top.v:1289, 1293), the register window `cw_*` with its ack, the DDR2 ports `c_*` and
`e_*` with ready, the clocks, and models of `MMCME2_ADV` and `BUFG` (`unisim.v`, for a core that makes its own clock). The bench loads the core
as the app does (reads `FB_BASE`/`FB_STRIDE`, writes them back, polls `FRAME_SEQ` and `FB_LATEST`) and checks: the machine runs, frames are counted,
a frame is published, every `e_*` write lies inside `w x h x 2` bytes of its buffer read with the **host's** stride, the newest buffer is written
whole, the colour bars stand in the rows the host reads, Freeze holds and releases. Three controls must fail: `app_pause` ORed into the halt line,
a frame writer whose `COLS` is not the descriptor's `w`, and a `COLS` the writer cannot lay out. A bench of the machine under a top of your own never
runs `layer2_<id>.v` and passes with both faults (the GameBoy fork of this repository showed black and then noise on the board).
The bench compiles `layer2_<id>.v`, the files of the core's `rtl` list and `unisim.v`, nothing of `blocks/`: a core whose RTL instantiates a
module of a block or another file names it in `L2_EXTRA_SRC` (`L2_EXTRA_SRC="build/<id>/stage/host/x.v" cores/<id>/sim/l2/l2.sh`). The picture's
width, the buffers and the controls come from your `app/desc.toml` and `app/gateware.toml`, and the bench fails when the register block's reset
values for `FB_BASE` and `FB_STRIDE` are not the descriptor's. `ci/lint.sh core:<id>` runs the bench where `verilator` is installed. The pipeline's
build image has no verilator, so on GitHub that step is skipped with a message ("no verilator here"): run `cores/<id>/sim/l2/l2.sh` locally before a
Vivado run. `tools/new_core.py` copies the folder to `cores/<id>/sim/l2/`; adapt the checks that
name the example's picture when yours differs.

## How the picture reaches the screens

`example_video.v` makes RGB565 pixels from the position, the pattern and the frame count. The frame writer `example_pixw.v` writes them
into the DDR2. The host's pixel layer reads that frame buffer and shows it on HDMI (`blocks/host/pix_layer.v`, `hdmi_out.v`); the host's
A/V port scans it out at 15 kHz (`av_rgb.v` with `PORT = 1`, `blocks/common/av_port.v`). The app's menu is an overlay over it.

## The way back

The menu entry "Return to host menu" writes the menu marker and reconfigures the FPGA from flash address 0 with an IPROG through the ICAP registers of the host top; the host
bitstream is already there, nothing is loaded through the ICAP ([core-guide.md](core-guide.md); MultiCore's hand-over contract §7,
[multicore/handover-contract.md](multicore/handover-contract.md)). The base app does this; the core
writes no code for it.

## Make it yours

`tools/new_core.py <id>` copies it ([fork.md](fork.md)). Then change:

1. `rtl/` and `layer2_<id>.v`: your machine (the copies `new_core.py` made: `rtl/<id>_*.v`). Keep the ports; `python3 tools/layer2_ports.py check <id>` checks them.
   Change the picture's size in every place of the table above; `sim/l2/l2.sh` reads `[video]` of your `app/desc.toml`.
2. `core.toml` `blocks` (only the blocks your gateware reads: fewer blocks, fewer key moves) and `rtl` (every file of `rtl/` your gateware reads).
3. `app/gateware.toml`: your register blocks. `app/desc.toml`: your menu. `app/lib/`: your code.
4. `logo/`: your icon.

The whole tree and the checklist of a core in a fork: [core-guide.md](core-guide.md). What the base offers an app (settings, persistence, network, files, REST): MultiCore's core app guide and SDK guide
([multicore/core-app-guide.md](multicore/core-app-guide.md), [multicore/sdk-guide.md](multicore/sdk-guide.md)). The skill
`.claude/skills/multicore-core/` walks through the same with Claude Code.
