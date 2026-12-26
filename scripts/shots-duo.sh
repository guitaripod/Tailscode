#!/usr/bin/env bash
# Photograph the iPhone Duo masters: ten captures per locale on a dedicated iPhone Duo simulator,
# each in the pose its caption is best told in, written where scripts/market-compose-duo.py reads them.
#
# Which screen, in which pose, for which slug is the Duo table of marketing/captions/layout.json; what
# launches each screen (the app's DEBUG hooks, the same ones scripts/shots.sh uses) is below. Run it on
# the Mac that holds the simulator, from a tree of its own:
#
#   TAILSCODE_DUO_UDID=<iPhone Duo simulator on the iOS 27.1 runtime> \
#   TAILSCODE_DUO_APP=<Tailscode.app, Debug, built with Xcode 27.1 or later for that simulator> \
#   scripts/shots-duo.sh                       # en-US
#   scripts/shots-duo.sh de-DE ja              # these locales
#   scripts/shots-duo.sh --all                 # every caption locale
#   TAILSCODE_DUO_SLUGS="02-the-wall" scripts/shots-duo.sh --all   # retake only these slugs
#   TAILSCODE_SHOT_NEWCOMER=1 scripts/shots-duo.sh   # the first-launch screens in what a newcomer wears
#
# The app must be linked against the iOS 27.1 SDK or later or the Duo never adapts (a black rail); the
# script refuses a binary that vtool stamps below 27.1. TAILSCODE_DUO_CAPTURE is the iphone-duo skill's
# capture.py, TAILSCODE_DUO_PYTHON a Python with Pillow, and `duoctl` and `frames` must be on PATH.
# Four screens need a fresh install, because the demo world, a queued message and the room the Colosseum was
# left in all outlive a launch: the welcome and the setup guide (they are what a first launch shows), the
# steer (one queued message, not one per pose) and the raid (the board after it must not open in its room).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE=com.guitaripod.tailscode
UDID="${TAILSCODE_DUO_UDID:?set TAILSCODE_DUO_UDID to the iPhone Duo simulator}"
APP="${TAILSCODE_DUO_APP:?set TAILSCODE_DUO_APP to the Debug Tailscode.app}"
CAPTURE="${TAILSCODE_DUO_CAPTURE:-$HOME/.claude/skills/iphone-duo/scripts/capture.py}"
PYTHON="${TAILSCODE_DUO_PYTHON:-python3}"
RUNS="${TAILSCODE_DUO_RUNS:-${TMPDIR:-/tmp}/tailscode-duo-runs}"
SETTLE="${TAILSCODE_DUO_SETTLE:-14}"
TABLE="$ROOT/marketing/captions/layout.json"
CAPTIONS="$ROOT/marketing/captions"

language_args() {
  case "$1" in
    en-US) echo "" ;;
    de-DE) echo "-AppleLanguages (de) -AppleLocale de_DE" ;;
    es-ES) echo "-AppleLanguages (es) -AppleLocale es_ES" ;;
    fr-FR) echo "-AppleLanguages (fr) -AppleLocale fr_FR" ;;
    it) echo "-AppleLanguages (it) -AppleLocale it_IT" ;;
    pt-BR) echo "-AppleLanguages (pt-BR) -AppleLocale pt_BR" ;;
    ja) echo "-AppleLanguages (ja) -AppleLocale ja_JP" ;;
    pl) echo "-AppleLanguages (pl) -AppleLocale pl_PL" ;;
    ko) echo "-AppleLanguages (ko) -AppleLocale ko_KR" ;;
    zh-Hans) echo "-AppleLanguages (zh-Hans) -AppleLocale zh_CN" ;;
    zh-Hant) echo "-AppleLanguages (zh-Hant) -AppleLocale zh_TW" ;;
    sv) echo "-AppleLanguages (sv) -AppleLocale sv_SE" ;;
    da) echo "-AppleLanguages (da) -AppleLocale da_DK" ;;
    no) echo "-AppleLanguages (nb) -AppleLocale nb_NO" ;;
    fi) echo "-AppleLanguages (fi) -AppleLocale fi_FI" ;;
    *) echo "unknown locale $1" >&2; exit 1 ;;
  esac
}

