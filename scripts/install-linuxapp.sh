#!/usr/bin/env bash
# Build the Linux client in release and install what was just built, so the `tailscode` on PATH is
# the code that was just written rather than whatever was there last week.
#
#   scripts/install-linuxapp.sh            # build this checkout, install, restart if it was running
#   scripts/install-linuxapp.sh --no-restart
#   scripts/install-linuxapp.sh --origin   # build what origin/master holds, in the install's own checkout
set -euo pipefail

RESTART=yes
ORIGIN=no
for arg in "$@"; do
    case "$arg" in
        --no-restart) RESTART=no ;;
        --origin) ORIGIN=yes ;;
        *) echo "usage: $0 [--origin] [--no-restart]" >&2; exit 2 ;;
    esac
done

cd "$(dirname "$0")/.."
REPO_ROOT=$PWD
BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
INSTALL_SOURCE="${XDG_DATA_HOME:-$HOME/.local/share}/tailscode-source"
LEGACY_SOURCE="${XDG_DATA_HOME:-$HOME/.local/share}/tailscode/source"

# Swift lives in the login profile's PATH (swiftly, or its shim beside the installed binary), so an
# install started over a plain `ssh host cmd` or from the app's own updater found no compiler at all.
find_swift() {
    command -v swift >/dev/null && return
    PATH="$BIN_DIR:${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/bin:$PATH"
    command -v swift >/dev/null || { echo "no swift on PATH (install it with swiftly)" >&2; exit 1; }
}

# A release build from a fresh tree is ten minutes or more: every package fetched, ghostty-vt copied,
# every dependency compiled. A build from a tree that only moved forward is the modules that changed,
# because SwiftPM keys its work on each file's mtime and a checkout rewrites only the files that
# differ. So --origin keeps one checkout that belongs to the install itself, a plain clone rather
# than a worktree so no sweep of side trees finds it, beside the app's data rather than inside it
# (the headless harness copies that whole directory into a tmpfs, and a source tree with its build
# filled it), fast-forwards it to origin/master, and hands
# over to that tree's own copy of this script, which then builds it like any other checkout. It is
# also the checkout the stamp names, so the app's own updater pulls and rebuilds the same warm tree.
# The remote is the whole truth for this tree: a tag the seeding checkout moved locally is replaced
# by the remote's, where a plain fetch would refuse it and stop the install.
# A lock holds it for the whole run (the descriptor survives the exec), so two installs queue
# instead of building one tree at once.
install_from_origin() {
    mkdir -p "$(dirname "$INSTALL_SOURCE")"
    exec 9>"$INSTALL_SOURCE.lock"
    flock 9
    if [ ! -d "$INSTALL_SOURCE/.git" ]; then
        rm -rf "$INSTALL_SOURCE"
        git clone -q --no-checkout "$REPO_ROOT" "$INSTALL_SOURCE"
        git -C "$INSTALL_SOURCE" remote set-url origin "$(git -C "$REPO_ROOT" remote get-url origin)"
    fi
    git -C "$INSTALL_SOURCE" fetch -q --force --prune --prune-tags --tags origin
    git -C "$INSTALL_SOURCE" checkout -q -f -B master origin/master
    git -C "$INSTALL_SOURCE" clean -fdq
    echo "building $(git -C "$INSTALL_SOURCE" log -1 --format='%h %s' | cut -c1-100)"
    local pass=()
    [ "$RESTART" = no ] && pass=(--no-restart)
    exec "$INSTALL_SOURCE/scripts/install-linuxapp.sh" "${pass[@]}"
}

# The install's checkout used to live inside the app's data, where the headless harness copies it
# into a tmpfs. A checkout older than the move still clones there and hands over to that clone's
# copy of this script, which lands here: it goes on as --origin into the checkout that belongs
# beside the data, and that checkout's run deletes the old one.
retire_legacy_source() {
    [ "$REPO_ROOT" = "$LEGACY_SOURCE" ] && ORIGIN=yes
    if [ "$REPO_ROOT" = "$INSTALL_SOURCE" ] && [ -d "$LEGACY_SOURCE" ]; then
        rm -rf "$LEGACY_SOURCE" "$LEGACY_SOURCE.lock"
    fi
    return 0
}

retire_legacy_source
[ "$ORIGIN" = yes ] && install_from_origin
find_swift

scripts/ghostty-vt.sh

