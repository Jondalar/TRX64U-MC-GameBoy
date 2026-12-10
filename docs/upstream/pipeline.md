# The pipeline

The pipeline has the form of the Kawari core's (decision D4): a thin `pipeline.yml` and one reusable `matrix.yml`. The lanes come from
data: `ci/dispatch.py` reads `trx64.toml` and `cores/*/core.toml` and prints every list a job takes. No core name and no per-fork value is
in a workflow.

## Triggers

| Event | What runs |
|---|---|
| push to any branch | the matrix |
| push to a branch of `[releases] publish_refs` (default `main`) | the matrix, then the pre-release of each core |
| push of a tag `v<x.y.z>` | the matrix, the pre-release `<core>-v<x.y.z>`, the registry step when it is on |
| pull request from a foreign fork | the matrix on GitHub's runners, Vivado host `none`, no secrets |
| pull request from a branch of this repository | nothing (the push's run covers it) |
| a push of only `*.md`, `docs/`, `.claude/` | nothing |

One run per ref at a time; a newer push waits for the older run.

## The jobs of `matrix.yml`

| Job | Runs on | What it does |
|---|---|---|
| dispatch | GitHub, build image | the plan: lint groups, cores, the key of each core, which keys no release holds, the Vivado host; with host `builder` the artifact `work-order` |
| approve | GitHub, environment `vivado` | waits for a reviewer when Vivado must run and the actor is not in `[vivado] approvers` |
| lint | GitHub, build image | `ci/lint.sh tree`, `ci/lint.sh core:<id>` |
| vivado_local | your runner (label `[vivado] runner_label`) | Vivado for each missing key, one at a time |
| hz_start, hz_vivado | GitHub; your rented server | a server from your snapshot, then Vivado for the missing keys |
| bitstreams | GitHub, environment `bitstreams` | host `builder`: waits until the maintainer's builder has published the missing entries (no code runs) |
| bits_publish | GitHub, build image | the new entries as releases `<prefix>bit-<id>-<key>` |
| core | GitHub, build image | per core: the app links first (needs no bitstream), then the entry by key (red with its message when no release holds it), the `.cor`, the artifact `deliver-<id>` |
| emu | GitHub, emulator image | per core: the `.cor`'s app in ue2emu (identified, started, menu opened and closed) |
| summary | GitHub | the table of results |

`pipeline.yml` adds the keeper of the rented server, the pre-release ([releases.md](releases.md)), the registry step
([registry.md](registry.md)) and the result.

## Bitstream keys

`ci/keys.py <id>` hashes the normalised content (`ci/code_hash.py`: comments and documentation drop out) of:

- `blocks/<b>` for each block in `core.toml` `blocks`;
- `cores/<id>/` without `app/`, `sim/`, `logo/` and `core.toml`, overrides included;
- `tools/build_core.sh`, `tools/build_core.tcl`;
- the part, `[vivado] image`, `core.toml`'s `blocks`, `features`, `defs`, `rtl`, `layer2_extra`, and the stage path of each block.

The entry `<id>-<key>` is the release `<prefix>bit-<id>-<key>`. `ci/bits.py` looks for it in `[releases] repository` (empty: this
repository), then in upstream. Vivado runs only for a key no release holds. A key no release holds with Vivado host `none` is red, and
the message says how to build and publish it.

## Vivado hosts (D8)

| `[vivado] host` | Where Vivado runs | Guide |
|---|---|---|
| `none` (default) | never in CI; you publish entries from your machine | [build-local.md](build-local.md) |
| `local` | your self-hosted runner, your `vivado-env` image | [runner-local.md](runner-local.md) |
| `ephemeral` | a rented server per run, from your snapshot | [runner-ephemeral.md](runner-ephemeral.md) |
| `builder` | the maintainer's builder (TRX64U MultiCore's), for a repository it has a row for (D17) | below |

Rules for both machines of yours (and for the builder):

