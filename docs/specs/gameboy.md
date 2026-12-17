# Spec: Game Boy and Game Boy Color core (`cores/gameboy/`)

**Status:** built and routed (2026-12-11). Board, 2026-12-11: first black and silent (`app_pause` in the machine's halt line), then noise
with the right music (the template's example writer laid rows 352 pixels apart, the host reads rows of 160); both fixed the same day
(`rtl/gb_fbw.v`, `run.sh l2`): `chisel/` (Game Bub vendored, our top with its audio filter),
`layer2_gameboy.v` with `rtl/gb_*.v`, the app `app/lib/gameboy.cc`. `sim/run.sh all` passes S4-S9 and acid2 on the board's path; the
builder routed it (S3). Open: S10 (the app's save path, on the board), savestates (S11), the board (S12), the Mooneye question (section 1).
**Replaces:** TRX64U MultiCore T173 (`docs/specs/T173-gameboy-core.md` there, PROPOSED 2026-11-05). T173 planned a DFX core in `pb_l2`
and the MiSTer machine; both are void: from 0.4.x every core is a large core (MultiCore ADR-0065, `docs/upstream/multicore/adr-0065-large-cores-only.md`),
and the source is Game Bub. T173's measurements of the Game Boy itself (memories, clocks, cartridge header) still hold and are not repeated here.
**Order:** the example path first (TODO.md, step 0), then this core, then `gba`.

## 1. The machine and its source

One core plays Game Boy (DMG) and Game Boy Color (CGB) cartridge files; the machine picks DMG or CGB mode from the header byte `$0143`.

Source: [Game Bub](https://github.com/elipsitz/gamebub), read at `db5a26e9` (2026-12-08), FPGA sources in Chisel under `fpga/src/main/scala/gameboy/`
(CPU, PPU, APU, timer, serial, DMA, `cart/emu/` mappers MBC1, MBC2, MBC3, MBC5, MBC7). Licence of `fpga/`: CERN-OHL-S-2.0 (README "License");
`fpga/framework/LICENSE` grants CERN-OHL-W-2.0 to a core that uses the Game Bub framework unmodified through its documented interfaces.
Game Bub runs on an XC7A100T; its size on the XC7A50T beside the host is not measured.

Measured (code read, generated, run; 2026-12-10):

- **Size** (yosys `synth_xilinx`, the machine with MBC1/2/3/5, without boot ROM and cache): 4,761 LUT, 2,417 FF, 12 RAMB36 (WRAM 32 KiB,
  VRAM 16 KiB), 2 DSP. Host + example core routed: 13,097 LUT, 26.5 of 75 block RAM tiles.
- **Clock:** one clock, Game Bub's 8 MHz with enables (`Clocker.scala`). Ours: the free fifth MMCM from `cpu_clk`, 100 MHz x 58.5 / 7 /
  99.625 = 8.388600 MHz (-0.9 ppm); the MBC3 clock counts it (`chisel/generate.sh` CLOCK_HZ).
- **Cartridge:** a request/answer port; a late answer holds the whole machine (`stall`), so any latency works. The deadline is 7 clocks
  in single speed, 3 in double speed and for HDMA. `rtl/gb_cartmem.v` answers a hit in 2 clocks.
- **Boot:** the machine always runs a boot ROM (`Cpu.scala` starts at 0 with zeroed registers; `skipBootrom` does not work). D7's fast
  boot is therefore SameBoy's `cgb_boot_fast.bin`, not a skip.
- **Savestates:** Game Bub has none. D9 means building them: every register of CPU, PPU, APU, timer, DMA and mapper readable and
  writable, plus WRAM/VRAM/OAM/HRAM through their ports.
- **Picture:** a pixel strobe (`ppu.valid`, 160 a line, not at fixed dot positions), `hblank`/`vblank` levels, CGB 15-bit colour; DMG as
  `dmgColor` {isBg, palette, shade} with the shade inverted (3 = white).
- **Sound:** `apu.left/right` SInt(10), a new value every clock, no sample strobe. Ours: Game Bub's own `lib/audio` filter chain
  (CIC, FIR, interpolation, DC block) in `TrxGameboy` to 16 bit at 48 kHz, handed to `mclk` by a toggle.
- **Registers:** block `gb` in `app/gateware.toml` (0x101A0100-0x101A017F, `rtl/gb_regs.v`); the SDK's `rtl_check.py check` finds all
  38 properties of the core in the RTL.
- **Open (Alex):** S2 asks for Mooneye's accepted set. Game Bub's timing fails 58 of 99; meeting S2 means reworking Game Bub's CPU, timer
  and PPU timing. Until decided the baseline in `sim/mooneye.expect` stands in for S2.

Bench results (`sim/run.sh`, SameBoy boot ROMs):

- dmg-acid2 and cgb-acid2: equal to the reference pixel for pixel, on the ideal memory and through `gb_cartmem` with a DDR2 model of
  293-693 ns latency (300 frames: 323 / 419 line fetches, the machine held 0.004 % of its clocks).
- Mooneye: Game Bub fails most of the cycle-timing tests (CPU access timing, timer, OAM DMA timing, PPU interrupt timing) in its own
  form; the same with 4 MHz clocking and with the original boot ROM, so it is the machine, not our wiring. `sim/mooneye.expect` holds the
  result of every test as the baseline; a change is a regression or an improvement, never silent.
- S3: routed on the builder (entry `bit-gameboy-821524ff034e65fa`): WNS +0.251 ns, 19,103 LUT (58.6 %, host + example alone 13,097),
  22,059 FF, 49 of 75 block RAM tiles, 46 DSP, 5 of 5 MMCM.
- S5 (`run.sh banks`, `sim/banks/`): seven generated images (MBC1 512 KiB and 2 MiB, MBC2, MBC3 2 MiB with clock and 64 KiB, MBC5 8 MiB
  and 256 KiB), each bank holding its number; a table program (`banks.asm`) sweeps the banks up and down, switches 64 times at random, asks
  for banks past the size, the MBC2 A8 rule, MBC3 bit 7, the RAM banks, MBC1 mode 1's 0x0000 region, RAM disabled, and the MBC3 clock
  (23:59:59 day 511 rolls over to day 0 with the carry; latched values hold). Expected values come from a Pan Docs model in
  `make_banks.py`. All pass on the ideal memory and through the cache and DDR2 model; the control (an MBC5 image whose header says MBC1)
  fails as it must. Two of them (`mbc3_2m` with the clock, `mbc5_8m`) run again as Game Boy Color programs that switch to double speed
  first (KEY1 + STOP, then KEY1 b7 checked; the waits count twice the rounds): both pass, on the ideal memory and through the DDR2 model.
- S8 (`run.sh sound`, `sim/sound/`): square 1 at 439.9 Hz, square 2 at 879.4 Hz, wave at 520.3 Hz, noise at 258.1 Hz on both sides
  (expected 439.8 / 879.7 / 520.1 / 258.0 Hz), every channel off is silent (rms 0). The same program at double speed in Game Boy Color
  mode gives the same frequencies (the sound does not follow the CPU's speed); it runs with SameBoy's fast colour boot, whose animated
  boot plays its own sound into the window.
- S9 (`run.sh pad`, `sim/pad/`): the app's eight bits, both joysticks (fire = A) and the keys Space, F3, F1 give the right select-line
  nibbles, nothing pressed reads all released; with two expectations swapped the run fails.
- l2 (`run.sh l2`, `sim/l2/`): `layer2_gameboy.v` itself, as `tools/build_core.sh` stages it for Vivado, with the host's side as
  `blocks/host/top.v` gives it on the board (`app_pause = gate_frz & !machine_ctl[4]`, `c64_halt_req`, the `cw_*` window, the DDR2 ports,
  models of MMCM and BUFG in `l2/unisim.v`) and loaded in the app's order (dmg-acid2, SameBoy's boot ROMs): the machine runs, counts
  frames, publishes a frame through `e_*`, the PC moves; the app's stop holds it (STATUS held, no frame) and its release lets it run on.
  The frames lie where the host's layer reads them: buffer b at FB_BASE + b * FB_STRIDE, rows of w * 2 bytes back to back (w, h of
  `app/desc.toml` [video]; MultiCore coreapp `video.cc` PX_STRIDE), no `e_*` write outside, the newest buffer written whole. Controls:
  `app_pause` back in the halt line fails four checks; `rtl/gb_fbw.v` with the row stride of the template's old writer (352 pixels,
  CoreExample v0.1.2 `blocks/ddt/ddt_pixw.v`) fails the layout check. The benches above build their own top around the machine and never ran `layer2_gameboy.v`, and
  they read the frame buffer with the writer's 704-byte rows, not the host's: so the first board start was black (the halt line), the
  second noise (the rows). The machine benches now read rows of 320 bytes, as the host.
  The window bus as the host has it: one register stage on the request and one on the ack and data (`top.v:533-549, 1609-1617`). With it the bench found a race in the cache clear: the app's first read after the CACHE write came before the cache's busy had crossed back and read 0; `rtl/gb_regs.v` now holds busy from the write until the cache's own busy has arrived (control `flush`). JTAG (`rtl/trx_jrd.v`, Alex 2026-12-11, audit A31): the window reads over the host's debug master as trxdbg `trx <off>` does (page to 0x101400, word from 0x101000), read only, in clocks the app leaves free; the bench reads ident and `video.fb_base` that way, alone and beside the app's reads. Controls: rvalid in the clock of the read (`jtag_valid`), the JTAG reads' acks left to the app (`jtag_ack`). Out with `features` without "jtag" (`NO_JTAG_DBG`).
- Game Bub's MBC1 used BANK2 as the RAM bank in mode 0 as well (Mooneye `mbc1/ram_256kb`, `bits_mode`); fixed in `chisel/src/trx/TrxMbc1.scala`.

## 2. Decisions (Alex, 2026-12-10)

| # | Decision |
|---|---|
| D1 | One core for Game Boy and Game Boy Color, switched by the cartridge header |
| D2 | Mappers: MBC1, MBC2, MBC3 with its clock, MBC5. No other mapper (Alex: "I want to play cartridge ROMs, not exotic hardware") |
| D3 | Super Game Boy: later, not in v1 |
| D4 | Large core (ADR-0065); T173's DFX question is void |
| D5 | Colour Game Boy colours: a menu setting "corrected" (default) / "raw"; the correction computed in logic, not a 96 KiB table |
| D6 | Black-and-white games: a menu setting "grey" (default) / "green" |
| D7 | Boot: the SameBoy boot ROMs (MIT) built in, with their animation by default; a menu setting for fast boot; the user's original boot ROM file in the core folder's `roms/` replaces it when present |
| D8 | Input: a USB gamepad first (the SDK's pad map, default map in the menu record, "Map buttons" in the menu); fallback: joystick in either port = D-pad + A, Space = B, F3 = Select, F1 = Start |
| D9 | Savestates in v1, as the last step; dropped only by a decision with Alex. Rewind, cheats, link cable: later |
| D10 | Benches may use dmg-acid2, cgb-acid2 and Mooneye (licence checked per program, licence file beside it); Blargg's tests only by hand on the board |
| D11 | MBC3 clock keeps running while the C64U is off: the app reads the wall clock (`api->sys->wall_time`, SDK `api.md` 4.1.11); without a valid clock it stays frozen and the menu says so |
| D12 | Provenance as in MultiCore: every source and licence named in `PROVENANCE.md` and a `NOTICE`; on objection the code goes |

## 3. Parts

- **P1 Source and provenance:** Game Bub vendored pristine with checksums, the Chisel-to-Verilog generation, `NOTICE`.
- **P2 The machine runs:** CPU, timer, interrupts, DMA/HDMA, CGB double speed, DMG and CGB mode.
- **P3 Fit:** LUT, block RAM, DSP and timing on the XC7A50T beside the host, from Vivado's reports.
- **P4 Cartridge:** ROM (to 8 MiB) and cartridge RAM (to 128 KiB) in the DDR2 behind caches; header registers; the four mappers.
- **P5 Boot ROM:** SameBoy built in, the original optional.
- **P6 Picture:** 160 x 144 into the frame buffer, the two colour settings.
- **P7 Sound:** four channels to `audio_l`/`audio_r`.
- **P8 Input:** USB pad and the fallback.
- **P9 Saves and clock:** battery RAM and the MBC3 clock written to the core folder's `saves/`, the clock across power-off.
- **P10 Savestates.**
- **P11 Menu and media** (Alex, 2026-12-11): the icon "GB" in the style of MultiCore's core logos (`logo/make_icon.py`); the mount
  slot "Cartridge" (`app/desc.toml` [mount], the hooks `slot_spec`, `slot_mount`, `slot_eject`): "Persist medium mounts" stores the file's
  path and mounts it again at the next start, before the machine is released; started with no cartridge, the base holds the machine and
  opens the menu at Library (`needs_program` in `app/desc.toml`, MultiCore's T298 in SDK `sdk-0.6.3-82e91ea1`, audit A37): a cartridge
  that arrives in the empty slot is released by the base after the operation, one that replaces a running cartridge by the app; the hooks
  `init` (hold) and `release` (run) make Reset restart the game with its save memory. A save of a restored cartridge is registered once the write-back service is there
  (it is not while the start restores, audit A38). Loading progress (MultiCore's T312, SDK `sdk-0.6.4`, base 4.2; audit A39): "Play" is the menu's job (`job = true`) and `slot_mount` loads in steps (`slot_steps`), 128 KiB of the image a step with the percentage; <- cancels and leaves the slot empty; a call that is not stepped loads in one. The load itself waits on the base's SD read (~240 KB/s, MultiCore T297 D13). Board 2026-12-17: works; in the restore at the start the base rebuilds its boot-screen box on every step, which flickers (audit A47, MultiCore #395).

## 4. Scenarios

Test programs are ours or the ones D10 admits; commercial games are hand steps with Alex's files.

| # | Part | Scenario | Control |
|---|---|---|---|
| S1 | P1 | the vendored tree equals the upstream commit (checksums); `NOTICE` and `PROVENANCE.md` name CERN-OHL-S-2.0 and the commit; the generated Verilog is what the generator makes | one changed byte of a vendored file turns lint red |
| S2 | P2 | our CPU/timer/interrupt test program and Mooneye's accepted set run to their pass signature in DMG and CGB mode (single and double speed) | one opcode patched to a wrong flag ends in the fail signature |
| S3 | P3 | the core's bitstream routes with WNS >= 0; LUT, tiles and DSP read from `utilization.rpt` | none beyond the report: red when a number is over |
| S4 | P4 | ROM and cartridge RAM through the DDR2 model with its latency give the same WRAM/VRAM/cartridge RAM dumps as an ideal memory; the held share of clocks is reported | a cache that serves a stale line changes a dump |
| S5 | P4 | a generated ROM with each bank holding its number, MBC1/2/3/5 headers: every bank switch order reads the right number; size edges wrap as the header says | the header's type byte changed makes the read-back mismatch |
| S6 | P5 | with the SameBoy boot ROM the machine reaches `$0100` with the DMG (`A=$01`) and CGB (`A=$11`) post-boot registers and writes `$FF50` | the boot ROM with one byte changed does not reach `$0100` in the same time |
| S7 | P6 | dmg-acid2 and cgb-acid2 frame buffer hashes equal the reference images' hashes; both colour settings change the CGB hash, both palettes the DMG hash | red and blue swapped changes the hash |
| S8 | P7 | each channel in turn shows its frequency at the audio port, the muted ones silence | all channels off must be silent after a non-silent run |
| S9 | P8 | pad map and fallback give the eight button bits with the select lines; no stuck button | two keys swapped fails |
| S10 | P9 | the app writes `saves/<name>.sav` after a change and only then; a restart starts with that RAM; the MBC3 clock advances by the time off | without the save file the RAM is empty and the test says so |
| S11 | P10 | a savestate taken and restored gives the same WRAM/VRAM/registers dump | a restore with one register changed differs |
| S12 | all | Alex's cartridge files (a DMG game, a CGB game, an MBC3 game with clock, an MBC5 game with battery) play on the board: picture, sound, buttons, a save across a restart; Blargg's tests by hand | hand step, with a photo |
| S13 | P11 | on the board: a cartridge started with "Persist medium mounts" on is running after the next start of the core; with the slot empty (Eject) the next start opens the menu at Library; Reset restarts the game and keeps its save; the menu shows the icon | hand step, with a photo |

## 5. Later (not in v1, by decision)

Super Game Boy (D3); mappers other than MBC1/2/3/5 (D2); rewind, cheats, link cable (D9).
