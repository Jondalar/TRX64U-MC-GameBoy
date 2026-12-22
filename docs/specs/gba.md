# Spec: Game Boy Advance core (`cores/gba/`)

**Status:** built and routed (2026-12-11, pre-release `gba-fa4da3d5`); the first board start was black, no BIOS intro (`app_pause` in the
machine's halt line); the template's example writer laid rows 352 pixels apart where the host reads 240 (the Game Boy core showed the
noise); both fixed the same day (`rtl/gba_fbw.v`, `run.sh l2`): `chisel/src/trx/TrxGba.scala` around Game Bub's machine, `rtl/gamebub_gba.sv` generated,
`layer2_gba.v` with `rtl/gba_*.v`, the app `app/lib/gba.cc` (clock arithmetic in `app/lib/gba_clock.h`), the bench `sim/run.sh`. Open:
the board (G11) and with it G7's references.
**Replaces:** TRX64U MultiCore T183 (`docs/specs/T183-gba-core.md` there, PROPOSED). T183's verdict stands as the risk of this core: the
machine is expected at or over what fits beside the host (T183: MiSTer GBA estimated 18,500-20,000 LUT, kewalker/gba-core about 20,800
yosys LUT, against about 17,000 LUT that core and glue have ever had in a routed flat build). Only Vivado decides it: step G1 below.
**Order:** after `gameboy` (TODO.md).

## 1. The machine and its source

Source: [Game Bub](https://github.com/elipsitz/gamebub), read at `db5a26e9`, `fpga/src/main/scala/gba/` (ARM7TDMI, PPU, DMA, timers, APU,
cartridge emulation with SRAM/Flash/EEPROM backup, GPIO RTC, link). Licence CERN-OHL-S-2.0 as for `gameboy`. Game Bub runs it on an
XC7A100T; its size on the XC7A50T is the open question.

Read: `Bios.scala` reads the BIOS from outside storage one clock after the request and models the BIOS read lock; there is no built-in
BIOS (`agb_bootstub.s` is not used by the Scala). The machine stops as a whole while a memory is late: `EmulatedCartridge.stall`
(ROM, save) or `GBA.ewramStall` (EWRAM), as `HandheldGba.scala` wires them. `romSize` is the image's size minus 1, as Game Bub's firmware
writes it; bit 24 tells the EEPROM's address decode of a 32 MiB image. The cartridge clock (`cart/emu/Rtc.scala`, S-3511A) keeps date and
time as BCD registers that the outside reads and writes (select 0 date, 1 status and time). Not in Game Bub: savestates.

**Built (2026-12-11):**

- `TrxGba.scala`: Game Bub's `GBA` and `EmulatedCartridge` as its `SimGba.scala` / `HandheldGba.scala` wire them; no link, no sensors
  (accelerometer at rest, gyroscope 0, D3); the APU through Game Bub's audio filter chain to 16 bit at 48 kHz as in `gameboy`.
- Clock: own MMCM (`rtl/gba_clk.v`), 100 MHz x 31.625 / 4 / 47.125 = 16,777,188 Hz (-1.6 ppm).
- DDR2 (MultiCore, 2026-12-11: a large SDK core may use 0x01000000-0x03FFFFFF while it runs; `__ram_disk` is the `tempdisk` library's on
  the Monolith board only, `__cart_rom` the C64 cartridge's): EWRAM 0x01000000-0x0103FFFF, save memory 0x01040000-0x0105FFFF, frame buffers
  0x01C00000-0x01FFFFFF (the base reads frame buffers only below 0x02000000; `rtl/ddt_regs.v`, this core's copy, with the reset value as
  parameter, audit A26), the image 0x02000000-0x03FFFFFF (32 MiB).
- `rtl/gba_mem.v`: the three memory ports on `c_*`. ROM: an 8 KiB direct-mapped cache of 16-byte lines with a two-line prefetch on
  entering a new line; a halfword past the image reads as its address's low 16 bits. EWRAM: an 8 KiB write-through cache (writes go
  through an asynchronous FIFO; a read miss waits until it is empty), its data memory a halfword wide (written from both sides, see
  G1 below). Save memory: every access to the DDR2. 8 KiB each is what the block RAM leaves (G1); 16 KiB each did not fit.
- BIOS: 16 KiB block RAM (`rtl/gba_bios.v`), written by the app from `roms/gba_bios.bin` (D2).
- Registers: block `gba` in `app/gateware.toml` (0x101A0100-0x101A013F, `rtl/gba_regs.v`).
- App (`app/lib/gba.cc`): refuses to start without the BIOS and says where it goes; save type first from Game Bub's game table (game code
  at 0xAC: Pokémon Ruby/Sapphire/Emerald and the other clock cartridges, the sensor games' save types), else from the library strings
  (EEPROM_V, SRAM_V, SRAM_F_V, FLASH_V, FLASH512_V, FLASH1M_V) as Game Bub's firmware scans; the save file is Game Bub's (memory, then 16
  bytes of clock and the time of writing); the clock goes on by the time off (wall clock), else from the wall clock.
- Save type from the game (`chisel/src/trx/TrxGba.scala`, not in Game Bub): images of flash-cartridge collections are often patched to
  SRAM and keep their EEPROM string (Minish Cap, 2026-12-11). With CTRL b7 an EEPROM or no save turns SRAM at the game's first SRAM
  access (the select nCS2, in that clock), unless it wrote the EEPROM first; as mGBA's autodetect (`src/gba/memory.c`). The app sets b7
  for a type from the strings, not for Game Bub's table nor the Classic NES Series (code F..., EEPROM, as mGBA's `overrides.c`); it
  loads the save file as far as 32 KiB for such a cartridge and, when SAVE_FOUND b7 rises, writes the file at the SRAM's size. Not
  covered: a Flash image patched to SRAM (only nCS2 may switch the type in the same clock: the other cartridge lines depend on the
  clock enable, which depends on the type through the cartridge's stall), and an image without a save that writes 0x0E005555 first
  gets SRAM, not Flash.

**Size (G1, yosys estimate, 2026-12-11):** the machine alone, `synth_xilinx -flatten`: 23,196 LUT, 14,719 FF, 32 RAMB36 + 2 RAMB18, 34
DSP. Beside the host and glue (13,097 LUT measured with the example core) that is about 37,000-38,000 of 32,600 LUT. Per module (not
flattened) the largest are three memories yosys builds partly from logic (`mem_sram_32768x16` 5,126 LUT, `mem_sram_8192x32` 2,923,
`mem_sram_8192x16` 1,256), the sprite line buffer (`ObjectBuffer` 3,462), the CPU (2,294), the background renderer (1,949) and the DMA
(1,271). The memories are written as plain block-RAM patterns (registered read address), which Vivado maps to block RAM; only Vivado's
numbers decide G1.

**Vivado, first run (2026-12-11, builder, commit 897ef19):** placement refused: block RAM 163 of 150 RAMB18 after Vivado's resource
management, which then built IWRAM, the BIOS, the sprite VRAM, palette, OAM and four host line buffers from 34,536 LUT RAM cells
(37,558 LUT as logic). The cause was ours: two memories written with a byte part select at a variable position (`gba_mem` EWRAM data,
`gba_bios`), which Vivado builds one bit wide per block RAM (the EWRAM cache alone 128 RAMB18). Counted per block RAM tile (75): the
host 26.5 (the `gameboy` build's own report), Game Bub's memories 37 (VRAM 24, IWRAM 8, BIOS 4, palette and OAM 1), the frame
buffer writer 2, leaving about 9.5 for the caches; a memory written from both sides (the EWRAM cache) is true dual port, at most 36
bits a port. Fixed: byte enables with constant indices (`gba_bios`), the EWRAM data a halfword wide, both caches 8 KiB (ROM 2 tiles,
EWRAM 2, tags 1): about 70.5 of 75 tiles.

**Vivado, second run (2026-12-11, commit 8c7094d):** block RAM as counted (every memory in block RAM); placement refused for LUTs:
35,386 LUT cells after synthesis (about 30,900 LUT after packing, at the `gameboy` build's ratio: 95 % of 32,600), 33,439 flip-flops.
The largest single cause: Game Bub's sprite line buffer (`ObjectBuffer`, two of them), 240 entries of 14 bits as registers reset to 0
at the start of every line, which leaves Vivado 3,360 flip-flops and two 240-way multiplexers per buffer (yosys: 3,405 LUT each).
Changed (one edit of the vendored tree, `chisel/gamebub/FROM`): the entries in a memory without reset (LUT RAM) and a valid bit per
entry that the line's reset clears, so an entry not written since reads 0 as before (yosys: 551 LUT, 28 RAM128X1D, 256 flip-flops
each). Proof: a sprite program (`sim/obj/make_obj.py`: 34 sprites, every size, flips, 8 bits a pixel, priorities against BG0 and
each other, semi-transparent, object window, mosaic, affine and double size, cut at three edges) draws the same picture with the
old and the new Verilog; the new one with the valid bit ignored draws another. And the host without its C64 video path
(`NO_C64VIDEO`, as MultiCore's NES, SNES and A1200 builds: no VIC scaler, no C64 freeze text; the menu overlay stays). Expected
about 25,000 LUT (77 %).

**Vivado, third run (2026-12-11, commit fa4da3d, entry `bit-gba-c5f1f31fc5304a26`): routed, WNS +0.239 ns, WHS +0.021 ns.**
27,366 LUT of 32,600 (83.9 %: 26,407 logic, 959 memory), 26,401 flip-flops (40.5 %), block RAM 67.5 of 75 tiles (90 %), 64 of 120
DSP. The pipeline is green to the pre-release `gba-fa4da3d5` (`gba.cor`). G1 and G3 are met; the LUT share is above the 80 % past
which, by the MultiCore builds' experience, a change can tip routing. G1 decided with Alex (2026-12-11): go; MultiCore has fuller
cores that Vivado still routes.

**No JTAG since 2026-12-22 (Alex):** the builds since filled 8,138-8,150 of 8,150 slices, and commit 0c536a2 (28,860 LUT after synthesis)
did not place. `NO_JTAG_DBG` in `cores/gba/core.toml` takes the host's debug master and `rtl/trx_jrd.v` out, about 1,000 LUT; the
window is then not readable with `trxdbg` on this core. Room is the limit of every later change here.

Bench (`sim/run.sh`, the user's BIOS by `GBA_BIOS`, D7): jsmolka/gba-tests (MIT) on the board's path (`gba_mem` against a DDR2 model,
`gba_video`, `gba_fbw`), the result line read from the frame buffer (rows of 480 bytes, as the host reads them) (`check_text.py`); `tests.expect` holds what each program gives.
These programs stand in for "our ARM and Thumb test programs" of G5 (they test the same: conditions, branches, flags, shifts, data
processing, PSR transfer, multiplies, single/halfword/block transfers, SWP) and, for G9, the save memory (none, SRAM, Flash 64 / 128 KiB).

Bench results (2026-12-11, the user's BIOS): `arm`, `thumb`, `memory`, `bios`, `save/none`, `save/sram`, `save/flash64`,
`save/flash128` (400 frames each) all draw "All tests passed". The machine was held 0.00 % of its clocks (ROM: 14-19 line misses after
the boot), except with Flash: 1.20 %, because every save access goes to the DDR2 (the Flash tests erase and write 64 / 128 KiB).
The bench's own programs (`sim/arm.py`, a small ARM assembler; each program borrows its cartridge header from a jsmolka program at bench
time, so no header bytes are in the repository) start after the BIOS's intro (about 268 frames):
- G9 buttons (`run.sh pad`, `pad/make_pad.py`: KEYINPUT as a pixel): every source of `gba_pad` (app bits, both joysticks, Space, A, S,
  F3, F1) reaches exactly its KEYINPUT bit, 26 cases; the control with two swapped expectations fails.
- G8 sound (`run.sh sound`, `sound/make_sound.py`, `sound/check_sound.py`; 47,995 Hz at the filter's output): square 1 439.9 Hz, square 2
  879.3 Hz, wave 517.9 Hz, noise 258.0 Hz, direct sound A from DMA 1 and timer 0 511.8 Hz (expected 439.8 / 879.7 / 520.1 / 258.0 /
  512.0, within 2 %), each on both sides; everything off is silent (rms 0.3 against 4,170 for the quietest tone).
- G6 BIOS calls (`run.sh swi`, `swi/make_swi.py`, `swi/check_swi.py`): Div (8 cases with signs and the extremes), Sqrt (12, to
  0xFFFFFFFF), ArcTan2 (8), CpuSet and CpuFastSet (copy and fill), LZ77UnCompWram, RLUnCompWram, HuffUnComp (240 bytes each, the
  encoders in `swi/formats.py` checked against separately written decoders first), BitUnPack (2 and 1 bit to 8 and 4, offset, zero
  flag), BgAffineSet, ObjAffineSet, VBlankIntrWait (5, counted by the program's own interrupt handler, VCOUNT after), Halt: each result
  against what the script computes from GBATEK's definitions. ArcTan2 and the affine sets use the BIOS's own tables, not written down,
  so they are checked against exact trigonometry within a tolerance (0x80 of 0x10000; 2/256; 2 pixels). The control with one
  expected value changed fails.
- G9 save reload, EEPROM (`run.sh eeprom`, `save/make_eeprom.py`; jsmolka has no EEPROM test): a program reads block 0 (as games do at
  start; the core finds the 8 KiB size from that read's length), writes four blocks through DMA 3 from IWRAM; the save memory is kept and
  given to a reading program on a fresh machine, which finds all four; without it the reader fails. The kept file has block n at byte
  8n, its bits in the order sent: the layout other emulators' EEPROM .sav files use (`save/check_eeprom.py`). Both runs have the save
  detection on, as the app sets it: the BIOS and the program never select the SRAM window, the first EEPROM write locks the type
  (SAVE_FOUND 0x6C).
- Save type from the game (`tests.expect` "+detect"): jsmolka's `save/sram` on a cartridge set to EEPROM passes with the detection and
  fails without it (the control); `save/flash64` with the detection on still passes (a Flash cartridge is never switched). By hand
  (2026-12-11, not in `run.sh`: the image is Alex's): Minish Cap (SRAM-patched, EEPROM string) set to EEPROM with the detection creates
  File 1 ("Saving file...", 2,768 save writes, a 32 KiB file) and, given that file on a fresh machine, lists it again.
- G10 clock, the gateware's half (`run.sh rtc`, `rtc/make_rtc.py`: the S-3511A's serial protocol through the GPIO port, as games use it;
  `rtc/check_rtc.py`): written 2024-02-28 23:59:56 and 2099-12-31 23:59:56, after 6.02 s the core's port and the program both read
  2024-02-29 00:00:02 (leap day, weekday 3 to 4) and 2000-01-01 00:00:02 (two-digit year 99 to 00, weekday 4 to 5); a frozen clock
  expected fails. The hour's PM bit is not checked: Game Bub does not keep it (its own TODO).
- G10 clock, the app's half (`rtc/clock_test.cpp`, `rtc/check_clock.py`): `gba_clock.h` against Python's datetime, 687 cases (dates
  2000-2099 with leap days, month and year ends, weekday offsets, the round trip, the clock at load: saved plus the time off, saved
  when there is no wall clock, the wall clock when nothing is saved); the control that expects a saved clock unchanged fails.
- l2 (`run.sh l2`, the bench `../../gameboy/sim/l2/` of both cores): `layer2_gba.v` itself, as `tools/build_core.sh` stages it (the
  core's `rtl/ddt_regs.v`), with the host's side as `host/top.v` gives it on the board and loaded in the app's order (the
  user's BIOS, jsmolka's `arm.gba`): the machine runs, counts frames, publishes a frame, its caches miss and stall; the app's stop holds
  it and its release lets it run on; the frames lie where the host's layer reads them (rows of w * 2 bytes from FB_BASE + b * FB_STRIDE,
  none outside, the newest buffer whole). Controls: `app_pause` back in the halt line fails four checks (it held the machine from
  power-on: the first board start showed no BIOS intro); `rtl/gba_fbw.v` with the row stride of the template's old writer
  (352 pixels, CoreExample v0.1.2 `blocks/ddt/ddt_pixw.v`) fails the layout check.
  The window bus as the host has it: one register stage on the request and one on the ack and data (`top.v:533-549, 1609-1617`). With it the bench found a race in the cache clear: the app's first read after the CACHE write came before the cache's busy had crossed back and read 0; `rtl/gba_regs.v` now holds busy from the write until the cache's own busy has arrived (control `flush`). JTAG (`rtl/trx_jrd.v`, Alex 2026-12-11, audit A31): the window reads over the host's debug master as trxdbg `trx <off>` does (page to 0x101400, word from 0x101000), read only, in clocks the app leaves free; the bench reads ident and `video.fb_base` that way, alone and beside the app's reads. Controls: rvalid in the clock of the read (`jtag_valid`), the JTAG reads' acks left to the app (`jtag_ack`). Out with `features` without "jtag" (`NO_JTAG_DBG`).
- G4 caches (`run.sh mem`, `mem/make_mem.py`, `mem/check_mem.py`): the bench built a second time with an ideal memory in place of
  `gba_mem` (`sim_gba.v` `IDEAL`: ROM data the next clock, EWRAM and save two clocks after the request, never held). Five programs leave
  the same dump (EWRAM 256 KiB, the save memory, the picture) both ways: romwalk (a 2 MiB image: its upper MiB summed in order, 6,000
  halfwords at a stride of 0x2002 that conflicts in the cache, two reads past the image's end, 32 KiB by DMA 3 into EWRAM and summed
  there), ewrun (a routine copied to EWRAM that runs there, 12,000 rounds of halfword, byte and word stores read back over 128 KiB),
  and jsmolka's arm, thumb and memory. romwalk's and ewrun's results also equal the values the script computes. Held shares: romwalk
  0.22 %, ewrun 0.64 %, jsmolka's under 0.01 %. Control: the caches built with a write hit that leaves the line stale
  (`GBA_MEM_STALE_TEST`) change ewrun's dump. Only these memories sit behind the caches; IWRAM, VRAM, palette and OAM are block RAM in
  the machine, so the row's IWRAM/VRAM dump is the picture here.
- G7 pictures (`run.sh pic`, `pic/make_pic.py`, `obj/make_obj.py`, `pic/check_pic.py`): eleven still pictures (modes 0-5 with text and
  affine backgrounds, both bitmap pages, windows 0/1 and outside, alpha, brighten, darken, and the 34 sprites) are drawn and hashed;
  every picture must have colours and hash otherwise with red and blue swapped (the control). The references are the board's:
  `pic/pic.expect` gets a picture's hash once the board shows the same picture (G11); until then the bench reports "no board
  reference yet", writes a contact sheet (`.cache/pic/sheet.png`) and leaves the programs in `.cache/pic/*.gba` for the stick.
Not yet on the bench: G9's save reload for SRAM and Flash (the same uncached save path as the EEPROM's, not run on its own).

## 2. Decisions (Alex, 2026-12-10)

| # | Decision |
|---|---|
| D1 | Source Game Bub (not MiSTer GBA, not kewalker/gba-core) |
| D2 | BIOS: only the user's original file in the core folder's `roms/`; without it the core says so and does not start. No built-in BIOS |
| D3 | Savestates later. Out of v1: 2x resolution, shaders, rewind, cheats, sensors (gyro, tilt, solar, rumble), link |
| D4 | The cartridge clock (GPIO RTC) in v1, running on through the host's wall clock as in `gameboy` D11 |
| D5 | Speed: aim at full speed; slower on DDR2 misses only where it cannot be avoided, and then measured and reported |
| D6 | Input: USB gamepad first (SDK pad map); fallback joystick in either port = D-pad + A, Space = B, key A = L, key S = R, F3 = Select, F1 = Start |
| D7 | Benches that need the BIOS run only where the BIOS file is (locally); the pipeline skips them and says so |
| D8 | Provenance as in `gameboy` D12 |

## 3. Parts

- **P1 Source and provenance**, as `gameboy` P1 (shared vendored tree).
- **P2 Fit gate:** the clean machine synthesised alone for the XC7A50T (Vivado, out of context) before any glue.
- **P3 Fit, whole core:** routed with WNS >= 0 beside the host.
- **P4 Memories:** ROM (to 32 MiB), EWRAM (256 KiB) and saves in the DDR2 behind caches; IWRAM, VRAM, palette, OAM, BIOS in block RAM.
- **P5 The machine runs:** ARM and Thumb, exceptions, DMA, timers, interrupts, BIOS calls.
- **P6 Picture:** 240 x 160 into the frame buffer.
- **P7 Sound:** two direct-sound FIFOs and four PSG channels.
- **P8 Input and media:** ten buttons, ROM loading, save type by string scan, save files.
- **P9 Cartridge clock.**
- **P10 Menu and media** (Alex, 2026-12-11): the icon "GBA" in the style of MultiCore's core logos (`logo/make_icon.py`); the mount
  slot "Cartridge" (`app/desc.toml` [mount], the hooks `slot_spec`, `slot_mount`, `slot_eject`): "Persist medium mounts" stores the file's
  path and mounts it again at the next start, before the machine is released; started with no cartridge, the base holds the machine and
  opens the menu at Library (`needs_program` in `app/desc.toml`, MultiCore's T298 in SDK `sdk-0.6.3-82e91ea1`, audit A37): a cartridge
  that arrives in the empty slot is released by the base after the operation, one that replaces a running cartridge by the app; the hooks
  `init` (hold) and `release` (run) make Reset restart the game with its save memory. A save of a restored cartridge is registered once the write-back service is there
  (it is not while the start restores, audit A38). Loading progress (MultiCore's T312, SDK `sdk-0.6.4`, base 4.2; audit A39): "Play" is the menu's job (`job = true`) and `slot_mount` loads in steps (`slot_steps`), 128 KiB of the image a step with the percentage; <- cancels and leaves the slot empty; a call that is not stepped loads in one. The load itself waits on the base's SD read (~240 KB/s, MultiCore T297 D13). Board 2026-12-17: works; in the restore at the start the base rebuilds its boot-screen box on every step, which flickers (audit A47, MultiCore #395).
- **P11 Pace and sound** (Alex, 2026-12-11): a memory that is late holds the whole machine, the sound chip included. On the board the
  machine stood 0.3 % of the time without sprites, 1-3 % with them (Hyrule in Minish Cap: 50,000 ROM line misses a second, up to 7 % in
  50 ms windows), so the game ran up to 7 % slow in steps of tens of milliseconds and its music wavered audibly. The raw clock runs at
  18.44 MHz (`rtl/gba_clk.v`, 9.9 % above the machine's rate, room the last route's WNS of +7.8 ns at 16.78 MHz allowed); TrxGba's pacing
  grants the machine 1,107,400 of every 1,217,091 raw clocks and lets it take one only while it owes one, so after a hold it catches up
  at the raw clock's rate (the debt capped at 16,383 machine clocks, about 1 ms; Freeze and the menu are no debt). The audio filter runs
  on the machine's clocks (a BUFGCE passes the raw clock after each machine clock) and gives 48 kHz of machine time; a FIFO of 128 pairs
  in mclk (`rtl/gba_aufifo.v`, playing from half full) hands them to the host's I2S frames. The pacing's rate is chosen so that the two
  rates are equal: the machine runs at 16,778,297 Hz, 64 ppm above 2^24, because the host's frames are 48,003 Hz (both clocks from the
  board's one crystal; `chisel/generate.sh` reads the factors from the two MMCMs). The cartridge clock counts seconds of the raw clock
  (a marked edit of Game Bub's `Rtc.scala`). The cartridge sees the bus once per machine clock (a marked edit of `EmulatedCartridge.scala`):
  Game Bub's controller gives its request address depending on its enable, so in a paced clock without enable the GPIO took another
  request's address and was released before the machine took its data (the bench's clock program read bits of the ROM, `run.sh rtc`). The registers LAG_MAX, AU_UNDER, AU_OVER and AU_LEVEL (0x130-0x138) show the board's figures.
  The limit: the machine keeps real time while its holds take less than 9.9 % of its clocks over any stretch longer than the 1 ms debt;
  the board's worst 50 ms was 7 %. The bench's ROM walk (the ROM read in order, no line used twice) holds it more: the debt reaches the
  cap and the machine runs slow there, as before the pacing (the sound then loses pairs: the FIFO refills from half after it runs empty).

## 4. Scenarios

| # | Part | Scenario | Control |
|---|---|---|---|
| G1 | P2 | Vivado synth-only of the clean machine for the XC7A50T reports its LUT, FF, tiles and DSP; with the host's measured share it says go or no-go, decided with Alex | the same run with a known-large part left in must report more |
| G2 | P1 | as `gameboy` S1 | as there |
| G3 | P3 | the core routes, WNS >= 0, numbers from `utilization.rpt` | red when over |
| G4 | P4 | our ARM/Thumb programs plus a ROM-walking and an EWRAM-running one give the same EWRAM, save and picture dumps through the DDR2 model as with an ideal memory; the held share of clocks is reported (D5) | a stale cache line changes a dump |
| G5 | P5 | our ARM and Thumb test programs (data processing with all flag cases, shifts, multiplies, LDM/STM, SWP, BX, exceptions, banked registers) store their pass signature | one opcode patched to a wrong condition fails |
| G6 | P5 | BIOS calls (Div, Sqrt, ArcTan2, CpuSet, CpuFastSet, LZ77/Huffman/RL, BitUnPack, affine sets, Halt, VBlankIntrWait) against values computed by the bench script; local only (D7) | one expected value changed fails |
| G7 | P6 | test programs for modes 0-5, affine sprites, windows, blending hash the frame buffer against the reference checked on the board | red and blue swapped changes the hash |
| G8 | P7 | direct sound from a DMA FIFO and each PSG channel show their frequencies, the others silence | all off must be silent after a non-silent run |
| G9 | P8 | ROM into DDR2, save type found, save written on change and reloaded; ten button bits from pad and fallback | without the save file the RAM is empty; two keys swapped fails |
| G10 | P9 | the GPIO RTC reads the wall clock and advances by the time off | a frozen clock fails |
| G11 | all | Alex's cartridge files (SRAM, Flash, EEPROM, one with RTC) play on the board, saves survive a restart | hand step, with a photo |
| G12 | P10 | on the board: a cartridge started with "Persist medium mounts" on is running after the next start of the core; with the slot empty (Eject) the next start opens the menu at Library; Reset restarts the game and keeps its save; the menu shows the icon | hand step, with a photo |
| G13 | P11 | `run.sh pace`: the pacing grants the machine's rate per raw clock (within 0.02 %), the machine takes no clock more than granted and at most the cap fewer while its memories hold it, the filter gives 48 kHz of machine time; `run.sh l2`: through layer2 with the host's 48,003 Hz frames the sound FIFO fills, plays, and never runs empty nor drops a pair. On the board: AU_UNDER and AU_OVER stay 0 while a game plays (Hyrule), the frames come at 59.73 a second, and Alex hears no wavering | the pacing off and the filter on the raw clock fail `pace`; the filter on the raw clock and a FIFO without reserve fail `l2` |

## 5. Later (not in v1, by decision)

Savestates (D3), and everything D3 lists as out.
