#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Step 1 of the matrix, one leg per group of ci/dispatch.py (T279.1 D4). Runs on a laptop as well: `ci/lint.sh tree`, `ci/lint.sh core:example`.
#
#   tree        trx64.toml (tools/trx64cfg.py check), path ownership (tools/check_ownership.py: upstream red for a changed fork path; a fork
#               lists the upstream paths it changed and the overrides whose upstream file moved), no @NAME@ left in the seeds, the workflow
#               rules (ci/check_workflows.py), every FROM names files that exist, tools/new_core.py makes a core that owns its copies of the
#               example's RTL and bench (tests/tools/test_new_core.py), the syntax of every Python and shell file (shellcheck and actionlint
#               too where they are installed)
#   core:<id>   core.toml, the ports of layer2_<id> against the contract, the stage of tools/build_core.sh, and the app against the pinned SDK:
#               the menu record (descrec.py compile) and the TOML A and B (app_build.py build --dry-run), and the layer2 bench of the core
#               (cores/<id>/sim/l2/l2.sh: layer2_<id>.v against the host's side, with its controls) where verilator is installed
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
group="${1:?usage: ci/lint.sh tree | core:<id>}"
red=0
step() { echo "--- $*"; }
bad() { echo "LINT RED: $*"; red=1; }
cd "$ROOT"

case "$group" in
  tree)
    step "trx64.toml"
    python3 -I tools/trx64cfg.py check || bad "trx64.toml"
    for c in $(cfg fork.cores); do [ -f "cores/$c/core.toml" ] || bad "trx64.toml names the core $c, there is no cores/$c/core.toml"; done
    step "path ownership (ci/upstream.toml)"
    python3 -I tools/check_ownership.py || bad "path ownership"
    step "the seeds carry no placeholder"
    for s in README.md BUILD.md CONTRIBUTING.md PROVENANCE.md LICENSING.md; do
      [ -f "$s" ] || { bad "no $s (tools/new_core.py writes it)"; continue; }
      ! grep -n -E '@[A-Z][A-Z0-9_]*@' "$s" || bad "$s holds a placeholder: render it with tools/new_core.py"
    done
    step "workflows"
    python3 -I ci/check_workflows.py || bad "workflow rules"
    step "every FROM names files that exist"
    while IFS= read -r f; do
      dir="$(dirname "$f")"
      python3 -I - "$f" "$dir" <<'PY' || bad "$f"
import os, re, sys
sys.path.insert(0, "tools")
import trx64cfg
t = trx64cfg.toml_load(sys.argv[1])
miss = [x for x in (re.sub(r" \(from .*\)$", "", f) for f in t.get("files", [])) if not os.path.exists(os.path.join(sys.argv[2], x))]
if miss:
    sys.exit("%s names files that are not there: %s" % (sys.argv[1], ", ".join(miss[:5])))
PY
    done < <(git ls-files '*FROM' | grep -E '(^|/)FROM$')
    step "tools/new_core.py (the new core owns its copies of the example's RTL and bench)"
    python3 -I tests/tools/test_new_core.py || bad "tools/new_core.py"
    step "syntax"
    while IFS= read -r f; do python3 -m py_compile "$f" 2>&1 || bad "$f"; done < <(git ls-files '*.py')
    while IFS= read -r f; do bash -n "$f" || bad "$f"; done < <(git ls-files '*.sh')
    if command -v shellcheck > /dev/null; then
      git ls-files 'ci/*.sh' 'tools/*.sh' 'runners/*.sh' 'vivado/*.sh' 'ci/ephemeral/*.sh' | xargs shellcheck -x -S warning || bad "shellcheck"
    else echo "(no shellcheck here)"; fi
    if command -v actionlint > /dev/null; then actionlint || bad "actionlint"; else echo "(no actionlint here)"; fi ;;
  core:*)
    id="${group#core:}"
    step "core.toml of $id"
    python3 -I - "$ROOT" "$id" <<'PY' || bad "cores/$id/core.toml"
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "tools"))
import trx64cfg
c = trx64cfg.core(sys.argv[2])
for k in ("rtl", "icon"):
    for f in (c.get(k) or []) if isinstance(c.get(k), list) else [c.get(k)] if c.get(k) else []:
        if not os.path.exists(os.path.join(sys.argv[1], "cores", sys.argv[2], f)):
            sys.exit("core.toml %s names %s, which is not there" % (k, f))
print("core %s: %s %s, blocks %s" % (c["id"], c["name"], c["version"], " ".join(c["blocks"])))
PY
    step "the ports of layer2_$id"
    python3 -I tools/layer2_ports.py check "$id" || bad "layer2_$id ports"
    step "the stage (tools/build_core.sh --stage-only)"
    tools/build_core.sh "$id" --stage-only || bad "stage"
    step "the app against the pinned SDK"
    if sdk_ready; then
      A="cores/$id/app" T="$HANDOFF/lint-$id"; rm -rf "$T"; mkdir -p "$T"
      maps=(--maps "$SDK/maps"); [ -z "$(ls "$A"/*.map.toml 2>/dev/null)" ] || maps+=(--maps "$A")
      python3 -I "$SDK_TOOLS/descrec.py" compile "$A/desc.toml" "$T/desc.bin" "${maps[@]}" --sizes "$A/sdk.toml" > /dev/null || bad "desc.toml"
      [ ! -s "$T/desc.bin" ] || python3 -I "$SDK_TOOLS/app_build.py" build --sdk "$SDK" --toml-b "$A/sdk.toml" --out "$T/app" --src "$A/lib" \
        --record "$T/desc.bin" --dry-run || bad "the TOML A and B against the SDK"
    else bad "no SDK (tools/sdk_pin.py --fetch)"; fi
    if [ -x "cores/$id/sim/l2/l2.sh" ]; then
      step "the layer2 bench of $id (cores/$id/sim/l2/l2.sh)"
      if command -v verilator > /dev/null; then "cores/$id/sim/l2/l2.sh" || bad "the layer2 bench of $id"
      else echo "(no verilator here: the layer2 bench of $id did not run)"; fi
    fi ;;
  *) echo "usage: ci/lint.sh tree | core:<id>"; exit 2 ;;
esac
[ "$red" = 0 ] || { echo "LINT RED: $group"; exit 1; }
echo "lint $group: green"
