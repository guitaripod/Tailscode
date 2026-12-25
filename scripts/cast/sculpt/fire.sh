#!/usr/bin/env bash
# Moulds, fires and lays out characters: fire.sh OUT SAMPLES name…  Four kilns at a time.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$1 samples=$2; shift 2
export PYTHONDONTWRITEBYTECODE=1
clay=(uv run -q --with skia-pathops --with numpy --with scipy --with pillow --with scikit-image --with OpenEXR python)
"${clay[@]}" "$here/mould.py" "$out" "$@" >"$out/mould.log" || { tail -20 "$out/mould.log"; exit 1; }
names=("$@"); [ ${#names[@]} -gt 0 ] || names=($(ls "$out" | while read -r n; do [ -f "$out/$n/scene.json" ] && echo "$n"; done))
kilns=${KILNS:-6}
for k in $(seq 0 $((kilns - 1))); do
  mine=(); for i in "${!names[@]}"; do [ $((i % kilns)) -eq "$k" ] && mine+=("${names[$i]}"); done
  [ ${#mine[@]} -gt 0 ] && blender -b --python-exit-code 1 -P "$here/kiln.py" -- "$out" "$samples" "${mine[@]}" >"$out/kiln$k.log" 2>&1 &
done
wait
grep -h "FIRED\|Error\|error:" "$out"/kiln*.log || true
