#!/usr/bin/env bash
# Stops an iPhone and iPad build whose version and build number disagree about which side of 2.0
# it is (ProSteering.startedBeforeGate, D48 and D58). A copy first downloaded from 2.0 on is known
# by the build number it was downloaded at, 300 or higher, and a copy from before is offered the
# early price for its first thirty days of 2.0. A 2.0 release with a lower build would offer that
# price to every new copy for good, and a build of 300 or more before 2.0 would take it from the
# copies it was promised to. A release tool that takes the next free build number knows none of
# this, so Xcode runs this before every build of the app: 2.0 is shipped with `--build 300`, and
# every later build climbs from there by itself.
set -euo pipefail

FIRST_GATED_BUILD=300
FIRST_GATED_MAJOR=2
version=${MARKETING_VERSION:?MARKETING_VERSION is not set}
build=${CURRENT_PROJECT_VERSION:?CURRENT_PROJECT_VERSION is not set}
major=${version%%.*}

case "$major$build" in
  *[!0-9]*)
    echo "error: cannot read version $version build $build as numbers for the 2.0 line" >&2
    exit 1
    ;;
esac

if [ "$major" -ge "$FIRST_GATED_MAJOR" ] && [ "$build" -lt "$FIRST_GATED_BUILD" ]; then
  echo "error: Tailscode $version must carry build $FIRST_GATED_BUILD or higher, not $build: a new copy is known by its build, and a lower one would be offered the early price of the copies from before 2.0. Ship with --build $FIRST_GATED_BUILD." >&2
  exit 1
fi
if [ "$major" -lt "$FIRST_GATED_MAJOR" ] && [ "$build" -ge "$FIRST_GATED_BUILD" ]; then
  echo "error: Tailscode $version is from before 2.0 and must stay below build $FIRST_GATED_BUILD, not $build: a copy downloaded at this build would lose the early price it was promised." >&2
  exit 1
fi
