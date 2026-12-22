---
name: c64u-gateware
description: Working method for FPGA gateware of a TRX64U core (C64U / U64 Elite II, XC7A50T, Vivado 2024.1) - VHDL/Verilog changes in cores/<id>/ and the blocks, routing and timing failures, LUT and block-RAM budget, bitstream entries and pre-releases, board tests over JTAG. Use before changing a core's gateware, before pushing a commit that moves a bitstream key, and when a Vivado run fails.
---

> Copy of TRX64U-MultiCore `.claude/skills/fpga-gateware/SKILL.md` (T279 skill 1, T279.1 D12). The source is kept there. Paths below are MultiCore's tree: here the host files are the staged `host/` (the foundation's blocks: `blocks.pin`), a core is `cores/<id>/` (docs/upstream/layout.md), and there is no private builder (docs/upstream/pipeline.md). The section "Host contract or example" and the two RAM traps at the end of section 3 are this repository's own. The rest is MultiCore's maintainer text and is not rewritten here: DFX partials, `host/layers.txt`, `ci/plan.py`, the builder, the benches (section 6), the CI and release operations (sections 7 and 8), the person it names and the numbered runs are MultiCore's own. Here every core is a large core and the host is no partition.

# FPGA gateware in TRX64U-MultiCore: how we work

Started with the T79 DFX work (2026-10-11/12), carried on through T94-T121 and T284 (2026-12-19: no DFX any more). The machine is the
evidence: the code, the Vivado reports, the bench output and the board. Comments and prose are third choice.

## Host contract or example (this repository: read this first)

Two kinds of file, and the kind decides what you do with it.

- **The host's contract: change it only on purpose.** `host/`, `cores/common/`, `vendor/gideon/`, `vendor/icepi/`, `tools/` (copies of the foundation's blocks; a core that must differ has its own version in `cores/<id>/host/` and a row in `stage.toml`), the 247 ports of `layer2`
  (`contract/layer2_ports.txt`), the register window `cw_*` at 0x101A0000, the DDR2 ports `c_*`/`e_*`, the halt rule below and the `[video]`
  rules of the frame buffer (row stride = `[video] w` x 2 bytes for RGB565, rows 16-byte aligned, `nbuf` buffers at `fb_base + n x fb_stride`,
  `latest`/`seq`: `docs/upstream/core-guide.md`, "The frame buffer the host reads").
- **The example's own: copy, rename, change.** Everything in `cores/example/` (`layer2_example.v`, `rtl/example_*.v` = register block, frame writer,
  raster, picture, clock load, JTAG read, `sim/l2/`, `app/`). The picture path and the registers belong to your core; the example shows one way and states
  its fixed assumptions (352 x 200, 704 bytes a row, four buffers) in the first lines of its RTL files, `layer2_example.v`, `app/desc.toml` and `app/lib/example.cc`. `trx64mc-cli init` gives a new core its own
  renamed copies; change those, never assume a file under `cores/example/` is shared infrastructure.
- **Halt rule.** Never OR `app_pause` into a halt. It is a gate: `app_pause = gate_frz && !machine_ctl[4]` (`host/top.v:1289`), 1 on the board
  the whole time, so the machine is held from power-on. The app's stop already arrives in `c64_halt_req = machine_ctl[3] | (app_stop & app_pause)`
  (top.v:1293). The halt line is `c64_halt_req | mc_halt_s[1] | machine_ctl[1] | ctrl[1]` (`layer2_example.v`). Only a bench of `layer2_<id>.v` with the
  host's side of its ports sees this fault (`cores/<id>/sim/l2/l2.sh`; its control with `| app_pause` must fail).

## 0. The tree and its rules (T94)

- `host/` = the host: one flat full bitstream (T284). The boot ROM, the menu, the platform blocks and no machine. It has no
  partition, no floorplan, no pblock and no contract. Built by `ci/bitstream.sh c64u --lane host` (`build_host` in `ci/lib.sh`,
  `host/build.tcl`). Change it only with Alex's go.
