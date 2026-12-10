#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The reader of trx64.toml, the one file that holds every per-fork value (T279.1 P-2).

    python3 tools/trx64cfg.py get <section.key>        print one value (a list: one item per line; a bool: true/false)
    python3 tools/trx64cfg.py json                     print the whole configuration, defaults filled in, as JSON
    python3 tools/trx64cfg.py check                    exit 1 when trx64.toml holds an unknown key or a value of the wrong type

Every key has a default here, so upstream never has to change trx64.toml (a fork path) to add a key: a fork that has
not written a key gets the default. TRX64_TOML names another file (tests).
Also imported by the other tools: load(), core(<id>), toml_load(<path>).
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

DEFAULTS = {
    "fork": {
        "name": "",                       # shown in release texts; empty = the repository's name
        "cores": ["example"],             # the cores the pipeline builds: cores/<id>/core.toml each
    },
    "releases": {
        "repository": "",                 # empty = this repository (D9); else owner/name of a builds repository
        "tag_prefix": "",                 # every release tag of this fork starts with it
        "keep_prereleases": 10,           # pre-releases kept per core; older ones are deleted by the cleanup job
        "publish_refs": ["main"],         # branches whose pushes publish a pre-release (v* tags always do)
    },
    "vivado": {
        "host": "none",                   # none | local | ephemeral (D8) | builder (D17: the maintainer's builder, by its row of this repository)
        "runner_label": "trx64-vivado",   # local: the one label of the self-hosted runner
        "image": "vivado-env:2024.1",     # local and ephemeral: the image that holds Vivado
        "approvers": [],                  # GitHub numeric user ids whose own pushes start Vivado without the approval
        "timeout_minutes": 180,
    },
    "ephemeral": {
        "types": ["ccx23", "ccx33"],
        "locations": ["nbg1", "fsn1"],
        "cap_minutes": 360,
        "snapshot_selector": "purpose=gh-ephemeral,role=vivado",
    },
    "sdk": {
        "release": "",                    # empty = sdk.pin; else an SDK release that overrides the pin (testing a newer SDK)
    },
    "registry": {
        "publish": False,                 # T239.4.5: off until the registry repository exists
        "repository": "Jondalar/TRX64U-MC-CoreRegistry",
        "maintainer": "",                 # GitHub login of the maintainer
        "state": "experimental",          # maintained | experimental | orphaned (T239.4 D14)
    },
}


# --- a TOML reader: tomllib where Python has it (3.11), else the subset the repository's files use
def _value(s, where):
    s = s.strip()
    if s.startswith('"'):
        m = re.match(r'"((?:[^"\\]|\\.)*)"\s*$', s)
        if not m:
            raise ValueError("%s: bad string %s" % (where, s))
        return bytes(m.group(1), "utf-8").decode("unicode_escape")
    if s in ("true", "false"):
        return s == "true"
    if s.startswith("["):
        inner = s[1:-1].strip() if s.endswith("]") else None
        if inner is None:
            raise ValueError("%s: an array must end on its line: %s" % (where, s))
        items, cur, q = [], "", False
        for ch in inner:
            if ch == '"':
                q = not q
            if ch == "," and not q:
                if cur.strip():
                    items.append(_value(cur, where))
                cur = ""
            else:
                cur += ch
        if cur.strip():
            items.append(_value(cur, where))
        return items
    if re.match(r"^[+-]?(0x[0-9a-fA-F_]+|[0-9_]+)$", s):
        return int(s.replace("_", ""), 0)
    raise ValueError("%s: unsupported value %s" % (where, s))


def _strip_comment(line):
    out, q = "", False
    for ch in line:
        if ch == '"':
            q = not q
        if ch == "#" and not q:
            break
        out += ch
    return out


