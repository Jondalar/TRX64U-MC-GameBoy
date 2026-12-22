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
| `core.toml` | id, name, version, the host's build switches (`features`, `defs`), its RTL, its icon |
| `layer2_example.v` | the module with exactly the 247 ports of the contract (`contract/layer2_ports.txt` of the pinned foundation, a line of the lock); the build renames it to `layer2` |
| `rtl/example_regs.v` | the register block at 0x101A0000 (ID, build, IRQ, DDR2 calibration, geometry, CTRL, VMODE, PICTURE, STATUS, INFO, the frame-buffer registers) |
| `rtl/example_pixw.v` | the frame writer: RGB565 rows of COLS pixels into four buffers of the DDR2 through the host's `e_*` port |
| `rtl/example_dots.v` | the raster of the machine (400 x 312 pixels of two `mclk`) |
| `rtl/example_video.v` | the four test pictures (bars, grid, gradient, moving checkerboard), each with a running white square |
| `rtl/example_clk_load.v` | a flop on each clock port the core does not use (a carry-over from MultiCore's DFX builds, where an unloaded clock port in the partition failed the DRC; harmless in this flat build) |
| `rtl/example_jrd.v` | the register window read over JTAG (`trx_j_rdata`): MultiCore's `tools/trxdbg.sh trx <off>` reads the running core's registers on the board |
| `rtl/FROM` | where the first version of these files came from (history) |
| `sim/l2/` | the layer2 bench: `l2.sh`, `tb_l2.cpp`, `unisim.v` (below) |
| `app/sdk.toml` | the app's TOML B: the TOML A, the blocks of the host it uses, the sizes, the library `example` |
| `app/gateware.toml` | the TOML A: the core's register blocks (`ident`, `irq`, `ddr_cal`, `geom`, `machine`, `video`) |
| `app/desc.toml` | the menu record: the core, the frame buffer (`[video]`), Freeze, the settings "Test picture" and "Video system", the tasks "Save picture to file" and "Reset" |
| `app/lib/example.cc` | the core hooks init, release and start (below), the operations `example.save` (the picture as a BMP file in the core's folder) and `example.set_system` (the setting "Video system"), the state `example.frames` |
| `app/tests/test_example.cc` | the app's host test: the library against a fake base (`ci/lint.sh core:<id>` builds and runs it with the host's C++ compiler) |
| `app/ue2emu.toml` | the emulator profile of the core lane's round |
| `logo/` | the icon of the host menu (`make_icon.py` writes `icon.rgb565`) |

## Host contract or example

Everything in this folder is the example's own, not the host's: the register block, the frame writer, the raster and the picture are one way to
do it, written for a 352 x 200 RGB565 picture, and a core of your own copies and changes them (`trx64mc-cli init` writes renamed copies).
The host's side is `host/`, `cores/common/` and `vendor/` ([layout.md](layout.md)) and the contract of [core-guide.md](core-guide.md) (the ports, the register window, the halt rule, "The frame
buffer the host reads"). Every file here starts with the line that says so; the RTL files, `layer2_example.v`, `app/desc.toml` and `app/lib/example.cc` state the example's
fixed assumptions again in their first lines:

| Assumption | Where |
|---|---|
| 352 x 200 pixels: `COLS`/`LINES` of the frame writer, `PIX_W`/`GEOM_LINES` of the register block, `W`/`H` of the picture, `[video] w`/`h` of `app/desc.toml`, `W`/`H` of `app/lib/example.cc` | change all of them together |
| RGB565, 2 bytes a pixel; the row stride is `COLS` x 2 = 704 bytes, packed; `COLS` a multiple of 8 and at most 504 (rows 16-byte aligned) | `rtl/example_pixw.v` (a COLS it cannot lay out stops the elaboration) |
| four buffers, `FB_BASE` 0x01C00000, `FB_STRIDE` 0x00100000 (reset values; the app writes the same values back) | `rtl/example_regs.v`, `app/desc.toml` |
| the raster: 400 x 312 pixels of two `mclk` (49.2 frames a second); the picture is its top left 352 x 200. This is the example's machine, not a rule of the host: your machine's own timing takes its place ("Picture timing" below) | `rtl/example_dots.v`, `rtl/example_video.v` |
| the halt line `c64_halt_req \| mc_halt_s[1] \| machine_ctl[1] \| ctrl[1]` and `gate_frz = 1` | `layer2_example.v` (the halt rule: [core-guide.md](core-guide.md)) |
| one register block behind the register window, its reads without side effects, so JTAG can read it beside the app | `rtl/example_jrd.v`, `layer2_example.v` |

## The registers of the machine and the app's code

| Register | Bits | Written by |
|---|---|---|
| CTRL 0x0A0 | b0 reset hold, b1 halt | the core hooks: `init` sets b0, `release` clears it (read, change, write: the other bits stay) |
| VMODE 0x0A1 | b0 the 60 Hz raster (below) | the operation `example.set_system` |
| PICTURE 0x0A2 | b1:0 the test picture | the setting "Test picture", a `reg_bind` |
| STATUS 0x0A4 | b0 in reset, b1 held | the gateware |

Three registers, not one: the base writes a register that a `reg_bind` setting names as a whole byte, composed from the settings bound to it,
at every start and every change (MultiCore `coreapp/src/regset.cc`, `regset_commit`). A reset hold or a mode bit in the same byte would be
cleared at the next commit, so a `reg_bind` register holds settings only.

The core hooks (`core_hooks.h` of the SDK, the export `corehooks`). The base's start is `init`, every setting applied, `release`, then `start`
once. Reset (the task "Reset", `machine.cold_reset`) is `init`, the reset-time settings, `[core] reset_ms`, `release`. Restart Core
(`machine.restart`) is the core's `cold_start` hook when it has one (the example has none), then `init`, the ROMs, every setting (the live ones
too), `[core] reset_ms`, `release`; `start` does not run again (MultiCore `coreapp/src/boot.cc`, `boot_restart` and `reload`). With hooks that
do nothing neither entry resets the machine, so the example's `init` and `release` hold and release the machine. `start` applies the
stored "Video system" once more: it is the place for what a core sets once at its start (a core with one system and no such setting makes its
`video_set_system` call and sets its raster bit there).

