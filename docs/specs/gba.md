# Spec: Game Boy Advance core (`cores/gba/`)

**Status:** decided with Alex 2026-12-10, nothing of the machine built. `cores/gba/` is still the example core's copy.
**Replaces:** TRX64U MultiCore T183 (`docs/specs/T183-gba-core.md` there, PROPOSED). T183's verdict stands as the risk of this core: the
machine is expected at or over what fits beside the host (T183: MiSTer GBA estimated 18,500-20,000 LUT, kewalker/gba-core about 20,800
yosys LUT, against about 17,000 LUT that core and glue have ever had in a routed flat build). Only Vivado decides it: step G1 below.
**Order:** after `gameboy` (TODO.md).

## 1. The machine and its source

Source: [Game Bub](https://github.com/elipsitz/gamebub), read at `db5a26e9`, `fpga/src/main/scala/gba/` (ARM7TDMI, PPU, DMA, timers, APU,
cartridge emulation with SRAM/Flash/EEPROM backup, GPIO RTC, link). Licence CERN-OHL-S-2.0 as for `gameboy`. Game Bub runs it on an
XC7A100T; its size on the XC7A50T is the open question.

Read so far: `Bios.scala` reads the BIOS from external storage and models the BIOS read lock; `src/main/resources/agb_bootstub.s` is a
stub "patched into official BIOS at 0x68" to skip the boot animation, so Game Bub expects the original BIOS. Not read yet: clocks, memory
interfaces and their latency tolerance (`mem/EwramController.scala`, `cart/CartridgePrefetch.scala`), the size of the generated Verilog.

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

## 4. Scenarios

| # | Part | Scenario | Control |
|---|---|---|---|
| G1 | P2 | Vivado synth-only of the clean machine for the XC7A50T reports its LUT, FF, tiles and DSP; with the host's measured share it says go or no-go, decided with Alex | the same run with a known-large part left in must report more |
| G2 | P1 | as `gameboy` S1 | as there |
| G3 | P3 | the core routes, WNS >= 0, numbers from `utilization.rpt` | red when over |
| G4 | P4 | our ARM/Thumb programs plus a ROM-walking and an EWRAM-running one give the same IWRAM/VRAM/palette dumps through the DDR2 model as with an ideal memory; the held share of clocks is reported (D5) | a stale cache line changes a dump |
| G5 | P5 | our ARM and Thumb test programs (data processing with all flag cases, shifts, multiplies, LDM/STM, SWP, BX, exceptions, banked registers) store their pass signature | one opcode patched to a wrong condition fails |
| G6 | P5 | BIOS calls (Div, Sqrt, ArcTan2, CpuSet, CpuFastSet, LZ77/Huffman/RL, BitUnPack, affine sets, Halt, VBlankIntrWait) against values computed by the bench script; local only (D7) | one expected value changed fails |
| G7 | P6 | test programs for modes 0-5, affine sprites, windows, blending hash the frame buffer against the reference checked on the board | red and blue swapped changes the hash |
| G8 | P7 | direct sound from a DMA FIFO and each PSG channel show their frequencies, the others silence | all off must be silent after a non-silent run |
| G9 | P8 | ROM into DDR2, save type found, save written on change and reloaded; ten button bits from pad and fallback | without the save file the RAM is empty; two keys swapped fails |
| G10 | P9 | the GPIO RTC reads the wall clock and advances by the time off | a frozen clock fails |
| G11 | all | Alex's cartridge files (SRAM, Flash, EEPROM, one with RTC) play on the board, saves survive a restart | hand step, with a photo |

## 5. Later (not in v1, by decision)

Savestates (D3), and everything D3 lists as out.
