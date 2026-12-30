#!/bin/sh
# Builds and signs build/<name>.app, and puts the names of its functions in build/<name>.dSYM for scripts/symbols.sh. With --install it also copies the app to ~/Applications.
# VERSION sets the version shown in Finder.
set -eu
cd "$(dirname "$0")/.."
. scripts/app.env

version=${VERSION:-0.1.0}
app="build/$NAME.app"
symbols="build/$NAME.dSYM"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
rm -rf "$app" "$symbols"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# The oldest macOS that Tilux runs on. Blood hands it to clang and the linker.
export MACOSX_DEPLOYMENT_TARGET=26.0
blood build tilux.main --release --opt z --lto full --symbols -o "$work/$EXECUTABLE"
ls -la "$work"
# The app itself stays small without the names. Both carry the same ID, which ties a crash report to them.
if [ -d "$work/$EXECUTABLE.dSYM" ]; then mv "$work/$EXECUTABLE.dSYM" "$symbols"; else dsymutil "$work/$EXECUTABLE" -o "$symbols"; fi
find "$symbols" -type f
cp "$work/$EXECUTABLE" "$app/Contents/MacOS/"
strip "$app/Contents/MacOS/$EXECUTABLE"
id_of() { dwarfdump --uuid "$1" | awk '{ print $2 }'; }
id=$(id_of "$app/Contents/MacOS/$EXECUTABLE")
[ -n "$id" ] && [ "$id" = "$(id_of "$symbols")" ] || { echo "The symbols do not fit the app." >&2; exit 1; }
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleExecutable</key><string>$EXECUTABLE</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>LSMinimumSystemVersion</key><string>$MACOSX_DEPLOYMENT_TARGET</string>
    <key>LSUIElement</key><true/>
    <!-- Uses less memory. See pack_memory in app/native/tilux.m. -->
    <key>LSEnvironment</key><dict><key>MallocSpaceEfficient</key><string>1</string></dict>
    <key>CFBundleIconName</key><string>Tilux</string>
</dict>
</plist>
PLIST

# Compiled by scripts/icon.sh, which needs Xcode 26.0.
cp app/icon/compiled/Assets.car "$app/Contents/Resources/"

# The app contains parts of Blood, so its notices have to travel along.
toolchain=$(dirname "$(readlink -f "$(command -v blood)")")
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
for notice in LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt; do
    cp "$toolchain/$notice" "$app/Contents/Resources/Blood-$notice"
done

scripts/sign.sh "$app"

if [ "${1:-}" = "--install" ]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/$NAME.app"
    cp -R "$app" "$HOME/Applications/"
    echo "Installed ~/Applications/$NAME.app"
fi
