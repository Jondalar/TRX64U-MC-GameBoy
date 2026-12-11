#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""tools/new_core.py makes a core that owns its copies of the example's RTL and bench (T279.1; the frame-buffer rules of docs/upstream/core-guide.md).

    python3 -I tests/tools/test_new_core.py [--bench]

Copies the working tree (tracked and new files, not build/) into a temporary folder, runs tools/new_core.py there for a core `tcore`, and checks:
  - cores/tcore/rtl/ has tcore_{video,pixw,dots,regs,clk_load}.v and FROM, cores/tcore/sim/l2/ its bench; no file of cores/tcore is called example_*;
  - no text of cores/tcore (RTL, bench, layer2, TOMLs) names example_ (the modules, the files) or layer2_example, the banner says the core owns the file;
  - core.toml's `rtl` names the renamed files, every one is there, `blocks` has no ddt; FROM names files that exist;
  - the ID parameter of the register block and of layer2 is the new core's four characters;
  - tools/layer2_ports.py check and tools/build_core.sh --stage-only pass for the new core;
  - the example's own files are as they were (a copy, not a move);
  - a second core is made from the example too (it does not copy the first).
--bench also runs the new core's layer2 bench (cores/tcore/sim/l2/l2.sh, needs verilator; about a minute).
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
fails = 0


def check(ok, what):
    global fails
    print("%s %s" % ("ok  " if ok else "FAIL", what))
    if not ok:
        fails += 1


def run(args, cwd):
    return subprocess.run(args, cwd=cwd, capture_output=True, text=True)


def files(top):
    for dp, _, fs in os.walk(top):
        for f in fs:
            yield os.path.join(dp, f)


