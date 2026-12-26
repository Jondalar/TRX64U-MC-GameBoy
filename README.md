# Game Boy and Game Boy Advance

Two cores for TRX64U MultiCore on the C64 Ultimate and the Ultimate 64 Elite II (XC7A50T):

| Core | Folder | ID register | Plays |
|---|---|---|---|
| Game Boy | `cores/gameboy/` | `GBOY` | Game Boy and Game Boy Color cartridge files (`.gb`, `.gbc`); the machine picks its mode from the cartridge header |
| Game Boy Advance | `cores/gba/` | `GBAD` | Game Boy Advance cartridge files (`.gba`); needs the user's own BIOS file |

**State:** both cores play cartridge files on the board and are experimental. What they do and what is open:
[docs/specs/gameboy.md](docs/specs/gameboy.md), [docs/specs/gba.md](docs/specs/gba.md), [TODO.md](TODO.md).

This repository is also the first outside walk of
[Jondalar/TRX64U-MC-CoreExample](https://github.com/Jondalar/TRX64U-MC-CoreExample): what its guides and tools miss is written down in
[docs/coreexample-audit.md](docs/coreexample-audit.md).

No ROM, BIOS or cartridge image is in this repository or in a `.cor` it publishes.

## Get it

The pipeline publishes `<core>.cor` as the pre-release `<core>-<sha8>` of every push to `main`
([releases](https://github.com/trx64-mc/gameboy/releases)). Copy it to `cores/` on the USB stick or the SD card and start it
from the MultiCore host menu. `manifest.json` and `SHA256SUMS` beside it give its SHA-256.

## Issues

Report problems with these cores in the [issues of TRX64U MultiCore](https://github.com/Jondalar/TRX64U-MultiCore/issues), not in this repository.

## Build

[BUILD.md](BUILD.md).

## Contribute

[CONTRIBUTING.md](CONTRIBUTING.md).

## Based on

A copy (not a GitHub fork) of [trx64-mc/core-example](https://github.com/trx64-mc/core-example); its guides are in
[docs/upstream/](docs/upstream/). This repository owns every file its bitstreams are built from: `cores/<core>/stage.toml` lists them,
`trx64.sources.toml` names the block of [trx64-mc/sdk-foundation](https://github.com/trx64-mc/sdk-foundation) each came from. Nothing is merged from
core-example any more; newer blocks and SDKs come with `trx64mc-cli` or by hand ([docs/upstream/updates.md](docs/upstream/updates.md)).

## Licence

GPL-3.0 ([LICENSE](LICENSE)). Files copied from elsewhere keep their own notices ([LICENSING.md](LICENSING.md),
[PROVENANCE.md](PROVENANCE.md)).
