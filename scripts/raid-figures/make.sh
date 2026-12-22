#!/usr/bin/env bash
# Takes sculpted figures to baked and painted ones: make.sh <name…>, beside a mesh2/ that sculpt runs filled.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p bake looks
for name in "$@"; do
  [ -f "bake/${name}_skin.npz" ] || SOLID_N=${SOLID_N:-352} python3 solid.py mesh2 "$name"
  [ -f "bake/$name.npz" ] || blender -b --factory-startup -P bake.py -- "$name" mesh2 "bake/$name.npz"
  python3 project.py mesh2 "$name"
done