The setting "Video system" (PAL 50 Hz, NTSC 60 Hz, PAL-60 60 Hz: the System Mode 0, 1, 2) runs `example.set_system`: `board->video_set_system`
(the base's `picture_set_system`: the 50 or 60 Hz rows of Picture, the System Mode the menu shows) and VMODE b0, nothing else of the host.
Not `io->video_format` (`C64_VIDEOFORMAT`): it moves `sys_clk`, the reference of the HDMI synthesizer, and HDMI then runs at 62 Hz (NTSC)
or 52 Hz (PAL-60) (core-example #8, measured on the board with a Vectrex and an Intellivision core).

## The layer2 bench

`cores/example/sim/l2/l2.sh` (Verilator 5, a C++ compiler; `nice -n 15`, a minute) builds `layer2_example.v` and its `rtl` as
`tools/build_core.sh --stage-only` stages them for Vivado and runs it with the host's side of its ports as the staged `host/top.v` gives it:
`app_pause = gate_frz & !machine_ctl[4]` and `c64_halt_req` (top.v:1289, 1293), the register window `cw_*` through the host's two register
stages (one on the request, one on the ack and the data: top.v `cw_*_r`, `cw_ack_q`, `cw_rdata_q`), the debug master of JTAG with the host's
selection of the core's window (`dbg_trx_sel`, `trx_j_rvalid`), the DDR2 ports `c_*` and
`e_*` with ready, the clocks, and models of `MMCME2_ADV`, `PLLE2_BASE` and `BUFG` (`unisim.v`, for a core that makes its own clock). The
bench loads the core as the app does (reads `FB_BASE`/`FB_STRIDE`, writes them back, polls `FRAME_SEQ` and `FB_LATEST`) and checks: the machine runs, frames are counted,
a frame is published, every `e_*` write lies inside `w x h x 2` bytes of its buffer read with the **host's** stride, the newest buffer is written
whole, the colour bars stand in the rows the host reads and PICTURE changes the picture (the picture checks are the example's: a new core rewrites them in `tb_l2.cpp`),
the raster on `pix_x` / `pix_y` is 504 x 312 and 501 x 263 with VMODE b0, the hold of CTRL b0 stops the machine and its clear lets it run,
JTAG reads the window as the app does (alone and while the app reads it), Freeze holds and releases. Three controls must fail: `app_pause` ORed into the halt line,
a frame writer whose `COLS` is not the descriptor's `w`, and a `COLS` the writer cannot lay out. A bench of the machine under a top of your own never
runs `layer2_<id>.v` and passes with both faults (the GameBoy fork of this repository showed black and then noise on the board).
The bench's model runs with `build/<id>/stage/host` as its working directory, as Vivado does, so a relative `$readmemh` path means the
same in both. The bench compiles `layer2_<id>.v`, the files of the core's `rtl` list and `unisim.v`, nothing of the foundation's files: a core whose RTL
instantiates a module of a block or another file names it in `L2_EXTRA_SRC` (`L2_EXTRA_SRC="build/<id>/stage/host/x.v" cores/<id>/sim/l2/l2.sh`). The picture's
width, the buffers and the controls come from your `app/desc.toml` and `app/gateware.toml`, and the bench fails when the register block's reset
values for `FB_BASE` and `FB_STRIDE` are not the descriptor's. `ci/lint.sh core:<id>` runs the bench where `verilator` is installed. The pipeline's
build image has no verilator, so on GitHub that step is skipped with a message ("no verilator here"): run `cores/<id>/sim/l2/l2.sh` locally before a
Vivado run. `trx64mc-cli init` leaves the bench out; copy the folder to `cores/<id>/sim/l2/` if you want it and adapt the checks that
name the example's picture when yours differs.

## How the picture reaches the screens

`example_video.v` makes RGB565 pixels from the position, the pattern and the frame count. The frame writer `example_pixw.v` writes them
into the DDR2. The host's pixel layer reads that frame buffer and shows it on HDMI (`host/pix_layer.v`, `hdmi_out.v`); the host's
A/V port scans it out at 15 kHz (`av_rgb.v` with `PORT = 1`, `cores/common/av_port.v`). The app's menu is an overlay over it.

## Picture timing: what the host needs and what it does not

- **The frame buffer is the only picture path.** The core writes whole frames into the DDR2 at its machine's own rate and reports the newest in
  `FB_LATEST` / `FRAME_SEQ`. The HDMI output runs at the rate and resolution of the person's Picture setting (50 or 60 Hz) and shows the newest
  complete frame. A machine at 49.2 Hz (the example), 50, 59.7 (Game Boy) or 60 Hz, with 312, 262 or 154 lines, works the same way. Nothing on
  HDMI locks to the core: the VIC path that does (`vic_scaler.v`) is the C64 cores', and the host top of this repository passes `c64_type` 0.
- **The raster on `pix_color` / `pix_x` / `pix_y` is host wiring, not the machine's raster.** `layer2_example.v` drives one that never stops:
  504 x 312 dots of 4 `sys_clk` (50.12 Hz), and 501 x 263 (59.82 Hz, the line `av_rgb.v` makes at 60 Hz) while VMODE b0 is set. Two parts of the
  host read it: the A/V port, when its standard is Auto, counts its lines per frame and runs 50 Hz for 288 lines or more, 60 Hz for fewer
  (`av_rgb.v`, `s60`); and the pixel layer's still. VMODE is in `cpu_clk`: two flops bring it into `sys_clk`; the dot counter has 10 bits (a
  longer line, 520 dots, does not fit 9). It follows the app's register, not `vmode_sys`: the app does not write `C64_VIDEOFORMAT` (above), so
  `vmode_sys` stays PAL. A 50 Hz machine keeps 312 lines, a 60 Hz one 263. Do not derive it from your machine's own line count, and do not take a
  VIC's 312 lines and 50 Hz as the model of your machine.
- **A black picture is a frame-buffer fault, not a timing one.** The usual causes are `w` / `h` of `app/desc.toml` that differ from the frame writer's
  `COLS` / `LINES`, a frame that is never reported in `FB_LATEST`, or a halt line that holds the machine (the layer2 bench's controls above).

## The way back

The menu entry "Return to host menu" writes the menu marker and reconfigures the FPGA from flash address 0 with an IPROG through the ICAP registers of the host top; the host
bitstream is already there, nothing is loaded through the ICAP ([core-guide.md](core-guide.md); MultiCore's hand-over contract §7,
[multicore/handover-contract.md](multicore/handover-contract.md)). The base app does this; the core
writes no code for it.

## Make it yours

`trx64mc-cli init` (profile Standard) starts a new project with a renamed copy of it. Then change:

1. `rtl/` and `layer2_<id>.v`: your machine (`rtl/<id>_*.v`). Keep the ports; `python3 tools/layer2_ports.py check <id>` checks them.
   Change the picture's size in every place of the table above; `sim/l2/l2.sh` reads `[video]` of your `app/desc.toml`.
2. `rtl` in `core.toml` (every file of `rtl/` your gateware reads).
3. `app/gateware.toml`: your register blocks. `app/desc.toml`: your menu. `app/lib/`: your code.
4. `logo/`: your icon.

The whole tree and the checklist of a core: [core-guide.md](core-guide.md). What the base offers an app (settings, persistence, network, files, REST): MultiCore's core app guide and SDK guide
([multicore/core-app-guide.md](multicore/core-app-guide.md), [multicore/sdk-guide.md](multicore/sdk-guide.md)). The skill
`.claude/skills/multicore-core/` walks through the same with Claude Code.
