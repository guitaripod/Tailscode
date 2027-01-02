#!/bin/bash
# Export the parts of the painter inside the device from the model its makers published.
#
#   scripts/device-image/export.sh [part…]     painter encoder1 encoder2 decoder eye, or all of them
#
# Needs a checkout of github.com/apple/coreai-models (COREAI_MODELS, default ~/Dev/coreai-models) and
# uv. The parts land in DEVICE_IMAGE_HOME (default ~/Dev/DeviceImage/klein) for compile.sh.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="${DEVICE_IMAGE_HOME:-$HOME/Dev/DeviceImage/klein}"
mkdir -p "$out/logs"
cd "${COREAI_MODELS:-$HOME/Dev/coreai-models}"

one() {
  local part="$1" began=$SECONDS
  if uv run python "$here/klein.py" "$out" "$part" > "$out/logs/export-$part.log" 2>&1; then
    echo "$part exported in $((SECONDS - began)) s"
  else
    echo "$part failed: $out/logs/export-$part.log" >&2
    return 1
  fi
}

[ $# -gt 0 ] || set -- painter encoder1 encoder2 decoder eye
running=""
for part in "$@"; do
  one "$part" &
  running="$running $!"
done
failed=0
for id in $running; do wait "$id" || failed=1; done
if [ ! -f "$out/words.bin" ]; then
  tokenizer="$(uv run python -c "from huggingface_hub import hf_hub_download as get; print(get('black-forest-labs/FLUX.2-klein-4B', 'tokenizer/tokenizer.json'))")"
  python3 "$here/words.py" "$tokenizer" "$out/words.bin"
fi
exit $failed
