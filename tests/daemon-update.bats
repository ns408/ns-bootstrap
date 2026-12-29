#!/usr/bin/env bats
# scripts/launchd-daemon/update-daily.sh, the LaunchDaemon's script. It is run
# from a copy outside the repository, as when installed, under macOS's own
# Bash, with a stub brew: nothing real is upgraded.

setup() {
    ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    TEST_HOME=$(mktemp -d)
    export HOME="$TEST_HOME" STUB_LOG="${TEST_HOME}/stub.log"
    mkdir -p "${HOME}/stubs" "${HOME}/installed" "${HOME}/.config/ns-bootstrap"
    printf '#!/bin/sh\necho "brew $*" >> "$STUB_LOG"\n' > "${HOME}/stubs/brew"
    chmod 755 "${HOME}/stubs/brew"
    SCRIPT="${HOME}/installed/update-daily.sh"
    cp "${ROOT}/scripts/launchd-daemon/update-daily.sh" "$SCRIPT"
    SETTINGS="${HOME}/.config/ns-bootstrap/settings"
    unset NS_BOOTSTRAP_DAILY_SCOPE NS_BOOTSTRAP_DAILY_UPDATE NS_BOOTSTRAP_DIR
}

teardown() {
    rm -rf "$TEST_HOME"
}

daily() {
    rm -f "$STUB_LOG"
    run env PATH="${HOME}/stubs:/usr/bin:/bin" /bin/bash "$SCRIPT"
}

@test "upgrades formulae and casks by default, and logs the run" {
    daily
    [[ "$status" -eq 0 ]]
    [[ "$(cat "$STUB_LOG")" == $'brew update\nbrew upgrade' ]]
    grep -q "=== Done: " "${HOME}"/.local/log/brew-daily-*.log
    grep -qF "Script: ${SCRIPT} (scope: all)" "${HOME}"/.local/log/brew-daily-*.log
}

@test "scope formulae leaves casks alone" {
    echo 'NS_BOOTSTRAP_DAILY_SCOPE="formulae"  # apps are mine' > "$SETTINGS"
    daily
    [[ "$(cat "$STUB_LOG")" == $'brew update\nbrew upgrade --formula' ]]
}

@test "off runs nothing" {
    echo 'NS_BOOTSTRAP_DAILY_UPDATE=off' > "$SETTINGS"
    daily
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"NS_BOOTSTRAP_DAILY_UPDATE=off; skipping"* ]]
    [[ ! -e "$STUB_LOG" ]]
}

@test "a failed upgrade fails the job" {
    printf '#!/bin/sh\n[ "$1" = update ]\n' > "${HOME}/stubs/brew"
    daily
    [[ "$status" -ne 0 ]]
}

@test "the settings file is read, never run" {
    echo "NS_BOOTSTRAP_DAILY_SCOPE=\$(touch ${HOME}/ran)" > "$SETTINGS"
    daily
    [[ "$status" -eq 0 ]]
    [[ ! -e "${HOME}/ran" ]]
}

@test "settings resolve as install/lib/settings.sh resolves them" {
    local key want got line profile
    eval "$(sed -n '/^setting() {/,/^}/p' "$SCRIPT")"
    SETTINGS_FILE="$SETTINGS" PROFILE_FILE="${HOME}/.config/ns-bootstrap/profile"
    for profile in "" work; do
        printf '%s' "$profile" > "$PROFILE_FILE"
        for line in "" "KEY=off" "KEY = 'formulae' " 'KEY="all" # note' $'KEY=on\nKEY=off' "#KEY=off" "KEY="; do
            for key in NS_BOOTSTRAP_DAILY_UPDATE NS_BOOTSTRAP_DAILY_SCOPE; do
                printf '%s\n' "${line//KEY/$key}" > "$SETTINGS_FILE"
                want="$(bash -c 'source "$1"; ns_setting "$2"' _ "${ROOT}/install/lib/settings.sh" "$key")"
                if [[ "$key" == *SCOPE ]]; then got="$(setting "$key" all formulae)"; else got="$(setting "$key" on off)"; fi
                [[ "$got" == "$want" ]] || { echo "${key} '${line}' profile '${profile}': ${got}, not ${want}"; return 1; }
            done
        done
    done
}

@test "the script sources and runs no other file" {
    local code
    code="$(sed -e 's/#.*//' "$SCRIPT")"
    run grep -nE '(^|[;&|(])[[:space:]]*(source|\.|eval|exec|bash|sh|zsh)[[:space:]]' <<< "$code"
    [[ "$status" -eq 1 ]]
}

@test "the daemon template runs the root-owned script and names no clone" {
    local t="${ROOT}/scripts/launchd-daemon/com.ns-bootstrap.update-daily.daemon.plist.template"
    grep -qF '<string>/Library/Application Support/ns-bootstrap/update-daily.sh</string>' "$t"
    run grep -n 'PROJECT_ROOT' "$t"
    [[ "$status" -eq 1 ]]
    [[ "$(grep -A1 '<key>UserName</key>' "$t" | tail -n 1)" == *'<string>${UPDATE_RUN_AS_USER}</string>'* ]]
}
