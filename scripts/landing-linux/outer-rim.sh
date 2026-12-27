#!/bin/bash
# The Linux figures of midgarcorp.cc/tailscode: the window in Far Reach, by night and by day.
#
#   scripts/landing-linux/outer-rim.sh <output folder> [split] [terminal] [models] [studio] [columns] [grid]
#                                      [colosseum] [cast] [pack] [avatar] [worn]
#
# TAILSCODE_LANDING_THEME=<theme id> shoots the same scenes in another place, Cloud Nine's
# (cloudnine) for its section of the page. TAILSCODE_LANDING_FACES=dark or light shoots one face alone.
#
# Writes linux-split.png, linux-terminal.png and linux-models.png, each with its -day twin, at
# 3840x2160, the names scripts/landing-figures.py reads from <shots>/linux. Naming scenes shoots
# only those; none shoots all three.
#
# columns, grid, colosseum and cast are the pictures the Linux software shops show (marketing/desktop,
# scripts/gen-metainfo.py). pack, avatar and worn show a pack of avatars (TAILSCODE_LANDING_PACK, chess unless
# it says otherwise): its page, the page of TAILSCODE_LANDING_AVATAR burning, and a chat with every model
# wearing it. The desktop's are taken in TAILSCODE_LANDING_THEME=system: three chats side by side, four panes with
# an approval waiting in one, the Colosseum over the window, and the avatars a person
# gave their models. In marketing/desktop the last two are linux-arena and linux-avatars; linux-colosseum and
# linux-cast beside them are what the software shops show of 2.3.
#
# linux-studio.png is the image Studio with a finished picture on the stage, the next one painting and
# one more behind it. It needs a stand-in render machine that holds its second job, and is left out
# unless it is named. The first picture has to be done after the second is asked for (nine seconds), or the
# stage follows the sketch; a finished one is written to the shelf, so clear it between faces:
#   MOCK_OUTPUT=<shelf without the two below> MOCK_RESULTS_FROM=<their folder> \
#   MOCK_RESULTS=02-aurora-cabin.png,01-lighthouse.png MOCK_PAUSE_AT_STEP=15 MOCK_PAUSE_FROM_JOB=2 \
#   MOCK_RENDER_SECONDS=9 MOCK_PORT=8222 scripts/mock-comfyui.py
#   TAILSCODE_STUDIO_MACHINE=http://arch:8222 scripts/landing-linux/outer-rim.sh <out> studio
#
# Every scene is one launch of the headless harness (scripts/dev-linuxapp.sh, display
# ${TAILSCODE_DEV_DISPLAY_NUM:-84}, a 3840x2300 screen at GDK_SCALE=2) on a home this script writes
# itself and starts with --clean: the harness otherwise seeds a new home from the real settings, and a
# scripted key press then lands in a real chat. A home that holds more than its own ui.json after the
# launch stops the run before anything is typed. The clocks in the window stand between nine and ten in the
# morning whenever this runs, and at night over the Colosseum. Build first: scripts/dev-linuxapp.sh build debug,
# or release with TAILSCODE_LANDING_BUILD=release.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${1:?output folder}
shift
SCENES=" ${*:-split terminal models} "
PYX=$HOME/.cache/tailscode-dev/xvenv/bin/python
THEME=${TAILSCODE_LANDING_THEME:-outerrim}
export TAILSCODE_DEV_DISPLAY_NUM=${TAILSCODE_DEV_DISPLAY_NUM:-84} TAILSCODE_DEV_GEOM=3840x2300x24 GDK_SCALE=2
unset TAILSCODE_HOST TAILSCODE_PASSWORD
BUILD=$([ "${TAILSCODE_LANDING_BUILD:-debug}" = debug ] || echo --release)
HOME_DIR=${XDG_RUNTIME_DIR:?}/tailscode-dev/$TAILSCODE_DEV_DISPLAY_NUM/home
SPLIT="6100:mark=0;6200:mark=2;6300:mark=10;8000:marksplit=mainStack;11000:shed=0;11100:keeplive=on"
STUDIO="3000:image;4200:imageaspect=landscape;4600:imagetype=northern lights over a small log cabin beside a frozen lake, snow, stars, long exposure;5000:imagego;15000:imagetype=a lighthouse on a cliff at dusk, waves breaking below, last light on the lamp room;15400:imagego;16400:imagetype=the same lighthouse in a snowstorm, lamp lit;16800:imagego"
COLUMNS_PLAN="800:shed=0;3000:keeplive=on;3100:mark=0;3200:mark=2;3300:mark=10;4500:marksplit=sideBySide"
GRID_PLAN="800:shed=0;3000:keeplive=on;3100:mark=0;3200:mark=1;3300:mark=2;3400:mark=10;4500:marksplit=grid"
CAST="2000:icon=staged:local;3000:settings=icons"
PACK=${TAILSCODE_LANDING_PACK:-chess}
AVATAR=${TAILSCODE_LANDING_AVATAR:-ivoryQueen}
PACK_PLAN="3000:settings=icons;5000:icon=pack:$PACK;6500:icon=wear"
AVATAR_PLAN="$PACK_PLAN;7500:icon=avatar:$AVATAR"
WORN_PLAN="700:icon=staged:$PACK;$SPLIT"
mkdir -p "$OUT"