- Only a push or a dispatch reaches them. A pull request is always host `none`.
- The approval of the environment `vivado` comes first, unless the actor is one of `[vivado] approvers` and started the run himself
  (host `builder`: a push only; a dispatch always needs the approval).
- The runner has one label and no default label. Its job-started hook refuses every job but a push or dispatch run of `pipeline.yml`.
- `ci/check_workflows.py` (lint) is red for any other `runs-on` and for such a job without the guard.

## Vivado host `builder`

The maintainer's builder (the machine that builds TRX64U MultiCore's gateware) builds the bitstreams of a repository it has a row for. A row
is the maintainer's to add (T279.1 D17; the first is `Jondalar/TRX64U-MC-GameBoy`). Nothing of the builder is reachable from GitHub: it
asks. Every 5 minutes it reads the open runs of `pipeline.yml`, and for a run it trusts it builds what the run's work order names.

What the repository sets:

- `trx64.toml`: `[vivado] host = "builder"`, `[vivado] approvers` = the builder's maintainer account only. The builder trusts a push of
  that account (or a commit `main` contains); everything else waits for the approval of `vivado`. An approver the builder does not trust
  would skip that approval, and the run would wait at `bitstreams` for good.
- `[releases] repository = ""` and `tag_prefix = ""`: the builder publishes `bit-<id>-<key>` into this repository (its row says where).
- The environments: `vivado` (the maintainer as required reviewer) and `bitstreams` (the builder's GitHub App `trx64-builder` as the
  custom deployment protection rule; the App installed on this repository). Make both before the first run with host `builder`: GitHub
  makes a missing environment without protection, and the core lanes would run before the build.

What a run does:

1. `dispatch` writes the work order (`ci/dispatch.py`, `WORK_ORDER_OUT`) and uploads it as the artifact `work-order`:
   `{"version": 1, "sha": "<commit>", "lanes": ["bits:<id>", ...], "entries": ["<id>-<key>", ...]}`, one entry per core whose key no release holds.
2. The builder computes the names itself with `ci/keys.sh --data <the commit>` of this repository's `main` (the key code: `ci/keys.sh`,
   `ci/keys.py`, `ci/code_hash.py`, `ci/codehash-requirements.txt`, `tools/trx64cfg.py`). An entry it does not compute is refused (key drift).
3. Per entry it runs `ci/builder_bits.sh <id>` of the commit in its Vivado image: `tools/build_core.sh <id>` (negative WNS fails), then
   `ci/bits.py stage`. The release `bit-<id>-<key>` holds `<id>.bit`, `key`, `wns.txt`, `reports.tar.gz` (the reports and `vivado.log.gz`)
   and `SHA256SUMS`; `ci/bits.py fetch` reads it like one of its own.
4. The builder posts the statuses `builder/bits-<id>` and `builder/order` on the commit, and its App lets the job `bitstreams` through,
   or rejects it with the reason (a failed build, a bad work order, key drift). The core lanes run after it.

A pull request never reaches the builder (host `none`). A change to the key code reaches the builder from `main` only: until it is there,
a commit that changes it gets key drift.

## Images and actions

The build, simulation and emulator images of TRX64U MultiCore are public (`ghcr.io/jondalar/trx64u-build`, `-sim`, `-emu`) and pinned
by digest in `ci/images.env`. The workflows repeat the digests because GitHub reads no file; lint compares them. Every action is
pinned by its commit.

## Secrets and variables

| Name | Kind | Needed for |
|---|---|---|
| `BUILDS_TOKEN` | secret | `[releases] repository` names another repository |
| `HCLOUD_TOKEN`, `EPH_APP_KEY`, `EPH_APP_ID` (variable) | secret, variable | Vivado host `ephemeral` |
| `REGISTRY_TOKEN`, `REGISTRY_SSH_KEY` | secret | the registry step |

The job token (`contents: write`) makes the releases of this repository.

## Run a step by hand

`ci/lane.sh <id> app|fetch|package|deliver|emu` runs one step of a lane on your machine (`CI_BIT_CACHE`, `CI_HANDOFF` name the folders).
