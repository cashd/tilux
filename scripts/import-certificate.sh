#!/bin/sh
# Puts the signing certificate from the repository's secrets into a throwaway keychain on a CI runner.
set -eu
umask 077
: "${SIGNING_CERTIFICATE:?is not set}" "${SIGNING_CERTIFICATE_PASSWORD:?is not set}" "${RUNNER_TEMP:?only runs in CI}"

keychain="$RUNNER_TEMP/signing.keychain-db"
p12="$RUNNER_TEMP/signing.p12"
trap 'rm -f "$p12"' EXIT
password=$(openssl rand -hex 24)

printf %s "$SIGNING_CERTIFICATE" | base64 -D > "$p12"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$p12" -k "$keychain" -P "$SIGNING_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
# Lets codesign use the key without a dialog.
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" > /dev/null
security list-keychains -d user -s "$keychain" login.keychain-db
