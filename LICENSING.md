# Licensing of TRX64U-MC-GameBoy

This repository is licensed under the GNU General Public License version 3 ([LICENSE](LICENSE)), as TRX64U MultiCore and
[Jondalar/TRX64U-MC-CoreExample](https://github.com/Jondalar/TRX64U-MC-CoreExample) are.

Files copied from elsewhere keep their own notices:

| Files | Licence |
|---|---|
| `blocks/gideon/` | Gideon Zweijtzer's 1541ultimate: GPL-3.0 |
| `blocks/host/hdmi_enc/`, `blocks/icepi/` | hdl-util/hdmi: MIT or Apache-2.0 (the licence files beside them) |
| the other files of `blocks/`, `ci/`, `tools/`, `tests/` | TRX64U MultiCore and [Jondalar/TRX64U-MC-CoreExample](https://github.com/Jondalar/TRX64U-MC-CoreExample): GPL-3.0 |
| `cores/gameboy/`, `cores/gba/` | GPL-3.0 unless a file says otherwise |

The machines will come from Game Bub's FPGA sources under the CERN Open Hardware Licence v2, strongly reciprocal (CERN-OHL-S-2.0); the
rows for them come with the files ([PROVENANCE.md](PROVENANCE.md)).

A `.cor` holds a bitstream made with AMD Vivado from these sources and an app linked from the SDK of TRX64U MultiCore.
