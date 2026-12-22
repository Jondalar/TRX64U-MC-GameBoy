# Layout: the tree and the files that describe a core

| Path | What it holds |
|---|---|
| `cores/<id>/` | a core: `core.toml`, `stage.toml`, `layer2_<id>.v`, `rtl/`, `sim/`, `app/`, `logo/`, optional `build.tcl`, and its own versions of host files if it needs any |
| `host/`, `cores/common/`, `vendor/`, `contract/`, `tools/vivado_lib.tcl` | the host's gateware every core is built with: copies of the foundation's blocks, yours to change |
| `trx64.sources.toml`, `cores/<id>/trx64.sources.toml` | where those copies came from: block, release, original path, SHA-256. Written by `trx64mc-cli`, never by hand |
| `sdk.pin` | the SDK release the app is built with, with every hash |
| `trx64.toml` | the configuration of the repository |
| `.github/workflows/`, `ci/` | the pipeline ([pipeline.md](pipeline.md)) |
| `tools/`, `runners/local/`, `vivado/` | the build scripts, the self-hosted runner, the recipe of the `vivado-env` image |
| `tests/` | the tests of the repository's own tools and the emulator round of a core |

## `trx64.toml`

Every value that differs between repositories is in this file; no script holds one. A key you leave out takes its default
(`tools/trx64cfg.py`). `python3 tools/trx64cfg.py json` shows the whole configuration with the defaults. `check` finds an unknown key or a
wrong type.

| Section | Keys |
|---|---|
| `[fork]` | `name`, `cores` (the cores the pipeline builds) |
| `[releases]` | `repository` (empty: this repository), `tag_prefix`, `keep_prereleases`, `publish_refs` |
| `[vivado]` | `host` (`none`, `local`, `ephemeral`), `runner_label`, `image`, `approvers` (GitHub user ids), `timeout_minutes` |
| `[ephemeral]` | `types`, `locations`, `cap_minutes`, `snapshot_selector` |
| `[sdk]` | `release` (empty: `sdk.pin`; else an SDK release to try before you move the pin) |
| `[registry]` | `publish` (off until `tools/register.py`), `repository` (`trx64-mc/registry`), `maintainer`, `state`, `listed` (`hidden`, `test` or `stable`, default `stable`) |

## `core.toml`

One flat table per core: `id`, `name`, `short` (1 to 4 letters, digits, `+`, `/` or `.`: the `.cor`'s short name), `version`, `experimental`, `features`, `defs`, `rtl`, `icon`, and
`layer2_extra` when the core's own version of the host top adds ports. The host files the gateware reads are not a key of this file: they are the rows of
`stage.toml` (below).

Three optional build keys, for a core that was built in MultiCore with these switches. All three are part of the bitstream key.

| Key | Default | Meaning |
|---|---|---|
| `vhdl2008` | `false` | `true`: every `.vhd` file of `rtl` is read with `read_vhdl -vhdl2008 -library work`. |
| `include_dirs` | `[]` | Directories relative to `cores/<id>/`, passed to `synth_design -include_dirs` (as absolute paths of the stage). |
| `data_files` | `[]` | Files relative to `cores/<id>/`, copied into `host/` of the stage, which is Vivado's working directory (for a `$readmemh`). Two files may not share a name, and none may replace a host file. |

A path stays inside `cores/<id>/`, exists, has no `..`, uses only `A-Z a-z 0-9 . _ + / -`, and is not under `app/`, `sim/` or `logo/` (not staged, or moves no key). `include_dirs = ["."]` is the core folder itself. A wrong value stops
the build with a message that names `core.toml` and the key.

Two optional install keys, for the files a core writes into its folder on the stick: record 8 of the `.cor` (what the base does with it:
[multicore/core-guide.md](multicore/core-guide.md), the `.cor`). A core sets one of the two, never both: the SDK's `cor_pack.py` packs one
folder, and the script owns the folder it writes.

| Key | Meaning |
|---|---|
| `install_dir` | A committed folder relative to `cores/<id>/` (MultiCore's key of the same name). Its files go into the `.cor` at their path below it. |
| `install_stage` | A script relative to `cores/<id>/`. `tools/pack_core.sh` empties `build/<id>/files`, runs `python3 -I cores/<id>/<script> <id> build/<id>/files` from the repository's root, and packs what the script wrote there. A script that ships committed files too copies them itself. |

The path follows the rule of the build keys (inside `cores/<id>/`, exists, no `..`, the same characters, not under `app/`, `sim/`
or `logo/`). Record 8 is packaging, not gateware: the install folder and the script move no bitstream key (`ci/keys.py` leaves them out), so
`install_dir` is not the core folder itself and neither key may hold a file of `rtl`, `include_dirs` or `data_files`. A change in them reaches
the `.cor` of the next run, which packs every core anew (a push that changes only `.md` files starts no run). Without either key the `.cor`
has no record 8, as before. MultiCore's `install_old` (earlier shipped versions a file may replace) is not read here.

## `stage.toml`

Vivado does not read the repository's tree but a stage, `build/<id>/stage`, that `tools/stage_core.py` makes: the tree shape MultiCore's build has, so every file keeps its
relative paths. One table says which file of the repository goes where:

```toml
schema = 1

[files]
"host/top.v" = "host/top.v"                          # stage path = file of this repository
"host/ultimate_sys.vhd" = "cores/mycore/host/ultimate_sys.vhd"
```

The core's own files need no row: everything in `cores/<id>/` but `app/` and `sim/` is staged at its own path, and `data_files` go into the stage's `host/`. A file that a row names is
staged only where the row says. `tools/build_core.sh <id> --stage-only` writes the stage without Vivado.

**Change a host file.** For every core of the repository: edit it in place. For one core: copy it to `cores/<id>/host/`, edit the copy and point the core's row at it. A version of
`host/top.v` that adds ports to `layer2` lists them in `core.toml` `layer2_extra`. Every staged file is part of the bitstream key ([pipeline.md](pipeline.md#bitstream-keys)).

**The boot ROM.** `host/bootrom_pkg.vhd` holds the host ROM of MultiCore 0.3.5. The ROMs are described in [the MultiCore guide](multicore/core-guide.md), section 5.
