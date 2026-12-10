#!/usr/bin/env bats
# check-brew-packages: compares the installed packages with the profile's
# Brewfile, and your own, without installing anything. brew is a stub that
# logs its arguments and fails when a file's path is in STUB_FAIL.

setup() {
    ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    TEST_HOME=$(mktemp -d)
    export HOME="$TEST_HOME"
    export STUB_LOG="${TEST_HOME}/stub.log"
    export STUB_FAIL=""
    mkdir -p "${TEST_HOME}/stubs" "${TEST_HOME}/repo/install/lib" "${TEST_HOME}/repo/packages" \
        "${HOME}/.config/ns-bootstrap"
    cp "${ROOT}/install/lib/settings.sh" "${TEST_HOME}/repo/install/lib/"
    for p in work developer; do echo 'brew "jq"' > "${TEST_HOME}/repo/packages/Brewfile.${p}"; done
    export NS_BOOTSTRAP_DIR="${TEST_HOME}/repo"
    cat > "${TEST_HOME}/stubs/brew" <<'STUB'
#!/usr/bin/env bash
echo "brew $*" >> "$STUB_LOG"
for a in "$@"; do
    [[ -n "$STUB_FAIL" && "$a" == "--file=${STUB_FAIL}" ]] && { echo "brew: missing jq" >&2; exit 1; }
done
exit 0
STUB
    chmod 755 "${TEST_HOME}/stubs/brew"
    export PATH="${TEST_HOME}/stubs:${PATH}"
    unset NS_BOOTSTRAP_BREWFILE_LOCAL
    source "${ROOT}/shell/platform/macos/update-system.sh"
}

teardown() {
    rm -rf "$TEST_HOME"
}

@test "checks the remembered profile's Brewfile, without upgrading" {
    echo work > "${HOME}/.config/ns-bootstrap/profile"
    run check-brew-packages
    [[ "$status" -eq 0 ]]
    grep -qx "brew bundle check --verbose --no-upgrade --file=${NS_BOOTSTRAP_DIR}/packages/Brewfile.work" "$STUB_LOG"
    [[ "$(wc -l < "$STUB_LOG")" -eq 1 ]]
}

@test "a named profile wins over the remembered one" {
    echo work > "${HOME}/.config/ns-bootstrap/profile"
    run check-brew-packages developer
    [[ "$status" -eq 0 ]]
    grep -q -- "--file=${NS_BOOTSTRAP_DIR}/packages/Brewfile.developer" "$STUB_LOG"
}

@test "with no profile to go on, it says so and runs nothing" {
    run check-brew-packages
    [[ "$status" -eq 2 ]]
    [[ "$output" == *"No remembered profile"* ]]
    [[ ! -e "$STUB_LOG" ]]
}

@test "an unknown profile stops before brew runs" {
    run check-brew-packages nosuch
    [[ "$status" -eq 2 ]]
    [[ ! -e "$STUB_LOG" ]]
}

@test "your own Brewfile is checked too, and a gap in the first does not skip it" {
    echo work > "${HOME}/.config/ns-bootstrap/profile"
    echo 'brew "fd"' > "${HOME}/own.Brewfile"
    echo "NS_BOOTSTRAP_BREWFILE_LOCAL=~/own.Brewfile" > "${HOME}/.config/ns-bootstrap/settings"
    export STUB_FAIL="${NS_BOOTSTRAP_DIR}/packages/Brewfile.work"
    run check-brew-packages
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"brew: missing jq"* ]]
    grep -q -- "--file=${HOME}/own.Brewfile" "$STUB_LOG"
}