- `cores/<name>/` = one core. Every core is a large core: its own full bitstream, built by `ci/bitstream_mono.sh` from
  `cores/<name>/mono/` (`build_mono.tcl`, the core's `mono_env`). `core.toml` = id, version, app, `experimental`, sources.
  `cores/common/` = IEC bus, 1541 drive and shared modules several cores read.
- A large core builds from its own copy of the host files (`cores/<id>/mono/host/`, `tools/check_large_copies.py`). The copies
  keep dead decoupler signals from the DFX time (T284 D7). **Nothing that a large core's key reads may change** without a new
  build of that core: `tools/vivado_lib.tcl` (hashed raw), `cores/<id>/mono/**`, the `shared:` files of `host/layers.txt`.
- Vivado runs with `host/` (host build) or the core's `mono/` folder as working directory: paths in Tcl are relative to it.
- There is no reference core and no null core. The host shows no picture of its own: its pixel layer runs a dummy raster.

## 1. Read, compare, plan. Runs only verify

A Vivado run costs 10-30 min on the builder; a wrong guess costs the next one too. Before a push:

1. List what the change touches: every module, every signal across a module edge, every RAM.
2. Read each consumer of a changed signal (who samples it, with which valid/ack/enable, in which clock). Write the
   comparison down (signal, consumer, needs, what the change gives).
3. Estimate the cost: LUT/FF per module, and the device total of the build it lands in.
4. Plan the check: which report line, bench line or board observation proves it.

Never iterate by trying directives or flags at random ("lotto"), never "poke" on the board to find a cause. If a run
fails, read the report first, name the cause, then change one thing. Alex expects the cause from the code, not a
series of experiments.

## 2. Budget and density

- The budget of a build is the device (XC7A50T) minus what the design already uses: read the LUT, RAMB36 and DSP lines of the
  last green run's utilisation report for the host or the core before planning. The host is one flat build, so its density is
  the whole device's. Routing results depend on the build above about 80 % LUT; no run is "safe" by margin alone.
- Routing failures were always density, never the number of crossing signals.
- History (DFX time, 2026-12-01..04, kept as the measurement): **above about 80 % LUT a region routes by luck.** `pb_l1` (host)
  at 14,174 of 17,400 LUT (81.5 %) routed in 6 min; the same design plus a 10-line change did not route (overlapping nodes
  12,923 -> 8,818 -> 5,777 -> 9,048 over four passes, WNS -1.84 ns), while the placer reported no congested window above level 5.
  Room came from the floorplan then, never from directive lotto. Watch `Number of Nodes with overlaps`: a pass that climbs back
  to thousands after falling to hundreds is not converging; cancel instead of waiting for the limit (`ci/lib.sh vivado_limited`).
- History: the reference core `c64ref` had to stay as large as the real DFX cores, and cutting crossing pins loose made every DFX core
  miss timing by 1.4-1.6 ns (2026-11-26). Both are gone with the partition (T284).
- Device facts (prjxray tilegrid of xc7a50t): clock region X1 starts at slice X36; region rows are slice rows 0-49 / 50-99 / 100-149;
  BRAM column 0 between X7|X8, column 1 X47|X48, column 2 X57|X58; DSP column 0 X11|X12, column 1 X53|X54.
- Measure before guessing: per-module utilisation from `utilization_hier_synth.rpt`, compared with the last green run.
- Gate control at the edge (request, enable, valid, ack, toggles, resets), not wide data buses whose consumers already
  qualify them.

## 3. Inference and language traps (all seen on this design)

- **A second write to a RAM array turns it into FFs or LUTRAM** (30k FFs once). One write port per RAM; a write address
  different from the read address gave LUTRAM even with `ram_style "block"`. Split a wide RAM into byte RAMs with one
  write each rather than one RAM with byte enables written from two places (A1200 floppy buffer: Vivado tied WEA to 0
  and the core read zeros - T97).
- **VHDL-2008 constructs fail in Vivado here**: `core_sources.tcl` reads VHDL without `-vhdl2008`. `process (all)`
  stopped the VC-20 core (CI 947); GHDL benches run in 2008 mode and do not see it. Check new VHDL with
  `ghdl -a --std=93c -fsynopsys -fexplicit -frelaxed-rules` in the container before pushing.
- Verilog: a signal used before its declaration is an implicit net. Lint with yosys (`-noautowire` / `check -assert`).
- Holding a register in reset blocks software that writes and polls it: reset once on an edge, do not hold.
- A core's full bitstream initialises its block RAM from the bitstream: ROMs and RAM start as built; the application writes what it loads at run time.
- **A RAM written at a byte part select of variable position builds one bit wide per block RAM**: `mem[a][8*i +: 8] <= d` with `i` not a constant
  (a GBA core: 163 RAMB18 of 150, its 16 KiB cache alone 128; Vivado then moved other memories to LUT RAM). Write byte enables with constant
  indices: `for (k = 0; k < 4; k = k + 1) if (be[k]) mem[a][8*k +: 8] <= d[8*k +: 8];`.
- **A RAM written from both ports is true dual port: at most 36 bits a port at any depth.** A wider word is several RAMs side by side, or one write
  port.

## 4. Timing

- A miss of a few ps on a path you did not touch is placement noise: post-route `phys_opt_design` (the core stage does
  this; zxnext went from -0.107 to +0.015 ns that way).
- A real miss on a path you added gets a register stage (ZX Next: z80n `ir` -> cache RAM address, -0.401 ns, fixed by
  holding the request capture and reading the RAMs from it - T116 S12).
- Read the worst path (`Source`, `Destination`, `Logic Levels`) before deciding which case it is.
- "A few ps" is noise only on a path you did not touch AND with few levels. -0.019 ns through 14 levels (9 CARRY4) in logic
  you changed is a real path (SNES `snes_cubic`, run 1093); retries will not save it.
- A combinational iteration loop through a DSP into its own enable (multiply -> add -> compare -> next z, one iteration per clock) cannot meet 100 MHz: pipeline the loop and interleave
  independent contexts so the throughput stays one iteration per clock; take the decision (compare, done) off the loop and let a context run one junk iteration until it arrives (ddt_mandel,
  run 1101 WNS -2.304 ns, 13 levels with 6 CARRY4 and a DSP; T168 S5).
- Observation logic (peak meters, counters, debug registers) taps values that are already registered, never the end of an
  arithmetic chain: the SNES hand-over peak on the cubic's output (saturation + |x| + compare in one clock) cost -0.141 ns
  (run 1091); it now takes the registered pair in two stages (|x|, then the maximum).
- Before adding a pipeline clock, find the consumer's latency budget in the code (SNES: the hand-over waits 12 clocks after
  a new pair, the cubic went from 8 to 9). Cheap stages: register a module's inputs locally when one source register fans
  out to two instances (`r2` -> `cl`/`cr`); split a multi-term sum over two clocks when the result is only delayed anyway
  (`b1` -> `b2` was a pure delay).
