# Build

The two cores are `gameboy` and `gba` (`trx64.toml` `[fork] cores`). Every command below takes the core id.

## In the pipeline

Every push runs lint, the app, the `.cor` and the emulator round on GitHub's runners
([docs/upstream/pipeline.md](docs/upstream/pipeline.md)). The Vivado host is `builder` (`trx64.toml`): GitHub never runs Vivado. A
run whose cores have no bitstream entry uploads its work order and waits at the environment `bitstreams`; the builder of TRX64U
MultiCore, which has a row for this repository, polls the open runs every 5 minutes, builds the missing entries, publishes them as
releases `bit-<core>-<key>` here and lets the run go on ([docs/upstream/pipeline.md](docs/upstream/pipeline.md), "Vivado host
`builder`"). It trusts a push of the account in `[vivado] approvers`; anything else waits for the approval of the environment `vivado`.

## On your machine

Linux on x86-64, docker, and your own `vivado-env:2024.1` image (Vivado 2024.1 is not redistributable:
[docs/upstream/runner-local.md](docs/upstream/runner-local.md#the-vivado-env-image)).

```
tools/build_local.sh gameboy
tools/build_local.sh gba
```

builds the bitstream, the app and `build/<core>/<core>.cor`, and prints WNS, the size and the SHA-256 of the `.cor`. Details:
[docs/upstream/build-local.md](docs/upstream/build-local.md).

## Without Vivado

`ci/lint.sh tree` and `ci/lint.sh core:gameboy` / `core:gba` check the configuration, the ports, the stage and the app against the
pinned SDK; they run on macOS too (after `python3 tools/sdk_pin.py --fetch`). `tools/pack_core.sh <core> --app-only` links the app;
it needs `riscv32-unknown-elf-g++` with newlib, or docker for the build image.
