#!/usr/bin/env bats
# Commands GNU systems have and macOS does not (checked on macOS 26). coreutils
# adds them, but bootstrap runs before any Brewfile is installed, so a script
# here must not need them: use another way, as tests/hooks.bats does with perl
# for timeout. Ubuntu-only files are skipped.

setup() {
    ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
}

@test "no script run on macOS calls a command macOS lacks" {
    local missing='timeout|nproc|tac|numfmt|shuf|base32'
    # Command position: line start, after a pipe, ;, &, ( or $(, or after
    # then, do, exec or xargs.
    local pattern="(^|[|;&(]|\\\$\\(|\\bthen|\\bdo|\\bexec|\\bxargs)[[:space:]]*(${missing})\\b"
    # Comment lines may name them.
    run bash -c 'grep -rnE "$1" --exclude-dir=.git --exclude-dir=.github \
        --exclude-dir=tests --exclude-dir=ubuntu "$2" | grep -vE "^[^:]+:[0-9]+:[[:space:]]*#"' \
        _ "$pattern" "$ROOT"
    [[ "$status" -eq 1 ]] || { echo "macOS lacks these until coreutils is installed; use another way:"; echo "$output"; false; }
}
