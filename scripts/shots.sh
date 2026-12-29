#!/usr/bin/env bash
# Photograph the app's screens from the demo backend, for the site's figures and for looking at.
# The store's own pictures are `scripts/store/shoot.py`.
#
# Every shot is one clean launch on a dedicated 6.9" simulator: no shared device,
# no leftover state, no touches to drive. The app's DEBUG launch hooks put each
# screen on screen by itself, so the set is reproducible and reviewable.
#
#   scripts/shots.sh                 # all shots, to build/shots/iphone
#   scripts/shots.sh --ipad          # the landscape workspace set on a 13" iPad
#   scripts/shots.sh 07-home 08-usage
#   TAILSCODE_SHOT_LOCALE=de-DE scripts/shots.sh   # the app in German, to build/shots/de-DE/iphone
#   TAILSCODE_SHOT_SKIP_BUILD=1 scripts/shots.sh …  # reuse the app the last run built (a per-locale pass)
#   TAILSCODE_SHOT_PATIENCE=3 scripts/shots.sh …    # wait three times as long for each screen to settle (a loaded Mac)
#   scripts/shots.sh lock            # the real Lock Screen with the app's Live Activity boards (headless, axe)
#   TAILSCODE_SHOT_NEWCOMER=1 scripts/shots.sh welcome   # what a first launch wears; otherwise every shot keeps one look
#   Every shot starts on a device already told the demo machine's agent news, so Home carries no card about it.
#   scripts/shots.sh ev-chores ev-questions ev-game   # the chats that are not about code (TAILSCODE_DEMO_EVERYDAY)
#
# The Studio shots (studio-paint, studio-done, video-run, video-done) need real pictures:
#   TAILSCODE_STUDIO_ART=<folder with lighthouse.png, cat-roof.png, ... and manifest.json> scripts/shots.sh studio-paint
# studio-paint and studio-done render against a mock ComfyUI that this script starts on
# TAILSCODE_STUDIO_MOCK_HOST (default arch, over ssh) so the machine pill reads the real machine's
# name, and stops again afterwards. scripts/shots-landing.sh runs the four in both appearances.
# fl-studio and fl-studio-lock, the landing page's Studio and its Lock Screen card, use the same mock with
# a tall picture painting and a second one waiting; name them, they are not part of a full run.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE=com.guitaripod.tailscode
DEVICE_NAME="${TAILSCODE_SHOT_DEVICE_NAME:-TailscodeShots}"
DERIVED="${TAILSCODE_SHOT_DERIVED:-$ROOT/build}"
STUDIO_ART="${TAILSCODE_STUDIO_ART:-}"
STUDIO_MOCK_HOST="${TAILSCODE_STUDIO_MOCK_HOST:-arch}"
STUDIO_MOCK_PORT="${TAILSCODE_STUDIO_MOCK_PORT:-8201}"
STUDIO_PROMPT="a lighthouse on a cliff at dusk, waves breaking below, last light on the lamp room"
STUDIO_TALL_PROMPT="a narrow fjord seen from a rock ledge at sunrise, layered mountains"
STUDIO_NEXT="northern lights over a small log cabin beside a frozen lake, snow, stars, long exposure"
STUDIO_SEED=2477689473
STUDIO_STEPS=25
STUDIO_SECONDS="${TAILSCODE_STUDIO_SECONDS:-5.5}"
DEVICE_TYPE=com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max
LOCALE="${TAILSCODE_SHOT_LOCALE:-en-US}"
PATIENCE="${TAILSCODE_SHOT_PATIENCE:-1}"
OUT="$ROOT/build/shots/iphone"
# The look is always named. iOS may start a fresh copy by itself before the first launch here, with none
# of its arguments, and that start dresses it as a newcomer's: one shot in ten came out in Far Reach.
THEME_ENV="TAILSCODE_THEME=${TAILSCODE_SHOT_THEME:-system} TAILSCODE_APPEARANCE=${TAILSCODE_SHOT_APPEARANCE:-dark}"
[ "${TAILSCODE_SHOT_NEWCOMER:-}" = 1 ] && THEME_ENV=""
if [ "${1:-}" = "--ipad" ]; then
  shift
  DEVICE_NAME="${TAILSCODE_SHOT_IPAD_DEVICE_NAME:-TailscodeShotsPad}"
  DEVICE_TYPE=com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB
  OUT="$ROOT/build/shots/ipad"
  IPAD=1
fi
if [ "$LOCALE" != "en-US" ]; then
  OUT="$ROOT/build/shots/$LOCALE/$( [ -n "${IPAD:-}" ] && echo ipad || echo iphone )"
fi
[ -n "${TAILSCODE_SHOT_OUT:-}" ] && OUT="$TAILSCODE_SHOT_OUT"

# The store locale's language and region, as the launch arguments simctl hands the app.
# The demo content is scripted in English; this switches the chrome the captions sit over.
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
LANGUAGE_ARGS="$(language_args "$LOCALE")"
LOOK_ARGS="-tailscode.theme.welcomed YES"
[ "${TAILSCODE_SHOT_NEWCOMER:-}" = 1 ] && LOOK_ARGS=""
NEWS_ARGS='-tailscode.agentNews.seen ("demo-claude·goose")'
# An opened Ironwit lists every step of the turn, not only what the agent said.
STEPS_ARGS='-tailscode.neural.listStart everything'

