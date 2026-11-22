#!/usr/bin/env bash
# Rebuild every season pack's shaders (seasons/*/shaders/*.frag → .frag.qsb) with qsb from
# qt6-shadertools. The .qsb files are committed, so nothing is needed at run time.
set -euo pipefail
qsb=$(command -v qsb || echo /usr/lib/qt6/bin/qsb)
[[ -x $qsb ]] || { echo "qsb not found (qt6-shadertools)"; exit 1; }
hud=$(cd "$(dirname "$0")/../.." && pwd)
for f in "$hud"/seasons/*/shaders/*.frag; do
    [[ -e $f ]] || continue
    "$qsb" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "$f.qsb" "$f" && echo "built ${f#$hud/}.qsb"
done
