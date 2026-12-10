#!/usr/bin/env bats
# Commands GNU systems have and macOS does not (checked on macOS 26). Scripts
# that run on a Mac use the g-prefixed coreutils name, or another way, as
# tests/hooks.bats does with perl for timeout. Ubuntu-only files are skipped.

setup() {
    ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
}

@test "no script run on macOS calls a command macOS lacks" {
    local missing='timeout|nproc|tac|numfmt|shuf|base32'
    # Command position: line start, after a pipe, ;, &, ( or $(, or after
    # then, do, exec or xargs.
    local pattern="(^|[|;&(]|\\\$\\(|\\bthen|\\bdo|\\bexec|\\bxargs)[[:space:]]*(${missing})\\b"
    run grep -rnE "$pattern" \
        --exclude-dir=.git --exclude-dir=.github --exclude-dir=tests \
        --exclude-dir=ubuntu "$ROOT"
    [[ "$status" -eq 1 ]] || { echo "Use the g-prefixed coreutils name (gtimeout...) instead:"; echo "$output"; false; }
}