def main():
    listed = subprocess.run(["git", "-C", ROOT, "ls-files", "--cached", "--others", "--exclude-standard"], capture_output=True, text=True).stdout.split("\n")
    with tempfile.TemporaryDirectory() as td:
        for rel in listed:
            if rel and os.path.isfile(os.path.join(ROOT, rel)):
                os.makedirs(os.path.dirname(os.path.join(td, rel)) or td, exist_ok=True)
                shutil.copy2(os.path.join(ROOT, rel), os.path.join(td, rel))
        before = {os.path.relpath(f, td): open(f, "rb").read() for f in files(os.path.join(td, "cores", "example"))}
        r = run([sys.executable, "-I", "tools/new_core.py", "tcore", "--name", "Test Core", "--four-cc", "TCOR", "--repo", "owner/tcore"], td)
        check(r.returncode == 0, "new_core.py tcore runs" + ("" if r.returncode == 0 else ": " + (r.stderr or r.stdout).strip()[-300:]))
        if r.returncode:
            return 1
        core = os.path.join(td, "cores", "tcore")
        for n in ("video", "pixw", "dots", "regs", "clk_load"):
            check(os.path.isfile(os.path.join(core, "rtl", "tcore_%s.v" % n)), "cores/tcore/rtl/tcore_%s.v" % n)
        check(os.path.isfile(os.path.join(core, "rtl", "FROM")), "cores/tcore/rtl/FROM")
        for n in ("l2.sh", "tb_l2.cpp", "unisim.v"):
            check(os.path.isfile(os.path.join(core, "sim", "l2", n)), "cores/tcore/sim/l2/%s" % n)
        check(not [f for f in files(core) if os.path.basename(f).startswith("example_")], "no file of cores/tcore is called example_*")
        bad = []
        for f in files(core):
            try:
                s = open(f, encoding="utf-8").read()
            except UnicodeDecodeError:
                continue
            rel = os.path.relpath(f, core)
            s = "\n".join(l for l in s.split("\n") if "Made from the example core's file" not in l)   # the provenance names the source on purpose
            if re.search(r"example_(video|pixw|dots|regs|clk_load)|layer2_example|cores/example/|EXAMPLE - owned", s):
                bad.append(rel)
        check(not bad, "no text of cores/tcore names the example's files or modules or keeps the example's banner" + ("" if not bad else ": " + ", ".join(bad)))
        prov = {"rtl/tcore_pixw.v": "cores/example/rtl/example_pixw.v", "rtl/tcore_regs.v": "cores/example/rtl/example_regs.v",
                "app/lib/tcore.cc": "cores/example/app/lib/example.cc", "app/desc.toml": "cores/example/app/desc.toml",
                "layer2_tcore.v": "cores/example/layer2_example.v", "sim/l2/tb_l2.cpp": "cores/example/sim/l2/tb_l2.cpp"}
        wrong = [k for k, v in prov.items() if "Made from the example core's file (%s)" % v not in open(os.path.join(core, k), encoding="utf-8").read()]
        check(not wrong, "the banner of a copy names the example's file it came from, not the copy" + ("" if not wrong else ": " + ", ".join(wrong)))
        banner = [f for f in files(os.path.join(core, "rtl")) if f.endswith(".v") and "Owned by this core" not in open(f).read()]
        check(not banner, "every RTL file of the new core says it is owned by the core" + ("" if not banner else ": " + ", ".join(banner)))
        toml = open(os.path.join(core, "core.toml"), encoding="utf-8").read()
        m = re.search(r"(?m)^rtl\s*=\s*\[([^\]]*)\]", toml)
        rtl = re.findall(r'"([^"]+)"', m.group(1)) if m else []
        check(len(rtl) == 5 and all(x.startswith("rtl/tcore_") and os.path.isfile(os.path.join(core, x)) for x in rtl), "core.toml rtl names the five renamed files: %s" % rtl)
        check('"ddt"' not in toml, "core.toml blocks has no ddt")
        from_t = open(os.path.join(core, "rtl", "FROM"), encoding="utf-8").read()
        names = re.findall(r'"(tcore_[a-z_]+\.v)"', from_t)
        check(len(names) == 4 and all(os.path.isfile(os.path.join(core, "rtl", n)) for n in names), "rtl/FROM names files that exist: %s" % names)
        regs = open(os.path.join(core, "rtl", "tcore_regs.v"), encoding="utf-8").read()
        l2 = open(os.path.join(core, "layer2_tcore.v"), encoding="utf-8").read()
        check("32'h524F4354" in regs and "32'h524F4354" in l2, "the ID parameter is TCOR (byte 0 first) in the register block and in layer2")
        r = run([sys.executable, "-I", "tools/layer2_ports.py", "check", "tcore"], td)
        check(r.returncode == 0, "layer2_ports.py check tcore" + ("" if r.returncode == 0 else ": " + r.stdout.strip()[-200:]))
        r = run(["tools/build_core.sh", "tcore", "--stage-only"], td)
        check(r.returncode == 0 and os.path.isfile(os.path.join(td, "build", "tcore", "stage", "cores", "tcore", "rtl", "tcore_pixw.v")),
              "build_core.sh tcore --stage-only stages the core's own rtl" + ("" if r.returncode == 0 else ": " + (r.stderr or r.stdout).strip()[-200:]))
        after = {os.path.relpath(f, td): open(f, "rb").read() for f in files(os.path.join(td, "cores", "example"))}
        check(before == after, "cores/example is as it was (a copy, not a move)")
        r = run([sys.executable, "-I", "tools/new_core.py", "second", "--four-cc", "SECD"], td)
        sec = os.path.join(td, "cores", "second", "rtl")
        check(r.returncode == 0 and os.path.isfile(os.path.join(sec, "second_pixw.v")) and not [f for f in os.listdir(sec) if f.startswith("tcore")],
              "a second core is made from the example, not from the first")
        if "--bench" in sys.argv:
            r = run(["bash", "cores/tcore/sim/l2/l2.sh"], td)
            print("\n".join("  " + l for l in r.stdout.strip().splitlines()[-8:]))
            check(r.returncode == 0 and "FAIL" not in r.stdout, "the new core's layer2 bench passes and its controls fail")
    print("test_new_core: %s" % ("FAILED (%d)" % fails if fails else "ok"))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
