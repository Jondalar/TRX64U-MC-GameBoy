# Licensing of TRX64U-MC-GameBoy

This repository is licensed under the GNU General Public License version 3 ([LICENSE](LICENSE)), as TRX64U MultiCore and
[Jondalar/TRX64U-MC-CoreExample](https://github.com/Jondalar/TRX64U-MC-CoreExample) are.

Files copied from elsewhere keep their own notices:

| Files | Licence |
|---|---|
| `vendor/gideon/` | Gideon Zweijtzer's 1541ultimate: GPL-3.0 |
| `host/mem/ovl_font8.mem`, `ovl_font12.mem` (the host overlay's fonts) | made from Gideon Zweijtzer's `char_generator_rom_pkg.vhd` and `font_pkg.vhd` (1541ultimate): GPL-3.0 (`vendor/gideon/LICENSE.txt`) |
| `host/hdmi_enc/`, `vendor/icepi/` | hdl-util/hdmi: MIT or Apache-2.0 (the licence files beside them) |
| the other files of `host/`, `vendor/`, `cores/common/`, `contract/`, `ci/`, `tools/`, `tests/` | TRX64U MultiCore and [Jondalar/TRX64U-MC-CoreExample](https://github.com/Jondalar/TRX64U-MC-CoreExample): GPL-3.0 |
| `chisel/`, `cores/gameboy/rtl/gamebub_gb.sv` and every file whose header says so | Game Bub and derived from it: CERN Open Hardware Licence v2, strongly reciprocal (CERN-OHL-S-2.0, `chisel/gamebub/LICENSE-CERN-OHL-S`) |
| `cores/gameboy/boot/*.bin` | SameBoy: MIT (`cores/gameboy/boot/LICENSE-SameBoy`) |
| `cores/gameboy/`, `cores/gba/` otherwise | GPL-3.0 unless a file says otherwise |

The sources of every `.cor` are this repository at the commit its pre-release names (CERN-OHL-S-2.0 asks for the source of what is
distributed).

A `.cor` holds a bitstream made with AMD Vivado from these sources and an app linked from the SDK of TRX64U MultiCore.
