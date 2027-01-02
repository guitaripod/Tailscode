#!/bin/bash
# Put the painter's pack on a device that has a development build of the app, which Apple hosts nothing
# for. Set Up in the Studio then takes it from there as it would a download (DeviceSetupRehearsal).
#
#   scripts/device-image/push.sh <device> [chip] [bundle id]
#
# The chip is read from the device's model where it is one of ours (iPad mini h19p, iPhone Air h18p).
# Needs 4.2 GB free there.
set -euo pipefail
home="${DEVICE_IMAGE_HOME:-$HOME/Dev/DeviceImage/klein}/pack/klein-4b"
[ $# -gt 0 ] || { sed -n '2,8p' "$0"; exit 64; }
[ -d "$home" ] || { echo "no pack: run scripts/device-image/pack.sh first" >&2; exit 66; }
device="$1"
chip="${2:-}"
app="${3:-com.guitaripod.tailscode}"
if [ -z "$chip" ]; then
  case "$(xcrun devicectl list devices 2>/dev/null | grep -F "$device")" in
    *iPad19,*) chip=h19p ;;
    *iPhone18,*) chip=h18p ;;
    *) echo "say which chip: $(ls "$home/chips" | xargs)" >&2; exit 64 ;;
  esac
fi
[ -d "$home/chips/$chip" ] || { echo "the pack has nothing for $chip" >&2; exit 65; }
for part in words.bin "chips/$chip" weights/Decoder.bin weights/Eye.bin weights/Encoder1.bin weights/Encoder2.bin weights/Painter.bin; do
  began=$SECONDS
  xcrun devicectl device copy to --device "$device" --domain-type appDataContainer \
    --domain-identifier "$app" --source "$home/$part" \
    --destination "Library/Application Support/DeviceImage/pack/klein-4b/$part" > /dev/null
  echo "$part in $((SECONDS - began)) s"
done
