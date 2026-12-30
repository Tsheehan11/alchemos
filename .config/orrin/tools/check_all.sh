#!/usr/bin/env bash
# Every Orrin test suite + the alchemos-ipad and alchemos-sort suites + the router eval + the HUD skin check. Exits non-zero if anything is red, so nothing red gets
# committed: the dotfiles pre-commit hook (~/.config/alchemos-hooks/pre-commit, core.hooksPath) runs this whenever
# .config/orrin files are staged.
#   tools/check_all.sh            all suites, then the router eval (0 wrong actions at 0.70 required)
#   tools/check_all.sh -q         only the failures and the verdict
set -uo pipefail
cd "$(dirname "$0")/.."
PY=.venv/bin/python
QUIET=${1:-}
fail=()

# Each suite gets its own state dir and database, so a suite that forgets to isolate itself still
# can't write into the live trace.log, orrin.db or action history (the suites set their own as well).
iso=$(mktemp -d -t orrin-check-XXXXXX)
trap 'rm -rf "$iso"' EXIT

for t in tests/test_*.py; do
    d="$iso/$(basename "$t" .py)"; mkdir -p "$d/state"
    out=$(XDG_STATE_HOME="$d/state" ORRIN_DB="$d/orrin.db" ORRIN_HISTORY="$d/history.json" timeout 300 "$PY" "$t" 2>&1)
    rc=$?
    if [ $rc -ne 0 ]; then
        fail+=("$t")
        echo "FAIL $t (exit $rc)"
        echo "$out" | grep -E "^FAIL|Error|Traceback" | head -15 | sed 's/^/    /'
    elif [ "$QUIET" != "-q" ]; then
        echo "ok   $t"
    fi
done

ev=$(timeout 300 "$PY" -I tools/eval_router.py 2>&1)
rc=$?
wrong=$(echo "$ev" | grep -A1 "threshold 0.70, gap" | grep -oP "wrong actions \K[0-9]+" | head -1)
if [ $rc -ne 0 ] || [ -z "$wrong" ]; then
    fail+=("eval_router (exit $rc, no result)")
    echo "FAIL tools/eval_router.py: no result at 0.70"
elif [ "$wrong" -ne 0 ]; then
    fail+=("eval_router ($wrong wrong actions)")
    echo "FAIL tools/eval_router.py: $wrong wrong actions at 0.70"
elif [ "$QUIET" != "-q" ]; then
    echo "ok   router eval: 0 wrong actions at 0.70"
fi

# The iPad screen's backend (alchemos-ipad): plain python3, stdlib only; it fakes Hyprland, NetworkManager
# and the root helper and keeps its state in a temp dir.
ipad=$HOME/.config/alchemos-ipad/tests/test_alchemos_ipad.py
if [ -f "$ipad" ]; then
    out=$(timeout 120 python3 -I "$ipad" 2>&1); rc=$?
    if [ $rc -ne 0 ]; then
        fail+=("$ipad"); echo "FAIL alchemos-ipad tests (exit $rc)"
        echo "$out" | grep -E "^FAIL|^ERROR|Error|Traceback" | head -15 | sed 's/^/    /'
    elif [ "$QUIET" != "-q" ]; then
        echo "ok   alchemos-ipad/tests/test_alchemos_ipad.py"
    fi
fi

# The Downloads sorter (alchemos-sort): plain python3, stdlib only; temp folders under ~/.cache, fake pacman /
# qs / notify-send, so it never touches the real Downloads, the HUD or the package database.
sorter=$HOME/.config/alchemos-sort/tests/test_alchemos_sort.py
if [ -f "$sorter" ]; then
    out=$(timeout 180 python3 -I "$sorter" 2>&1); rc=$?
    if [ $rc -ne 0 ]; then
        fail+=("$sorter"); echo "FAIL alchemos-sort tests (exit $rc)"
        echo "$out" | grep -E "^FAIL|Error|Traceback" | head -15 | sed 's/^/    /'
    elif [ "$QUIET" != "-q" ]; then
        echo "ok   alchemos-sort/tests/test_alchemos_sort.py"
    fi
fi

# Photos (alchemos-sd): generated pictures in temp folders under ~/.cache; every outside command is faked, so no
# card, network or phone is touched.
photos=$HOME/.config/alchemos-sd/tests/test_alchemos_sd.py
if [ -f "$photos" ]; then
    out=$(timeout 180 python3 -I "$photos" 2>&1); rc=$?
    if [ $rc -ne 0 ]; then
        fail+=("$photos"); echo "FAIL alchemos-sd tests (exit $rc)"
        echo "$out" | grep -E "^FAIL|^ERROR|Error|Traceback" | head -15 | sed 's/^/    /'
    elif [ "$QUIET" != "-q" ]; then
        echo "ok   alchemos-sd/tests/test_alchemos_sd.py"
    fi
fi

# HUD skins: every installed skin's components and the shared primitives render offscreen without a QML
# error, and a skin with a baseline (the legacy one) still matches it pixel for pixel. Needs Wayland.
skins=$HOME/.config/quickshell/tools/skincheck/check_skins.sh
if [ -x "$skins" ] && [ -n "${WAYLAND_DISPLAY:-}" ]; then
    out=$("$skins" -q 2>&1); rc=$?
    if [ $rc -ne 0 ]; then
        fail+=("skins"); echo "FAIL skins"; echo "$out" | grep -v '^skins ok' | head -15 | sed 's/^/    /'
    elif [ "$QUIET" != "-q" ]; then
        echo "ok   skins (every installed skin renders; baselines match)"
    fi
elif [ -x "$skins" ]; then
    echo "skip skins: no Wayland session to render in"
fi

if [ ${#fail[@]} -ne 0 ]; then
    echo "RED: ${#fail[@]} failing: ${fail[*]}"
    exit 1
fi
echo "GREEN: all suites (Orrin + alchemos-ipad + alchemos-sort + alchemos-sd), the router eval and the skin check pass"
