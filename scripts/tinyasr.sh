#!/usr/bin/env bash
# Rebuilds the speech engine dictation listens with (tinyasr, GPL-3.0-or-later) from the source kept in
# TailscodeCore/Upstream/tinyasr, which has no dependencies. What it writes is committed, so no build of
# the apps ever needs Rust; run it on both systems after the source changes, and commit the result.
#
#   scripts/tinyasr.sh            on a Mac, TailscodeCore/Binaries/TinyASR.xcframework;
#                                 on Linux, TailscodeCore/Binaries/linux-{x86_64,aarch64}/libtinyasr.a
#   scripts/tinyasr.sh --check    exit 0 when every binary was built from the source in this tree
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="$ROOT/TailscodeCore/Upstream/tinyasr"
BINARIES="$ROOT/TailscodeCore/Binaries"
FRAMEWORK="$BINARIES/TinyASR.xcframework"

digest() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi | cut -c1-16; }
source_stamp() {
    (cd "$SOURCE" && find Cargo.toml include src -type f | LC_ALL=C sort | while read -r f; do echo "$f"; cat "$f"; done) | digest
}

STAMP="$(source_stamp)"

check() {
    local built status=0
    for built in "$FRAMEWORK" "$BINARIES/linux-x86_64" "$BINARIES/linux-aarch64"; do
        [[ "$(cat "$built/STAMP" 2>/dev/null)" == "$STAMP" ]] && continue
        echo "tinyasr.sh: $(basename "$built") is not built from this source" >&2
        status=1
    done
    return $status
}

# Every target builds at once in a folder of its own, so none waits on another's lock.
compile() {
    local pids=() target pid
    for target in "$@"; do
        (cd "$SOURCE" && CARGO_TARGET_DIR="$WORK/$target" cargo rustc --quiet --release --lib \
            --features c-api --crate-type staticlib --target "$target") & pids+=($!)
    done
    for pid in "${pids[@]}"; do wait "$pid"; done
}

library() { echo "$WORK/$1/$1/release/libtinyasr.a"; }

apple() {
    export IPHONEOS_DEPLOYMENT_TARGET=18.0 MACOSX_DEPLOYMENT_TARGET=15.0
    local targets=(aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin x86_64-apple-darwin) target
    compile "${targets[@]}"
    for target in "${targets[@]}"; do strip -S -x "$(library "$target")" 2>/dev/null; done
    mkdir -p "$WORK/mac" "$WORK/headers/TinyASR"
    lipo -create "$(library aarch64-apple-darwin)" "$(library x86_64-apple-darwin)" -output "$WORK/mac/libtinyasr.a"
    cp "$SOURCE/include/tinyasr.h" "$WORK/headers/TinyASR/"
    rm -rf "$FRAMEWORK"
    xcodebuild -create-xcframework \
        -library "$(library aarch64-apple-ios)" -headers "$WORK/headers" \
        -library "$(library aarch64-apple-ios-sim)" -headers "$WORK/headers" \
        -library "$WORK/mac/libtinyasr.a" -headers "$WORK/headers" \
        -output "$FRAMEWORK" >/dev/null
    echo "$STAMP" > "$FRAMEWORK/STAMP"
}

linux() {
    local cpus=(x86_64 aarch64) cpu strip
    compile "${cpus[@]/%/-unknown-linux-gnu}"
    strip="$(command -v llvm-strip || command -v llvm-objcopy)" \
        || { echo "tinyasr.sh: llvm-strip is needed (package llvm)" >&2; exit 1; }
    for cpu in "${cpus[@]}"; do
        "$strip" --strip-unneeded "$(library "$cpu-unknown-linux-gnu")"
        rm -rf "$BINARIES/linux-$cpu"
        mkdir -p "$BINARIES/linux-$cpu"
        cp "$(library "$cpu-unknown-linux-gnu")" "$BINARIES/linux-$cpu/"
        echo "$STAMP" > "$BINARIES/linux-$cpu/STAMP"
    done
}

case "${1:-}" in
    --check) check; exit $? ;;
    "") ;;
    *) echo "usage: $0 [--check]" >&2; exit 2 ;;
esac

command -v cargo >/dev/null || { echo "tinyasr.sh: Rust (cargo) is needed" >&2; exit 1; }
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
if [[ "$(uname -s)" == Darwin ]]; then apple; else linux; fi
echo "tinyasr $STAMP built"
