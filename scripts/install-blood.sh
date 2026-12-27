#!/bin/sh
# Installs the Blood toolchain on a CI runner and checks it against a known hash.
set -eu
version=0.0.23
sha256=f211878a859e2c230a952092a10b07979783afc18d68ab321f4ea927c3e34355
archive="blood-$version-macos-arm64.tar.gz"
: "${RUNNER_TEMP:?only runs in CI}" "${GITHUB_PATH:?only runs in CI}"

cd "$RUNNER_TEMP"
curl -fsSLO "https://github.com/anomalyco/blood/releases/download/v$version/$archive"
echo "$sha256  $archive" | shasum -a 256 -c -
mkdir -p blood
tar -xzf "$archive" -C blood
echo "$RUNNER_TEMP/blood" >> "$GITHUB_PATH"
