#!/usr/bin/env bash
# How the tiger's films and the steppe of docs/hunt.md were made, in order. Run it in an empty folder that holds the painted
# poses in pics/, BiRefNet in biref/ and Metric3D v2 in metric3d/ and weights/, with ComfyUI running and COMFY_OUT set to the
# folder it writes to. Every step says what it writes at its head.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
export PYTHONPATH="$here:$PWD"
run() { python "$here/$1.py" "${@:2}"; }
run stand
run shoot guard:1 walk:1 gallop:1 leap:1 swat:1 hurt:1 roar:1 turn:1 down:1 doze:1 wake:1
run stride 1
run refilm 0.909:1:0.8
run rewalk
run rewalk .909 1 .7
run evenwalk rewalk_1 36 .909 5 .7
films=(ready stalk gallop leap swat hurt roar turn down doze wake)
run bake "${films[@]}"
run pack "${films[@]}"
run lower
run moon pics/wide.png pics/tall.png pics/wide_moon.png
run fine pics/wide_moon.png pics/wide_fine.png 2976 2016
run fine pics/tall.png pics/tall_fine.png 2016 2976
run sink pics/wide_fine.png pics/wide_low.png 1561 830 255 118 1.35 1205
run sink pics/tall_fine.png pics/tall_low.png 1008 626 277 330 1.3 1300
echo "Copy reels/*.reel to TailscodeCore/Sources/CCastArt/tiger, the two paintings as JPEG to steppe, and run scripts/hunt/trim.py, scripts/hunt/shrink.py and scripts/embed-art.py, in that order."
