# Building a core in a fork

This is the guide for a core in a fork of this repository. It names this repository's tree and files. MultiCore's own core guide
([multicore/core-guide.md](multicore/core-guide.md)) is the background it was written from: that text describes MultiCore's tree
(`coreapp/cores/<name>.cc`, `host/layers.txt`, `mono/`, DFX partials), not yours. Read it for what the host does for a core (its
sections 4 and 6); do not follow its file names or its build steps.

## What a core is here

A core is a **large core** (ADR-0065, [multicore/adr-0065-large-cores-only.md](multicore/adr-0065-large-cores-only.md)): one full
bitstream of the XC7A50T that holds the host's top and your machine, packed with your app and an icon into one `.cor`. The host menu
starts it; the way back to the menu is a reconfiguration from flash (below). There is no partition, no partial bitstream and no
`pb_l2`. DFX cores belonged to 0.3.x; nothing in a fork builds one, so skip section 3 of the MultiCore guide.

## The tree of a core

```
cores/<id>/
  core.toml           id, name, short, version, experimental, blocks, features, defs, rtl, icon   (layout.md)
  layer2_<id>.v       the module with exactly the 247 ports of the contract (blocks/contract/layer2_ports.txt)
  rtl/                your machine
  override/<block>/   a changed copy of one block file (layout.md, Overrides)
  app/                sdk.toml (TOML B), gateware.toml (TOML A), desc.toml (the menu record), lib/ (your code), ue2emu.toml
  logo/               icon.rgb565
```

`tools/build_core.sh <id>` stages `blocks/` and `cores/<id>/` in MultiCore's shape (the host files as `host/`, your files beside them) and
runs Vivado; the host's top instantiates your module, renamed to `layer2`. There is no `core_sources.tcl`, no `mono/` folder and no
copy of the host under your core: the host files come from `blocks/host/` and a change of upstream's block moves your key (the
`blocks` list of `core.toml` names what you read). `tools/new_core.py` makes this tree from `cores/example/` ([fork.md](fork.md)).

## The three jobs

1. **The machine** (`layer2_<id>.v`, `rtl/`). Keep the contract's ports; `python3 tools/layer2_ports.py check <id>` checks them. What the
   host brings to a core (HDMI and the frame buffer, the overlay, audio, input, storage, DDR2, network, LEDs, flash protection) is section
   4 of [the MultiCore guide](multicore/core-guide.md); what can be copied (register block, frame writers) is its section 6: here those
   are `blocks/ddt/`.
2. **The app** (`app/`): the menu, settings, files and operations of your core, linked from the pinned SDK. The two guides are
   [multicore/core-app-guide.md](multicore/core-app-guide.md) and [multicore/sdk-guide.md](multicore/sdk-guide.md); the exact calls an
   app can make are the SDK's `api.md` and `include/` in `.sdk/trx64-sdk-<version>/` after `python3 tools/sdk_pin.py --fetch` (for
   example the wall clock of the board, `api->sys->wall_time`, for a cartridge's real-time clock).
3. **The delivery**: the pipeline ([pipeline.md](pipeline.md)) builds the app and packs `<id>.cor` with the bitstream entry of your
   key; a push to `main` publishes it ([releases.md](releases.md)).

## Return to the host

The core app's menu entry "Return to host menu" writes the menu marker into the hand-over page (DDR2 keeps it) and reconfigures the
whole FPGA from flash address 0 with the ICAP's IPROG command (`WBSTAR := 0`, `CMD := IPROG`): the host bitstream is already in flash and
nothing is streamed through the ICAP. The host starts, reads the marker and shows its menu. The base app does this; the core writes no code
for it, but its bitstream must keep the host's ICAP loader (it does, as long as you keep the host's top) and must leave the flash and the
ICAP registers alone. The core must survive an IPROG at any moment. MultiCore's section 7 and
[multicore/handover-contract.md](multicore/handover-contract.md) section 7 say the same in more detail.

## Checklist for a new core

1. `python3 tools/new_core.py <id> --name "..."` ([fork.md](fork.md)); a second core: run it again.
2. Machine in `rtl/` and `layer2_<id>.v`; `layer2_ports.py check <id>` green.
3. `core.toml`: only the blocks you read; `app/`: your registers (`gateware.toml`), menu (`desc.toml`), code (`lib/`); `logo/`: your icon.
4. `ci/lint.sh core:<id>` and `ci/lint.sh tree` green (they run on a Mac too: [build-local.md](build-local.md)).
5. The bitstream: `tools/build_local.sh <id> --publish`, or a Vivado of the pipeline ([pipeline.md](pipeline.md)).
6. `PROVENANCE.md` and the core's `NOTICE`: one row for every vendored part, in the same commit that adds it. No ROM, Kickstart or
   disk image goes into a core, a `.cor` or a release.
7. Board test by hand; the pre-release is the delivery.
