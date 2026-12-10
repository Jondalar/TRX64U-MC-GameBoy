# CoreExample audit — a first outside core, "wie in echt"

Walk of `Jondalar/TRX64U-MC-CoreExample` at `ba7af86` (2026-12-10) as a developer who knows only that repository: clone, `new_core.py`,
local build, lint, emulator round, for two real cores (Game Boy + Color, Game Boy Advance). Machine: macOS arm64 (no docker); the repository is a public GitHub copy
(not a fork: an owner cannot fork his own repository), its bitstreams come from the shared builder's pull pipeline. Every finding names file and line of the clone. **[insider]** marks a finding I could make
only because I know MultiCore beyond this repository; an outside developer would not have seen it.

Severity: **S1** blocks the walk or leads to a wrong core, **S2** costs hours or forces a guess, **S3** confusing or stale, **S4** cosmetic.

## Findings (in the order met)

| # | Sev | Where | What |
|---|---|---|---|
| A1 | S2 | `README.md:16`, `docs/upstream/fork.md:7-9` | The only path is "fork on GitHub, clone your fork". A local start (clone upstream, no fork yet) is not described. `new_core.py --repo` defaults to the URL of `origin`, which is then upstream's repository: the rendered documents would name `Jondalar/TRX64U-MC-CoreExample` as the core's repository. The guide does not say to pass `--repo` or to re-point `origin`. |
| A2 | S2 | `README.md:32`, `BUILD.md:5`, `docs/upstream/build-local.md:7` | Linux x86-64 + docker is the only platform named. Nothing says which steps run on macOS (arm64) without docker: `new_core.py`, `layer2_ports.py`, `trx64cfg.py`, `sdk_pin.py --fetch`, `ci/lint.sh`? `BUILD.md:22-25` "Without Vivado" lists `pack_core.sh --app-only` and `ci/lint.sh` without saying whether they need docker (`build-local.md:12`: the app is built in the build image). |
| A3 | S3 | `README.md:19`, `fork.md:39-42` | "the bitstream of the key of your gateware": "key" is first used undefined; explained only in `build-local.md:58` and `pipeline.md:37-48`. Whether `new_core.py`'s renames (module, ID, `--four-cc`) move the key, i.e. whether a fresh `mycore` can ever pack a `.cor` with upstream's published `example` bitstream, is left to inference from `fork.md:42`. |
| A4 | S2 | `build-local.md:29` | `--bit FILE` packs a given bitstream, but no guide says how to obtain a published entry by hand (release name `bit-<id>-<key>`, which repository, which asset) to pack a `.cor` without Vivado. |
| A5 | S1 | `docs/upstream/multicore/core-guide.md:11-12, 55-76, 191-210` | The copied MultiCore core guide describes MultiCore's tree, not a fork: the app as `coreapp/cores/<name>.cc`, a `core.toml` with `contract`, `app`, `order`, `sources` (required) — but `layout.md:47` lists `id, name, short, version, experimental, blocks, features, defs, rtl, icon`; the large core as `cores/<id>/mono/build_mono.tcl`, `mono/host/` copy, `host/layers.txt`, `tools/check_large_copies.py`, none of which exist in a fork. Its §3 (DFX core) is still the longest part although `core-guide.md:3-5` and ADR-0065 forbid DFX. A reader cannot tell which half applies. |
| A6 | S2 | `docs/upstream/example-core.md:5` | The example has no sound, no input, no cartridge/ROM path, no save. Those are exactly what a console core needs. The only description is `core-guide.md:176-183` (audio, input, storage, DDR2), written for MultiCore's tree. No worked example in the fork for: audio ports, joystick/keyboard, USB pad (`PadSpec`, `[pad]`: `core-app-guide.md:362-366`), loading a ROM file into the DDR2 window, writing back a save file. |
| A7 | S3 | `core-app-guide.md`, `sdk-guide.md` (whole files) | Wall-clock time for a core (needed for a cartridge RTC) is in neither guide of `docs/upstream/` (grep `wall|rtc|clock`). It exists: the fetched SDK's `api.md` 4.1.11 `api->sys->wall_time` (`.sdk/trx64-sdk-0.6.3/include/svc_sys.h:29-31`), false when the board has no clock. A reader of the guides does not know to look in the SDK's `api.md`; no guide points there for "what can my app call". |
| A8 | S3 | `example-core.md:29`, `multicore-core/SKILL.md:18` vs `core-guide.md:229-244` | "Return to host menu ... starts the ICAP loader of the host top, which loads the host bitstream" — `core-guide.md` §7 says it is IPROG from flash address 0 through the ICAP registers (no bitstream is loaded through the ICAP). Same words, two pictures. |
| A9 | S2 | `tools/new_core.py:90-105`, `fork.md:8-13` vs `ci/dispatch.py:44-60`, `trx64.toml:7-8` | One core or several per fork? The pipeline takes a list (`[fork] cores`, one lane per entry in `dispatch.py`), but `new_core.py` and the five seed documents assume one: a second run replaces `cores = [...]` with the second id alone (the first core silently leaves the pipeline) and re-renders the five documents for the second core, overwriting the first's. No warning, and no guide says which is intended. Workaround here: `cores = ["gameboy", "gba"]` by hand, the five documents by hand. |
| A10 | S3 | `ci/upstream.toml` (`.gitignore` is upstream's) | A fork cannot ignore its own files (a vendored upstream checkout, generated trees, local BIOS paths) without changing an upstream path. Not mentioned; `cores/<id>/.gitignore` or `.git/info/exclude` would be the guess. |
| A11 | S2 | `docs/upstream/templates/*.in` (`README.md.in:11,24`, `PROVENANCE.md.in:3,7-8`, `CONTRIBUTING.md.in:7`, `LICENSING.md.in:4,12`) | `@REPO@` and `@UPSTREAM@` are always rendered as `https://github.com/...`. The whole delivery (`.github/workflows/`, `ci/ghrel.py`, releases, bitstream entries by release) assumes GitHub. A core hosted elsewhere (here: an internal Gitea) has no described path: no pipeline, no place for bitstream entries, wrong links in its documents. |
| A12 | S2 | `tools/check_ownership.py:15,54`; `lint.sh tree` output | The mode (upstream or fork) comes from the URL of `origin`. A local clone of upstream, after `new_core.py`, still has `origin` = upstream: `ci/lint.sh tree` prints `ownership: upstream mode (this repository Jondalar/TRX64U-MC-CoreExample ...)` and is green. The fork checks (changed upstream paths, moved overrides) never run. The guides do not say that `origin` must be the fork, or that `--mode fork` exists. |
| A13 | S4 | `tools/new_core.py:66-90` | After the rename the core's library is still `example` (`app/sdk.toml:24-27`, `lib/example.cc`, `desc.toml:15` `hooks = "example"`, `desc.toml:49` `op = "example.save"`), and the comments of `sdk.toml`, `desc.toml`, `gateware.toml`, `ue2emu.toml:4` (`layer2_example.v ID 32'h504D5845` beside `id = "GBOY"`) still describe the example. `short` is forced to the four-cc (4 characters) although `layout.md:47` allows 1 to 4. |
| A14 | S1 (on macOS) | `tools/pack_core.sh`, `BUILD.md:22-25`, `build-local.md:12` | On macOS arm64 without docker the app cannot be built: `pack_core: no riscv32-unknown-elf-g++ and no docker`. The SDK's `README.md` "Requirements" names the right compiler (with newlib; Homebrew's `riscv64-elf-gcc` does not do), but no guide of `docs/upstream/` tells a Mac user what to install. `ci/lint.sh tree` and `core:<id>` (incl. `descrec.py compile` and `app_build.py --dry-run`) do run on the Mac and are green, which `BUILD.md` does not say either. The emulator round (`ci/lane.sh <id> emu`, emu image) is docker-only. |
| A15 | S2 | `.github/workflows/pipeline.yml:46,65,91,132,160`, `matrix.yml:34,73,84,162`; `ci/ghrel.py:19,74`; `ci/lane.sh` (vivado) | The pipeline runs only on GitHub. On a Gitea 1.27 that reads `.github/workflows/` (here: one org runner, label `builder`): every job but `vivado_local` asks for `ubuntu-latest` and waits forever; releases and bitstream entries upload to the fixed `https://uploads.github.com/` (only the API base follows `GITHUB_API_URL`); `environment: vivado` approval does not exist; the Vivado lane takes no lock, so a runner shared with other projects cannot bound concurrent Vivado runs. No guide names a non-GitHub host. (Met while trying an internal Gitea; this repository then went to GitHub.) |
| A16 | S4 | `.github/workflows/vivado-sweep.yml:3-13`, `fork.md` | The sweep runs every hour (`cron: '17 * * * *'`) in every copy and fork; without `EPH_APP_ID` its job is skipped, but each hour lists a run. The reason and the remedy (disable the workflow in the Actions tab) are only in the workflow's comment, not in `fork.md`'s first-run steps. A copy (no fork) has its schedules on from the first push. |
| A17 | S3 | `README.md:42-53`, `docs/upstream/updates.md:3-12`, `tools/check_ownership.py` | Updates are taken by merging upstream's release tags `v<x.y.z>`, but upstream has none (`git ls-remote --tags` lists no `v*`; only `bit-example-*` and `example-*`). A fork cannot follow the guide yet, and `check_ownership.py` in fork mode compares nothing ("no upstream release tag (v*) is merged into HEAD ... not listed") until a first `v*` exists. |
| A18 | S4 | `.github/workflows/*.yml` (`actions/checkout@11bd719…` v4.2.2, `actions/cache@5a3ec84…` v4.2.3) | Every run of a fresh copy carries the annotation "Node.js 20 is deprecated ... being forced to run on Node.js 24" for the pinned actions (run 48637301453). The pins want a bump upstream. |

## Upstream's fixes, checked against v0.1.2 (2026-12-10)

Checked by running the tool in a scratch clone of `v0.1.2` or by reading the named file; not taken from the commit messages.

| # | State | Evidence |
|---|---|---|
| A1 | fixed | `fork.md:12-13, 25` "A start without a fork", copy when the owner cannot fork |
| A2, A14 | fixed | `build-local.md:18-27`: the table "Linux x86-64 / macOS (arm64)" says what runs where |
| A3 | fixed | `fork.md:43-46`: what the key is, a renamed core never shares the example's key |
| A4 | fixed | `build-local.md:53`: `ci/bits.py fetch <id> --out ...` fetches a published entry by hand |
| A5 | fixed | `docs/upstream/core-guide.md` (new, fork side); MultiCore's guide kept as background |
| A6 | partly | `core-guide.md:33-36` points to section 4 of MultiCore's guide for audio, input, storage, DDR2; still no worked example in a fork for sound, input, a ROM file into DDR2, a save file. The Game Boy core will be the first |
| A7 | fixed | `core-guide.md:37-41`: the SDK's `api.md` and `include/` as the reference, `api->sys->wall_time` named |
| A8 | fixed | `example-core.md:34-35`: IPROG from flash address 0, nothing loaded through the ICAP |
| A9 | fixed | scratch clone: `new_core.py aaa`, then `bbb` gives `cores = ["aaa", "bbb"]` and leaves README.md untouched |
| A10 | fixed | `fork.md:40`: `.git/info/exclude` or `cores/<id>/.gitignore` |
| A11, A15 | stated | `fork.md:7`: GitHub only, "no path" for another host; the templates' `github.com` links are therefore consistent |
| A12 | fixed | scratch clone with `origin` = upstream after `new_core.py`: `check_ownership.py` runs in fork mode against `v0.1.2` |
| A13 | fixed | scratch clone: the library, its file, hooks, operation, state and register function are renamed (`cores/bbb/app/lib/bbb.cc`, `hooks = "bbb"`, `op = "bbb.save"`) |
| A16 | fixed | `fork.md:58`: disable the sweep in the Actions tab |
| A17 | fixed | tags `v0.1.0`, `v0.1.1`, `v0.1.2` exist; this repository merged `v0.1.2` without a conflict |
| A18 | open | the action pins are unchanged |

## Where the walk stands (2026-12-10)

| Step of the task | State |
|---|---|
| clone | done (`ba7af86`), then pushed as the public copy `Jondalar/TRX64U-MC-GameBoy`, `upstream` = CoreExample |
| `new_core.py` | done for `gameboy` (GBOY) and `gba` (GBAD); `cores` fixed by hand, the five documents written by hand (A9) |
| lint | `ci/lint.sh tree`, `core:example`, `core:gameboy`, `core:gba`: green on macOS |
| app, `.cor`, emulator round | run 48637301453 (`9ad969f`): lint 3x green, app of both cores green (1,364,788 bytes), core lanes red at `fetch` as `fork.md` says (no entry `gameboy-baf1921ab4562d8a`); emulator not reached |
| Vivado | run 48649717132 (`02f9950`, host `builder`): waited at `bitstreams`, the builder published `bit-gameboy-baf1921ab4562d8a` (WNS +0.330 ns) and `bit-gba-7b082b02692f59b5` (WNS +0.106 ns), all jobs green in 16 min, emulator round green for both, pre-releases `gameboy-02f99504` and `gba-02f99504` (`gameboy.cor` 3,102,820 bytes). Host + example core: 13,097 LUT (40.17 %), 17,137 FF, 26.5 of 75 block RAM tiles, 33 DSP |
| board | open: Alex starts both `.cor` from the host menu |
| not tested | the GitHub-fork behaviour (`fork.md` §2: Actions off in a new fork, fork pull requests, "Sync fork") |
