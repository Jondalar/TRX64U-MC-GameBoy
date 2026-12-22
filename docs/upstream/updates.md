# Newer blocks and SDKs; moving an older fork

Nothing in your repository changes unless you change it.

## Look and update

With [`trx64mc-cli`](https://github.com/trx64-mc/sdk-foundation#start-a-core-with-trx64mc-cli) and a folder of downloaded releases (`store`):

```
trx64mc-cli outdated --store store            # which blocks and which SDK have something newer
trx64mc-cli diff ID --store store             # what would change
trx64mc-cli update ID --store store           # merge it into your files; review and commit it yourself
```

An update keeps your own changes: the original, the newer version and your file are merged, and a conflict stops it before anything is written. The SDK is the selection `sdk`.
`python3 tools/sdk_pin.py sdk-<x.y.z>` moves `sdk.pin` too, and `trx64.toml` `[sdk] release` tries an SDK without moving the pin.

A changed gateware file moves the bitstream key, so the next run needs Vivado or a published entry ([build-local.md](build-local.md)). A new SDK alone does not.

The scripts and workflows are yours after you copied them; there is no merge from this repository any more. Look here when you want something newer and take what you need.

## An older fork with a `blocks/` folder and no `blocks.pin`

It keeps working as it is: `blocks/` holds its files. Do not merge this repository's `main` into it any more. `adopt` needs `blocks.pin` and a
`blocks.lock` for each core, so make them first:

1. Commit everything and keep a copy of `build/<id>/stage` of each core after `tools/build_core.sh <id> --stage-only`.
2. `git fetch https://github.com/trx64-mc/core-example.git main`, then
   `git checkout ab7db40 -- blocks.pin tools/blocks_pin.py tools/trx64cfg.py`.
3. `git rm blocks/gideon/VENDOR.md` (a document the kit does not have).
4. `python3 -I tools/blocks_pin.py lock <id>` for each core. It names every file it does not know: a change of yours, or an old version. Move each to
   `cores/<id>/override/<folder>/<path>` for every core, remove it from `blocks/`, and run it again. An old `blocks/host/bootrom_pkg.vhd` (before
   `c1e2ec0`) is the host's boot ROM: a core with it can stay black with Core program = Flash. Take the newer file instead.
5. Commit, then go on with the next section. Delete `blocks/` too in its step 3. In step 4 the only differences are the added `contract/` folder and
   `vendor/gideon/VENDOR.md`.

## An older fork (`blocks.pin`, `blocks.lock`)

It keeps working as it is: its build fetches the foundation commit it is pinned to. The last commit of this repository in that form is `ab7db40`. To give the fork its own files:

1. Commit everything. Download the kit that holds your blocks into `store` (`kit-0.1.0` covers the pins up to 2026-12-21).
2. `trx64mc-cli adopt --core <id> --store store` for each core. It copies the files, writes `stage.toml` and the source history, and names what to do next. Two cores that
   need different versions of one file: it prints the `--map` to use.
3. Take `tools/build_core.sh`, `tools/build_core.tcl`, `tools/stage_core.py`, `tools/layer2_ports.py`, `tools/trx64cfg.py`, `ci/keys.py`, `ci/bits.py` and `ci/lint.sh` from here; delete `tools/blocks_pin.py`, `tools/check_no_copies.py`,
   `tools/check_ownership.py`, `tools/new_core.py`, `tools/sync_from_multicore.py`, `ci/upstream.toml` and their tests.
4. `tools/build_core.sh <id> --stage-only` before and after must give the same files. `git revert` of the adoption brings the old form back.