# The language and region the whole simulator speaks, so the status column's clock reads 9:41 and the
# system strings follow the app. Korean and Traditional Chinese take a 24-hour clock, as in shots.sh.
system_language() {
  case "$1" in
    en-US) echo "en en_US" ;;
    de-DE) echo "de de_DE" ;;
    es-ES) echo "es es_ES" ;;
    fr-FR) echo "fr fr_FR" ;;
    it) echo "it it_IT" ;;
    pt-BR) echo "pt-BR pt_BR" ;;
    ja) echo "ja ja_JP" ;;
    ko) echo "ko ko_KR@hours=h23" ;;
    pl) echo "pl pl_PL" ;;
    zh-Hans) echo "zh-Hans zh_CN" ;;
    zh-Hant) echo "zh-Hant zh_TW@hours=h23" ;;
    sv) echo "sv sv_SE" ;;
    da) echo "da da_DK" ;;
    no) echo "nb nb_NO" ;;
    fi) echo "fi fi_FI" ;;
  esac
}

speak_locale() {
  local pair language region
  pair=$(system_language "$1")
  language=${pair% *}
  region=${pair#* }
  [ "$(xcrun simctl spawn "$UDID" defaults read -g AppleLocale 2>/dev/null)" = "$region" ] && return
  xcrun simctl spawn "$UDID" defaults write -g AppleLanguages -array "$language"
  xcrun simctl spawn "$UDID" defaults write -g AppleLocale -string "$region"
  xcrun simctl shutdown "$UDID"
  xcrun simctl boot "$UDID"
  xcrun simctl bootstatus "$UDID" >/dev/null 2>&1 || true
}

# Launch arguments of a screen, as the app's DEBUG hooks read them.
screen_launch() {
  case "$1" in
    agents | wall | raid) echo "--demo --agents" ;;
    peek) echo "--demo --agent-peek" ;;
    costs) echo "--demo --analytics" ;;
    usage) echo "--demo --usage" ;;
    setup | welcome) echo "" ;;
    *) echo "--demo" ;;
  esac
}

# The time zone it is 9:41 in when the picture is taken, the given seconds from now: the Colosseum draws a
# clock of its own on the inner display, which no status bar override reaches.
zone_at_nine_forty_one() {
  local now=$(($(date +%s) + ${1:-40})) off sign=+
  off=$(((581 - now / 60 % 1440 + 1440) % 1440))
  [ "$off" -gt 840 ] && { off=$((1440 - off)); sign=-; }
  printf 'GMT%s%02d%02d' "$sign" $((off / 60)) $((off % 60))
}

