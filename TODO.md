# TODO

One line per item; details in the specs and the history below.

| # | Item | State |
|---|---|---|
| 0 | Example path end to end with both cores as `new_core.py` made them: GitHub pipeline, builder row, pre-release `.cor`, board | pipeline green, pre-releases out; board 2026-12-11: black (halt line), then noise (row stride), both fixed; `a1c486f5`: picture and sound good in both, GBA faults in rows 7, 8 |
| 0.1 | Vivado host | builder (row 2026-12-10); `ephemeral` 2026-12-11/12: its first run hung after synthesis (audit A41), back on the builder (Alex); `ephemeral` since 2026-12-22 with the organization's setup, first Vivado run there open |
| 0.2 | CoreExample audit findings to upstream ([docs/coreexample-audit.md](docs/coreexample-audit.md)) | checked against v0.1.2: all fixed or stated except A6 (partly) and A18 (open); A28-A33 new (2026-12-11), A34-A39 new (2026-12-11), A43-A46 new (2026-12-14); v0.1.3 fixes A29, A32, A33 (merged); A28, A30, A31 open; SDK 0.6.4 fixes A39 (2026-12-16); A47 new (2026-12-17, MultiCore #395); A48 fixed by the registry pin `2a65fdb2` (v0.2.2 in the registry, 2026-12-21), A48 new (2026-12-17) |
| 1 | `gameboy`: Game Bub vendored + generated, machine on an ideal memory (spec S1, S2, S6) | done 2026-12-10: acid2 pixel-exact, Mooneye baseline |
| 2 | `gameboy`: cartridge in DDR2, mappers, picture, sound, input, saves, clock (S3-S10) | routed, S4-S9 pass on the bench (2026-12-11); S10 on the board |
| 3 | `gameboy`: savestates (S11) | open |
| 4 | `gameboy`: board session (S12) | open |
| 5 | `gba`: fit gate G1 | done 2026-12-11: routed at 83.9 % LUT, Alex: go |
| 6 | `gba`: the rest per spec | built ahead of G1 (2026-12-11, Alex: "bis zum fertigen gba"): machine, memories, app, bench (G5 via jsmolka, G6, G8, G9 buttons, save memory and EEPROM reload, G10 pass); G1/G3 (routed, WNS +0.239 ns, 83.9 % LUT, pre-release gba-fa4da3d5); G4 bench green; G7 bench drawn, references from the board open; G11 open |
| 7 | Both cores: Reset and Restart Core did nothing (the hooks `init` / `release` were empty, audit A34): `init` now holds the machine, `release` lets it run | built 2026-12-11; board open |
| 8 | `gba` board: Minish Cap could not save: the image is patched to SRAM but keeps its `EEPROM_V124` string, so the app set EEPROM and the SRAM window stayed empty (bus trace in the bench). The core now turns EEPROM / no save into SRAM at the game's first SRAM access (`TrxGba` saveDetect, as mGBA) | built 2026-12-11, bench; board open |
| 9 | Both cores: the window readable over JTAG (`trxdbg.sh trx <off>`, `rtl/trx_jrd.v`; Alex's wish, audit A31), off with `features` without "jtag" | built 2026-12-11, l2 bench; board open; off in `gba` since 2026-12-22 (`NO_JTAG_DBG`, Alex: the slices are needed), `gameboy` keeps it |
| 10 | Both cores: the cache clear's busy read 0 right after the CACHE write (it crosses two clocks; the app could start on a half-cleared cache); `{gb,gba}_regs.v` hold it from the write | fixed 2026-12-11, l2 bench (control `flush`) |
| 11 | Both cores: icons "GB" / "GBA" in MultiCore's logo style (they were the example's colour bars, audit A35) | done 2026-12-11 |
| 12 | Both cores: mount slot "Cartridge" with "Persist medium mounts"; started with no cartridge the menu opens at Library (F3) (Alex, 2026-12-11; spec P11 / P10) | built 2026-12-11; 2026-12-13 SDK `sdk-0.6.3-82e91ea1` (MultiCore's T298): `needs_program` replaces the app's open of Library; CI green with the emulator round (A40), pre-releases `gameboy-e9888f90` / `gba-e9888f90` on the card; board open |
| 13 | Both cores: progress while a large cartridge loads (Alex, 2026-12-11) | built 2026-12-16 on SDK `sdk-0.6.4` (MultiCore T312, base 4.2): "Play" is the menu's job, `slot_mount` steps at the start and in a config, 128 KiB a step, <- cancels (A39 fixed); host harness green, CI green (run 49916048929); board 2026-12-17 (Alex): Play, cancel, restore and config load work; the boot screen's box flickers on every percent in the restore at the start (SDK, A47, MultiCore #395). The 70 s of Minish Cap stay the base's SD read (~240 KB/s, MultiCore T297 D13) |
| 14 | `gba`: the sound wavered (Alex, 2026-12-11): memory holds slowed the machine 1-7 % in steps; raw clock 18.44 MHz, pacing with catch-up, filter on machine time, sound FIFO (spec P11, G13) | built 2026-12-11, bench `pace` and `l2`; Vivado on the builder 2026-12-12 (clk0 +3.36 ns, 85.2 % LUT); board open |
| 15 | Both cores: SemVer on every build: `manifest.json` `version` is the `.cor`'s own (`x.y.z-dev+<sha8>`, `x.y.z` on a tag `v<x.y.z>`); after each release `core.toml` `version` moves to the next one (MultiCore, Alex 2026-12-14; audit A43) | built 2026-12-14 (branch `semver`, merged); released v0.2.0 2026-12-14 (Alex: not v0.1.0, whose name CoreExample's tags v0.1.0-v0.1.3 in this history hold, audit A45); released v0.2.2 2026-12-21 (run 50757225842: `gameboy-v0.2.2`, `gba-v0.2.2`, full releases); released v0.2.3 2026-12-22 (run 51072006750); `core.toml` 0.2.4 is the next |
| 17 | Own files (core-example #33, MultiCore T342) and the core boot ROM: with Core program = Flash both cores probably stayed black up to v0.2.2 (host boot ROM, MultiCore #392) | built 2026-12-22, on `main` (Alex: both together); `gameboy` routed (WNS +0.080 ns); `gba` did not place with JTAG (run 50998134303), without it routed (WNS +0.063 ns, 26,578 LUT, 8,100 of 8,150 slices); run 51002467480 green, pre-releases `gameboy-954fcb32` / `gba-954fcb32`; board 2026-12-22 with these builds, start with Core program = Flash included (Alex: "klappt alles"); release v0.2.3 |
| 16 | Registry entries through MultiCore's reusable workflow `publish-entry.yml` in `trx64-mc/registry` (T239.4.5) | built 2026-12-14: pipeline job `registry` calls it for a tag v<x.y.z> (pinned `2a65fdb2` since 2026-12-18; full releases only, Alex), both cores experimental; proven with v0.2.0: registry PR #8 (`gameboy` 0.2.0, `gba` 0.2.0, signed, opened by the app) merged by the registry's own checks. The own step built before is parked unpushed (local branch `registry-app`, audit A44). v0.2.1 (2026-12-17) was refused (A48); v0.2.2 (2026-12-21) is in: registry PR #56 (`gameboy` 0.2.2, `gba` 0.2.2) merged, both entries stable (no `listed`; Alex, 2026-12-21), with the pin `2a65fdb2` (registry PR #36, the SDK's own checker) |

Not built by decision (Alex, 2026-12-10): Super Game Boy, mappers other than MBC1/2/3/5, rewind, cheats, link cable; for `gba` also
savestates, 2x resolution, shaders, sensors. Untested by decision: the GitHub-fork behaviour of CoreExample (this repository is a copy,
not a fork: an owner cannot fork his own repository).

## History

- 2026-12-10: repository started as a copy of CoreExample `ba7af86`; `new_core.py` for `gameboy` (GBOY) and `gba` (GBAD); decisions of the
  specs taken with Alex; source Game Bub; audit of CoreExample started.
- 2026-12-10: first run (host `none`) red at `fetch` as expected; upstream added Vivado host `builder` (D17) and this repository's row;
  merged CoreExample `v0.1.2`, host `builder`, approvers = Alex's account.
- 2026-12-10: run 48649717132 green: the builder built both entries (WNS +0.330 / +0.106 ns), emulator round green, pre-releases
  `gameboy-02f99504`, `gba-02f99504`. Baseline host + example core: 13,097 LUT, 26.5 block RAM tiles, 33 DSP.
- 2026-12-10: Game Bub's `gameboy` package vendored (`chisel/`), our top `TrxGameboy`, Verilog generated (`rtl/gamebub_gb.sv`, 4,761 LUT
  by yosys); SameBoy boot ROMs built in; bench `sim/run.sh`: acid2 equal to the references, also through the cache and a DDR2 model;
  Mooneye baseline (Game Bub fails most cycle-timing tests); Game Bub's MBC1 RAM bank in mode 0 fixed (`TrxMbc1`).
- 2026-12-10: `layer2_gameboy.v` drives the machine: own MMCM (8.388600 MHz), `gb_regs` (block `gb`, `rtl_check` agrees), cache on `c_*`,
  `gb_video` (LCD-off frame, colour correction, DMG palette) into `ddt_pixw` (since 2026-12-11 the core's own `gb_fbw`), Game Bub's audio filter to 48 kHz, `gb_pad`. App `gameboy.cc`:
  load, header, boot ROM choice, save file through the write-back service with the MBC3 clock, palette. acid2 pixel-exact on the board's path.
- 2026-12-11: `gameboy` routed on the builder (WNS +0.251 ns, 19,103 LUT, 49 tiles). Benches added: mapper banks and MBC3 clock (S5),
  sound channels (S8), pad and fallback (S9); `run.sh all` passes. `FROM` files of `chisel/` and `boot/` rewritten as TOML (lint).
- 2026-12-11: pipeline green, pre-release `gameboy-51666005`. The app had not compiled (string helpers the SDK lacks; lint's dry run does
  not compile, audit A27). Game Boy Color at double speed: mapper bench (with the MBC3 clock) and sound bench pass.
- 2026-12-11: `gba` bench: buttons, sound (PSG + direct sound), the cartridge clock (gateware and app), an EEPROM save kept and
  reloaded, and the BIOS calls (G6) pass. Bench fix in both cores: the e_ port model took a word with the e_rdy of the clock before, so about one frame-buffer
  word in nine was lost unseen.
- 2026-12-11: `gba` first Vivado run (builder): placement refused, block RAM 163 of 150 RAMB18. Two of our memories were written with a
  byte part select at a variable position and built one bit wide per block RAM; fixed (byte enables, EWRAM cache data a halfword wide),
  both caches 8 KiB.
- 2026-12-11: `gba` second Vivado run: block RAM fits, LUTs do not (about 95 %). Game Bub's sprite line buffer rebuilt as LUT RAM with
  valid bits (one edit of the vendored tree, proven by an old/new picture comparison), the host without its C64 video path.
- 2026-12-11: `gba` routed (third run): WNS +0.239 ns, 27,366 LUT (83.9 %), block RAM 67.5 of 75; pipeline green, pre-release
  `gba-fa4da3d5`.
- 2026-12-11: `gba` G4 bench (caches against an ideal memory, five programs, stale-line control) green; G7 bench: eleven picture
  programs and the sprite program, hashed, contact sheet; the board's references come with G11.
- 2026-12-11: `gba` G1 decided with Alex: go at 27,366 LUT (83.9 %), block RAM 67.5 of 75; MultiCore has fuller cores that route.
- 2026-12-11: the template's placeholder pre-releases `gba-02f99504`, `gba-51666005`, `gameboy-02f99504` and their bitstream entries
  `bit-gba-7b082b02692f59b5`, `bit-gameboy-baf1921ab4562d8a` deleted with their tags (Alex).
- 2026-12-11: first board start of both cores (FTP to /SD/cores, the GBA BIOS in /SD/cores/gba/roms): menu fine, after Play black and
  silent, no boot animation, no BIOS intro. JTAG showed the image in DDR2 and no frame ever written. Cause (found by the MultiCore
  session): both layer2 files had `app_pause` in the machine's halt line; it is a permission, 1 on the board the whole time. Fixed;
  `run.sh l2` runs the board top with the host's side and fails with the old line. Audit A31 (debugging in the template), A32 (no
  layer2 bench in the template).
- 2026-12-11: second board start (`d3bc0c23`): Game Boy with Zelda, the music right, the picture noise and stripes. JTAG: the frame
  buffers hold the right picture, in rows 704 bytes apart (the template's `blocks/ddt/ddt_pixw.v`, stride fixed to 352 pixels); the
  host's layer reads rows of w * 2 (320, GBA 480). Each core now has its own writer (`rtl/gb_fbw.v`, `rtl/gba_fbw.v`, rows back to
  back), the machine benches read as the host, `run.sh l2` checks the layout with the template's writer as a control. Audit A33.
- 2026-12-11: sync to CoreExample v0.1.3 (A29, A32, A33 built upstream; `blocks/ddt/` removed). Before the merge each core took its
  own copy of the template's `ddt_regs.v` (the GBA's former override, reset values as parameters) and `ddt_clk_load.v` into `rtl/`;
  `ddt` left `blocks`. `sim/l2/l2.sh` runs without arguments as `ci/lint.sh core:<id>` calls it (GBA: a wrapper, skips without
  GBA_BIOS); its writer control now sets the core's own writer to rows 352 pixels apart.
- 2026-12-11: board with the `a1c486f5` cores: picture and sound clean in both (Link's Awakening, Minish Cap); the Game Boy's save
  file is written. Two GBA faults found (rows 7, 8): Reset and Restart Core do nothing (empty `init` / `release` hooks, read in
  MultiCore's `hookhost.cc`, `boot.cc`); the EEPROM save never reaches the DDR2 (read over JTAG), cause open.
- 2026-12-11: the window readable over JTAG in both cores (`rtl/trx_jrd.v`, row 9); the l2 bench models the host's register stages on
  the window and found the cache clear race (row 10, fixed). TRX64U-FW (TRX64-Ultimate `cart_fill.v`) checked our save write against
  theirs: 16-bit `c_addr` units, byte mask, data with `c_en`, one accept; `gba_mem.v` matches all four. Audit A34-A36.
- 2026-12-11: row 8's cause: the board's registers over JTAG (CTRL 0x69 EEPROM, `rom_last` right, no save write, the save area
  0xFF) and the bench with the same image to "File 1 corrupted": 600 accesses to the SRAM window 0x0E00xxxx, none to the EEPROM's.
  The image is SRAM-patched with its EEPROM string kept. Ruled out by controls: the EEPROM path (IWRAM and EWRAM buffers), the trimmed
  image (padded to 16 MiB fails the same). Fix: the save type from the game's first access (`TrxGba.scala`, CTRL b7, SAVE_FOUND 0x101);
  Game Bub's table and the Classic NES Series (code F...) stay fixed, as mGBA's overrides.
- 2026-12-11: Vivado host `ephemeral` (Alex: "wir bauen ab jetzt damit weiter"): CoreExample's own host with `ci/ephemeral/` from
  Kawari; the App `trx64-hetzner-vivado` installed on this repository, secrets `HCLOUD_TOKEN` (a token of its own, project
  `gh-trx64-ephemeral`) and `EPH_APP_KEY` (a key of its own) set by Alex, variable `EPH_APP_ID`. The project's 8 dedicated vCPUs are
  shared with TRX64-Ultimate and Kawari: a third server fails while both run (Alex: accepted, builds rarely overlap).
- 2026-12-12: the first `ephemeral` run (48913588821, ccx23 in nbg1) synthesized in 4 min and then sat idle (CPU 2 %, no disk, no log
  line) for 75 min; cancelled, the server deleted by the sweep (86 min, EUR 0.28 net). No log of the hang exists (audit A41). Back on
  the builder (Alex: "Das kostet sonst pro Stunde ein paar Cents"); the App, the secrets and the variable stay.
- 2026-12-11: rows 7, 11, 12: both apps got the hold/run hooks, the mount slot "Cartridge" and the menu at Library on an empty start
  (from MultiCore's NES pattern, `cores/nes/app/lib/nes.cc:159-179`); the icons "GB" / "GBA" follow MultiCore's
  `tools/core_logos/build.py`. Compiled against SDK 0.6.3 (a misspelt register name fails), `lint core:gameboy` and `core:gba` green.
  Row 13: a file action cannot report progress in SDK 0.6.3 (A39).
- 2026-12-13: row 12: SDK pinned to `sdk-0.6.3-82e91ea1` (MultiCore main 7b0f76d3, release 0.3.2), by `tools/sdk_pin.py` in this repository
  as MultiCore said (audit A42). It carries T298 (the base sets "a program is loaded" from `slot_spec` of a hooks core, SDK api.md
  9.7.14), so both apps name `needs_program` / `program_ext` and the poll's `goto_screen` and notice are gone; a load into the empty slot
  no longer runs the machine itself (the base releases after the operation), a load that replaces a running cartridge does. A39 is not in
  it (MultiCore: not planned). Run 49101946464 green: the emulator round passes both cores as `program` cores (the first end-to-end
  proof of T298, told to MultiCore); both pre-releases on the card (SHA-256 read back).
- 2026-12-11: row 14: measured over JTAG (STALLS, FRAMES, the miss counters every 50 ms): the machine stood 0.3 % of the time without
  sprites, 2.8 % in Minish Cap's Hyrule (50,000 ROM line misses a second, up to 5 % in 20 ms windows, 7 % peaks), 8.7 machine clocks a
  miss. Every hold stopped the sound chip while the filter ran on, so the music slowed and sped with the scene. The core now runs on an
  18.44 MHz raw clock and TrxGba grants the machine its 16.78 MHz (1,107,400 / 1,217,091), catching up after a hold; the filter runs on
  the machine's clocks (BUFGCE) and a 128-pair FIFO in mclk feeds the host. The pacing makes the filter's 48 kHz of machine time equal to
  the host's 48,003 Hz frames (machine 64 ppm above 2^24). Game Bub's RTC got its clock rate as a parameter (marked edit). The pacing broke the bench's clock
  program (it read ROM bits in place of the clock's): Game Bub's cartridge edges, GPIO address and GPIO/EEPROM release ran on every raw
  clock while the controller's address depends on its enable; they now run once per machine clock (marked edit). Bench: `pace`
  (granted 16,778,297 Hz, taken exactly, filter 48 kHz of machine time; the controls fail), `l2` (the FIFO through layer2).
- 2026-12-14: row 13: the 70 s Minish Cap waits at "Starting the core" are the base's SD read: 16 MiB at the 240 KB/s MultiCore
  measured in T297 D13 (SPI at 12.5 MHz, one CMD17 per 512-byte sector, `host-app/software/io/sd_card/sd_card.cc:266-301`); the progress
  is MultiCore's T312 (PROPOSED, Alex confirmed it there). Row 15: `manifest.json` said `"version": "0.1.0"` on main pre-releases
  (`gba-e9888f90`) while the `.cor` said `0.1.0-dev+e9888f90`; `ci/release.py` now writes the `.cor`'s own, CoreExample's fix of branch
  `semver` (trx64-mc/core-example) taken word for word (A43). Row 16: the registry step through the organization's app was built
  (54 test checks green on the Mac) and stopped before any push: MultiCore moves publishing into one reusable workflow of the registry
  (Alex: "stop the others"); the branch `registry-app` stays local until Alex decides (A44).
- 2026-12-14: row 16: MultiCore's `publish-entry.yml` is merged in `trx64-mc/registry` (PR #6, `5663938d`); the pipeline's job `registry`
  now calls it for a tag v<x.y.z> with the tags the job prerelease published (`gameboy-v<x.y.z> gba-v<x.y.z>`), maintainer Jondalar, the
  app's id and the two secrets by name; upstream's own job (build image without ssh-keygen, A44) is gone from this pipeline. MultiCore's dry
  run of the workflow over `gameboy-e9888f90 gba-e9888f90` was green (both `0.1.0-dev+e9888f90`). trx64.toml [registry] names the new
  registry and the maintainer (they feed `registry-entry.json` and the plan's summary only).
- 2026-12-14: rows 15, 16: Alex asked for a release ("ich setze keine tags. Mach einen release") and chose v0.2.0: the names v0.1.0 to
  v0.1.3 are CoreExample's tags, merged into this history (A45). Both `core.toml` to 0.2.0 (the version moves no bitstream key,
  `ci/keys.py` CORE_KEYS), then the tag v0.2.0, then 0.2.1 as the next.
- 2026-12-14: release v0.2.0 (tag on `93387e2`, run 49393768158 green): releases `gameboy-v0.2.0` and `gba-v0.2.0` (both 0.2.0, published
  as GitHub pre-releases by `ci/release.py`); the registry workflow opened trx64-mc/registry PR #8 as `trx64-mc-publisher[bot]`, the four
  files signed, and the registry merged it (check, decide, merge green). `core.toml` of both cores to 0.2.1, the next release.
- 2026-12-14: row 16: Alex: "In die registry gehen nur releases. Kein pre Zeugs." `gameboy-v0.2.0` and `gba-v0.2.0` turned into full
  releases (assets unchanged, the registry's sha256 still theirs); `ci/release.py` publishes a tag v<x.y.z> as a full release
  (CoreExample's commit 200ab09 taken word for word, audit A46); the registry refuses pre-releases and drafts since `d7420ea1`, the pin of
  the job `registry` now.
- 2026-12-16: row 13: MultiCore's T312 (PR #382, merged by Alex) is in SDK `sdk-0.6.4` (a full release from MultiCore main `cad48197`, base
  API 4.2). Alex: "Bau das jetzt so", after MultiCore's advice to pin it here now: `sdk.pin` moved to `sdk-0.6.4` by `tools/sdk_pin.py`
  (the same pin core-example PR #9 carries, not merged yet; audit A42). Both libraries load in steps: `gba.load` / `gb.load` answer
  `more` while the menu's job of "Play" (`desc.toml` `job = true`) calls them, and `slot_mount` answers `SLOT_MORE` while the base steps
  it (the table now reaches `slot_steps` = 1: the restore at the start with its boot screen, the menu's config job); 128 KiB of the image a
  step with `ctx.job_progress`, the save, the clock and the start in the last; <- (`ctx.job_cancelled`) lets go of the half load and leaves
  the slot empty; a call that is not stepped loads in one as before; a path that does not fit the slot's spec (260 bytes) is refused (it
  would restart every step). Checked on the Mac: both `desc.toml` compile with the SDK's `descrec.py`, `app_build.py --dry-run`, both
  libraries compile (gnu++11 with the SDK's headers), and a host harness with fake services (scratchpad, not in the repository) passes both
  libraries: 8 steps of a 1 MiB file with a rising percentage, `slot_spec` 0 while half in, the image in the DDR2, cancel, one call,
  a base 4.1 (`abi_minor` 1) loading in one, another file restarting, eject and a read error dropping the half load, the long path; its
  control (cancel without the drop) fails. In SDK 0.6.4 the 4.2 lock still says `released = false`; MultiCore fixes it in 0.6.5.
- 2026-12-17: board test of the stepped load (`0.2.1-dev+624d4498`, both `.cor` from run 49916048929 on the SD, Alex added them): Play
  with the percentage and the bar, <- cancels, the restore at the start and the config load all work (Alex). The restore's boot-screen box
  is rebuilt on every percent and flickers: the base's `mount_restore` calls `ui_message` each step (A47), reported as MultiCore #395.
  `t312-progress` merged into `main` for release v0.2.1.
- 2026-12-17: v0.2.1 released from `main` 19fe8ce (Alex): run 50017895830 published `gameboy-v0.2.1` and `gba-v0.2.1` as full
  releases; its registry job stopped at the registry's `.cor` check (`a bad file type action`): the registry's vendored `descrec.py` predates
  T312's `job` flag (A48). No registry entry for 0.2.1 yet. `core.toml` 0.2.2 is the next.
- 2026-12-18: row 16: registry entries get the field `listed` ("hidden", "test", "stable"; MultiCore T239.4.6 D1, D2): F5 Download
  lists stable always, test only with "Show test entries" (F8 tab 4), hidden never. Alex: both cores `test`. The publish call passes
  `listed: gameboy=test gba=test` (withdrawn 2026-12-21: both stable); the job `registry` pins registry `2a65fdb2` (main, PR #36, the first commit that declares the input;
  inputs `release`, `maintainer`, `app-id` and both secrets unchanged there). That commit is 24 ahead of `02f5690c` and loads
  `cor_pack`, `descrec` and `libtab` from the newest SDK release (`tools/sdktools.py`), so it also clears A48 for the next tag.
  core-example v0.1.5 (MultiCore T320: a fork core starts with Core program = Flash) and sdk-0.6.7 (descrec file rows; no USB mouse
  reports without the library `mouse`) are not merged here yet.
- 2026-12-21: MultiCore T334: the SDK comes from `trx64-mc/sdk-foundation` (sdk-0.7.0, base 4.5); here it arrives with a merge of
  core-example main (Alex decides). T334 D4 (Alex): our gateware goes into the foundation's blocks as
  trx64-mc/sdk-foundation PR #1 (four blocks, copied byte for byte from `4ca0a6ea`): `chipsets/game-bub` (Game Bub's Chisel, our tops,
  both generated `.sv`), `trx-services/paced-audio-fifo`, `memory-and-mappers/{gb-cartridge-ddr2,gba-memory-ddr2}`; no boot ROM,
  BIOS or glue. MultiCore's review dropped `trx_jrd.v` (core-example's `example_jrd.v` is its newer state, f19f407's handshake: take it
  with the next upstream merge) and `*_fbw.v` (one more `ddt_pixw` writer; a shared block comes with T334); both stay here.
- 2026-12-21: row 16: Alex: both cores are listed, not test ("Die sollen ja gelistet sein"): the job `registry` passes no `listed`,
  so both entries stay `stable` as the 0.2.0 entries are (index read 2026-12-20).
- 2026-12-21: v0.2.2 released from `main` 16fb142 (Alex): main run 50756458363 green, tag run 50757225842 published `gameboy-v0.2.2`
  and `gba-v0.2.2` as full releases, and its registry job (check, send) opened trx64-mc/registry PR #56, merged: both entries 0.2.2,
  without `listed` (stable). A48 is fixed. `core.toml` 0.2.3 is the next.
- 2026-12-22: row 17: `host/bootrom_pkg.vhd` is core-example's core ROM (`c1e2ec0`); ours was the host's ROM with the fast start since the
  first import, which waits for JTAG in a core. `blocks/` is gone: `trx64mc-cli` 0.1.0 `adopt` (kit-0.1.0) put both cores' 200 staged files
  into `host/`, `cores/common/`, `vendor/`, `contract/`; the stage of both cores differs from v0.2.2's only by the boot ROM, the added
  `contract/` and `vendor/gideon/VENDOR.md`, by `trx_jrd.v` (the handshake of core-example `f19f407`), `core.toml` without `blocks` and paths in comments. Scripts, workflows, guides and
  `cores/example/` are core-example `5579a65`; our edits of `pipeline.yml` and `ci/release.py` are in them, the registry values come from
  `trx64.toml`. New there: the registry's `.cor` check on every `main` build. No merge from core-example any more. The SDK stays 0.6.4.
- 2026-12-22: `gba` of 0c536a2 did not place (run 50998134303: "failed to commit all instances", 28,860 LUT after synthesis); every
  routed build so far filled 8,138-8,150 of 8,150 slices. Alex: JTAG out of `gba` (`jtag_dbg` 673 LUT, `trx_jrd` 330 LUT): `defs` has
  `NO_JTAG_DBG`, because an empty `features` means "jtag" (audit A49). The l2 bench builds with the core's own `defs` and runs the debug
  build with JTAG beside it.
- 2026-12-22: row 17: board test of `gameboy-954fcb32` / `gba-954fcb32` good (Alex: "klappt alles"); v0.2.3 released on his word.
- 2026-12-22: v0.2.3 is out: run 51072006750 green, full releases `gameboy-v0.2.3` / `gba-v0.2.3`, registry PR #65 merged. `core.toml` 0.2.4 is the next.
- 2026-12-22: the repository moved from `Jondalar/TRX64U-MC-GameBoy` to `trx64-mc/gameboy` (Alex), with its releases and tags; secrets and
  variables come from the organization. Vivado host `ephemeral` as the organization's other cores. The bitstream keys are the same. The
  registry entries name the old repository until the next release; GitHub forwards the links.
