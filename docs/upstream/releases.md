# Releases of a fork (D9)

A fork publishes into its own GitHub releases. Nothing goes to a shared repository unless `[releases] repository` names one.

## The pre-release of a core

A push to a branch of `[releases] publish_refs` (default `main`) or of a tag `v<x.y.z>` makes, after a green matrix, one release per
core (`ci/release.py prerelease`): a pre-release for a branch, a full release for a tag `v<x.y.z>` (the registry takes full releases only,
MultiCore T239.4.5 D15):

| Tag | When |
|---|---|
| `<prefix><id>-<sha8>` | a push to a branch of `publish_refs` |
| `<prefix><id>-v<x.y.z>` | a tag `v<x.y.z>` |

Its files:

| File | Content |
|---|---|
| `<id>.cor` | the core: bitstream, app, menu record, icon (`cor_pack.py check` passed in the core lane) |
| `manifest.json` | `version` (the `.cor`'s own, see below), `core`, `name`, `commit`, `ref`, `source`, `tag`, `files` (SHA-256 and size of each), `bitstream` (entry, its release, the bitstream's SHA-256), `sdk` (the pin) |
| `registry-entry.json` | the registry entry of the `.cor` ([registry.md](registry.md)); its SHA-256 and size are the `.cor`'s |
| `SHA256SUMS` | every other file |

The form is that of MultiCore's hand-over contract §1-2 ([multicore/handover-contract.md](multicore/handover-contract.md)): MultiCore
takes a core by the SHA-256 of its file.

A release is made as a draft, filled one file at a time, each upload's digest compared with `SHA256SUMS`, and published only then
(`ci/ghrel.py`). A half-made release is never public. A published release is immutable: the same files again are a no-op, other files
are an error.

The `.cor`'s own version: `x.y.z` on a tag, `x.y.z-dev+<sha8>` otherwise (`ci/lib.sh` `cor_version`); `manifest.json` `version` is the same text. A fork bumps `core.toml` `version` to the next one after each release, so the dev builds sort above it; the tag `v<x.y.z>` gives the release version.

## Bitstream entries

Each bitstream the pipeline or `tools/build_local.sh --publish` built is a pre-release `<prefix>bit-<id>-<key>`: `<id>.bit`, `wns.txt`,
`timing.rpt`, `utilization.rpt`, `route_status.rpt`, `vivado.log.gz`, `key` (entry and commit), `SHA256SUMS`. The pipeline fetches them
by key. They are never deleted by the cleanup.

## The cleanup

`ci/release.py cleanup` runs after each pre-release. Per core it keeps the newest `[releases] keep_prereleases` (default 10)
pre-releases `<prefix><id>-<sha8>` and deletes the older ones with their tags. It never touches a `v` release or a bitstream entry.

## A release

A `v<x.y.z>` tag gives the pre-release `<prefix><id>-v<x.y.z>`. Turn it into a full release on GitHub by hand when you want one.

## Another releases repository

`[releases] repository = "owner/builds"` publishes there instead. The secret `BUILDS_TOKEN` must have contents write on it. Use
`tag_prefix` when several sources share that repository, so their tags cannot collide.