def toml_loads(text, name="toml"):
    try:
        import tomllib
        return tomllib.loads(text)
    except ImportError:
        pass
    data = {}
    cur = data
    lines = text.splitlines()
    n = 0
    while n < len(lines):
        raw = lines[n]
        n += 1
        line = _strip_comment(raw).strip()
        if not line:
            continue
        where = "%s:%d" % (name, n)
        # a multi-line array: the lines up to the one that closes it
        if re.match(r"^[A-Za-z0-9_-]+\s*=\s*\[", line) and line.count("[") > line.count("]"):
            while n < len(lines) and line.count("[") > line.count("]"):
                line += " " + _strip_comment(lines[n]).strip()
                n += 1
            line = re.sub(r",\s*\]$", "]", line)
        m = re.match(r"^\[([A-Za-z0-9_.-]+)\]$", line)
        if m:
            cur = data
            for part in m.group(1).split("."):
                cur = cur.setdefault(part, {})
            continue
        m = re.match(r"^([A-Za-z0-9_-]+)\s*=\s*(.+)$", line)
        if not m:
            raise ValueError("%s: not a key = value line: %s" % (where, raw))
        cur[m.group(1)] = _value(m.group(2), where)
    return data


def toml_load(path):
    with open(path, encoding="utf-8") as f:
        return toml_loads(f.read(), os.path.relpath(path, ROOT))


def path():
    return os.environ.get("TRX64_TOML") or os.path.join(ROOT, "trx64.toml")


def load(strict=False):
    have = toml_load(path()) if os.path.exists(path()) else {}
    out, errs = {}, []
    for sec, keys in DEFAULTS.items():
        got = have.get(sec, {})
        if not isinstance(got, dict):
            errs.append("[%s] is not a table" % sec)
            got = {}
        out[sec] = {}
        for k, d in keys.items():
            v = got.get(k, d)
            if type(v) is not type(d) or (isinstance(d, list) and d and not all(type(x) is type(d[0]) for x in v)):
                errs.append("%s.%s: %r is not of the type of its default %r" % (sec, k, v, d))
                v = d
            out[sec][k] = v
        for k in got:
            if k not in keys:
                errs.append("%s.%s: unknown key" % (sec, k))
    for sec in have:
        if sec not in DEFAULTS:
            errs.append("[%s]: unknown section" % sec)
    if out["vivado"]["host"] not in ("none", "local", "ephemeral", "builder"):
        errs.append("vivado.host: %r is none of none, local, ephemeral, builder" % out["vivado"]["host"])
    if out["registry"]["state"] not in ("maintained", "experimental", "orphaned"):
        errs.append("registry.state: %r is none of maintained, experimental, orphaned" % out["registry"]["state"])
    for c in out["fork"]["cores"]:
        if not re.match(r"^[a-z][a-z0-9_]{1,23}$", c):
            errs.append("fork.cores: %r is no core id (a-z, 0-9, _, 2-24 characters, a letter first)" % c)
    if strict and errs:
        raise SystemExit("trx64.toml: " + "; ".join(errs))
    return out, errs


def core(cid):
    """cores/<id>/core.toml, checked for the keys the build reads."""
    p = os.path.join(ROOT, "cores", cid, "core.toml")
    if not os.path.exists(p):
        raise SystemExit("no %s" % os.path.relpath(p, ROOT))
    c = toml_load(p)
    for k in ("id", "name", "version", "blocks"):
        if k not in c:
            raise SystemExit("%s: no key %s" % (os.path.relpath(p, ROOT), k))
    if c["id"] != cid:
        raise SystemExit("%s: id %r is not the folder's name %r" % (os.path.relpath(p, ROOT), c["id"], cid))
    return c


def main(argv):
    if not argv:
        raise SystemExit(__doc__)
    if argv[0] == "check":
        _, errs = load()
        for e in errs:
            print("trx64.toml: " + e)
        return 1 if errs else 0
    cfg, _ = load(strict=True)
    if argv[0] == "json":
        print(json.dumps(cfg, indent=2, sort_keys=True))
        return 0
    if argv[0] == "get" and len(argv) == 2:
        sec, _, key = argv[1].partition(".")
        if sec not in cfg or key not in cfg[sec]:
            raise SystemExit("no key %s" % argv[1])
        v = cfg[sec][key]
        if isinstance(v, list):
            for x in v:
                print(x)
        elif isinstance(v, bool):
            print("true" if v else "false")
        else:
            print(v)
        return 0
    raise SystemExit(__doc__)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
