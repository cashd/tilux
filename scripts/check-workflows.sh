#!/bin/sh
# Fails when a workflow uses the pull_request_target trigger. It runs with this repository's secrets and a token that
# can write, so one that also runs code from the pull request hands both to a stranger. Use pull_request instead.
#   scripts/check-workflows.sh [FOLDER]
set -eu
[ $# -gt 0 ] || cd "$(dirname "$0")/.."
folder=${1:-.github/workflows}
[ -d "$folder" ] || { echo "No folder $folder" >&2; exit 1; }

# Comments may mention it.
if grep -rnE '^([^#]|[^[:space:]]#)*pull_request_target' "$folder"; then
    echo "pull_request_target is not allowed in Tilux's workflows. Use pull_request instead."
    exit 1
fi
