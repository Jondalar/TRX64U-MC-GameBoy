#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The blocks pin (T334 D6): the foundation files a core is built from, by a commit and a lock per core, not by copies in this repository.

    python3 -I tools/blocks_pin.py fetch [--commit C]   put the blocks/ of the foundation commit (default: blocks.pin) into the cache, print its folder
    python3 -I tools/blocks_pin.py lock <id>            write cores/<id>/blocks.lock from the files the core's blocks/<b>/ hold now (first lock)
    python3 -I tools/blocks_pin.py move <commit>        re-hash every lock line's file at <commit>, rewrite the sha256 values and blocks.pin, print each changed line
    python3 -I tools/blocks_pin.py stage <id> <dir>     copy the files of cores/<id>/blocks.lock from the pinned commit to <dir>/<stage path>, each checked
    python3 -I tools/blocks_pin.py has <id> <path>      exit 0 when the lock of <id> stages <path>
    python3 -I tools/blocks_pin.py alias <name>         print the stage path of an override folder name (blocks.pin [override_alias])

blocks.pin names the foundation repository and commit. The cache is ${TRX_FOUNDATION_CACHE:-<repository>/build/foundation}/<commit>/blocks/ (the
download of https://codeload.github.com/<repository>/tar.gz/<commit>, only blocks/ is unpacked, with tarfile's "data" filter; made in a temporary
folder and renamed, so a stopped download leaves no half tree; a tree that is there is reused). A lock line is
`<stage path>  <file in the foundation's blocks/: <group>/<block>/<file>, a variant under variants/<tag>/>  <sha256>`; the sha256 is what the
stage must hold, so a fetched file that differs stops the stage (exit 1, the line named) before one file is copied.
`lock` matches each file by sha256 against the foundation files (block.toml, DEVIATIONS.md, INDEX.md and provenance/ are not files of a block);
with several matches it takes those with the file's own name, of these those whose block.toml `files` lists it, of these the first in sort order.
The contract (blocks/contract/: layer2_ports.txt, VERSION) is in every lock at the stage path contract/<file>.
"""
import hashlib
import time
import os
import re
import shutil
import sys
import tarfile
import tempfile
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import trx64cfg  # noqa: E402

HEX40 = re.compile(r"^[0-9a-f]{40}$")
META = ("block.toml", "DEVIATIONS.md", "INDEX.md")     # files of the foundation's blocks/ that describe, not belong to, a block
LOCK_HEADER = """\
# The foundation files this core is built from (T334 D6, tools/blocks_pin.py). One line per staged file, sorted by stage path:
#   <stage path>  <file in the foundation's blocks/>  <sha256>
# The commit is in blocks.pin at the repository's root. `tools/blocks_pin.py move <commit>` rewrites the sha256 values; a fetched file that
# differs from its line stops the stage. A core's key hashes this file.
"""


def pin_path():
    return os.path.join(ROOT, "blocks.pin")


def read_pin():
    """(repository, commit, override aliases) of blocks.pin."""
    p = pin_path()
    if not os.path.exists(p):
        raise SystemExit("blocks_pin: no blocks.pin at the repository's root")
    t = trx64cfg.toml_load(p)
    repo, commit = t.get("repository", ""), t.get("commit", "")
    if not re.match(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", repo):
        raise SystemExit("blocks.pin: repository %r is no owner/name" % repo)
    if not HEX40.match(commit):
        raise SystemExit("blocks.pin: commit %r is no 40-digit hex commit" % commit)
    return repo, commit, t.get("override_alias", {})


def cache_dir():
    return os.environ.get("TRX_FOUNDATION_CACHE") or os.path.join(ROOT, "build", "foundation")


def fetch(commit=None):
    """The folder cache/<commit>, holding blocks/. Downloads it when it is not there."""
    repo, pinned, _ = read_pin()
    commit = commit or pinned
    if not HEX40.match(commit):
        raise SystemExit("blocks_pin: %r is no 40-digit hex commit" % commit)
    dest = os.path.join(cache_dir(), commit)
    if os.path.isdir(os.path.join(dest, "blocks")):
        return dest
    os.makedirs(cache_dir(), exist_ok=True)
    now = time.time()
    for n in os.listdir(cache_dir()):              # the temp folders of a killed fetch (kill -9, a runner's timeout), older than a day
        p = os.path.join(cache_dir(), n)
        if n.startswith(".fetch-") and os.path.isdir(p) and now - os.path.getmtime(p) > 86400:
            shutil.rmtree(p, ignore_errors=True)
    tmp = tempfile.mkdtemp(prefix=".fetch-", dir=cache_dir())
    try:
        url = "https://codeload.github.com/%s/tar.gz/%s" % (repo, commit)
        tgz = os.path.join(tmp, "src.tar.gz")
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "trx64-blocks-pin"}), timeout=120) as r, open(tgz, "wb") as f:
                shutil.copyfileobj(r, f)
        except (urllib.error.URLError, OSError) as e:
            raise SystemExit("blocks_pin: the download of %s failed: %s (no network, a wrong repository or commit, or GitHub is down; "
                             "TRX_FOUNDATION_CACHE can hold the tree already)" % (url, e))
        x = os.path.join(tmp, "x")
        if not hasattr(tarfile, "data_filter"):
            raise SystemExit("blocks_pin: this Python (%s) has no tarfile 'data' filter (3.10.12, 3.11.4, 3.12 or newer): the archive is not unpacked unchecked"
                             % sys.version.split()[0])
        try:
            with tarfile.open(tgz) as tf:
                members = [m for m in tf.getmembers() if len(m.name.split("/")) >= 2 and m.name.split("/")[1] == "blocks"]
                if not members:
                    raise SystemExit("blocks_pin: %s holds no blocks/ folder" % url)
                tf.extractall(x, members=members, filter="data")
        except (tarfile.TarError, OSError) as e:
            raise SystemExit("blocks_pin: the archive of %s cannot be unpacked: %s" % (url, e))
        top = os.listdir(x)[0]
        out = os.path.join(tmp, "out")
        os.makedirs(out)
        os.rename(os.path.join(x, top, "blocks"), os.path.join(out, "blocks"))
        if os.path.isdir(dest) and not os.path.isdir(os.path.join(dest, "blocks")):
            shutil.rmtree(dest, ignore_errors=True)     # a folder of that commit without blocks/ (left by hand or a broken copy): replaced
        try:
            os.rename(out, dest)
        except OSError:
            if not os.path.isdir(os.path.join(dest, "blocks")):    # a parallel fetch won the rename: its tree is the same
                raise
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return dest


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def foundation_files(tree):
    """{path under blocks/: sha256} of every file of a block (not block.toml, DEVIATIONS.md, INDEX.md, provenance/)."""
    base = os.path.join(tree, "blocks")
    res = {}
    for dp, dns, fns in os.walk(base):
        dns[:] = sorted(d for d in dns if d != "provenance")
        for f in sorted(fns):
            if f in META:
                continue
            p = os.path.join(dp, f)
            res[os.path.relpath(p, base).replace(os.sep, "/")] = sha(p)
    return res


def lock_path(cid):
    return os.path.join(ROOT, "cores", cid, "blocks.lock")


def read_lock(cid):
    """[(line number, stage path, foundation file, sha256)] of cores/<id>/blocks.lock."""
    p = lock_path(cid)
    if not os.path.exists(p):
        raise SystemExit("blocks_pin: no cores/%s/blocks.lock (tools/blocks_pin.py lock %s makes it)" % (cid, cid))
    rows = []
    for n, line in enumerate(open(p, encoding="utf-8"), 1):
        if not line.strip() or line.startswith("#"):
            continue
        f = line.split()
        if len(f) != 3 or not re.match(r"^[0-9a-f]{64}$", f[2]):
            raise SystemExit("cores/%s/blocks.lock:%d: not `<stage path>  <foundation file>  <sha256>`: %s" % (cid, n, line.rstrip()))
        rows.append((n, f[0], f[1], f[2]))
    return rows


def checked(cid, tree):
    """The lock lines of core cid against the tree's files: [(stage path, source file)]; a missing file or a sha256 that differs stops (exit 1,
    every bad line named)."""
    bad, ok = [], []
    for n, stage, ff, want in read_lock(cid):
        src = os.path.join(tree, "blocks", *ff.split("/"))
        if not os.path.isfile(src):
            bad.append("cores/%s/blocks.lock:%d: %s: the foundation has no file %s at the pinned commit" % (cid, n, stage, ff))
        elif sha(src) != want:
            bad.append("cores/%s/blocks.lock:%d: %s: %s has sha256 %s, the lock says %s" % (cid, n, stage, ff, sha(src), want))
        else:
            ok.append((stage, src))
    if bad:
        raise SystemExit("blocks_pin: the stage of %s stops:\n  %s\n(the foundation file changed under the pinned commit, or the lock is stale: "
                         "tools/blocks_pin.py move <commit>)" % (cid, "\n  ".join(bad)))
    return ok


def stage(cid, dest):
    files = checked(cid, fetch())
    for st, src in files:
        d = os.path.join(dest, *st.split("/"))
        os.makedirs(os.path.dirname(d), exist_ok=True)
        shutil.copyfile(src, d)
    return len(files)


def read_file(cid, stage_path):
    """The bytes of the lock's file staged at stage_path (checked against its sha256)."""
    tree = fetch()
    for st, src in checked(cid, tree):
        if st == stage_path:
            return open(src, "rb").read()
    raise SystemExit("blocks_pin: cores/%s/blocks.lock stages no %s" % (cid, stage_path))