cd TailscodeLinux
# Which engines the manifest links is decided by what is on the machine when Package.swift is
# evaluated, and SwiftPM keeps that plan until the manifest itself changes — so an engine
# installed after the last build stayed out of the binary however many times this ran. The
# machine's answer is stamped, and a change to it is a change to the manifest.
ENGINES="webkit=$([ -f /usr/include/webkitgtk-6.0/webkit/webkit.h ] && echo 1 || echo 0) mpv=$([ -f /usr/include/mpv/render_gl.h ] && echo 1 || echo 0) pulse=$([ -f /usr/include/pulse/simple.h ] && echo 1 || echo 0) layer=$([ -f /usr/include/gtk4-layer-shell/gtk4-layer-shell.h ] && echo 1 || echo 0)"
STAMP=.build/engines.stamp
if [ "$(cat "$STAMP" 2>/dev/null)" != "$ENGINES" ]; then
    mkdir -p .build
    echo "$ENGINES" > "$STAMP"
    touch Package.swift
fi
# A release build compiles each module whole, so the app's own module is one batch for minutes and
# SwiftPM names it only twice: when it starts planning the module and, with -v, when it finishes and
# lists the files. What is shown is therefore the module being compiled with how long it has been on
# it and the build's total, redrawn in place on a terminal and said once per step (and again every
# thirty seconds of silence) anywhere else, followed by a permanent line per module with its files
# once it is done. The verbose commands, warnings and errors go to the log; errors are also shown.
# A failed build must abort the install, or a stale binary from the last good build gets installed
# and "installed/restarted" lies about what is running.
BUILD_LOG="${TMPDIR:-/tmp}/tailscode-linux-build.log"
BUILD_STATE=$(mktemp)
BUILD_TTY=no
[ -t 1 ] && BUILD_TTY=yes
BUILD_START=$SECONDS

span() {
    local total=$1
    if [ "$total" -ge 60 ]; then printf '%dm %02ds' $((total / 60)) $((total % 60)); else printf '%ds' "$total"; fi
}

progress_ticker() {
    local last="" since=$SECONDS beat=$SECONDS cols step
    cols=${COLUMNS:-$(tput cols 2>/dev/null || echo 100)}
    while sleep 1; do
        step=$(cat "$BUILD_STATE" 2>/dev/null)
        [ -n "$step" ] || continue
        if [ "$step" != "$last" ]; then last=$step; since=$SECONDS; beat=$SECONDS; fi
        if [ "$BUILD_TTY" = yes ]; then
            printf '\r\033[K%.*s' $((cols - 1)) "$step  $(span $((SECONDS - since)))  (total $(span $((SECONDS - BUILD_START))))"
        elif [ $((SECONDS - beat)) -ge 30 ]; then
            beat=$SECONDS
            echo "  ... $step ($(span $((SECONDS - since))), total $(span $((SECONDS - BUILD_START))))"
        fi
    done
}

progress_ticker &
TICKER=$!
trap 'kill "$TICKER" 2>/dev/null || true; rm -f "$BUILD_STATE"' EXIT
echo "building (full log: $BUILD_LOG)"
set +e
swift build -c release --manifest-cache none -v 2>&1 | tee "$BUILD_LOG" | sed -u 's/\xe2\x80\x89/ /g' |
    awk -v tty="$BUILD_TTY" -v state="$BUILD_STATE" -f ../scripts/lib/swift-progress.awk
BUILD_STATUS=${PIPESTATUS[0]}
set -e
kill "$TICKER" 2>/dev/null || true
[ "$BUILD_TTY" = yes ] && printf '\r\033[K'
if [ "$BUILD_STATUS" -ne 0 ] || ! grep -q "^Build complete" "$BUILD_LOG"; then
    echo "** BUILD FAILED ** (full log: $BUILD_LOG)" >&2
    exit 1
fi
echo "built in $(span $((SECONDS - BUILD_START)))"
BUILT=$PWD/.build/release/tailscode
[ -x "$BUILT" ] || { echo "no binary at $BUILT"; exit 1; }

# The install's own clone is never edited, so anything the build changed in its tracked files is the
# build's doing: SwiftPM pins the kit from its remote where the committed Package.resolved does not.
# It is put back, or the stamp would call the tree dirty and the app's updater would refuse it.
restore_install_source() {
    [ -d "$INSTALL_SOURCE" ] || return 0
    [ "$(cd "$REPO_ROOT" && pwd -P)" = "$(cd "$INSTALL_SOURCE" && pwd -P)" ] || return 0
    git -C "$REPO_ROOT" checkout -q -- .
}
restore_install_source

