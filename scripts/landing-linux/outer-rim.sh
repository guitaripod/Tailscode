#!/bin/bash
# The Linux figures of midgarcorp.cc/tailscode: the window in Outer Rim, by night and by day.
#
#   scripts/landing-linux/outer-rim.sh <output folder> [split] [terminal] [models] [studio]
#
# TAILSCODE_LANDING_THEME=<theme id> shoots the same scenes in another place, Cloud Nine's
# (cloudnine) for its section of the page. TAILSCODE_LANDING_FACES=dark or light shoots one face alone.
#
# Writes linux-split.png, linux-terminal.png and linux-models.png, each with its -day twin, at
# 3840x2160, the names scripts/landing-figures.py reads from <shots>/linux. Naming scenes shoots
# only those; none shoots all three.
#
# linux-studio.png is the image Studio with a finished picture on the stage, the next one painting and
# one more behind it. It needs a stand-in render machine that holds its second job, and is left out
# unless it is named:
#   MOCK_PAUSE_AT_STEP=15 MOCK_PAUSE_FROM_JOB=2 MOCK_RENDER_SECONDS=4 MOCK_PORT=8222 scripts/mock-comfyui.py
#   TAILSCODE_STUDIO_MACHINE=http://arch:8222 scripts/landing-linux/outer-rim.sh <out> studio
#
# Every scene is one launch of the headless harness (scripts/dev-linuxapp.sh, display
# ${TAILSCODE_DEV_DISPLAY_NUM:-84}, a 3840x2300 screen at GDK_SCALE=2) on a home this script writes
# itself and starts with --clean: the harness otherwise seeds a new home from the real settings, and a
# scripted key press then lands in a real chat. A home that holds more than its own ui.json after the
# launch stops the run before anything is typed. Build first: scripts/dev-linuxapp.sh build debug.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${1:?output folder}
shift
SCENES=" ${*:-split terminal models} "
THEME=${TAILSCODE_LANDING_THEME:-outerrim}
export TAILSCODE_DEV_DISPLAY_NUM=${TAILSCODE_DEV_DISPLAY_NUM:-84} TAILSCODE_DEV_GEOM=3840x2300x24 GDK_SCALE=2
unset TAILSCODE_HOST TAILSCODE_PASSWORD
HOME_DIR=${XDG_RUNTIME_DIR:?}/tailscode-dev/$TAILSCODE_DEV_DISPLAY_NUM/home
SPLIT="3000:mark=0;3100:mark=4;3200:mark=7;3300:mark=2;4500:marksplit=sideBySide;8000:chord=ctrl+w a;8600:chord=ctrl+w a;9200:chord=ctrl+w a"
STUDIO="3000:image;4200:imageaspect=landscape;4600:imagetype=northern lights over a small log cabin beside a frozen lake, snow, stars, long exposure;5000:imagego;15000:imagetype=a lighthouse on a cliff at dusk, waves breaking below, last light on the lamp room;15400:imagego;16400:imagetype=the same lighthouse in a snowstorm, lamp lit;16800:imagego;21000:imageact=next"
mkdir -p "$OUT"

h() { "$ROOT/scripts/dev-linuxapp.sh" "$@"; }

settings() {
    python3 - "$HOME_DIR/config/tailscode/ui.json" "tailscode.theme=\"$THEME\"" "$@" <<'PY'
import json
import sys

values = {
    "tailscode.theme": "outerrim", "tailscode.theme.welcomed": True, "tailscode.appearance": "dark",
    "tailscode.window.width": 1920, "tailscode.window.height": 1080, "tailscode.window.maximized": False,
    "tailscode.divider.sidebar": 305, "tailscode.divider.terminal": 640, "tailscode.divider.project": 1105,
    "tailscode.pane.terminal": False, "tailscode.compactTools": True,
    "tailscode.agentNews.seen": ["demo-claude·goose"], "tailscode.agents.entryShimmered": True,
}
for pair in sys.argv[2:]:
    key, value = pair.split("=", 1)
    values[key] = json.loads(value)
json.dump(values, open(sys.argv[1], "w"))
PY
}

machine_setting() {
    python3 -c 'import base64, json, sys
print(json.dumps({"__data": base64.b64encode(json.dumps({"address": sys.argv[1]}).encode()).decode()}))' \
        "$TAILSCODE_STUDIO_MACHINE"
}

launch() {
    local drive=$1 wait=$2
    shift 2
    h stop >/dev/null 2>&1 || true
    rm -rf "$HOME_DIR"
    mkdir -p "$HOME_DIR/config/tailscode"
    settings "$@"
    h start --fresh --clean --no-build --drive "$drive" -- --demo | tail -1
    sleep "$wait"
    local strangers
    strangers=$(find "$HOME_DIR/config/tailscode" -mindepth 1 ! -name ui.json | head -1)
    [ -z "$strangers" ] || { h stop; echo "the harness home holds more than the demo: $strangers" >&2; exit 1; }
}

capture() {
    h shot "$OUT/$1.raw.png" >/dev/null 2>&1
    magick "$OUT/$1.raw.png" -crop 3840x2160+0+0 +repage "$OUT/$1.png"
    rm -f "$OUT/$1.raw.png"
    echo "  $1.png"
}

run_commands() {
    h click 1400 1800 >/dev/null
    sleep 0.6
    local line
    for line in "git status" "swift test" "git log --oneline -3"; do
        h type "$line" >/dev/null
        h key Return >/dev/null
        sleep 0.5
    done
    sleep 1.5
}

for face in ${TAILSCODE_LANDING_FACES:-dark light}; do
    suffix=$([ "$face" = light ] && echo -day || true)
    if [[ $SCENES == *" split "* ]]; then
        launch "$SPLIT" 18 "tailscode.appearance=\"$face\""
        capture "linux-split$suffix"
    fi
    if [[ $SCENES == *" terminal "* ]]; then
        launch "3500:openid=demo-c3" 10 "tailscode.appearance=\"$face\"" "tailscode.pane.terminal=true"
        run_commands
        capture "linux-terminal$suffix"
    fi
    if [[ $SCENES == *" models "* ]]; then
        launch "3000:modelsintel" 12 "tailscode.appearance=\"$face\""
        capture "linux-models$suffix"
    fi
    if [[ $SCENES == *" studio "* ]]; then
        curl -sf -X POST "${TAILSCODE_STUDIO_MACHINE:?a stand-in render machine}/mock/forget" >/dev/null
        launch "$STUDIO" 26 "tailscode.appearance=\"$face\"" "tailscode.image.endpoint=$(machine_setting)"
        capture "linux-studio$suffix"
    fi
done
h stop >/dev/null 2>&1 || true
echo "-> $OUT"
