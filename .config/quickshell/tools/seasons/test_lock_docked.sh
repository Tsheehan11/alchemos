#!/usr/bin/env bash
# Lock-screen snow is docked-only (docs/SEASONS.md), offscreen: in laptop mode the doors have no season touch
# and hyprlock gets the plain picture; docked it gets the season's once drawn (the plain one until then);
# a dock change swaps them without a render; Super+L undocked captures only the plain one; and the undocked
# doors are pixel-identical to the season-off doors. Runs tools/seasons/lock_docked_test.qml in a temp copy
# of the HUD with the skin check's mocks and HOME in the temp dir (the pictures land there). Needs a Wayland
# session. Part of check_skins.sh.
set -uo pipefail
hud=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/locktest.XXXXXX")
trap 'rm -rf "$work"' EXIT
rsync -a --exclude '.git' --exclude 'baseline' --exclude 'tools' "$hud/" "$work/hud/"
cp "$hud"/tools/skincheck/mocks/*.qml "$hud/tools/skincheck/WinStub.qml" "$work/hud/"
python3 -I "$hud/tools/skincheck/pin.py" "$work"/hud/*.qml
cd "$work/hud" || exit 1
grep -q 'property bool docked: true' Roles.qml && grep -q 'property bool forced: false' Season.qml \
    || { echo "FAIL lock-docked: test setup no longer matches the mocks"; exit 1; }
cp "$hud/tools/seasons/lock_docked_test.qml" shell.qml
mkdir -p "$work/home/.config/hypr" "$work/out"
out=$(HOME=$work/home LOCKTEST_OUT=$work/out timeout 60 qs -p "$work/hud" --no-duplicate 2>&1)
echo "$out" | grep -E 'PASS|FAIL' | sed 's/.*qml.\[0m: //' | grep -v '^LOCKTEST' | { [[ ${1:-} == -q ]] && grep FAIL || cat; }
errs=$(echo "$out" | grep -E 'ERROR|TypeError|ReferenceError|is not a type|could not save' | head -5)
# the pixels: undocked doors = season-off doors; docked ones differ (the snow); the season picture differs from the plain one
px=$(python3 -I - "$work" <<'PY'
import sys
from pathlib import Path
from PIL import Image, ImageChops
w = Path(sys.argv[1]); o = w / "out"
def bad(a, b):
    x, y = Image.open(a).convert("RGBA"), Image.open(b).convert("RGBA")
    if x.size != y.size: return 10 ** 9
    d = ImageChops.difference(x, y)
    data = d.get_flattened_data() if hasattr(d, "get_flattened_data") else d.getdata()
    return sum(1 for p in data if max(p) > 2)
try:
    plain, season = o / "pic-plain.png", o / "pic-season.png"
    n = bad(o / "undocked.png", o / "off.png"); print(("PASS" if n == 0 else "FAIL") + f" undocked doors = season-off doors, pixel for pixel  ({n} px differ)")
    n = bad(o / "docked.png", o / "off.png"); print(("PASS" if n > 1000 else "FAIL") + f" docked doors show the snow  ({n} px differ from season off)")
    n = bad(plain, season); print(("PASS" if n > 1000 else "FAIL") + f" the season picture differs from the plain one  ({n} px)")
except Exception as e:
    print(f"FAIL pixels: {e}")
PY
)
echo "$px" | { [[ ${1:-} == -q ]] && grep FAIL || cat; }
if [[ -n $errs ]] || ! echo "$out" | grep -q 'LOCKTEST ALL PASS' || echo "$px" | grep -q FAIL; then
    echo "FAIL lock-docked"; [[ -n $errs ]] && echo "$errs" | sed 's/^/    /'; exit 1
fi
[[ ${1:-} == -q ]] || echo "ok   lock-docked"
exit 0
