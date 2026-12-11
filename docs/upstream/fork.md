# Start a fork

This guide makes a fork of TRX64U-MC-CoreExample into the repository of your own core.

**The pipeline and the delivery are GitHub-only.** The workflows (`.github/workflows/`), the bitstream entries and the pre-releases
(`ci/ghrel.py` talks to GitHub's API and upload host), the environment `vivado` and the rented-server step all assume GitHub and GitHub
Actions. No other host (Gitea, GitLab, a plain git server) is supported, and there is no path for one. You can still use the local build
([build-local.md](build-local.md)) anywhere; only the pipeline needs GitHub.

## 1. Fork and rename the example

1. Fork `Jondalar/TRX64U-MC-CoreExample` on GitHub. Clone your fork. (An owner cannot fork his own repository: then make a copy
   repository on GitHub and clone that. A clone of upstream that you only want to try locally works too, see "A start without a fork"
   below.)
2. Run `python3 tools/new_core.py mycore --name "My Core"`. Options: `--four-cc MYCR` (the four characters of the core's ID register),
   `--repo owner/name` (default: the URL of `origin`; the documents name this repository, so `origin` must already be yours or you pass
   `--repo`).
3. The tool does this:
   - It copies `cores/example/` to `cores/mycore/` and renames the module, the ID, the app's names and the app's library (`mycore`). The example's own RTL
     (`rtl/example_*.v`) and its layer2 bench (`sim/l2/`) come with it, renamed `rtl/mycore_*.v`: your core owns its copies.
   - It writes `cores = ["mycore"]` into `trx64.toml`.
   - It renders `README.md`, `BUILD.md`, `CONTRIBUTING.md`, `PROVENANCE.md` and `LICENSING.md` from `docs/upstream/templates/`.
4. Check the ports: `python3 tools/layer2_ports.py check mycore`.
5. Commit `cores/mycore`, `trx64.toml` and the five documents. Push.

### A start without a fork

Clone upstream, run `new_core.py` with `--repo yourname/yourrepo`, create the empty repository `yourname/yourrepo` on GitHub, then point
`origin` at it (`git remote set-url origin <url>`; keep upstream as the remote `upstream`, [updates.md](updates.md)) and push. Until
`origin` is yours, the documents name the wrong repository. The ownership check does not depend on `origin`: a tree whose `trx64.toml`
`cores` names a core other than `example` is checked as a fork (`python3 tools/check_ownership.py --mode fork` forces it).

### A second core in the same repository

Run `new_core.py` again with the second id. It adds the id to `cores = [...]` (a list the pipeline builds, one lane per core) and
leaves the five documents alone: they are the repository's, one set for all cores, so edit them by hand to mention both. Each core has
its own bitstream key and its own `.cor`.

### Files of your own that git should not see

`.gitignore` is upstream's (a merge would conflict). Ignore your own files in `.git/info/exclude` (local) or in `cores/<id>/.gitignore`
(yours, committed).

### What the bitstream key is, and what a rename does to it

The key is a 16-digit hash of the normalised content of the files the gateware reads ([pipeline.md](pipeline.md#bitstream-keys)); the
entry is `<core id>-<key>`. A core made with `new_core.py` has another id, another module name and another ID register, so its key never
equals upstream's: a fresh `mycore` can never pack a `.cor` from upstream's published `example` bitstream. Only a core you leave
unchanged under the id `example` fetches upstream's entry.

Do not delete `cores/example/`. It is upstream's folder. A merge of an upstream release keeps it current, and its tests stay green.

## 2. Settings of the fork on GitHub

| Setting | Where | Why |
|---|---|---|
| Actions enabled | Actions tab | GitHub disables workflows in a new fork |
| Workflow permissions: leave at read | Settings, Actions, General | the jobs that write (the bitstream entries, the pre-release) ask for `contents: write` themselves; no other job can write |
| Disable the workflow "Vivado: rented server sweep" | Actions tab | it lists one skipped run an hour (a schedule GitHub cannot filter); needed only with `[vivado] host = "ephemeral"`, then enable it ([runner-ephemeral.md](runner-ephemeral.md)) |
| Environment `vivado` with required reviewers | Settings, Environments | a push of a person not in `[vivado] approvers` waits for this approval before Vivado runs |
| Fork pull request workflows: require approval | Settings, Actions, General | a foreign pull request runs only GitHub's runners, never yours; approval keeps its minutes in check |

Without the environment `vivado`, GitHub creates it at the first use without reviewers.

## 3. The first run

The first run of a new core is red in the job of its lane. The message names the missing bitstream entry. A new fork has no Vivado
(`trx64.toml` `[vivado] host = "none"`, decision D8). Do one of these:

- Build the bitstream on your machine and publish its entry: `tools/build_local.sh mycore --publish` ([build-local.md](build-local.md)).
- Give the pipeline a Vivado: a self-hosted runner ([runner-local.md](runner-local.md)) or a rented server
  ([runner-ephemeral.md](runner-ephemeral.md)).

Then run the pipeline again. It fetches the entry by its key and packs `mycore.cor`. A push to `main` publishes the pre-release
`mycore-<sha8>` ([releases.md](releases.md)).

A fork that does not change the example's gateware fetches upstream's entry of `example`: the key is the same.

## 4. Keep in step

Merge upstream's release tags ([updates.md](updates.md)). Send what you improve in upstream's paths back by pull request.
