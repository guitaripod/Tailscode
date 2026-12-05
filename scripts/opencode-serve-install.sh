#!/usr/bin/env bash
# Retired. This used to set up `opencode serve` for Tailscode. One server, tailscode-server, now
# runs Claude Code, opencode and Oh My Pi on a machine, and the app moves a machine that still has
# opencode's own server by itself. A version of the app from before that move still runs this
# script when somebody presses Set up this server, so it changes nothing on the machine, says the
# one command and fails: the old app then reports honestly that the setup did not take.
set -euo pipefail

cat >&2 <<'RETIRED'
This installer has been retired, and nothing was changed on this machine.

opencode now runs through the one Tailscode server, together with Claude Code and Oh My Pi.
Install it with:

  curl -fsSL https://raw.githubusercontent.com/guitaripod/tailscode-server/master/install.sh | bash

Then update Tailscode. It finds the server and brings your chats along.
RETIRED
exit 1
