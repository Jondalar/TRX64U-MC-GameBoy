# Provenance of TRX64U-MC-GameBoy

Where the files of [Jondalar/TRX64U-MC-GameBoy](https://github.com/Jondalar/TRX64U-MC-GameBoy) come from. Every source and licence is
named here; whoever objects to a file's use gets it removed.

| Path | Source |
|---|---|
| `cores/gameboy/`, `cores/gba/` | this repository, started from `cores/example/` of [Jondalar/TRX64U-MC-CoreExample](https://github.com/Jondalar/TRX64U-MC-CoreExample) at `ba7af86` by `tools/new_core.py` |
| everything `ci/upstream.toml` gives to upstream | [Jondalar/TRX64U-MC-CoreExample](https://github.com/Jondalar/TRX64U-MC-CoreExample); each folder's `FROM` names its own source, commit and edits |
| the SDK | not in git: `sdk.pin` names the release of TRX64U MultiCore and its SHA-256 |
| the build, simulation and emulator images | not in git: `ci/images.env` names them by digest |

Planned sources, not in the tree yet (each gets its row, its `NOTICE` and its checksums in the commit that adds it):
[Game Bub](https://github.com/elipsitz/gamebub) (FPGA sources, CERN-OHL-S-2.0) for both machines, the SameBoy boot ROM sources (MIT)
for the Game Boy, the test programs dmg-acid2, cgb-acid2 and Mooneye (licence checked per program) for the benches.

No ROM, BIOS, boot ROM dump, disk image or firmware image is in this repository or in a `.cor` it publishes.
