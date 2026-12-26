# Contributing to trx64-mc/gameboy

- Open an issue first for anything larger than a fix, in the [issues of TRX64U MultiCore](https://github.com/Jondalar/TRX64U-MultiCore/issues) and not in this repository, then a pull request against `main`.
- A pull request runs lint, the app, the `.cor` (with a bitstream this repository has published) and the emulator round on GitHub's
  runners. It never reaches the Vivado server; a change of the gateware gets its bitstream after the merge.
- Change files of the two cores (`cores/gameboy/`, `cores/gba/`) and this repository's documents. A fix of a gateware block (`host/`,
  `cores/common/`, `vendor/`, `contract/`) or of the SDK belongs into [trx64-mc/sdk-foundation](https://github.com/trx64-mc/sdk-foundation);
  the files here are copies (`trx64.sources.toml` names the originals).
- Never commit a ROM, a BIOS, a boot ROM dump, a cartridge or disk image, firmware or any file you may not distribute. A file from
  elsewhere keeps its notice and goes into [PROVENANCE.md](PROVENANCE.md).
- Commits in English, small, one change each.

By sending a pull request you license your contribution under the GPL-3.0 ([LICENSING.md](LICENSING.md)).
