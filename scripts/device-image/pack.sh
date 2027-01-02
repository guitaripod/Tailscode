#!/bin/bash
# Put the painter's parts together as they travel to a device: the weights once, and for each chip the
# little that is its own. Apple hosts the archive and the app unpacks it (DeviceModelPack in Core).
#
#   scripts/device-image/pack.sh            klein/pack from every chip that was compiled
#   scripts/device-image/pack.sh --archive  and klein/klein-4b.aar, for App Store Connect
#
# The chips are those of DeviceImageGen.chips, which share one set of weights: a chip whose weights
# differ is refused. Nothing is copied that the disk can share.
set -euo pipefail
home="${DEVICE_IMAGE_HOME:-$HOME/Dev/DeviceImage/klein}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-27.2.0.app/Contents/Developer}"
chips="h17g h18p h19p"
parts="Encoder1 Encoder2 Painter Decoder Eye"
cd "$home"
rm -rf "$home/pack"
mkdir -p pack/klein-4b/weights pack/klein-4b/chips

weights() { find "$1" -name resources.bin; }

first="${chips%% *}"
for part in $parts; do
  cp -c "$(weights "$first/$part.aimodelc")" "pack/klein-4b/weights/$part.bin"
done
cp -c words.bin pack/klein-4b/words.bin
for chip in $chips; do
  for part in $parts; do
    own="$(weights "$chip/$part.aimodelc")"
    cmp -s "$own" "pack/klein-4b/weights/$part.bin" || { echo "$chip has weights of its own in $part" >&2; exit 1; }
    place="pack/klein-4b/chips/$chip/$part.aimodelc"
    mkdir -p "$(dirname "$place")"
    rsync -a --exclude resources.bin "$chip/$part.aimodelc/" "$place/"
    : > "$place/${own#"$chip/$part.aimodelc/"}"
  done
done
du -sh pack/klein-4b pack/klein-4b/chips/*

[ "${1:-}" = "--archive" ] || exit 0
cat > pack/manifest.json <<'JSON'
{
  "assetPackID": "klein-4b",
  "downloadPolicy": { "onDemand": {} },
  "fileSelectors": [{ "directory": "klein-4b" }],
  "platforms": ["iOS"]
}
JSON
rm -f klein-4b.aar
(cd pack && xcrun ba-package manifest.json -o ../klein-4b.aar)
stat -f "%z bytes in %N" klein-4b.aar
