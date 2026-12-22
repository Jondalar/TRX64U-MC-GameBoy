# Take the pipeline into your repository

Start your core with [`trx64mc-cli`](https://github.com/trx64-mc/sdk-foundation#start-a-core-with-trx64mc-cli). This page is about this repository's pipeline: lint, Vivado on a runner of yours or on a rented server, a `.cor` for every push, the
registry step.

**It is GitHub-only.** The workflows, the bitstream entries and the pre-releases (`ci/ghrel.py`), the environment `vivado` and the rented server all assume GitHub and
GitHub Actions. The local build ([build-local.md](build-local.md)) works anywhere.

## 1. The files

Copy into your repository, and keep them as your own from then on:

`.github/workflows/`, `ci/`, `runners/`, `vivado/`, `tests/coreapp/`, `tests/tools/`, `contract/`, and from `tools/`: `build_core.sh`, `build_core.tcl`, `build_local.sh`, `pack_core.sh`,
`stage_core.py`, `trx64cfg.py`, `sdk_pin.py`, `layer2_ports.py`, `harness.py`, `ue2emu_core.py`, `register.py`, `registry_register.py`.

A project of `trx64mc-cli init` has a `stage.toml` for each core already, which these scripts read. Name your cores in `trx64.toml` `[fork] cores`; the sections of that file
are in [layout.md](layout.md#trx64toml).

## 2. Settings on GitHub

| Setting | Where | Why |
|---|---|---|
| Actions enabled | Actions tab | GitHub disables workflows in a fork |
| Workflow permissions: leave at read | Settings, Actions, General | the jobs that write (the bitstream entries, the pre-release) ask for `contents: write` themselves; no other job can write |
| Disable the workflow "Vivado: rented server sweep" | Actions tab | it lists one skipped run an hour (a schedule GitHub cannot filter); needed only with `[vivado] host = "ephemeral"`, then enable it ([runner-ephemeral.md](runner-ephemeral.md)) |
| Environment `vivado` with required reviewers | Settings, Environments | a push of a person not in `[vivado] approvers` waits for this approval before Vivado runs |
| Fork pull request workflows: require approval | Settings, Actions, General | a foreign pull request runs only GitHub's runners, never yours; approval keeps its minutes in check |

Without the environment `vivado`, GitHub creates it at the first use without reviewers.

## 3. The first run

The first run of a new core is red in the job of its lane. The message names the missing bitstream entry. A new repository has no Vivado
(`trx64.toml` `[vivado] host = "none"`, decision D8). Do one of these:

- Build the bitstream on your machine and publish its entry: `tools/build_local.sh mycore --publish` ([build-local.md](build-local.md)).
- Give the pipeline a Vivado: a self-hosted runner ([runner-local.md](runner-local.md)) or a rented server
  ([runner-ephemeral.md](runner-ephemeral.md)).

Then run the pipeline again. It fetches the entry by its key and packs `mycore.cor`. A push to `main` publishes the pre-release
`mycore-<sha8>` ([releases.md](releases.md)).

## 4. Publish to the registry

Run `python3 tools/register.py` once. After the registry's team merged your registration, every tag `v<x.y.z>` publishes your core's entry by itself; other pushes publish
pre-releases, which the registry does not take. Details: [registry.md](registry.md).