def core_blocks(cid):
    t = trx64cfg.toml_load(os.path.join(ROOT, "cores", cid, "core.toml"))
    if "blocks" not in t:
        raise SystemExit("cores/%s/core.toml: no `blocks`: the first lock is made from the blocks/ folders that list names" % cid)
    return t["blocks"]


def listed(tree, ff):
    """True when the block.toml of the block of foundation file ff lists the file in `files`."""
    parts = ff.split("/")
    bt = os.path.join(tree, "blocks", parts[0], parts[1], "block.toml")
    if len(parts) < 3 or not os.path.isfile(bt):
        return False
    return "/".join(parts[2:]) in trx64cfg.toml_load(bt).get("files", [])


def pick(tree, name, cands):
    for keep in (lambda c: c.split("/")[-1] == name, lambda c: listed(tree, c)):
        k = [c for c in cands if keep(c)]
        if k:
            cands = k
    return sorted(cands)[0]


def make_lock(cid):
    tree = fetch()
    _, _, alias = read_pin()
    found = foundation_files(tree)
    by_sha = {}
    for ff, h in found.items():
        by_sha.setdefault(h, []).append(ff)
    staged, missing, rows = {}, [], []
    for b in list(core_blocks(cid)) + ["contract"]:
        if b not in alias:
            raise SystemExit("blocks_pin: no stage path for the folder %s in blocks.pin [override_alias]" % b)
        base = os.path.join(ROOT, "blocks", b)
        if not os.path.isdir(base):
            raise SystemExit("blocks_pin: core.toml names the block %s, there is no blocks/%s" % (b, b))
        for dp, _, fns in os.walk(base):
            for f in sorted(fns):
                if f == "FROM" and dp == base:
                    continue
                p = os.path.join(dp, f)
                rel = os.path.relpath(p, base).replace(os.sep, "/")
                st = alias[b] + "/" + rel
                if st in staged:
                    raise SystemExit("blocks_pin: %s is staged twice" % st)
                staged[st] = 1
                cands = by_sha.get(sha(p), [])
                if not cands:
                    missing.append(os.path.relpath(p, ROOT).replace(os.sep, "/"))
                else:
                    rows.append((st, pick(tree, f, cands), sha(p)))
    if missing:
        raise SystemExit("blocks_pin: no file of the foundation at %s has the bytes of:\n  %s" % (os.path.basename(tree), "\n  ".join(sorted(missing))))
    rows.sort()
    with open(lock_path(cid), "w", encoding="utf-8") as f:
        f.write(LOCK_HEADER)
        for st, ff, h in rows:
            f.write("%s  %s  %s\n" % (st, ff, h))
    return len(rows)


