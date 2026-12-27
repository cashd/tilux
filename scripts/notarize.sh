#!/bin/sh
# Has Apple check a signed app, attaches the ticket and packs it: scripts/notarize.sh build/Tilux.app out.zip
# Needs NOTARY_KEY (the contents of the .p8 file), NOTARY_KEY_ID and NOTARY_ISSUER_ID.
set -eu
umask 077
app=$1
out=$2
: "${NOTARY_KEY:?is not set}" "${NOTARY_KEY_ID:?is not set}" "${NOTARY_ISSUER_ID:?is not set}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf '%s\n' "$NOTARY_KEY" > "$work/key.p8"
notary() { xcrun notarytool "$@" --key "$work/key.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID"; }

ditto -c -k --keepParent "$app" "$work/upload.zip"
notary submit "$work/upload.zip" --wait --timeout 45m --output-format json > "$work/result.json" || true
cat "$work/result.json"
echo
status=$(plutil -extract status raw -o - "$work/result.json" 2>/dev/null || true)
id=$(plutil -extract id raw -o - "$work/result.json" 2>/dev/null || true)
if [ "$status" != Accepted ]; then
    echo "Apple did not accept the app (status: ${status:-none})." >&2
    [ -z "$id" ] || notary log "$id" >&2 || true
    exit 1
fi

xcrun stapler staple "$app"
# Quiet, because its details name the certificate owner in the public log.
spctl --assess --type execute "$app"
rm -f "$out"
ditto -c -k --keepParent "$app" "$out"
