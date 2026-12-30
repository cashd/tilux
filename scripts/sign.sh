#!/bin/sh
# Signs an app: scripts/sign.sh build/Tilux.app
# Uses SIGN_IDENTITY when set ("-" means ad hoc), then a Developer ID, then an Apple Development certificate.
#
# The hardened runtime stops other programs from loading code into the app to borrow its access.
# macOS ties that access to the signature. A certificate keeps it across rebuilds. An ad hoc
# signature changes with every build, and then access has to be granted again.
#
# With Apple's provisioning profile, Tilux can prove to its site who it is, which crash reports need. It goes with the
# Developer ID only, and macOS refuses to open an app whose profile does not fit. PROVISIONING_PROFILE names the file.
set -eu
app=$1
profile=${PROVISIONING_PROFILE:-$HOME/.config/provisioning/Tilux.provisionprofile}

find_identity() { security find-identity -v -p codesigning | awk -v kind="$1" 'index($0, "\"" kind ":") { print $2; exit }'; }

developer_id=$(find_identity "Developer ID Application")
identity=${SIGN_IDENTITY:-$developer_id}
identity=${identity:-$(find_identity "Apple Development")}
identity=${identity:--}

if [ "$identity" = - ]; then
    codesign --force --options runtime --sign - "$app"
    echo "Signed ad hoc: allow the app again in System Settings after each rebuild."
else
    set --
    if [ -f "$profile" ] && { [ "$identity" = "$developer_id" ] || [ "$identity" = "Developer ID Application" ]; }; then
        work=$(mktemp -d)
        trap 'rm -rf "$work"' EXIT
        security cms -D -i "$profile" -o "$work/profile.plist"
        plutil -extract Entitlements xml1 -o "$work/entitlements.plist" "$work/profile.plist"
        # Tilux shares no keychain items.
        plutil -remove keychain-access-groups "$work/entitlements.plist" > /dev/null 2>&1 || true
        cp "$profile" "$app/Contents/embedded.provisionprofile"
        set -- --entitlements "$work/entitlements.plist"
    else
        echo "No provisioning profile, so this copy cannot send crash reports."
    fi
    # Notarization needs Apple's timestamp.
    codesign --force --options runtime --timestamp "$@" --sign "$identity" "$app"
fi
codesign --verify --strict --verbose=2 "$app"