# The language and region the whole simulator speaks for a store locale. The launch arguments above
# only reach the app; the status bar's clock, the Lock Screen's date and every system string follow
# the device's own region, which on this machine is Finland's and writes the time as 9.41.
# Korean and Traditional Chinese are set to a 24-hour clock: measured here, the Lock Screen clock
# ignored the status-bar time override under their default 12-hour region ("오전", "上午") and showed
# the real time, and followed it as soon as the same region was switched to hours=h23.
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

# Switches the simulator to the locale's own language and region, restarting it when they differ.
speak_locale() {
  local id=$1 pair language region
  pair=$(system_language "$LOCALE")
  language=${pair% *}
  region=${pair#* }
  [ "$(xcrun simctl spawn "$id" defaults read -g AppleLocale 2>/dev/null)" = "$region" ] && return
  xcrun simctl spawn "$id" defaults write -g AppleLanguages -array "$language"
  xcrun simctl spawn "$id" defaults write -g AppleLocale -string "$region"
  xcrun simctl shutdown "$id"
  xcrun simctl boot "$id"
  xcrun simctl bootstatus "$id" >/dev/null 2>&1 || true
}

# name | launch args | env (space separated KEY=VALUE) | seconds to settle
# "welcome" and "setup" run against a fresh install with no demo backend: they are
# the first screen and the setup checklist a first launch actually shows. The faked
# tailnet keeps this machine's real 100.x address out of the marketing set.
SHOTS=(
  "01-live|--demo|TAILSCODE_OPEN_SESSION=demo-c1 TAILSCODE_DIAL=level:max TAILSCODE_NEURAL_OPEN=1|14"
  "02-work|--demo|TAILSCODE_OPEN_SESSION=demo-c2|9"
  "03-approval|--demo|TAILSCODE_OPEN_SESSION=demo-c3 SHOT_CONTENT_SIZE=extra-extra-large|12"
  "04-question|--demo|TAILSCODE_OPEN_SESSION=demo-o2 SHOT_CONTENT_SIZE=extra-extra-large|11"
  "05-subagents|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_AGENTS=first|11"
  "06-render|--demo|TAILSCODE_OPEN_SESSION=demo-o1|9"
  "07-home|--demo|TAILSCODE_HIDE_DEMO_BADGE=1|6"
  "07-home-ultra|--demo|TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_HOME_DIAL=level:ultracode|7"
  "widgets-store|--demo --widget-preview-store||6"
  "08-usage|--demo --usage||7"
  "09-chats|--demo|TAILSCODE_OPEN_CHATS=1|7"
  "cast|--demo|TAILSCODE_OPEN_SETTINGS=1 TAILSCODE_OPEN_SCREEN=icons TAILSCODE_WEAR_PACK=local TAILSCODE_HIDE_DEMO_BADGE=1|9"
  "theme|--demo|TAILSCODE_SETTINGS_SECTION=theme TAILSCODE_HIDE_DEMO_BADGE=1|8"
  "02-dial|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=pick:claude-opus-4-8+level:xhigh+pins+star:claude-haiku-4-5 TAILSCODE_OPEN_MODELS=1 TAILSCODE_MODELS_DELAY=12|17"
  "10-models|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_MODELS=1|9"
  "11-compaction|--demo|TAILSCODE_OPEN_SESSION=demo-c4|9"
  "12-git|--demo|TAILSCODE_OPEN_SESSION=demo-c1 TAILSCODE_OPEN_GIT=1|12"
  "13-diff|--demo|TAILSCODE_OPEN_SESSION=demo-c1 TAILSCODE_OPEN_GIT=diff TAILSCODE_GIT_LARGE=1|14"
  "14-analytics|--demo --analytics||9"
  "15-delegate|--demo|TAILSCODE_OPEN_DELEGATE=studio.tailnet-demo.ts.net|10"
  "pk-pill-auto|--demo|TAILSCODE_HIDE_DEMO_BADGE=1|6"
  "pk-pill-haiku|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=pick:claude-haiku-4-5|9"
  "pk-pill-sonnet|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=pick:claude-sonnet-5+level:low|9"
  "pk-pill-opus|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=pick:claude-opus-4-8+level:xhigh|9"
  "pk-pill-fable|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=pick:claude-fable-5+level:ultracode|9"
  "pk-menu|--demo|TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_HOME_DIAL=pins+menu|10"
  "pk-rail|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=pick:claude-opus-4-8+rail:ultracode|14"
  "pk-cycle|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_TOAST_HOLD=12 TAILSCODE_DIAL=pick:claude-opus-4-8+level:xhigh+pins+cycle|12"
  "pk-carry|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_TOAST_HOLD=12 TAILSCODE_DIAL=pick:claude-opus-4-8+level:xhigh+model:claude-sonnet-5|12"
  "pk-list|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=pick:claude-opus-4-8+level:xhigh+pins+star:claude-haiku-4-5 TAILSCODE_OPEN_MODELS=1 TAILSCODE_MODELS_DELAY=12|17"
  "pk-peek|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=pick:claude-opus-4-8+level:xhigh+pins+star:claude-haiku-4-5 TAILSCODE_OPEN_MODELS=1 TAILSCODE_MODELS_DELAY=12 TAILSCODE_MODELS_PEEK=claude-sonnet-5|18"
  "pk-home|--demo|TAILSCODE_HIDE_DEMO_BADGE=1|7"
  "vx-o1-rail|--demo|TAILSCODE_OPEN_SESSION=demo-o1 TAILSCODE_DIAL=rail:medium|12"
  "vx-o2-rail|--demo|TAILSCODE_OPEN_SESSION=demo-o2 TAILSCODE_DIAL=rail:nothink|12"
  "vx-o3-pill|--demo|TAILSCODE_OPEN_SESSION=demo-o3|10"
  "vx-home-local|--demo|TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_HOME_DIAL=aim:demo-opencode+pick:ollama^qwen3:14b+level:think|9"
  "vx-home-menu|--demo|TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_HOME_DIAL=aim:demo-opencode+menu|10"
  "vx-home-rail|--demo|TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_HOME_DIAL=aim:demo-opencode+pick:openai^gpt-5.1-codex+rail|10"
  "pv-prime|--demo|TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_HOME_DIAL=aim:demo-opencode+menu|9"
  "pv-claude|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=pick:claude-opus-4-8+level:xhigh+pins TAILSCODE_OPEN_MODELS=1 TAILSCODE_MODELS_DELAY=12|18"
  "pv-homelab|--demo|TAILSCODE_OPEN_SESSION=demo-o1 TAILSCODE_DIAL=pick:openai^gpt-5.1-codex+level:medium+pins TAILSCODE_OPEN_MODELS=1 TAILSCODE_MODELS_DELAY=12|18"
  "pv-homelab-tab|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=pick:claude-opus-4-8+level:xhigh TAILSCODE_OPEN_MODELS=1 TAILSCODE_MODELS_DELAY=12 TAILSCODE_MODELS_MACHINE=1|20"
  "pv-demo|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=8|14"
  "pv-demo-m2|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=8 TAILSCODE_MODELS_MACHINE=1|14"
  "pv-demo-m3|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=8 TAILSCODE_MODELS_MACHINE=2|14"
  "pv-demo-door|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=8 TAILSCODE_MODELS_DOOR=2|14"
  "pv-demo-expand|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=8 TAILSCODE_MODELS_EXPAND=1|14"
  "pv-demo-search|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=8 TAILSCODE_MODELS_SEARCH=deep|16"
  "pv-search|--demo|TAILSCODE_OPEN_SESSION=demo-o1 TAILSCODE_OPEN_MODELS=1 TAILSCODE_MODELS_DELAY=8 TAILSCODE_MODELS_SEARCH=qwen|16"
  "studio-paint|--demo|TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_OPEN_IMAGE=$STUDIO_MOCK_HOST:$STUDIO_MOCK_PORT TAILSCODE_IMAGE_ENGINE=quality TAILSCODE_IMAGE_ASPECT=landscape TAILSCODE_IMAGE_SEED=$STUDIO_SEED|15"
  "studio-done|--demo|TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_OPEN_IMAGE=$STUDIO_MOCK_HOST:$STUDIO_MOCK_PORT TAILSCODE_IMAGE_ENGINE=quality TAILSCODE_IMAGE_ASPECT=landscape TAILSCODE_IMAGE_SEED=$STUDIO_SEED|30"
  "fl-studio|--demo|TAILSCODE_OPEN_IMAGE=$STUDIO_MOCK_HOST:$STUDIO_MOCK_PORT TAILSCODE_IMAGE_ENGINE=quality TAILSCODE_IMAGE_ASPECT=portrait TAILSCODE_IMAGE_QUEUE=1|20"
  "fl-studio-lock|--demo|TAILSCODE_OPEN_IMAGE=$STUDIO_MOCK_HOST:$STUDIO_MOCK_PORT TAILSCODE_IMAGE_ENGINE=quality TAILSCODE_IMAGE_ASPECT=portrait TAILSCODE_IMAGE_QUEUE=1|20"
  "video-run|--demo|TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_VIDEO_STATE=running TAILSCODE_VIDEO_FRAME=1 TAILSCODE_FORGE_ART=$STUDIO_ART|12"
  "video-done|--demo|TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_VIDEO_STATE=done TAILSCODE_VIDEO_FRAME=1 TAILSCODE_FORGE_ART=$STUDIO_ART|14"
  "welcome||TAILSCODE_FAKE_TAILNET=up|5"
  "setup||TAILSCODE_OPEN_GUIDE=1 TAILSCODE_FAKE_TAILNET=up|6"
  "lock|--demo|TAILSCODE_LOCKSCREEN=1|0"
  "fl-agents|--demo --agents|SHOT_CLOCK=1 TAILSCODE_COLOSSEUM_AT=37.3 TAILSCODE_COLOSSEUM_DO=2:room=board TAILSCODE_HIDE_DEMO_BADGE=1|9"
  "fl-peek|--demo --agent-peek|TAILSCODE_HIDE_DEMO_BADGE=1|10"
  "fl-models|--demo|TAILSCODE_OPEN_SESSION=demo-c3 TAILSCODE_OPEN_MODELS=1 TAILSCODE_MODELS_DELAY=8|16"
  "fl-setup||TAILSCODE_OPEN_GUIDE=1 TAILSCODE_SETUP_AGENT=claude TAILSCODE_SETUP_WAY=install TAILSCODE_FAKE_TAILNET=up|8"
  "fl-steer|--demo|TAILSCODE_OPEN_SESSION=demo-c1 TAILSCODE_DIAL=level:max TAILSCODE_AUTOSEND=also%20add%20a%20test%20for%20the%20jitter%20bound TAILSCODE_NEURAL_OPEN=1|16"
  "fl-gpu|--demo|TAILSCODE_OPEN_SESSION=demo-o5 TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_NEURAL_OPEN=1 TAILSCODE_NEURAL_WALK=7:rows|11"
  "fl-later|--demo|TAILSCODE_OPEN_SESSION=demo-c4 TAILSCODE_OPEN_ASK_LATER=1 TAILSCODE_HIDE_DEMO_BADGE=1|10"
  "fl-scheduled|--demo|TAILSCODE_OPEN_SCHEDULED=1 TAILSCODE_HIDE_DEMO_BADGE=1|9"
  "fl-journal|--demo|TAILSCODE_JOURNAL=written TAILSCODE_HIDE_DEMO_BADGE=1|10"
  "fl-journal-writing|--demo|TAILSCODE_JOURNAL=writing TAILSCODE_HIDE_DEMO_BADGE=1|7"
  "fl-model|--demo|TAILSCODE_FILM=model TAILSCODE_MODEL=live,turn,press:Handle_L TAILSCODE_HIDE_DEMO_BADGE=1|14"
  "fl-schedule|--demo|TAILSCODE_OPEN_SCHEDULE=demo-s1 TAILSCODE_HIDE_DEMO_BADGE=1|9"
  "fl-machine-agents|--demo|TAILSCODE_OPEN_MACHINE_AGENTS=1 TAILSCODE_HIDE_DEMO_BADGE=1|9"
  "fl-hermes|--demo|TAILSCODE_OPEN_AGENT=hermes TAILSCODE_HIDE_DEMO_BADGE=1|9"
  "fl-carry|--demo|TAILSCODE_OPEN_SESSION=demo-o6 TAILSCODE_HIDE_DEMO_BADGE=1 TAILSCODE_NEURAL_OPEN=first TAILSCODE_NEURAL_WALK=9:hover=1|20"
  "fl-party|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_DIAL=fleetparty|14"
  "fl-wall|--demo --agents|SHOT_CLOCK=1 TAILSCODE_COLOSSEUM_AT=26 TAILSCODE_COLOSSEUM_DO=2:room=board TAILSCODE_HIDE_DEMO_BADGE=1|9"
  "fl-raid|--demo --agents|SHOT_CLOCK=1 TAILSCODE_COLOSSEUM_DO=2:room=raid TAILSCODE_HIDE_DEMO_BADGE=1|12"
  "fl-master|--demo|TAILSCODE_OPEN_MASTER=demo-x-ipad TAILSCODE_HIDE_DEMO_BADGE=1|10"
  "fl-debrief|--demo|TAILSCODE_OPEN_MASTER=demo-x-ipad:debrief TAILSCODE_HIDE_DEMO_BADGE=1|11"
  "fl-terminal|--demo|TAILSCODE_OPEN_SESSION=demo-c3 TAILSCODE_OPEN_TERMINAL=5 TAILSCODE_TERMINAL_TYPE=git%20status\nswift%20test\ngit%20log%20--oneline%20-3|22"
  "fl-calendar|--demo|TAILSCODE_OPEN_CHATS=1 TAILSCODE_CALENDAR_FIXTURE=past TAILSCODE_HIDE_DEMO_BADGE=1|12"
  "fl-unit|--demo|TAILSCODE_SETTINGS_SECTION=quota-unit TAILSCODE_QUOTA_UNIT=2 TAILSCODE_HIDE_DEMO_BADGE=1|9"
  "fl-unit-usage|--demo --usage|TAILSCODE_QUOTA_UNIT=2 TAILSCODE_HIDE_DEMO_BADGE=1|8"
  "fl-discover|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=8|14"
  "fl-compare|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=8 TAILSCODE_MODELS_PEEK=kimi-k3|17"
  "fl-week|--demo|TAILSCODE_OPEN_SESSION=demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=8 TAILSCODE_MODELS_WEEK=large|16"
  "ev-chores|--demo|TAILSCODE_DEMO_EVERYDAY=1 TAILSCODE_OPEN_SESSION=demo-e1 SHOT_CONTENT_SIZE=extra-extra-large|10"
  "ev-questions|--demo|TAILSCODE_DEMO_EVERYDAY=1 TAILSCODE_EVERYDAY_ART=$ROOT/marketing/everyday-art TAILSCODE_OPEN_SESSION=demo-e2 SHOT_CONTENT_SIZE=extra-extra-large|12"
  "ev-game|--demo|TAILSCODE_DEMO_EVERYDAY=1 TAILSCODE_OPEN_SESSION=demo-e3 SHOT_CONTENT_SIZE=extra-extra-large|10"
)

# The iPad is photographed as the workspace it is, in landscape: the device boots upright and
# cannot be turned from a script, so TAILSCODE_WINDOW lays the window out a quarter turned (and
# drops the status bar it would wear down its side), the capture is turned back, and
# TAILSCODE_WORKSPACE_WALK presses the sidebar's rows on a clock.
if [ -n "${IPAD:-}" ]; then
  SHOTS=(
    "01-live|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c1 TAILSCODE_DIAL=level:ultracode TAILSCODE_NEURAL_OPEN=1 TAILSCODE_NEURAL_WALK=9:rows SHOT_CONTENT_SIZE=extra-extra-large|18"
    "03-approval|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c3 SHOT_CONTENT_SIZE=extra-extra-large|14"
    "04-question|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-opencode/demo-o2|13"
    "02-work|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c2 SHOT_CONTENT_SIZE=extra-extra-large|11"
    "05-subagents|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c2 TAILSCODE_OPEN_AGENTS=first SHOT_CONTENT_SIZE=extra-extra-large|14"
    "13-diff|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c1 TAILSCODE_OPEN_GIT=diff SHOT_CONTENT_SIZE=extra-extra-large|17"
    "08-usage|--demo|TAILSCODE_WORKSPACE_WALK=5:usage SHOT_CONTENT_SIZE=extra-extra-large|10"
    "14-analytics|--demo|TAILSCODE_WORKSPACE_WALK=5:analytics SHOT_CONTENT_SIZE=extra-extra-large|11"
    "15-delegate|--demo|TAILSCODE_WORKSPACE_WALK=5:delegate=studio SHOT_CONTENT_SIZE=extra-extra-large|12"
    "whole|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c4,8:hide SHOT_CONTENT_SIZE=extra-extra-large|13"
    "welcome||TAILSCODE_FAKE_TAILNET=up SHOT_CONTENT_SIZE=accessibility-medium|8"
    "pv-demo|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=12|20"
    "pv-demo-m3|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=12 TAILSCODE_MODELS_MACHINE=2|22"
    "fl-agents|--demo --agents|SHOT_CLOCK=1 TAILSCODE_COLOSSEUM_AT=36 TAILSCODE_COLOSSEUM_DO=2:room=board TAILSCODE_HIDE_DEMO_BADGE=1 SHOT_CONTENT_SIZE=extra-extra-large|12"
    "fl-peek|--demo --agent-peek|TAILSCODE_HIDE_DEMO_BADGE=1 SHOT_CONTENT_SIZE=extra-extra-large|13"
    "fl-models|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c3 TAILSCODE_OPEN_MODELS=1 TAILSCODE_MODELS_DELAY=12|22"
    "fl-gpu|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-opencode/demo-o5 TAILSCODE_NEURAL_OPEN=1 TAILSCODE_NEURAL_WALK=7:rows SHOT_CONTENT_SIZE=extra-extra-large|14"
    "fl-later|--demo|TAILSCODE_OPEN_SESSION=demo-c4 TAILSCODE_OPEN_ASK_LATER=1 SHOT_CONTENT_SIZE=extra-extra-large|14"
    "fl-model|--demo|TAILSCODE_FILM=model TAILSCODE_MODEL=open,turn,press:Handle_L|14"
    "fl-party|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c2 TAILSCODE_DIAL=fleetparty SHOT_CONTENT_SIZE=extra-extra-large|20"
    "fl-wall|--demo --agents|SHOT_CLOCK=1 TAILSCODE_COLOSSEUM_AT=12 TAILSCODE_COLOSSEUM_DO=2:room=board TAILSCODE_HIDE_DEMO_BADGE=1|10"
    "fl-raid|--demo --agents|SHOT_CLOCK=1 TAILSCODE_COLOSSEUM_DO=2:room=raid TAILSCODE_HIDE_DEMO_BADGE=1|12"
    "cast|--demo|TAILSCODE_OPEN_SETTINGS=1 TAILSCODE_OPEN_SCREEN=icons TAILSCODE_WEAR_PACK=local TAILSCODE_HIDE_DEMO_BADGE=1|11"
    "fl-master|--demo|TAILSCODE_OPEN_MASTER=demo-x-ipad SHOT_CONTENT_SIZE=extra-extra-large|13"
    "fl-debrief|--demo|TAILSCODE_OPEN_MASTER=demo-x-ipad:debrief SHOT_CONTENT_SIZE=extra-extra-large|14"
    "fl-terminal|--demo|TAILSCODE_OPEN_SESSION=demo-c3 TAILSCODE_OPEN_TERMINAL=6 TAILSCODE_TERMINAL_KEYS=0 TAILSCODE_TERMINAL_TYPE=git%20status\nswift%20test\ngit%20log%20--oneline%20-3|24"
    "fl-calendar|--demo|TAILSCODE_OPEN_CHATS=1 TAILSCODE_CALENDAR_FIXTURE=past TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c1,9:all TAILSCODE_HIDE_DEMO_BADGE=1 SHOT_CONTENT_SIZE=extra-extra-large|18"
    "fl-discover|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=12|20"
    "fl-compare|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=12 TAILSCODE_MODELS_PEEK=kimi-k3|23"
    "fl-week|--demo|TAILSCODE_WORKSPACE_WALK=5:open=demo-claude/demo-c2 TAILSCODE_OPEN_MODELS=demo TAILSCODE_MODELS_DELAY=12 TAILSCODE_MODELS_WEEK=1|22"
  )
fi

# The status bar's own 9:41 and full bars. The Lock Screen's clock follows the same override, which a
# locale switch's restart can drop, so the lock shot sets it again before it locks.
override_status_bar() {
  xcrun simctl status_bar "$1" override \
    --time "2023-10-13T06:41:00.000Z" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 \
    >/dev/null 2>&1 || true
}

boot_device() {
  local id
  id=$(xcrun simctl list devices | awk -F'[()]' -v n="$DEVICE_NAME" '$0 ~ "    "n" \\(" {print $2; exit}')
  if [ -z "$id" ]; then
    local runtime
    runtime=$(xcrun simctl list runtimes | awk '/iOS 26/{print $NF}' | tail -1)
    id=$(xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$runtime")
    echo "created $DEVICE_NAME ($runtime)" >&2
  fi
  xcrun simctl boot "$id" 2>/dev/null || true
  xcrun simctl bootstatus "$id" >/dev/null 2>&1 || true
  speak_locale "$id" >&2
  xcrun simctl ui "$id" appearance "${TAILSCODE_SHOT_APPEARANCE:-dark}" >/dev/null 2>&1 || true
  xcrun simctl spawn "$id" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true >/dev/null 2>&1 || true
  xcrun simctl ui "$id" content_size "${TAILSCODE_SHOT_CONTENT_SIZE:-large}" >/dev/null 2>&1 || true
  override_status_bar "$id"
  echo "$id"
}

build() {
  cd "$ROOT"
  if [ -n "${TAILSCODE_SHOT_SKIP_BUILD:-}" ]; then
    find "$DERIVED/Build/Products" -name Tailscode.app -maxdepth 3 | head -1
    return
  fi
  xcodegen generate >/dev/null
  xcodebuild -project Tailscode.xcodeproj -scheme Tailscode -configuration Debug \
    -destination "generic/platform=iOS Simulator" -derivedDataPath "$DERIVED" build \
    >/tmp/tailscode-shots-build.log 2>&1 ||
    { grep -E "error:|BUILD FAILED" /tmp/tailscode-shots-build.log | tail -25; exit 1; }
  find "$DERIVED/Build/Products" -name Tailscode.app -maxdepth 3 | head -1
}

install_fresh() {
  xcrun simctl uninstall "$1" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl install "$1" "$2"
}

studio_ssh() { ssh -o BatchMode=yes "$STUDIO_MOCK_HOST" "$@"; }

# Starts (or stops) the mock ComfyUI the Studio shots render against, on the machine whose name the
# machine pill should read. "paint" holds the render at 60 % of its steps so the sketch is
# recognisably forming; "done" lets it finish in the seconds the real machine took. The second argument
# is the picture handed back, which is kept off the shelf until then.
studio_mock() {
  local mode=$1 picture=${2:-lighthouse.png} dir=tailscode-shots-mock pause=0
  studio_ssh "if [ -f $dir/mock.pid ]; then kill \$(cat $dir/mock.pid) 2>/dev/null; rm -f $dir/mock.pid; fi" >/dev/null 2>&1 || true
  [ "$mode" = stop ] && return 0
  [ -n "$STUDIO_ART" ] || { echo "TAILSCODE_STUDIO_ART is not set" >&2; exit 1; }
  [ "$mode" = paint ] && pause=$((STUDIO_STEPS * 3 / 5))
  studio_ssh "mkdir -p $dir/out/studio $dir/results && find $dir/out -name 'tailscode-demo-new-*' -delete; rm -f $dir/out/studio/$picture" >/dev/null 2>&1
  rsync -a "$ROOT/scripts/mock-comfyui.py" "$STUDIO_MOCK_HOST:$dir/" >/dev/null 2>&1
  rsync -a --exclude "$picture" --exclude contact.png "$STUDIO_ART"/*.png "$STUDIO_MOCK_HOST:$dir/out/studio/" >/dev/null 2>&1
  rsync -a "$STUDIO_ART/$picture" "$STUDIO_MOCK_HOST:$dir/results/" >/dev/null 2>&1
  studio_ssh "cd $dir && { MOCK_OUTPUT=\$PWD/out MOCK_RESULTS_FROM=\$PWD/results MOCK_RESULTS=$picture MOCK_PORT=$STUDIO_MOCK_PORT MOCK_RENDER_SECONDS=$STUDIO_SECONDS MOCK_PAUSE_AT_STEP=$pause nohup python3 mock-comfyui.py </dev/null >mock.log 2>&1 & echo \$! >mock.pid; }" >/dev/null 2>&1
  sleep 2
}


lock_state() { xcrun simctl spawn "$1" notifyutil -g com.apple.springboard.lockstate | awk '{print $2}'; }

# The Lock Screen master. The app, launched with TAILSCODE_LOCKSCREEN, starts real Live Activities
# through AppActivityController, which land as the boards the default card size draws; this locks
# the simulator headlessly with axe, wakes its screen so the timers run, photographs the system's own Lock Screen, then
# unlocks so the next shot starts on a Home Screen. simslim's profile leaves the daemons
# behind the Lock Screen's cards and its wallpaper off, and a simslim that watches puts them off again some
# while after every boot, so they are looked for before every try, and the
# question iOS asks the first time an app's activity reaches the Lock Screen is answered once first.
lock_now() {
  local device=$1 attempt
  for attempt in 1 2 3 4; do
    axe button lock --udid "$device" >/dev/null 2>&1
    sleep 5
    [ "$(lock_state "$device")" = 1 ] && return 0
  done
  echo "the simulator did not lock" >&2
  exit 1
}

unlock_now() {
  local device=$1 presses
  for presses in 1 2 3 4; do
    axe button home --udid "$device" >/dev/null 2>&1
    sleep 3
    [ "$(lock_state "$device")" = 0 ] && return 0
  done
  return 0
}

# What is on the screen, as the accessibility tree has it.
on_screen() { axe describe-ui --udid "$1" 2>/dev/null; }

# Lights a locked screen. A locked simulator dims to its always-on face, where the timers read in whole
# minutes and there is no status bar, and Home lights it; pressed on a face a card has already lit, the
# same button would open it. The simulator's carrier is called the same in every language.
light_lock() {
  case "$(on_screen "$1")" in *'"Carrier"'*) return 0 ;; esac
  axe button home --udid "$1" >/dev/null 2>&1
  sleep 3
}

# Waits for a card to land on the Lock Screen, which a busy Mac draws half a minute after the app asked.
# What a card says is not in the accessibility tree, only that it stands there.
card_lands() {
  local look
  for look in $(seq 1 20); do
    case "$(on_screen "$1")" in *'"activity-content-view"'*) return 0 ;; esac
    sleep 2
  done
  return 1
}

# Whether iOS is asking, under the first card, if the app may show them.
card_asks() { case "$(on_screen "$1")" in *"\"$(allow_label)\""*) return 0 ;; esac; return 1; }

# Whether the picture can be taken: locked, lit, a card up and no question under it.
lock_is_ready() {
  local said
  [ "$(lock_state "$1")" = 1 ] || return 1
  said=$(on_screen "$1")
  case "$said" in *"\"$(allow_label)\""*) return 1 ;; esac
  case "$said" in *'"Carrier"'*) ;; *) return 1 ;; esac
  case "$said" in *'"activity-content-view"'*) return 0 ;; esac
  return 1
}

# Answers that question. Two cards arrive as a stack, whose first press only fans it out, so the button
# is pressed until it is gone.
allow_cards() {
  local press
  for press in 1 2 3 4; do
    axe tap --element-type Button --label "$(allow_label)" --wait-timeout 4 --udid "$1" >/dev/null 2>&1 || return 0
    sleep 2
  done
}

# Whether the simulator runs what draws cards.
cards_served() {
  case "$(xcrun simctl spawn "$1" launchctl list 2>/dev/null)" in *com.apple.liveactivitiesd*) return 0 ;; esac
  return 1
}

# Lets a simslim that watches have its say about a simulator that has just started, so that nothing
# turned on afterwards is put off again in the middle of a try.
await_slim() {
  local look
  pgrep -f "[s]imslim watch" >/dev/null || return 0
  for look in $(seq 1 15); do
    cards_served "$1" || return 0
    sleep 2
  done
}

# Turns on what draws cards, unless it runs, and starts SpringBoard anew to find it.
serve_cards() {
  cards_served "$1" && return 0
  command -v simslim >/dev/null 2>&1 || return 0
  xcrun simctl terminate "$1" "$BUNDLE" >/dev/null 2>&1 || true
  simslim enable "$1" widgets >/dev/null 2>&1 || true
  xcrun simctl spawn "$1" launchctl stop com.apple.SpringBoard >/dev/null 2>&1 || true
  sleep 12
}

# Takes the Lock Screen, or stops the run: a picture of anything else is never kept. The board's sixth
# turn ends 34 seconds after it starts, while the app is still in front to end it.
capture_lock() {
  local device=$1 name=$2 args=$3 envs=$4 delay=$5 attempt settling=0
  [ "$name" = lock ] && settling=38
  local prefixed=(SIMCTL_CHILD_TAILSCODE_HIDE_DEMO_BADGE=1)
  if [ "$name" = fl-studio-lock ]; then
    studio_mock paint portrait-fjord.png
    prefixed+=("SIMCTL_CHILD_TAILSCODE_IMAGE_PROMPT=$STUDIO_TALL_PROMPT|$STUDIO_NEXT")
  fi
  for pair in $envs $THEME_ENV; do prefixed+=("SIMCTL_CHILD_${pair//%20/ }"); done
  await_slim "$device"
  for attempt in 1 2 3 4 5; do
    serve_cards "$device"
    unlock_now "$device"
    xcrun simctl terminate "$device" "$BUNDLE" >/dev/null 2>&1 || true
    env "${prefixed[@]}" xcrun simctl launch "$device" "$BUNDLE" $args $LANGUAGE_ARGS $LOOK_ARGS $NEWS_ARGS $STEPS_ARGS >/dev/null
    sleep "$((6 + delay * PATIENCE + settling))"
    override_status_bar "$device"
    lock_now "$device"
    card_lands "$device" || continue
    light_lock "$device"
    if card_asks "$device"; then
      allow_cards "$device"
      lock_now "$device"
      light_lock "$device"
    fi
    lock_is_ready "$device" || continue
    xcrun simctl io "$device" screenshot "$OUT/$name.png" >/dev/null 2>&1
    lock_is_ready "$device" || continue
    unlock_now "$device"
    echo "  $name.png (locked: the app's Live Activity boards)"
    return 0
  done
  rm -f "$OUT/$name.png"
  echo "the Lock Screen never came up with its cards, so $name.png was not kept" >&2
  exit 1
}

# The Allow button of iOS's own first Live Activities question, in the simulator's language.
allow_label() {
  case "$LOCALE" in
    en-US) echo "Allow" ;;
    de-DE) echo "Erlauben" ;;
    es-ES) echo "Permitir" ;;
    fr-FR) echo "Autoriser" ;;
    it) echo "Consenti" ;;
    pt-BR) echo "Permitir" ;;
    ja) echo "許可" ;;
    ko) echo "허용" ;;
    pl) echo "Pozwalaj" ;;
    zh-Hans) echo "允许" ;;
    zh-Hant) echo "允許" ;;
    sv) echo "Tillåt" ;;
    da) echo "Tillad" ;;
    no) echo "Tillat" ;;
    fi) echo "Salli" ;;
  esac
}

# The Colosseum draws its own clock on a wide screen, which no status bar override reaches: the time zone
# the app is launched in is the one where it is 9:41 now.
zone_at_nine_forty_one() {
  local off=$(((581 - 10#$(date -u +%H) * 60 - 10#$(date -u +%M) + 1440) % 1440)) sign=+
  [ "$off" -gt 840 ] && { off=$((1440 - off)); sign=-; }
  printf 'GMT%s%02d%02d' "$sign" $((off / 60)) $((off % 60))
}

# Puts the filmed teapot where the app looks for it (FilmModel).
place_model() {
  local home
  home=$(xcrun simctl get_app_container "$1" "$BUNDLE" data)
  mkdir -p "$home/Documents/film"
  cp "$ROOT"/marketing/film-model/* "$home/Documents/film/"
}

capture() {
  local device=$1 name=$2 args=$3 envs=$4 delay=$5
  xcrun simctl terminate "$device" "$BUNDLE" >/dev/null 2>&1 || true
  local size="${TAILSCODE_SHOT_CONTENT_SIZE:-large}"
  for pair in $envs; do
    case "$pair" in SHOT_CONTENT_SIZE=*) size=${pair#*=} ;; esac
  done
  xcrun simctl ui "$device" content_size "$size" >/dev/null 2>&1 || true
  [ "$name" = fl-model ] && place_model "$device"
  local prefixed=(FOO=bar SIMCTL_CHILD_TAILSCODE_HIDE_DEMO_BADGE=1)
  case "$name" in
    studio-paint | studio-done)
      studio_mock "${name#studio-}"
      prefixed+=("SIMCTL_CHILD_TAILSCODE_IMAGE_PROMPT=$STUDIO_PROMPT")
      ;;
    fl-studio)
      studio_mock paint portrait-fjord.png
      prefixed+=("SIMCTL_CHILD_TAILSCODE_IMAGE_PROMPT=$STUDIO_TALL_PROMPT|$STUDIO_NEXT")
      ;;
  esac
  [ -n "${IPAD:-}" ] && prefixed+=(SIMCTL_CHILD_TAILSCODE_WINDOW=1376x1032 SIMCTL_CHILD_TAILSCODE_HIDE_DEMO_BADGE=1)
  case " $envs " in *" SHOT_CLOCK=1 "*) prefixed+=("SIMCTL_CHILD_TZ=$(zone_at_nine_forty_one)") ;; esac
  for pair in $envs $THEME_ENV; do prefixed+=("SIMCTL_CHILD_${pair//%20/ }"); done
  env "${prefixed[@]}" xcrun simctl launch "$device" "$BUNDLE" $args $LANGUAGE_ARGS $LOOK_ARGS $NEWS_ARGS $STEPS_ARGS >/dev/null
  sleep "$((delay * PATIENCE))"
  xcrun simctl io "$device" screenshot "$OUT/$name.png" >/dev/null 2>&1
  xcrun simctl ui "$device" content_size "${TAILSCODE_SHOT_CONTENT_SIZE:-large}" >/dev/null 2>&1 || true
  [ -n "${IPAD:-}" ] && sips -r 270 "$OUT/$name.png" >/dev/null
  echo "  $name.png"
}

mkdir -p "$OUT"
DEVICE=$(boot_device)
APP=$(build)
echo "device $DEVICE"
echo "app    $APP"
install_fresh "$DEVICE" "$APP"

for shot in "${SHOTS[@]}"; do
  IFS='|' read -r name args envs delay <<<"$shot"
  if [ $# -gt 0 ] && [[ ! " $* " == *" $name "* ]]; then continue; fi
  case "$name" in fl-studio | fl-studio-lock) [ $# -gt 0 ] || continue ;; esac
  if [ -n "${IPAD:-}" ]; then install_fresh "$DEVICE" "$APP"; fi
  case "$name" in welcome | setup | fl-setup | fl-studio | studio-* | video-*) install_fresh "$DEVICE" "$APP" ;; esac
  if [ "$name" = lock ] || [ "$name" = fl-studio-lock ]; then
    [ $# -gt 0 ] || continue
    capture_lock "$DEVICE" "$name" "$args" "$envs" "$delay"
    continue
  fi
  capture "$DEVICE" "$name" "$args" "$envs" "$delay"
done

xcrun simctl terminate "$DEVICE" "$BUNDLE" >/dev/null 2>&1 || true
case " $* " in *" studio-paint "* | *" studio-done "* | *" fl-studio "* | *" fl-studio-lock "*) studio_mock stop ;; esac
echo "-> $OUT"
