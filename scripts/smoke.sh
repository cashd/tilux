#!/bin/sh
# Runs Tilux against real windows: tiles two, switches workspace and back, then quits. Needs a
# Mac that lets this shell use Accessibility, such as a GitHub runner. It takes
# over every open window and replaces tilux.toml, so it refuses to run outside CI.
set -eu
[ "${CI:-}" = true ] || { echo "smoke.sh takes over every window and replaces tilux.toml, so it only runs in CI." >&2; exit 1; }
cd "$(dirname "$0")/.."
. scripts/app.env

work=$(mktemp -d)
cat > "$work/config.toml" <<'TOML'
[border]
    enabled = true
[gaps]
    inner.horizontal = 12
[mode.main.binding]
    alt-1 = 'workspace 1'
    alt-2 = 'workspace 2'
TOML
mkdir -p "$HOME/.config/tilux"
cp "$work/config.toml" "$HOME/.config/tilux/tilux.toml"

positions() { osascript -e 'tell application "System Events" to get {position, size} of windows of process "TextEdit"'; }
press() { osascript -e "tell application \"System Events\" to key code $1 using option down"; }

echo one > "$work/one.txt"
echo two > "$work/two.txt"
open -a TextEdit "$work/one.txt" "$work/two.txt"
sleep 4
echo "before:      $(positions)"

"build/$NAME.app/Contents/MacOS/$EXECUTABLE" --timing 2> "$work/log" &
pid=$!
sleep 4
tiled=$(positions)
echo "tiled:       $tiled"
press 19
sleep 1
away=$(positions)
echo "workspace 2: $away"
press 18
sleep 1
back=$(positions)
echo "workspace 1: $back"
press 19
sleep 1
kill "$pid"
wait "$pid" || true
echo "after quit:  $(positions)"
echo "--- log"
cat "$work/log"
screencapture -x "$work/screen.png" 2>/dev/null || true

[ "$tiled" != "$away" ] || { echo "FAIL: the switch did not move the windows"; exit 1; }
[ "$tiled" = "$back" ] || { echo "FAIL: the windows did not return to their places"; exit 1; }
echo PASS