# The app is single-instance on the session bus, so launching it while the old one is still alive
# remote-activates the process already running — the script then finds a tailscode, says
# "restarted", and leaves the person on the binary they just replaced. So the old process is waited
# out by pid before anything is installed. The app that stays standing runs as `tailscode
# --background` (the login launch, window hidden), so a process is matched with or without its
# arguments, and one that was standing hidden is brought back hidden rather than as a window
# opening on the person's desk.
OLD_PIDS=$(pgrep -f "^$BIN_DIR/tailscode( |$)" || true)
WAS_RUNNING=no
[ -n "$OLD_PIDS" ] && WAS_RUNNING=yes
RELAUNCH_ARGS=()
for pid in $OLD_PIDS; do
    tr '\0' '\n' < "/proc/$pid/cmdline" 2>/dev/null | grep -qx -- --background && RELAUNCH_ARGS=(--background)
done
for pid in $OLD_PIDS; do kill "$pid" 2>/dev/null || true; done
for _ in $(seq 1 50); do
    still=""
    for pid in $OLD_PIDS; do kill -0 "$pid" 2>/dev/null && still="yes"; done
    [ -z "$still" ] && break
    sleep 0.2
done
for pid in $OLD_PIDS; do kill -9 "$pid" 2>/dev/null || true; done

mkdir -p "$BIN_DIR" "$APPS_DIR"
install -m 0755 "$BUILT" "$BIN_DIR/tailscode"

# The head the neural trace draws is nine PNG layers beside the binary's data, in the same place a
# package puts them, so the installed app finds them without knowing where it was built.
NEURAL_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/tailscode/neural"
for layer in bloom0 bloom1 bloom2 chassis glass interior mask0 mask1 mask2; do
    install -Dm0644 "$REPO_ROOT/Resources/Neural/png/$layer.png" "$NEURAL_DIR/$layer.png"
done

# The binary is installed away from the checkout that built it, so the running program has no way to
# walk back to its source. This is the only link, and the app believes it only after checking it
# against the binary actually running — hence the size and mtime, read after the install.
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/tailscode"
SRC=$(cd .. && pwd)

# The checkout the stamp names, which the app later pulls and rebuilds. A linked worktree is a
# side tree made for one job and removed after it, often detached and never tracking an upstream,
# so a build from one names the main checkout that shares its objects instead.
home_checkout() {
    local common own
    common=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || { echo "$1"; return; }
    own=$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)
    if [ "$common" != "$own" ] && [ "$(basename "$common")" = ".git" ] && [ -d "$common" ]; then
        dirname "$common"
    else
        echo "$1"
    fi
}
HOME_SRC=$(home_checkout "$SRC")
mkdir -p "$STATE_DIR"
BIN="$BIN_DIR/tailscode"
DIRTY=false
if [ -n "$(git -C "$SRC" status --porcelain 2>/dev/null)" ]; then DIRTY=true; fi
printf '{"schema":1,"component":"tailscode-linux","installedAt":"%s","installedBy":"scripts/install-linuxapp.sh","flavour":"release","binary":{"path":"%s","size":%s,"modifiedAt":"%s"},"source":{"path":"%s","describe":"%s","commit":"%s","branch":"%s","upstream":"%s","dirty":%s},"marketingVersion":"%s"}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    "$BIN" \
    "$(stat -c %s "$BIN")" \
    "$(date -u -r "$BIN" +%Y-%m-%dT%H:%M:%SZ)" \
    "$HOME_SRC" \
    "$(git -C "$SRC" describe --tags --always --dirty 2>/dev/null)" \
    "$(git -C "$SRC" rev-parse HEAD 2>/dev/null)" \
    "$(git -C "$HOME_SRC" rev-parse --abbrev-ref HEAD 2>/dev/null)" \
    "$(git -C "$HOME_SRC" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null)" \
    "$DIRTY" \
    "$("$BIN" --version 2>/dev/null | awk '{print $NF}')" \
    > "$STATE_DIR/install.json"

# The desktop entry and icons are owned by the app itself (DesktopIntegration writes the
# GApplication-id-named files on every launch — the name GNotification and the Wayland shell
# both match against). The script only clears the misnamed entry earlier versions wrote.
rm -f "$APPS_DIR/tailscode.desktop"
update-desktop-database "$APPS_DIR" 2>/dev/null || true

echo "installed $("$BIN_DIR/tailscode" --version 2>/dev/null || echo "$BIN_DIR/tailscode")"