- The large-core flows (`cores/*/mono/build_mono.tcl`) retry (phys_opt, second placement) only when WNS < 0, so a +0.009 ns
  result is kept as is (Neo Geo). Read the margin, not only the sign.

### 4a. Deep logic where no clock may be added: patterns

A register stage is not always possible: the c64scpu 65C816 takes a step every 3 clk2x at 20 MHz (63.056 / 20 = 3.15), so a
fourth clock costs speed (T248). Then shorten the logic.

- Read the worst path in sections first. Take each section's time from the report (`Path(ns)` column): block RAM
  clock-to-out, decode, data mux, arithmetic, flag logic. Shorten the longest section. The density is not the cause when the
  congestion report has no window above level 5.
- A block RAM without its output register costs about 2.5 ns clock-to-out, plus the route out of the RAM column
  (`RAMB18E1` `CLKARDCLK -> DOADO` 2.453 ns, then 1.019 ns route; c64scpu class table, run 44854024836). A small table
  (thousands of entries of a few bits) can be a LUT ROM behind an address register: the same clock, the same values, and
  synthesis can merge the table with the decode after it.
- Arithmetic written as gate-level cells (full adders as sums of products, 4-bit ripple groups) does not use the carry
  chain: the decimal adder of the SNES core's 65C816 costs 10 LUT levels, 5.685 ns, for 8 bits. Write sums with `+`, so they
  map to CARRY4.