# The time zone in which it is that hour now, for the clocks in the window and the Colosseum's sky.
zone_at() {
    python3 -c 'import datetime as d, sys
east = (int(sys.argv[1]) - d.datetime.now(d.timezone.utc).hour + 11) % 24 - 11
print("Etc/GMT%+d" % -east if east else "Etc/GMT")' "$1"
}
export TZ=$(zone_at "${TAILSCODE_LANDING_HOUR:-9}")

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
    h start $BUILD --fresh --clean --no-build --drive "$drive" -- --demo | tail -1
    h click 3830 2290 >/dev/null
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

# The app's windows as a desktop stacks them: the harness's display has no window manager, so every window
# stands in its corner and each is laid over the main one here, in the middle, with a shadow.
capture_stack() {
    local out=$1 layer title
    shift
    capture "$out"
    for title in "$@"; do
        layer=$OUT/$out.layer
        h run sh -c "xwd -id \$(DISP=$TAILSCODE_DEV_DISPLAY_NUM $PYX $ROOT/scripts/landing-linux/winid.py '$title') -silent" >"$layer.xwd"
        magick "xwd:$layer.xwd" \( +clone -background black -shadow 70x46+0+34 \) +swap -background none -layers merge +repage "$layer.png"
        magick "$OUT/$out.png" "$layer.png" -gravity center -composite "$OUT/$out.png"
        rm -f "$layer.xwd" "$layer.png"
    done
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
        launch "$SPLIT" 50 "tailscode.appearance=\"$face\""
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
    if [[ $SCENES == *" columns "* ]]; then
        launch "$COLUMNS_PLAN" 40 "tailscode.appearance=\"$face\""
        capture "linux-columns$suffix"
    fi
    if [[ $SCENES == *" grid "* ]]; then
        launch "$GRID_PLAN" 40 "tailscode.appearance=\"$face\""
        capture "linux-grid$suffix"
    fi
    if [[ $SCENES == *" colosseum "* ]]; then
        TZ=$(zone_at 21) launch "3000:colosseum" ${TAILSCODE_LANDING_COLOSSEUM_WAIT:-20} "tailscode.appearance=\"$face\""
        capture "linux-colosseum$suffix"
    fi
    if [[ $SCENES == *" cast "* ]]; then
        launch "$CAST" 14 "tailscode.appearance=\"$face\""
        capture_stack "linux-cast$suffix" Settings
    fi
    if [[ $SCENES == *" pack "* ]]; then
        launch "$PACK_PLAN" 12 "tailscode.appearance=\"$face\""
        capture_stack "linux-pack$suffix" Settings "${TAILSCODE_LANDING_PACK_TITLE:-Chess Masters}"
    fi
    if [[ $SCENES == *" avatar "* ]]; then
        launch "$AVATAR_PLAN" 14 "tailscode.appearance=\"$face\""
        capture_stack "linux-avatar$suffix" Settings "${TAILSCODE_LANDING_PACK_TITLE:-Chess Masters}"
    fi
    if [[ $SCENES == *" worn "* ]]; then
        launch "$WORN_PLAN" 16 "tailscode.appearance=\"$face\""
        capture "linux-worn$suffix"
    fi
    if [[ $SCENES == *" studio "* ]]; then
        curl -sf -X POST "${TAILSCODE_STUDIO_MACHINE:?a stand-in render machine}/mock/forget" >/dev/null
        launch "$STUDIO" 26 "tailscode.appearance=\"$face\"" "tailscode.image.endpoint=$(machine_setting)"
        capture "linux-studio$suffix"
    fi
done
h stop >/dev/null 2>&1 || true
echo "-> $OUT"
