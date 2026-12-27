#!/bin/sh
# Signs an app: scripts/sign.sh build/Tilux.app
# Uses SIGN_IDENTITY when set ("-" means ad hoc), then a Developer ID, then an Apple Development certificate.
#
# The hardened runtime stops other programs from loading code into the app to borrow its access.
# macOS ties that access to the signature. A certificate keeps it across rebuilds. An ad hoc
# signature changes with every build, and then access has to be granted again.
set -eu
app=$1

find_identity() { security find-identity -v -p codesigning | awk -v kind="$1" 'index($0, "\"" kind ":") { print $2; exit }'; }

identity=${SIGN_IDENTITY:-$(find_identity "Developer ID Application")}
identity=${identity:-$(find_identity "Apple Development")}
identity=${identity:--}

if [ "$identity" = - ]; then
    codesign --force --options runtime --sign - "$app"
    echo "Signed ad hoc: allow the app again in System Settings after each rebuild."
else
    # Notarization needs Apple's timestamp.
    codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi
codesign --verify --strict --verbose=2 "$app"