- A carry that runs through a correction (decimal adjust) is a carry-select case: compute each nibble for carry in 0 and
  for carry in 1 in parallel, and let the real carry only select (one mux per nibble).
- A select that arrives late: compute both candidates and put the mux behind the arithmetic.
- A sequence that a multicycle recipe gives several clocks can shift its clocks between stages: a lookup that takes its
  address one clock earlier leaves a full clock to its consumer. Read the earlier stage's path in the report before the move.
- A rewrite that must keep the function is proven by comparing old and new: every input where the space allows (8-bit
  operands, all carries and modes), pseudo-random inputs for the rest. Then one Vivado run. T248 §5 has the result of the
  c64scpu case.

## 5. Host and core interfaces (7-series)

- There is no partition any more (T284): no partition pins, no decoupler, no `contract/`, no partial bitstream.
- Every non-C64 core draws into a DDR2 frame buffer of the host's pixel layer through `e_*` (RGB565, `*_pixw`); the
  C64 cores (`c64u`, `c128`, `c64scpu`) use the host's vic_scaler (T119). A core that leaves `pix_*` idle still feeds the scaler a free
  running dummy raster so it locks.
- History: the old DFX edge (247 ports, decoupler, `tools/host_pin.sh --check`) is in the T79/T94 specs.

## 6. Simulation benches

- Benches run on the builder only (container `trx64-sim-env:4`, `nice -n 15`, every run in `timeout`, only when
  no CI job runs there (`docker ps`), at most 2). **Nothing heavy on the Mac.** Leave nothing running.
- Every bench has a control (mutation or `ctl_*`) that MUST fail; a bench that cannot fail proves nothing.
- `ci/sims.sh` reads the bench's verdict from its output: a control's own lines carry the prefix `ctl| ` or its
  expected FAIL reads as the bench's (CI 940). The CI log shows only the last 25 lines of a bench.
- `ci/sims.txt` budgets are for 16 benches at once on the builder: a bench that takes 3,100 s alone times out at 3,600 s
  under that load (atari_machine, CI 945). Split long benches into lines of 2-4 modes and declare each in `ci/sims.deps`.
- A bench that tests a helper module with synthetic input does not test the chip in front of it: say what it drives
  (C264 sound: the averaging was benched, the board was silent).
- Host-side app tests (`tests/coreapp/run.sh`) apply `sed` mutations as controls; a pattern that no longer matches
  makes the control **vacuous and stops CI** (CI 946, 948). Change the control in the same commit as the code it mutates.
- Benches that can run in parallel never share a build directory: the four `apple2_video*` parts used one GHDL work dir and
  overwrote each other's library (link errors `undefined reference to work__a2_ram__...` and timeouts, nightly 1086).
- A wave of bench TIMEOUTs while agents also use the builder is load: run two of them alone (`tools/benches.sh <bench> -f`)
  and compare with the limit before touching RTL (nightly 1086: alone 251-1053 s against limits of 900-2400 s).
- BSD and GNU `diff` place hunks differently: compare by applying a diff and comparing the result, not diff text
  (Amiga fork check, CI 939). The sim image has no `patch`.

## 7. CI operations

