#!/usr/bin/env bats
setup() { ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"; }
@test "download_youtube reaches yt-dlp for each queued address" {
    printf 'u1\nu2\n' > "${BATS_TEST_TMPDIR}/q"
    run env YT_DIR="$BATS_TEST_TMPDIR" YT_QUEUE="${BATS_TEST_TMPDIR}/q" bash -c \
        'source "$1"; yt-dlp() { echo "dl $*"; }; download_youtube audio' _ "${ROOT}/shell/functions/system.sh"
    [[ "$(grep -c '^dl ' <<< "$output")" -eq 2 ]]
}
@test "no alias hides HTTPie's http and https commands" {
    run grep -nE "^alias https?=" -r "${ROOT}/shell/aliases"
    [[ "$status" -eq 1 ]]
}