# Optional engines are found at build time, so what was not on the machine is not in the binary.
# Said here, once, rather than discovered as an empty pane: a browser slot and a design board
# without WebKitGTK open in the desktop's browser instead, and a video slot without libmpv says so.
# ldd's whole answer is read first: under pipefail, grep -q leaving early hands ldd a SIGPIPE and
# the check would report every engine missing from a binary that links them all.
LINKED=$(ldd "$BIN_DIR/tailscode" 2>/dev/null || true)
if ! grep -q libwebkitgtk-6.0 <<<"$LINKED"; then
    echo "built WITHOUT WebKitGTK: no in-app browser slot or design board (pacman -S webkitgtk-6.0, then rerun)" >&2
fi
if ! grep -q libmpv <<<"$LINKED"; then
    echo "built WITHOUT libmpv: no in-app video slot (pacman -S mpv, then rerun)" >&2
fi
if ! grep -q libpulse-simple <<<"$LINKED"; then
    echo "built WITHOUT libpulse: the voice call has no audio (pacman -S libpulse, then rerun)" >&2
fi

# The install lock is let go before the app comes back: a relaunched app inherits every open
# descriptor, and one holding the lock made the next --origin install wait on it until the app quit.
exec 9>&-

# A restart has to look like a launch. The desktop's own portal only grants a key from the whole
# session to an app it can name, and it names one by the systemd scope its .desktop entry started
# it in — an app resurrected with a bare `nohup` inherits the caller's cgroup instead, is refused an
# app id, and quietly loses its global chord until the next launcher click.
if [ "$RESTART" = yes ] && [ "$WAS_RUNNING" = yes ]; then
    # The display must be the person's, not the caller's: run from an agent or a cron-less shell
    # there is no DISPLAY here, and an app restarted without one starts headless — alive, polling,
    # but with no window. The process being replaced is the authoritative witness of where its
    # window lived, so its own environment is adopted when this one has nothing to offer.
    # The user's systemd manager is asked first: the desktop session exported its display there
    # at login, so it answers even after a chain of restarts from agent shells left every
    # tailscode process without one — and an app whose environment names no display hands none
    # to the browser it opens, which then starts and dies unseen.
    # A shell that came in over ssh has no session bus to speak to, so the user's systemd manager
    # could not be asked for the display or for a scope: the old app was stopped and nothing came
    # back. The bus lives at a fixed place for as long as the person is logged in.
    if [ -z "${XDG_RUNTIME_DIR:-}" ] && [ -d "/run/user/$(id -u)" ]; then
        export XDG_RUNTIME_DIR="/run/user/$(id -u)"
    fi
    if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S "${XDG_RUNTIME_DIR:-/nonexistent}/bus" ]; then
        export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
    fi
    DISPLAY_ENV=""
    if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        DISPLAY_ENV=$(systemctl --user show-environment 2>/dev/null |
            grep -E '^(DISPLAY|WAYLAND_DISPLAY|XDG_RUNTIME_DIR|XDG_CURRENT_DESKTOP|XDG_SESSION_TYPE|XDG_SESSION_DESKTOP|DESKTOP_SESSION)=' |
            sed 's/^/--setenv=/' | tr '\n' ' ' || true)
        if ! printf '%s' "$DISPLAY_ENV" | grep -qE 'DISPLAY='; then
            for pid in $OLD_PIDS; do
                DISPLAY_ENV=$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null |
                    grep -E '^(DISPLAY|WAYLAND_DISPLAY|XDG_RUNTIME_DIR|XDG_CURRENT_DESKTOP|XDG_SESSION_TYPE)=' |
                    sed 's/^/--setenv=/' | tr '\n' ' ' || true)
                [ -n "$DISPLAY_ENV" ] && break
            done
        fi
    fi
    if command -v systemd-run >/dev/null 2>&1; then
        systemd-run --user --scope --quiet \
            -u "app-io.github.guitaripod.Tailscode-$$" \
            $DISPLAY_ENV \
            "$BIN_DIR/tailscode" "${RELAUNCH_ARGS[@]}" >/tmp/tailscode-linux-run.log 2>&1 &
    else
        nohup "$BIN_DIR/tailscode" "${RELAUNCH_ARGS[@]}" >/tmp/tailscode-linux-run.log 2>&1 &
    fi
    sleep 2
    NEW_PIDS=$(pgrep -f "^$BIN_DIR/tailscode( |$)" || true)
    for pid in $NEW_PIDS; do
        case " $OLD_PIDS " in *" $pid "*) ;; *) echo "restarted (pid $pid)"; exit 0 ;; esac
    done
    echo "NOT restarted — the old process is still what is running" >&2
    exit 1
fi
