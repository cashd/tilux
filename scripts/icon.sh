#!/bin/sh
# Compiles app/icon/Tilux.icon into app/icon/compiled. Run it after changing the icon and commit the result.
# This is the only step that needs Xcode. bundle.sh copies the compiled file.
#
# It has to be Xcode 26.0: later versions ignore the option that leaves out 1.8 MB of flat copies.
# With several versions installed: DEVELOPER_DIR=/Applications/Xcode_26.0.1.app scripts/icon.sh
set -eu
cd "$(dirname "$0")/.."

out=app/icon/compiled
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xcrun actool app/icon/Tilux.icon --compile "$work" --app-icon Tilux --platform macosx --target-device mac \
    --minimum-deployment-target 26.0 --output-partial-info-plist "$work/icon.plist" \
    --enable-icon-stack-fallback-generation=disabled --output-format human-readable-text --warnings --errors

size=$(wc -c < "$work/Assets.car")
[ "$size" -lt 200000 ] || { echo "Assets.car is $size bytes, so it holds the flat copies. Use Xcode 26.0." >&2; exit 1; }
mkdir -p "$out"
cp "$work/Assets.car" "$out/"
ls -l "$out"
