#!/usr/bin/env bats
# The app lists: packages/Brewfile.self-updating, HOMEBREW_BUNDLE_CASK_SKIP and
# install_self_updating_apps. brew is a stub, so nothing real is installed.

setup() {
    ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    TEST_HOME=$(mktemp -d)
    export HOME="$TEST_HOME" STUB_LOG="${TEST_HOME}/stub.log" PREFIX="${TEST_HOME}/brew"
    unset HOMEBREW_BUNDLE_CASK_SKIP NS_BOOTSTRAP_EXTRA_APPS
    mkdir -p "${TEST_HOME}/bin" "${PREFIX}/Caskroom/tracked" "${HOME}/.config/ns-bootstrap"
    cat > "${TEST_HOME}/bin/brew" <<'BREW'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
case "$1" in
    --prefix) echo "$PREFIX" ;;
    list)     [[ -d "${PREFIX}/Caskroom/$3" ]] ;;
    install)  [[ "$3" != present ]] && mkdir -p "${PREFIX}/Caskroom/$3" ;;
esac
BREW
    chmod 755 "${TEST_HOME}/bin/brew"
    export PATH="${TEST_HOME}/bin:${PATH}"
    LIST="${TEST_HOME}/list"
    printf '# cask "comment"\ncask "%s"\n' first > "$LIST"
    printf 'cask "%s"\n' wanted unwanted tracked present last >> "$LIST"
    source "${ROOT}/install/lib/common.sh"
}

teardown() {
    rm -rf "$TEST_HOME"
}

@test "each app is listed once: in the self-updating list or a profile, not both" {
    apps="$(brewfile_casks "${ROOT}/packages/Brewfile.self-updating")"
    [[ "$(wc -l <<< "$apps")" -gt 10 ]]
    [[ -z "$(sort <<< "$apps" | uniq -d)" ]]
    for profile in minimal developer cloud-engineer; do
        both="$(brewfile_casks "${ROOT}/packages/Brewfile.${profile}" | grep -Fx "$apps" || true)"
        [[ -z "$both" ]] || { echo "In both lists (${profile}): ${both}"; false; }
    done
}

@test "self-updating apps are installed, then forgotten by Homebrew" {
    run install_self_updating_apps "$LIST"
    [[ "$status" -eq 0 ]]
    for app in first wanted unwanted last; do
        grep -qx "install --cask ${app}" "$STUB_LOG"
        [[ ! -e "${PREFIX}/Caskroom/${app}" ]]
    done
    [[ "$(grep -c '^install' "$STUB_LOG")" -eq 5 ]]
}

@test "an app Homebrew already tracks is left as it is" {
    install_self_updating_apps "$LIST"
    [[ "$(grep -c 'install --cask tracked' "$STUB_LOG")" -eq 0 ]]
    [[ -d "${PREFIX}/Caskroom/tracked" ]]
}

@test "an app that fails to install is reported, and the rest still go in" {
    run install_self_updating_apps "$LIST"
    [[ "$output" == *"did not install present"* ]]
    [[ "$output" != *"Installed present"* ]]
    [[ "$output" == *"Installed last"* ]]
}

@test "a skipped app is not installed, and only whole names match" {
    export HOMEBREW_BUNDLE_CASK_SKIP="unwanted fir"
    run install_self_updating_apps "$LIST"
    [[ "$output" == *"Skipping unwanted"* ]]
    [[ "$(grep -c 'install --cask unwanted' "$STUB_LOG")" -eq 0 ]]
    grep -qx "install --cask wanted" "$STUB_LOG"
    grep -qx "install --cask first" "$STUB_LOG"
}

@test "the dry run names the skipped apps from the settings file" {
    [[ "$OSTYPE" == darwin* ]] || skip "macOS only"
    echo 'HOMEBREW_BUNDLE_CASK_SKIP="utm corretto"' > "${HOME}/.config/ns-bootstrap/settings"
    run bash -c '"$1/install/bootstrap.sh" --profile minimal --dry-run < /dev/null 2>&1' _ "$ROOT"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Except (HOMEBREW_BUNDLE_CASK_SKIP): utm corretto"* ]]
}

@test "bootstrap passes the setting to brew bundle before it runs" {
    skip_line="$(grep -n 'export HOMEBREW_BUNDLE_CASK_SKIP' "${ROOT}/install/bootstrap.sh" | cut -d: -f1)"
    bundle_line="$(grep -n 'brew bundle --file="\$BREWFILE" --verbose; then' "${ROOT}/install/bootstrap.sh" | cut -d: -f1)"
    [[ -n "$skip_line" && -n "$bundle_line" && "$skip_line" -lt "$bundle_line" ]]
}