- Only the coordinator pushes, only when no run is in progress or waiting; check the previous run's result first.
- **Plan scope decides what builds** (`ci/plan.py`): a feature branch builds only the host and the cores it names; `main`, `integration`,
  `integ-*`, `release/*` and tags build everything that changed. A host change rebuilds only the host: the large cores build from their own copies of the host files (`mono/host/`),
  not from `host/`.
- **A file under `host/layers.txt` `shared:` is an input of every large core** (`vendor/icepi/hdmi`, `cores/common`, ...): changing it rebuilds
  all 14 large cores. Keep vendored files upstream; a fix goes into the fork and its `.diff` (T283 D1).
- `.github/workflows/pipeline.yml` ignores `**.md`, `docs/**` and `.claude/**`: a push that changes only those starts no run;
  dispatch `pipeline.yml` by hand when one is needed.
- **An experimental core's failure makes the run red too** (T100 D9.6). After every run read the bitstream log of each changed
  core: `=== core <name>: WNS <x> ns` (and no `core <name> FAILED`). Then read the sims summary table, not only the job colour.
- Job logs: `gh run view <run> --log`, or `gh run view --job <id> --log`. The Vivado logs and reports come with the bitstream
  entries the builder publishes (`bit-<entry>` in the builds repository); the package artifact carries them too.

## 8. Releases and the board

- A push to `main` or a `v*` tag publishes a pre-release `<branch>-<sha8>` in the builds repository: the release bundle (T239.1
  D1, D42).
  A release is made by hand on GitHub with Alex's go; only Alex creates tags (T239.1 D28). Tell Alex which `.cor` changed
  against the previous release (SHA256SUMS diff) - "rebuilt" is not "new". A change in the generic core app changes every
  blueprint core's `.cor`.
- Never power-cycle the board; Alex does. Never touch pins. Flash writes are allowed.
- JTAG reads disturb nothing: `tools/trxdbg.sh console follow` shows the app's console (ROM search, menu timings,
  resets). "Return to host" reloads the host bitstream; a reader then sees zeros - reconnect in a retry loop.
- **A memory read is not a picture.** Claim "works" only after Alex's photo.
- The picture can be cut at all four edges by the monitor's overscan, at random per start and for every picture path
  (the HDMI timing is identical for all cores, T118); the AVI infoframe sends `SCAN_INFO` "no data".

## 9. Hygiene

- Every piece of work starts as a spec section; small commits; spec, TODO and history in the same commit;
  `python3 tools/check_todo.py`; stage by name, never `git commit -a`.
- English in code, commits, specs; German with Alex. No remarks about people in specs or commits.
- Clean room: never open Gideon's UltiSID, Copper, lp_filter or sampler VHDL. No ROM or disk image in the repository
  (the exceptions: `CLAUDE.md`, "Clean room and licences").
- QC every agent result against code and decisions before merging: agents claim tests they did not run, leave stale
  controls, and miss language-mode and tool differences between the Mac and CI.
- 2026-10-31 (T140 D24): a boundary scan names pin groups by behaviour, not by function; a board result (the luma pin shows the composite word) beats the scan - keep pin-to-word maps in one small module with a swap parameter and a bench that reads the balls from the XDC. A bench that only checks burst phase never sees a V sign error: decode (U, V) against the burst like a TV does. Moving the VIC's RAM to DDR2 fails on phi1 (16 clocks) against a 15-27 clock fetch; only the CPU may wait.

## 10. CPU cores: speed comes from microarchitecture, not frequency

From Tony (Bansai), Lemon64 forum, passed on by Alex 2026-12-04, for AI-assisted work on 6510 RTL (accelerated C64 / SuperCPU-class cores):
- Bank the C64's RAM/ROM block RAMs so a misaligned 32-bit read is possible in one access.
- Keep the 6510's semantics exact: dummy reads and writes, I/O timing, the $0000/$0001 port, $FF00 (C128 MMU) and friends.
- Prefetch the next 32 bits of instructions (critical for speedcode).
- "A 64 MHz design can then go quite a bit faster than a C77 ... you don't need frequency; you need microarchitecture."

