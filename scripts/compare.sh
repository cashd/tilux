#!/bin/sh
# Measures Tilux and AeroSpace on the same Mac, one after the other and in the same way: memory, processor
# time, switch time and app size. Writes build/compare/summary.md and results.json, and fails when the results
# should not be used. `scripts/bundle.sh` has to run first.
#
# Both get two workspaces with two plain windows each, the same gaps and the same key presses. Neither is asked
# how fast it is: the test windows of check/compare.m write down when they move.
#
# It takes over the screen and the keyboard and replaces config.toml, so it refuses to run outside CI. The Mac
# has to let this shell use Accessibility, as GitHub's runners do.
set -eu
[ "${CI:-}" = true ] || { echo "compare.sh takes over the screen and replaces config.toml, so it only runs in CI." >&2; exit 1; }
cd "$(dirname "$0")/.."
. scripts/app.env

aerospace=0.23.0-Beta
aerospace_sha256=fb0e882b84ec27db4e191324b14fa00ad0d0994e5c17e11048f9ca6518929f32
pairs=${PAIRS:-6} # each app runs once per pair
warm_up=4
switches=40
case $pairs in '' | *[!0-9]* | 0) echo "PAIRS has to be a number above 0." >&2; exit 2 ;; esac

work=$(mktemp -d)
out=$PWD/build/compare
rm -rf "$out"
mkdir -p "$out/runs"

manager=
windows=
stop() {
    for pid in $manager $windows; do kill "$pid" 2> /dev/null || true; done
    for pid in $manager $windows; do wait "$pid" 2> /dev/null || true; done
    manager=
    windows=
}
trap stop EXIT

tilux_app=$PWD/build/$NAME.app
[ -x "$tilux_app/Contents/MacOS/$EXECUTABLE" ] || { echo "Run scripts/bundle.sh first." >&2; exit 1; }
archive=AeroSpace-v$aerospace.zip
curl -fsSL -o "$work/$archive" "https://github.com/nikitabobko/AeroSpace/releases/download/v$aerospace/$archive"
echo "$aerospace_sha256  $work/$archive" | shasum -a 256 -c -
ditto -x -k "$work/$archive" "$work"
aerospace_app=$work/AeroSpace-v$aerospace/AeroSpace.app

# ---- The same setup for both

mkdir -p "$HOME/.config/tilux"
cat > "$HOME/.config/tilux/config.toml" <<'TOML'
[gaps]
windows = 8
edges = 8

[keys]
alt-1 = "workspace 1"
alt-2 = "workspace 2"

[[rules]]
app = "dev.cashd.tilux.compare1"
workspace = "1"

[[rules]]
app = "dev.cashd.tilux.compare2"
workspace = "2"
TOML
cat > "$work/aerospace.toml" <<'TOML'
config-version = 2
persistent-workspaces = ["1", "2"]
gaps.inner.horizontal = 8
gaps.inner.vertical = 8
gaps.outer.left = 8
gaps.outer.top = 8
gaps.outer.right = 8
gaps.outer.bottom = 8

[mode.main.binding]
alt-1 = 'workspace 1'
alt-2 = 'workspace 2'

[[on-window-detected]]
if.app-id = 'dev.cashd.tilux.compare1'
run = 'move-node-to-workspace 1'

[[on-window-detected]]
if.app-id = 'dev.cashd.tilux.compare2'
run = 'move-node-to-workspace 2'
TOML

clang -std=c17 -O2 -Wall -Wextra -Werror -fobjc-arc -framework AppKit -framework Carbon check/compare.m -o "$work/Compare"
"$work/Compare" clock
# One app per workspace, because both window managers can tell apps apart by their identifier.
for number in 1 2; do
    contents=$work/Compare$number.app/Contents
    mkdir -p "$contents/MacOS"
    cp "$work/Compare" "$contents/MacOS/Compare"
    cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>dev.cashd.tilux.compare$number</string>
    <key>CFBundleName</key><string>Compare $number</string>
    <key>CFBundleExecutable</key><string>Compare</string>
    <key>CFBundlePackageType</key><string>APPL</string>
</dict>
</plist>
PLIST
    codesign --force --sign - "$work/Compare$number.app" 2> /dev/null
done

# ---- What does not change between runs

version() { /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$1/Contents/Info.plist"; }
# The files of an app, a zip of it, and only the part of its program that an Apple silicon Mac runs.
sizes() {
    ditto -c -k --keepParent "$2" "$work/$1.zip"
    lipo "$3" -thin arm64 -output "$work/$1.arm64" 2> /dev/null || cp "$3" "$work/$1.arm64"
    echo "size $1 app $(find "$2" -type f -exec stat -f %z {} + | awk '{ sum += $1 } END { print sum }')"
    echo "size $1 zip $(stat -f %z "$work/$1.zip")"
    echo "size $1 program $(stat -f %z "$work/$1.arm64")"
}
{
    echo "about tilux $(version "$tilux_app") at $(git rev-parse --short HEAD)"
    echo "about aerospace $(version "$aerospace_app")"
    echo "about model $(sysctl -n hw.model)"
    echo "about chip $(sysctl -n machdep.cpu.brand_string), $(sysctl -n hw.ncpu) cores, $(($(sysctl -n hw.memsize) / 1073741824)) GB"
    echo "about macos $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
    echo "about windows 4"
    echo "about workspaces 2"
    sizes tilux "$tilux_app" "$tilux_app/Contents/MacOS/$EXECUTABLE"
    sizes aerospace "$aerospace_app" "$aerospace_app/Contents/MacOS/AeroSpace"
} > "$out/about.txt"
cat "$out/about.txt"

# ---- The runs

run() {
    app=$1
    file=$out/runs/$2-$app.txt
    echo "Run $2: $app"
    if [ "$app" = tilux ]; then
        "$tilux_app/Contents/MacOS/$EXECUTABLE" > "$file.log" 2>&1 &
    else
        "$aerospace_app/Contents/MacOS/AeroSpace" --config-path "$work/aerospace.toml" > "$file.log" 2>&1 &
    fi
    manager=$!
    sleep 5
    one=
    two=
    for color in 3b6ea5 4f8a5b; do
        "$work/Compare1.app/Contents/MacOS/Compare" window "Compare 1" "$color" > "$work/moves-1-$color" 2> /dev/null &
        one="$one $!"
        windows="$windows $!"
        sleep 1
    done
    for color in a5563b 8a4f7d; do
        "$work/Compare2.app/Contents/MacOS/Compare" window "Compare 2" "$color" > "$work/moves-2-$color" 2> /dev/null &
        two="$two $!"
        windows="$windows $!"
        sleep 1
    done
    sleep 15
    echo "windows 1$one" > "$file"
    echo "windows 2$two" >> "$file"
    # shellcheck disable=SC2086 # one word per window
    if ! { "$work/Compare" idle "$manager" 7 5 && "$work/Compare" series "$manager" "$warm_up" "$switches" $windows; } >> "$file"; then
        echo "Run $2 of $app stopped early. Its own output:" >&2
        cat "$file.log" >&2
        exit 1
    fi
    screencapture -x "$file.png" 2> /dev/null || true
    stop
    cat "$work"/moves-* >> "$file"
    sleep 3
}

pair=1
while [ "$pair" -le "$pairs" ]; do
    # Take turns at going first, so that a Mac that gets slower or faster over time favors neither.
    if [ $((pair % 2)) -eq 1 ]; then order="tilux aerospace"; else order="aerospace tilux"; fi
    for app in $order; do run "$app" "$pair"; done
    pair=$((pair + 1))
done

python3 -B check/compare.py "$out"
