#!/usr/bin/env bash
# Snowball logic, offscreen: rolling, stacking into a snowman, knocking its head off, limits, clear (and its
# collapse), melting (balls, snowman stages, saved progress, UNTIL CLEARED), smashing with a fast sweep and the
# restore after a restart. Runs tools/seasons/snowballs_test.qml in a temp copy of the HUD with the skin
# check's mocks (WINTER forced on, persistence in memory). Needs a Wayland session. Part of check_skins.sh.
set -uo pipefail
hud=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/sbtest.XXXXXX")
trap 'rm -rf "$work"' EXIT
rsync -a --exclude '.git' --exclude 'baseline' --exclude 'tools' "$hud/" "$work/hud/"
cp "$hud"/tools/skincheck/mocks/*.qml "$hud/tools/skincheck/WinStub.qml" "$work/hud/"
python3 -I "$hud/tools/skincheck/pin.py" "$work"/hud/*.qml
cd "$work/hud" || exit 1
sed -i 's/property bool forced: false/property bool forced: true/' Season.qml
sed -i 's/function persisted(k) { return undefined; } function persist(k, v) {} function forgetAll() {}/property var mem: ({}); function persisted(k) { return mem[k]; } function persist(k, v) { mem[k] = v; } function forgetAll() { mem = ({}); }/' Season.qml
sed -i 's|    readonly property string saveKey: scr ? "balls:" + Roles.keyOf(scr) : ""|    readonly property string saveKey: "balls:TEST"|' seasons/winter/Snowballs.qml
grep -q 'property var mem' Season.qml && grep -q 'balls:TEST' seasons/winter/Snowballs.qml || { echo "FAIL snowballs: test setup no longer matches the mocks"; exit 1; }
cp "$hud/tools/seasons/snowballs_test.qml" shell.qml
out=$(timeout 60 qs -p "$work/hud" --no-duplicate 2>&1)
echo "$out" | grep -E 'PASS|FAIL' | sed 's/.*qml.\[0m: //' | grep -v '^SBTEST' | { [[ ${1:-} == -q ]] && grep FAIL || cat; }
errs=$(echo "$out" | grep -E 'ERROR|TypeError|ReferenceError|is not a type' | head -5)
if [[ -n $errs ]] || ! echo "$out" | grep -q 'SBTEST ALL PASS'; then
    echo "FAIL snowballs"; [[ -n $errs ]] && echo "$errs" | sed 's/^/    /'; exit 1
fi
[[ ${1:-} == -q ]] || echo "ok   snowballs"
exit 0
