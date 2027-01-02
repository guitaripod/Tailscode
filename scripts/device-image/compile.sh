#!/bin/bash
# Compile the exported parts ahead of time for the GPU of each chip, which spares a phone minutes of
# work and a second copy of every weight.
#
#   scripts/device-image/compile.sh <chip…>
#
# h13g M1, h18p A19 Pro, h19p A20 Pro, and h17s for an M5 Pro Mac. The name a device goes by is
# AIModel.deviceArchitectureName. Each chip gets a folder of its own beside the exported parts.
set -euo pipefail
home="${DEVICE_IMAGE_HOME:-$HOME/Dev/DeviceImage/klein}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-27.2.0.app/Contents/Developer}"
[ $# -gt 0 ] || { sed -n '2,9p' "$0"; exit 64; }
cd "$home"
mkdir -p logs

one() {
  local part="$1" chip="$2" system=iOS
  case "$chip" in *s | *c | *d) system=macOS ;; esac
  rm -rf "$chip/$part.$chip.aimodelc"
  xcrun coreai-build compile "$part.aimodel" --platform "$system" --architecture "$chip" \
    --preferred-compute gpu --output "$chip" > "logs/compile-$part-$chip.log" 2>&1 \
    || { echo "$part $chip failed: $home/logs/compile-$part-$chip.log" >&2; return 1; }
  rm -rf "$chip/$part.aimodelc"
  mv "$chip/$part.$chip.aimodelc" "$chip/$part.aimodelc"
}

for chip in "$@"; do
  mkdir -p "$chip"
  running=""
  for part in Painter Encoder1 Encoder2 Decoder Eye; do
    one "$part" "$chip" &
    running="$running $!"
  done
  for id in $running; do wait "$id"; done
  cp -c words.bin "$chip/words.bin"
  echo "$chip $(du -sh "$chip" | cut -f1)"
done
