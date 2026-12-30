#!/bin/sh
# Names the functions in a crash report: scripts/symbols.sh 0.1.0 0x1a2b0 0x3c4d
# The numbers are the places in tilux that the report lists. Uses the symbols that were published with that version.
set -eu
version=$1
shift
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl -fsSL "https://github.com/cashd/tilux/releases/download/v$version/Tilux-$version.dSYM.zip" -o "$work/symbols.zip"
ditto -x -k "$work/symbols.zip" "$work"
for offset in "$@"; do
    # Programs start at this address before macOS moves them.
    printf '%s  ' "$offset"
    atos -o "$work/Tilux.dSYM/Contents/Resources/DWARF/tilux" -arch arm64 -l 0x100000000 "$(printf '0x%x' $((0x100000000 + offset)))"
done
