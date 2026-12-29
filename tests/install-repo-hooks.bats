#!/usr/bin/env bats
# Tests for install-repo-hooks (shell/functions/git-hooks.sh): installing a
# repository's own pre-commit hooks while a global core.hooksPath is set.

setup() {
    TEST_HOME=$(mktemp -d)
    STUBS="${TEST_HOME}/stubs"
    STUB_LOG="${TEST_HOME}/stub.log"
    REPO="${TEST_HOME}/repo"
    mkdir -p "$STUBS" "${TEST_HOME}/global-hooks" "$REPO"
    export HOME="$TEST_HOME" STUB_LOG
    unset XDG_CONFIG_HOME GIT_CONFIG_COUNT
    export GIT_CONFIG_NOSYSTEM=1
    git config --global core.hooksPath "${TEST_HOME}/global-hooks"
    git -C "$REPO" init -q
    printf 'repos: []\n' > "${REPO}/.pre-commit-config.yaml"
    # Only the stubs, git and the system tools: no real prek or pre-commit.
    BASE_PATH="${STUBS}:$(dirname "$(command -v git)"):/usr/bin:/bin"
    source "${BATS_TEST_DIRNAME}/../shell/functions/git-hooks.sh"
}

teardown() {
    [[ -n "${TEST_HOME:-}" ]] && rm -rf "$TEST_HOME"
}

stub() {   # name; records its arguments and the git config it sees
    printf '#!/usr/bin/env bash\n[[ "$1" == --version ]] && exit 0\necho "%s $* hooksPath=[$(git config --get core.hooksPath)] user=[$(git config --get user.name)]" >> "$STUB_LOG"\n' \
        "$1" > "${STUBS}/$1"
    chmod 755 "${STUBS}/$1"
}

@test "prek installs with --force past a global core.hooksPath, passing arguments on" {
    stub prek
    stub pre-commit
    cd "$REPO"
    PATH="$BASE_PATH" run install-repo-hooks --hook-type pre-push
    [[ "$status" -eq 0 ]]
    [[ "$(cat "$STUB_LOG")" == "prek install --force --hook-type pre-push hooksPath=[${TEST_HOME}/global-hooks] user=[]" ]]
}

@test "without prek, pre-commit runs with core.hooksPath hidden, keeping other GIT_CONFIG entries" {
    stub pre-commit
    cd "$REPO"
    PATH="$BASE_PATH" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=kept \
        run install-repo-hooks
    [[ "$status" -eq 0 ]]
    [[ "$(cat "$STUB_LOG")" == "pre-commit install hooksPath=[] user=[kept]" ]]
}

@test "real pre-commit installs into the repository's own hooks, not the global ones" {
    command -v pre-commit >/dev/null 2>&1 || skip "pre-commit not installed"
    cd "$REPO"
    PATH="$(dirname "$(command -v pre-commit)"):${BASE_PATH}" run install-repo-hooks
    [[ "$status" -eq 0 ]]
    [[ -x "${REPO}/.git/hooks/pre-commit" ]]
    [[ -z "$(ls -A "${TEST_HOME}/global-hooks")" ]]
}

@test "warns when the global hooks won't run the repository's, and not once they do" {
    stub prek
    cd "$REPO"
    PATH="$BASE_PATH" run install-repo-hooks
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"git config --global ns-bootstrap.chainRepoHooks true"* ]]
    git config --global ns-bootstrap.chainRepoHooks true
    PATH="$BASE_PATH" run install-repo-hooks
    [[ "$status" -eq 0 ]]
    [[ "$output" != *chainRepoHooks* ]]
}

@test "a repository without a pre-commit config is refused, with nothing installed" {
    stub prek
    rm "${REPO}/.pre-commit-config.yaml"
    cd "$REPO"
    PATH="$BASE_PATH" run install-repo-hooks
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"no .pre-commit-config.yaml"* ]]
    [[ ! -e "$STUB_LOG" ]]
}
