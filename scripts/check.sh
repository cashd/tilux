#!/bin/sh
# Runs every check that leaves the screen alone. It has to pass before a merge or a release.
# A warning counts as a failure. What needs a Mac is skipped elsewhere, and the last line says so.
#
# Moving real windows is a separate step, because it takes over the screen: scripts/check-switching.sh
set -eu
cd "$(dirname "$0")/.."

out=$(mktemp)
trap 'rm -f "$out"' EXIT
failed=0
skipped=0

# Runs a command, and shows what it printed only when it fails.
step() {
    printf '%-38s' "$1"
    shift
    if "$@" > "$out" 2>&1; then
        echo ok
    else
        echo FAILED
        sed 's/^/    /' "$out"
        failed=$((failed + 1))
    fi
}

skip() {
    printf '%-38s%s\n' "$1" "skipped, $2"
    skipped=$((skipped + 1))
}

# The same flags as the build, without the ones that only matter for the finished program.
flags=$(sed -n 's/.*c_flags: \[\(.*\)\].*/\1/p' app/package.blood | tr -d '",')
oldest=$(sed -n 's/^export MACOSX_DEPLOYMENT_TARGET=//p' scripts/bundle.sh)
flags="$flags -mmacosx-version-min=${oldest:-26.0}"
compile_native() {
    for file in app/native/*.m check/*.m; do
        # shellcheck disable=SC2086 # one word per flag
        clang $flags -Werror -fsyntax-only "$file" || return 1
    done
}
analyze_native() {
    for file in app/native/*.m check/*.m; do
        # shellcheck disable=SC2086 # one word per flag
        clang $flags --analyze --analyzer-output text -Xclang -analyzer-werror -o /dev/null "$file" || return 1
    done
}
format_native() {
    xcrun clang-format --dry-run -Werror app/native/*.[mh] check/*.m && return
    echo "To fix this: xcrun clang-format -i app/native/*.[mh] check/*.m"
    return 1
}
lint_scripts() {
    command -v shellcheck || { echo "shellcheck is missing. Install it with: brew install shellcheck"; return 1; }
    shellcheck -x scripts/*.sh
}

step "Fetch packages" blood pkg fetch
step "Types and ownership (blood check)" blood check
step "Lint (blood lint)" blood lint
step "Logic tests (blood test core)" blood test core
step "Comparison results (python3)" python3 -B check/compare_test.py
step "Shell scripts (shellcheck)" lint_scripts
step "Workflow triggers" scripts/check-workflows.sh
if [ "$(uname)" = Darwin ]; then
    step "Mac code, format (clang-format)" format_native
    step "Mac code, no warnings (clang)" compile_native
    step "Mac code, memory bugs (analyzer)" analyze_native
    step "Build and sign the app" scripts/bundle.sh
else
    skip "Mac code and app" "needs a Mac"
fi

commit=$(git rev-parse --short HEAD)
[ -z "$(git status --porcelain)" ] || commit="$commit with uncommitted changes"
if [ "$failed" -gt 0 ]; then
    echo "$failed failed on $commit."
    exit 1
fi
[ "$skipped" -eq 0 ] || { echo "The rest passed on $commit, but run this on a Mac before a merge."; exit 0; }
echo "All passed on $commit."
