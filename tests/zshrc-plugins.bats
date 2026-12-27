#!/usr/bin/env bats
# The plugin list in dotfiles/shell/.zshrc drops a plugin whose tool is not
# installed. Runs the plugin block alone, with PATH holding only stubs.

setup() {
    ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    STUBS=$(mktemp -d)
    BLOCK="${STUBS}/plugins.zsh"
    awk '/^plugins=\(/{on=1} on{print} /^# end of plugin selection/{exit}' \
        "${ROOT}/dotfiles/shell/.zshrc" > "$BLOCK"
}

teardown() {
    rm -rf "$STUBS"
}

plugins_with() {   # tool names to stub; prints the resulting plugins
    local t
    for t in "$@"; do printf '#!/bin/sh\n' > "${STUBS}/${t}"; chmod 755 "${STUBS}/${t}"; done
    PATH="$STUBS" /bin/zsh -f -c 'source "$1"; print -l $plugins' _ "$BLOCK"
}

# A plain "! cmd" line never fails a bats test, so absence goes through this.
refute_plugin() {
    if grep -qx "$1" <<< "$output"; then echo "still loaded: $1"; return 1; fi
}

@test "with none of the tools, their plugins are dropped and the rest kept" {
    run plugins_with
    [[ "$status" -eq 0 ]]
    for p in aws terraform kubectl docker docker-compose direnv; do refute_plugin "$p"; done
    grep -qx git <<< "$output"
    grep -qx copybuffer <<< "$output"
}

@test "an installed tool keeps its plugin; docker keeps docker-compose" {
    run plugins_with direnv docker
    grep -qx direnv <<< "$output"
    grep -qx docker <<< "$output"
    grep -qx docker-compose <<< "$output"
    refute_plugin aws
}
