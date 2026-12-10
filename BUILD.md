# Build

The two cores are `gameboy` and `gba` (`trx64.toml` `[fork] cores`). Every command below takes the core id.

## In the pipeline

Every push runs lint, the app, the `.cor` and the emulator round on GitHub's runners
([docs/upstream/pipeline.md](docs/upstream/pipeline.md)). The Vivado host is `none` (`trx64.toml`): GitHub never runs Vivado. The
bitstream entries are to come from the shared builder of TRX64U MultiCore (`trx64mc-builder`), which polls a repository's runs and
publishes the missing entries as releases; this repository's row there is not set up yet ([TODO.md](TODO.md)). Until then a push is
red in the core lanes at `fetch`, as `docs/upstream/fork.md` "The first run" says.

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