# Launch variables of a screen, comma separated for capture.py.
screen_env() {
  case "$1" in
    peek | costs | usage) echo "TAILSCODE_DUO=1" ;;
    agents) echo "TAILSCODE_DUO=1,TAILSCODE_COLOSSEUM_AT=36,TAILSCODE_HIDE_DEMO_BADGE=1,TZ=$(zone_at_nine_forty_one 150)" ;;
    raid) echo "TAILSCODE_COLOSSEUM_DO=2:room=raid,TAILSCODE_HIDE_DEMO_BADGE=1,TZ=$(zone_at_nine_forty_one)" ;;
    home) echo "TAILSCODE_DUO=1" ;;
    approval) echo "TAILSCODE_OPEN_SESSION=demo-c3" ;;
    live) echo "TAILSCODE_OPEN_SESSION=demo-c1,TAILSCODE_DIAL=level:max,TAILSCODE_NEURAL_OPEN=1" ;;
    terminal) echo "TAILSCODE_OPEN_SESSION=demo-c3,TAILSCODE_OPEN_TERMINAL=5,TAILSCODE_TERMINAL_TYPE=git status\\nswift test\\ngit log --oneline -3" ;;
    welcome) echo "TAILSCODE_FAKE_TAILNET=up" ;;
    homeo1) echo "TAILSCODE_OPEN_SESSION=demo-o1" ;;
    models) echo "TAILSCODE_OPEN_SESSION=demo-c3,TAILSCODE_OPEN_MODELS=1,TAILSCODE_MODELS_DELAY=8" ;;
    setup) echo "TAILSCODE_OPEN_GUIDE=1,TAILSCODE_SETUP_AGENT=claude,TAILSCODE_SETUP_WAY=install,TAILSCODE_FAKE_TAILNET=up" ;;
    steer) echo "TAILSCODE_OPEN_SESSION=demo-c1,TAILSCODE_DIAL=level:max,TAILSCODE_AUTOSEND=also add a test for the jitter bound,TAILSCODE_NEURAL_OPEN=1" ;;
    gpu) echo "TAILSCODE_OPEN_SESSION=demo-o5,TAILSCODE_INSPECT=tool" ;;
    later) echo "TAILSCODE_OPEN_SESSION=demo-c4,TAILSCODE_OPEN_ASK_LATER=1" ;;
    carry) echo "TAILSCODE_OPEN_SESSION=demo-o6" ;;
    party) echo "TAILSCODE_OPEN_SESSION=demo-c2,TAILSCODE_DIAL=fleetparty" ;;
    wall) echo "TAILSCODE_COLOSSEUM_AT=26,TAILSCODE_HIDE_DEMO_BADGE=1,TZ=$(zone_at_nine_forty_one 95)" ;;
    cast) echo "TAILSCODE_OPEN_SETTINGS=1,TAILSCODE_OPEN_SCREEN=icons,TAILSCODE_WEAR_PACK=local" ;;
    calendar) echo "TAILSCODE_OPEN_CHATS=1,TAILSCODE_CALENDAR_FIXTURE=past" ;;
    discover) echo "TAILSCODE_OPEN_SESSION=demo-c2,TAILSCODE_OPEN_MODELS=demo,TAILSCODE_MODELS_DELAY=8" ;;
  esac
}

# Prints "slug screen state" for every slug of the Duo table, or only for the slugs named in
# TAILSCODE_DUO_SLUGS (space separated) when a run retakes some of them.
table_rows() {
  "$PYTHON" -I - "$TABLE" "${TAILSCODE_DUO_SLUGS:-}" <<'PY'
import json, sys
wanted = set(sys.argv[2].split())
for slug, e in json.load(open(sys.argv[1]))["duo"].items():
    if not wanted or slug in wanted:
        print(slug, e["screen"], e["state"])
PY
}

refuse_unstamped_app() {
  local stamp
  stamp=$(xcrun vtool -show-build "$APP/Tailscode.debug.dylib" | awk '$1 == "sdk" {print $2; exit}')
  [ -n "$stamp" ] && [ "$(printf '%s\n27.1\n' "$stamp" | sort -V | head -1)" = "27.1" ] \
    || { echo "the app is stamped sdk $stamp, below 27.1: it would never adapt" >&2; exit 1; }
}

install_fresh() {
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl uninstall "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl install "$UDID" "$APP"
}

