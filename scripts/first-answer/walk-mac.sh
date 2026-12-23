#!/usr/bin/env bash
#
# Somebody new's way to a first answer in the Mac app itself, on a Mac that has nothing of ours on it: the
# chats Claude Code wrote are offered and shown, an answer is typed into one, the line is copied off the card
# and pasted into a terminal, and the answer goes out by itself. Nothing in the app knows of it: it is pressed
# from outside (press.swift), and the server is installed for real with the line it gave.
#
#   scripts/first-answer/walk-mac.sh <the app> <folder for its pictures> [where the stand-in for claude goes]
#
# It leaves a server and an app's settings behind, so it is for a Mac that is thrown away, a CI runner's. One
# that has a server or a Claude Code of its own is refused. STAND_IN names the stand-in for Claude Code, which
# is tailscode-server's scripts/fixtures/first-answer/fake-claude. UNTIL=copied ends once the line is copied, as
# far as an App Store build signed by nobody goes: it may not keep the password.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="${1:?usage: walk-mac.sh <the app> <folder for its pictures> [where claude goes]}"
OUT="${2:?usage: walk-mac.sh <the app> <folder for its pictures> [where claude goes]}"
CLAUDE="${3:-$HOME/.local/bin/claude}"
STAND_IN="${STAND_IN:?STAND_IN names the stand-in for Claude Code}"
CHAT="a1000000-5f3a-4000-8000-000000000001"
WORDS="Yes, ship it"
WORK="$(mktemp -d)"
PID=""

say() { printf '%3ss  %s\n' "$SECONDS" "$*"; }

picture() { screencapture -x "$OUT/$1.png" 2>/dev/null || say "no picture of $1"; }

die() {
  printf 'FAIL  %s\n' "$*" >&2
  picture failed
  [ -z "$PID" ] || "$WORK/press" "$PID" tree 2>/dev/null | sed 's/^/  the app    | /' | head -150 >&2 || true
  sed -E 's/(BRIDGE_PASSWORD|key)=[^ &]+/\1=…/g' "$WORK/line.log" 2>/dev/null | tail -30 | sed 's/^/  the line   | /' >&2 || true
  tail -20 "$HOME/.tailscode-server/bridge.log" 2>/dev/null | sed 's/^/  the server | /' >&2 || true
  exit 1
}

press() { "$WORK/press" "$PID" "$@"; }

listening() { (exec 3<>/dev/tcp/127.0.0.1/4098) 2>/dev/null; }

for taken in "$HOME/.tailscode-server" "$HOME/.claude-bridge" "$HOME/.claude/projects" "$CLAUDE"; do
  [ ! -e "$taken" ] || die "$taken is there: this is for a Mac that has none"
done
! listening || die "something answers on port 4098 here already"

mkdir -p "$OUT" "$(dirname "$CLAUDE")" "$WORK/weather-cli" "$HOME/.claude/projects/-first-answer"
cp "$STAND_IN" "$CLAUDE"
touch "$HOME/.claude/signed-in"
chmod 755 "$CLAUDE"
xcrun swiftc -O -parse-as-library -o "$WORK/press" "$HERE/press.swift"
python3 - "$CHAT" "$WORK/weather-cli" >"$HOME/.claude/projects/-first-answer/$CHAT.jsonl" <<'CHAT_EOF'
import json, sys
from datetime import datetime, timezone
chat, folder = sys.argv[1:]
own = {"sessionId": chat, "cwd": folder, "timestamp": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")}
said = {"role": "user", "content": "The forecast takes four seconds. Get it under one."}
answer = {"id": "msg_1", "role": "assistant", "model": "claude-opus-5-6", "stop_reason": "end_turn",
          "content": [{"type": "text", "text": "It answers in 0.61 s. Shall I ship it?"}]}
print(json.dumps({"type": "user", "uuid": chat + "-1", "message": said, **own}))
print(json.dumps({"type": "assistant", "uuid": chat + "-2", "parentUuid": chat + "-1", "message": answer, **own}))
CHAT_EOF

SECONDS=0
open -n "$APP"
NAME="$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$APP/Contents/Info.plist")"
until PID="$(pgrep -x "$NAME" | head -1)"; [ -n "$PID" ]; do
  [ "$SECONDS" -lt 60 ] || die "the app did not start"
  sleep 0.5
done
press see "Show Them" 60 || die "the chats are not offered"
say "the chats on this Mac are offered"
sleep 2; picture 1-offered
press press "Show Them" || die "Show Them cannot be pressed"
LIMIT=$((SECONDS + 40))
until press see "It answers in 0.61 s" 0 2>/dev/null; do
  [ "$SECONDS" -lt "$LIMIT" ] || die "the chat is not on screen"
  if press see "Show Chats" 0 2>/dev/null; then
    say "the App Store's copy asks for the folder"
    sleep 1; picture 1-panel
    press press "Show Chats" || die "the panel cannot be agreed to"
  fi
  sleep 0.5
done
say "the chat a terminal wrote is open"
sleep 1; picture 2-shown
say "the keyboard is in: $(press box)"
press into "Message" || die "the box does not take the keyboard"
press type "$WORDS"
press box | grep -Fq "$WORDS" || die "the words are not in the box: $(press box)"
press return
press see "Copy" 20 || die "no line is offered"
sleep 1; picture 3-asked
printf nothing | pbcopy
press press "Copy" || die "Copy cannot be pressed"
sleep 1
LINE="$(pbpaste)"
case "$LINE" in *BRIDGE_PASSWORD=*) ;; *) die "what was copied is no line that installs a server" ;; esac
say "the line is copied: $(printf '%s' "$LINE" | sed -E 's/BRIDGE_PASSWORD=[^ ]+/BRIDGE_PASSWORD=…/')"
picture 4-waiting
[ "${UNTIL:-}" != copied ] || { printf 'ok    as far as the line, which waits to be pasted\n'; exit 0; }
PASTED=$SECONDS
script -q /dev/null bash -c "$LINE" >"$WORK/line.log" 2>&1 </dev/null &
until listening; do
  [ "$SECONDS" -lt 300 ] || die "the line brought no server"
  sleep 0.1
done
say "the server listens, $((SECONDS - PASTED)) s after the line was pasted"
press see "You said: $WORDS" 60 || die "the answer did not go out by itself"
press under "You said: $WORDS" "$WORDS" 10 || die "Claude Code's answer cannot be read under the words it answers"
say "the answer went out by itself and Claude Code's stands under it"
sleep 2; picture 5-answered
press under "You said: $WORDS" "$WORDS" 0 || die "Claude Code's answer did not stay under the words it answers"
TIMES="$(grep -Fc "You said: $WORDS" "$HOME/.claude/projects/-first-answer/$CHAT.jsonl" || true)"
[ "$TIMES" = 1 ] || die "the chat it was typed into was asked $TIMES times, not once"
printf 'ok    the first answer from the Mac app, with Claude Code at %s\n' "$CLAUDE"
