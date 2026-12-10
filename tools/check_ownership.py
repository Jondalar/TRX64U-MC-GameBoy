#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Path ownership (T279.1 P-1, P-2, D5): which commits touch whose paths. The table is ci/upstream.toml.

    python3 tools/check_ownership.py [--base <commit>] [--head <commit>] [--mode upstream|fork] [--strict]
    python3 tools/check_ownership.py owner <path>...          print upstream or fork for each path

upstream mode (this repository is ci/upstream.toml's `repository`): red when a commit of base..head changes, deletes or renames a fork path.
  Creating one is allowed (a seed or a new file of the example). Upstream must never change a fork path: a fork that changed it would
  conflict at the next merge.
fork mode (any other repository): lists every upstream path the fork changed against the newest upstream release tag it merged (or
  --base), with the overrides cores/<id>/override/<path> and the block file each one shadows, and the block files of which a newer
  upstream copy (FROM) moved under an override. Green unless --strict, which makes an upstream path changed by the fork red.

The mode comes from --mode, else from the tree itself: a trx64.toml [fork] cores that names a core other than "example" is a clone that ran
tools/new_core.py, a fork whatever its origin says (a local clone of upstream has upstream's URL as origin); else from GITHUB_REPOSITORY, else
from the URL of the git remote origin. --base defaults to the push's
`before` (env BASE_SHA) in upstream mode and to the newest merged tag v* in fork mode; no base = the root commit.
"""
import fnmatch
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import trx64cfg  # noqa: E402


def git(*a, check=True):
    r = subprocess.run(["git", "-C", ROOT] + list(a), capture_output=True, text=True)
    if check and r.returncode != 0:
        raise SystemExit("git %s: %s" % (" ".join(a), r.stderr.strip()))
    return r.stdout


def table():
    t = trx64cfg.toml_load(os.path.join(ROOT, "ci", "upstream.toml"))
    return t["upstream"]["repository"], t["owners"]["upstream"], t["owners"]["fork"], t["owners"]["seeds"]


def owner(path, up, fk):
    for pats, who in ((up, "upstream"), (fk, "fork")):
        for p in pats:
            if fnmatch.fnmatchcase(path, p):
                return who
    return "fork"


def this_repo():
    r = os.environ.get("GITHUB_REPOSITORY", "")
    if r:
        return r
    url = git("remote", "get-url", "origin", check=False).strip()
    m = re.search(r"[:/]([^/:]+/[^/]+?)(\.git)?$", url)
    return m.group(1) if m else ""


def fork_cores():
    """The cores of trx64.toml [fork] other than the example: non-empty once tools/new_core.py ran (upstream's own list is ["example"])."""
    cfg, errs = trx64cfg.load()
    return [] if errs else [c for c in cfg["fork"]["cores"] if c != "example"]


def commit_ok(c):
    return bool(c) and set(c) != {"0"} and subprocess.run(["git", "-C", ROOT, "cat-file", "-e", c + "^{commit}"],
                                                         capture_output=True).returncode == 0


def changes(base, head):
    """[(status, path, old path)] of base..head; status A, M, D, R."""
    if base:
        mb = git("merge-base", base, head, check=False).strip()
        base = mb or base
    rng = [base, head] if base else [git("hash-object", "-t", "tree", "/dev/null").strip(), head]
    out = git("diff", "--name-status", "-M", *rng)
    res = []
    for line in out.splitlines():
        f = line.split("\t")
        st = f[0][0]
        if st == "R":
            res.append(("R", f[2], f[1]))
        else:
            res.append((st, f[1], f[1]))
    return res


def merged_tag():
    out = git("tag", "--merged", "HEAD", "--sort=-v:refname", "--list", "v*", check=False).split()
    return out[0] if out else ""


def overrides():
    """{override path: block file it shadows} for every cores/<id>/override/<block>/<path>."""
    res = {}
    for f in git("ls-files", "cores").splitlines():
        m = re.match(r"^cores/[^/]+/override/(.+)$", f)
        if m:
            res[f] = "blocks/" + m.group(1)
    return res


def from_commit(block_dir, rev):
    txt = git("show", "%s:%s/FROM" % (rev, block_dir), check=False)
    m = re.search(r"^commit\s*=\s*\"?([0-9a-f]{7,40})", txt, re.M)
    return m.group(1) if m else ""


def main(argv):
    up, fk, seeds = table()[1:]
    if argv[:1] == ["owner"]:
        for p in argv[1:]:
            print("%s %s" % (owner(p, up, fk), p))
        return 0
    base = head = mode = None
    strict = False
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ("--base", "--head", "--mode"):
            if i + 1 >= len(argv):
                raise SystemExit(__doc__)
            if a == "--base":
                base = argv[i + 1]
            elif a == "--head":
                head = argv[i + 1]
            else:
                mode = argv[i + 1]
            i += 2
        elif a == "--strict":
            strict = True
            i += 1
        else:
            raise SystemExit(__doc__)
    repo = table()[0]
    if mode is None:
        mode = "upstream" if this_repo().lower() == repo.lower() and not fork_cores() else "fork"
    if mode not in ("upstream", "fork"):
        raise SystemExit("--mode is upstream or fork")
    head = head or "HEAD"
    if base is None:
        base = os.environ.get("BASE_SHA", "") if mode == "upstream" else merged_tag()
    if not commit_ok(base):
        base = ""
    nobase = mode == "fork" and not base
    rows = [] if nobase else changes(base, head)
    if nobase:
        print("ownership: no upstream release tag (v*) is merged into %s, so there is no base to compare against and the changed upstream "
              "paths are not listed (pass --base <rev> to compare with a revision)" % head)
    if not nobase:
        print("ownership: %s mode (this repository %s, upstream %s), %s..%s, %d paths changed"
              % (mode, this_repo() or "?", repo, (base or "root")[:12], head, len(rows)))
    if mode == "upstream":
        bad = []
        for st, p, old in rows:
            for q in {p, old}:
                if owner(q, up, fk) == "fork" and st != "A":
                    bad.append("%s %s" % (st, q))
        for b in sorted(set(bad)):
            print("RED upstream changed the fork path %s (a fork that changed it conflicts at the next merge; %s)"
                  % (b, "a seed is created once and never changed" if b.split(" ", 1)[1] in seeds else "ci/upstream.toml"))
        if bad:
            return 1
        print("ownership: green - no fork path changed (created: %d)" % sum(1 for st, p, _ in rows if st == "A" and owner(p, up, fk) == "fork"))
        return 0
    mine = sorted({p for st, p, old in rows for p in {p, old} if owner(p, up, fk) == "upstream"})
    for p in mine:
        print("upstream path changed by this fork: %s (the next upstream merge may conflict here)" % p)
    ov = overrides()
    for o, b in sorted(ov.items()):
        block = "/".join(b.split("/")[:2])
        # the upstream file against its state when the override was last written: a change since then is upstream's (a merge)
        moved = ""
        at = git("log", "-1", "--format=%H", head, "--", o, check=False).strip()
        if at and git("diff", "--name-only", at, head, "--", b, check=False).strip():
            moved = " - UPSTREAM MOVED it since the override was written (%s; FROM %s -> %s): compare and update your override" % (
                at[:12], from_commit(block, at) or "?", from_commit(block, head) or "?")
        exists = "" if os.path.exists(os.path.join(ROOT, b)) else " - no such upstream file (it moved or left the block)"
        print("override %s shadows %s%s%s" % (o, b, exists, moved))
    if strict and mine:
        return 1
    print("ownership: %s, %d overrides" % ("upstream paths not compared" if nobase else "%d upstream paths changed" % len(mine), len(ov)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