# One capture.py run over the given screen:state cells. The first screen defined is the one the
# warm-up launches, so `agents` leads every run that is not the setup guide. The black rail check is
# off: a chat on the outer display is black to its trailing edge beside the bar's buttons, which reads
# as the rail of an app that never adapted, and refuse_unstamped_app already proves the SDK.
capture_cells() {
  local out=$1 locale=$2 cells=$3 first=$4
  local flags=() screens=() screen word look=,TAILSCODE_THEME=system,TAILSCODE_APPEARANCE=dark
  [ "${TAILSCODE_SHOT_NEWCOMER:-}" = 1 ] && look=""
  for word in $(language_args "$locale"); do flags+=("--arg=$word"); done
  [ "${TAILSCODE_SHOT_NEWCOMER:-}" = 1 ] ||
    flags+=("--arg=-tailscode.theme.welcomed" "--arg=YES")
  flags+=("--arg=-tailscode.agentNews.seen" '--arg=("demo-claude·goose")')
  flags+=("--arg=-tailscode.neural.listStart" "--arg=everything")
  for screen in $first $(echo "$cells" | tr ',' '\n' | cut -d: -f1 | sort -u); do
    case " ${screens[*]:-} " in *" $screen "*) continue ;; esac
    screens+=("$screen")
    flags+=(--screen "$screen:$(screen_env "$screen")")
    local launch
    launch=$(screen_launch "$screen")
    [ -n "$launch" ] && flags+=(--screen-arg "$screen=$launch")
  done
  "$PYTHON" -W ignore "$CAPTURE" --udid "$UDID" --bundle-id "$BUNDLE" --out "$out" --appearance dark \
    --settle "$SETTLE" --env "TAILSCODE_HIDE_DEMO_BADGE=1$look" --allow-black-rail --only "$cells" "${flags[@]}"
}

shoot_locale() {
  local locale=$1 run="$RUNS/$1" rows main="" board="" steer="" raid="" setup=""
  rows=$(table_rows)
  while read -r slug screen state; do
    case "$screen" in
      steer) steer="$screen:$state" ;;
      raid) raid="$screen:$state" ;;
      agents | wall) board="${board:+$board,}$screen:$state" ;;
      setup | welcome) setup="${setup:+$setup,}$screen:$state" ;;
      *) main="${main:+$main,}$screen:$state" ;;
    esac
  done <<<"$rows"
  speak_locale "$locale"
  xcrun simctl ui "$UDID" appearance dark >/dev/null 2>&1 || true
  rm -rf "$run"
  mkdir -p "$run"
  if [ -n "$main" ]; then
    install_fresh
    capture_cells "$run/main" "$locale" "$main" agents
  fi
  if [ -n "$board" ]; then
    [ -n "$main" ] || install_fresh
    capture_cells "$run/board" "$locale" "$board" "${board%%:*}"
  fi
  if [ -n "$steer" ]; then
    install_fresh
    capture_cells "$run/steer" "$locale" "$steer" agents
  fi
  if [ -n "$raid" ]; then
    install_fresh
    capture_cells "$run/raid" "$locale" "$raid" raid
  fi
  if [ -n "$setup" ]; then
    install_fresh
    capture_cells "$run/setup" "$locale" "$setup" "$(echo "$setup" | cut -d: -f1)"
  fi
  place_masters "$locale" "$run"
}

# Copies each slug's raw capture to the folder the composer reads.
place_masters() {
  local locale=$1 run=$2 destination
  if [ "$locale" = en-US ]; then
    destination="$ROOT/marketing/appstore/duo"
  else
    destination="$ROOT/marketing/appstore/l10n/$locale/duo"
  fi
  mkdir -p "$destination"
  while read -r slug screen state; do
    local file="${screen}__${state}.png" found=""
    for part in main board steer raid setup; do
      [ -f "$run/$part/raw/$file" ] && found="$run/$part/raw/$file"
    done
    [ -n "$found" ] || { echo "no capture of $file for $slug" >&2; exit 1; }
    cp "$found" "$destination/$slug.png"
    echo "  $locale/$slug.png <- $file"
  done <<<"$(table_rows)"
}

refuse_unstamped_app
locales=("$@")
if [ "${1:-}" = "--all" ]; then
  locales=($(cd "$CAPTIONS" && ls *.json | grep -v '^layout' | sed 's/\.json$//'))
fi
[ ${#locales[@]} -gt 0 ] || locales=(en-US)
for locale in "${locales[@]}"; do
  echo "== $locale"
  shoot_locale "$locale"
done
