#!/bin/sh
# Measures workspace switches with real windows, and fails when they get slower, when the desktop shows
# through, or when a window does not come back to its place. Run scripts/check.sh first: this uses the
# app it builds.
#
# It fills the main display with three plain test windows for about 20 seconds. The Tilux you use is paused
# meanwhile and then goes on. Your own windows, settings and remembered workspaces are not touched, because the
# app under test (`tilux --rehearse`) only manages the test windows and saves nothing.
set -eu
[ "${1:-}" = --take-over-screen ] || {
    echo "This covers the screen with test windows for about 20 seconds. When you can spare it, run:" >&2
    echo "    scripts/check-switching.sh --take-over-screen" >&2
    exit 2
}
cd "$(dirname "$0")/.."

switches=24 # as in app/rehearsal.blood
median_ms=60
worst_ms=120

app=$PWD/build/Tilux.app
probe=$PWD/build/Probe.app
[ -x "$app/Contents/MacOS/tilux" ] || { echo "Run scripts/check.sh first, which builds the app." >&2; exit 1; }
if pgrep -xq AeroSpace; then
    echo "AeroSpace is running. Quit it first." >&2
    exit 1
fi

rm -rf "$probe"
mkdir -p "$probe/Contents/MacOS"
clang -std=c17 -O2 -Wall -Wextra -Werror -fobjc-arc -framework AppKit check/probe.m -o "$probe/Contents/MacOS/Probe"
cat > "$probe/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>dev.cashd.tilux.probe</string>
    <key>CFBundleName</key><string>Tilux Probe</string>
    <key>CFBundleExecutable</key><string>Probe</string>
    <key>CFBundlePackageType</key><string>APPL</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$probe" 2> /dev/null

log=$(mktemp)
trace=$PWD/build/switching-trace.txt
paused=$(pgrep -x tilux || true)
waker=

# shellcheck disable=SC2329 # called by the trap
finish() {
    trap - EXIT INT TERM HUP
    pkill -f "$app/Contents/MacOS/tilux --rehearse" || true
    pkill -f "$probe/Contents/MacOS/Probe window" || true
    sleep 1
    for pid in $paused; do kill -CONT "$pid" 2> /dev/null || true; done
    [ -z "$waker" ] || kill "$waker" 2> /dev/null || true
    rm -f "$log"
}
trap finish EXIT
trap 'exit 130' INT TERM HUP

if [ -n "$paused" ]; then
    # Wakes your Tilux even when this script is killed. It ignores the signals that end the script.
    # shellcheck disable=SC2086 # one word per process
    (trap '' INT HUP; sleep 60; kill -CONT $paused) > /dev/null 2>&1 &
    waker=$!
    for pid in $paused; do kill -STOP "$pid"; done
fi

open -n "$probe" --args window "Probe 2 left" 2f6f8f
open -n "$probe" --args window "Probe 2 right" 3f8f6f
open -n "$probe" --args window "Probe 1" 8f5f3f
sleep 2
first=$(pgrep -f "$probe/Contents/MacOS/Probe window Probe 1" || true)
others=$(pgrep -f "$probe/Contents/MacOS/Probe window Probe 2" || true)
# shellcheck disable=SC2086 # one word per process
set -- $first $others
[ $# -eq 3 ] || { echo "The test windows did not open." >&2; exit 1; }

open -n -g --stderr "$log" "$app" --args --rehearse
result=0
"$probe/Contents/MacOS/Probe" watch "$log" "$trace" "$switches" "$median_ms" "$worst_ms" "$@" || result=$?
if [ "$result" -ne 0 ]; then
    echo "--- what Tilux printed"
    cat "$log"
    echo "--- where the test windows were: $trace"
fi
exit "$result"