def move(commit):
    """Re-hash every lock line at commit; nothing is written when a file is missing."""
    tree = fetch(commit)
    found = foundation_files(tree)
    plan, bad, changed = {}, [], []
    cores = sorted(d for d in os.listdir(os.path.join(ROOT, "cores")) if os.path.isfile(lock_path(d)))
    for cid in cores:
        lines = open(lock_path(cid), encoding="utf-8").read().split("\n")
        for n, stage, ff, old in read_lock(cid):
            if ff not in found:
                bad.append("cores/%s/blocks.lock:%d: %s: the foundation has no file %s at %s" % (cid, n, stage, ff, commit[:12]))
            elif found[ff] != old:
                lines[n - 1] = lines[n - 1].replace(old, found[ff])
                changed.append("cores/%s/blocks.lock:%d: %s  %s  %s -> %s" % (cid, n, stage, ff, old[:12], found[ff][:12]))
        plan[cid] = "\n".join(lines)
    if bad:
        raise SystemExit("blocks_pin: the pin does not move:\n  " + "\n  ".join(bad))
    for cid, text in plan.items():
        with open(lock_path(cid), "w", encoding="utf-8") as f:
            f.write(text)
    t = open(pin_path(), encoding="utf-8").read()
    t2, k = re.subn(r'(?m)^(commit\s*=\s*)"[0-9a-f]{40}"', r'\g<1>"%s"' % commit, t, count=1)
    if k != 1:
        raise SystemExit("blocks_pin: blocks.pin has no `commit = \"...\"` line")
    with open(pin_path(), "w", encoding="utf-8") as f:
        f.write(t2)
    return changed


def main(argv):
    if not argv:
        raise SystemExit(__doc__)
    cmd, a = argv[0], argv[1:]
    if cmd == "fetch" and (a == [] or (len(a) == 2 and a[0] == "--commit")):
        print(fetch(a[1] if a else None))
    elif cmd == "lock" and len(a) == 1:
        print("blocks_pin: cores/%s/blocks.lock, %d lines" % (a[0], make_lock(a[0])))
    elif cmd == "move" and len(a) == 1:
        for line in move(a[0]):
            print(line)
        print("blocks_pin: blocks.pin is at %s" % a[0])
    elif cmd == "stage" and len(a) == 2:
        print("blocks_pin: %d files of %s staged in %s" % (stage(a[0], a[1]), a[0], a[1]))
    elif cmd == "has" and len(a) == 2:
        return 0 if any(r[1] == a[1] for r in read_lock(a[0])) else 1
    elif cmd == "alias" and len(a) == 1:
        al = read_pin()[2]
        if a[0] not in al:
            raise SystemExit("blocks_pin: no folder %s in blocks.pin [override_alias]" % a[0])
        print(al[a[0]])
    else:
        raise SystemExit(__doc__)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
