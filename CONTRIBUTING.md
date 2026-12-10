# Contributing to TRX64U-MC-GameBoy

- Open an issue first for anything larger than a fix, then a pull request against `main`.
- A pull request runs lint, the app, the `.cor` (with a bitstream this repository has published) and the emulator round on GitHub's
  runners. It never reaches the Vivado builder; a change of the gateware gets its bitstream after the merge.
- Change files of the two cores (`cores/gameboy/`, `cores/gba/`) and this repository's documents. Files that came from
  [Jondalar/TRX64U-MC-CoreExample](https://github.com/Jondalar/TRX64U-MC-CoreExample) (`ci/upstream.toml` names them) are changed there:
  send the pull request upstream.
- Never commit a ROM, a BIOS, a boot ROM dump, a cartridge or disk image, firmware or any file you may not distribute. A file from
  elsewhere keeps its notice and goes into [PROVENANCE.md](PROVENANCE.md).
- Commits in English, small, one change each.

By sending a pull request you license your contribution under the GPL-3.0 ([LICENSING.md](LICENSING.md)).
