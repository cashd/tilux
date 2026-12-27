#!/bin/sh
# Builds build/Tilux.app. With --install it also copies the app to ~/Applications.
set -eu
cd "$(dirname "$0")/.."

app=build/Tilux.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# The oldest macOS that Tilux runs on. Blood hands it to clang and the linker.
export MACOSX_DEPLOYMENT_TARGET=26.0
blood build tilux.main --release --opt z --lto full -o "$app/Contents/MacOS/tilux"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>dev.cashd.tilux</string>
    <key>CFBundleName</key><string>Tilux</string>
    <key>CFBundleExecutable</key><string>tilux</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>LSMinimumSystemVersion</key><string>$MACOSX_DEPLOYMENT_TARGET</string>
    <key>LSUIElement</key><true/>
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

# The hardened runtime stops other programs from loading code into Tilux to borrow its access.
# macOS ties that access to the signature. A development certificate keeps it across
# rebuilds. An ad hoc signature changes with every build, and then access has to be granted again.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/ { print $2; exit }')
codesign --force --options runtime --sign "${identity:--}" "$app"
[ -n "$identity" ] || echo "Signed ad hoc: allow Tilux again in System Settings after each rebuild."

if [ "${1:-}" = "--install" ]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Tilux.app"
    cp -R "$app" "$HOME/Applications/"
    echo "Installed ~/Applications/Tilux.app"
fi
