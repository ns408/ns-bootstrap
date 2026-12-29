#!/usr/bin/env bats
# Admin mode: the admin of a two-account Mac gets copies it owns, and nothing
# it loads comes from the clone, which the daily account can edit. Real
# bootstrap.sh runs against a throwaway HOME.

setup() {
    ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    TEST_HOME="$(cd "$(mktemp -d)" && pwd -P)"
    COPY="${TEST_HOME}/.local/share/ns-bootstrap"
    mkdir -p "${TEST_HOME}/stubs"
    # Never the real launchd.
    printf '#!/bin/sh\nexit 0\n' > "${TEST_HOME}/stubs/launchctl"
    chmod 755 "${TEST_HOME}/stubs/launchctl"
}

teardown() {
    rm -rf "$TEST_HOME"
}

bootstrap() {
    run env -u NONINTERACTIVE -u NS_BOOTSTRAP_DIR HOME="$TEST_HOME" GIT_CONFIG_NOSYSTEM=1 \
        NS_BOOTSTRAP_DAEMON_PLIST="${TEST_HOME}/daemon.plist" \
        PATH="${TEST_HOME}/stubs:${PATH}" "${ROOT}/install/bootstrap.sh" "$@" < /dev/null
}

# Make every file look as if another account owned it, to the owner check only.
other_owner() {
    printf '#!/bin/sh\ncase "$*" in *%%u*) echo 99999 ;; *) exec /usr/bin/stat "$@" ;; esac\n' > "${TEST_HOME}/stubs/stat"
}

# Fails, naming them, if any link under the test home leads outside it.
no_outside_links() {
    local l links bad=0
    links="$(find "$TEST_HOME" -type l)"
    [[ -n "$links" ]] || { echo "no links found at all"; return 1; }
    while IFS= read -r l; do
        [[ "$(readlink "$l")" == "${TEST_HOME}"/* ]] || { echo "outside: $l -> $(readlink "$l")"; bad=1; }
    done <<< "$links"
    return "$bad"
}

@test "--admin --relink replaces links into the clone with links to an own copy" {
    bootstrap --relink
    [[ "$(readlink "${TEST_HOME}/.zshrc")" == "${ROOT}/dotfiles/shell/.zshrc" ]]
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    [[ "$(readlink "${TEST_HOME}/.zshrc")" == "${COPY}/dotfiles/shell/.zshrc" ]]
    [[ "$(readlink "${TEST_HOME}/.config/pip/pip.conf")" == "${COPY}/dotfiles/pip/pip.conf" ]]
    [[ "$(readlink "${TEST_HOME}/.config/atuin/config.toml")" == "${COPY}/dotfiles/atuin/config.toml" ]]
    no_outside_links
    grep -qxF "NS_BOOTSTRAP_DIR=\"${COPY}\"" "${TEST_HOME}/.config/ns-bootstrap/config"
}

@test "a group-writable clone with an access list gives a private copy" {
    source "${ROOT}/install/lib/common.sh"
    source "${ROOT}/install/lib/dotfiles.sh"
    LINKS_CHANGED=0
    local src="${TEST_HOME}/clone" d
    umask 000
    for d in dotfiles install packages scripts secrets shell; do mkdir -p "${src}/${d}"; echo x > "${src}/${d}/f"; done
    mkdir -p "$(dirname "$COPY")"
    if [[ "$OSTYPE" == darwin* ]]; then
        chmod +a "everyone allow write,add_file,file_inherit,directory_inherit" "$(dirname "$COPY")"
    fi
    install_admin_copy "$src" "$COPY"
    [[ -f "${COPY}/shell/f" ]]
    [[ -z "$(find "$COPY" -perm -g+w -o -perm -o+w)" ]]
    if [[ "$OSTYPE" == darwin* ]]; then
        run ls -leR "$COPY"
        [[ "$output" != *everyone* ]]
    fi
}

@test "the git hooks path is the admin's own" {
    bootstrap --relink
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    [[ "$(HOME="$TEST_HOME" git config --global core.hooksPath)" == "${TEST_HOME}/.config/git/hooks" ]]
    [[ ! -L "${TEST_HOME}/.config/git/hooks" ]]
}

leftover_link() {   # FILE: a link to a file outside the home must fail the run
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    ln -sf /etc/hosts "${TEST_HOME}/$1"
    bootstrap --admin --relink
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Not finished"*"${TEST_HOME}/$1 -> "* ]]
}

@test "a leftover link at ~/.zshrc.local fails the run and is named" { leftover_link .zshrc.local; }
@test "a leftover link at ~/.zshenv fails the run and is named" { leftover_link .zshenv; }

linked_folder() {   # FOLDER: refused before anything is written
    mkdir -p "$(dirname "${TEST_HOME}/$1")"
    OUTSIDE="$(cd "$(mktemp -d)" && pwd -P)"
    ln -s "$OUTSIDE" "${TEST_HOME}/$1"
    bootstrap --admin --relink
    local left; left="$(ls -A "$OUTSIDE")"
    rmdir "$OUTSIDE" || true
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Nothing was changed"* ]]
    [[ -z "$left" ]]
    [[ ! -e "${TEST_HOME}/.zshrc" ]]
}

@test "a linked ~/.config/git/hooks is refused" { linked_folder .config/git/hooks; }
@test "a linked ~/.config/pip is refused" { linked_folder .config/pip; }
@test "a linked ~/.config/ns-bootstrap is refused" { linked_folder .config/ns-bootstrap; }
@test "a linked ~/.local/share is refused" { linked_folder .local/share; }

@test "every line that sets NS_BOOTSTRAP_DIR is updated, exported or not" {
    mkdir -p "${TEST_HOME}/.config/ns-bootstrap"
    printf '# a\nNS_BOOTSTRAP_DIR="%s"\n# b\n  export NS_BOOTSTRAP_DIR=%s\nOTHER=1\n' "$ROOT" "$ROOT" \
        > "${TEST_HOME}/.config/ns-bootstrap/config"
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    [[ "$(grep -c "NS_BOOTSTRAP_DIR=\"${COPY}\"" "${TEST_HOME}/.config/ns-bootstrap/config")" -eq 2 ]]
    grep -qx OTHER=1 "${TEST_HOME}/.config/ns-bootstrap/config"
}

@test "a later run without --admin stays in admin mode" {
    bootstrap --admin --relink
    bootstrap --relink
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"has its own copy"* ]]
    no_outside_links
}

@test "a link or loose permission planted in the copy is gone after a run" {
    bootstrap --admin --relink
    ln -sf "${ROOT}/shell/loader.sh" "${COPY}/shell/loader.sh"
    chmod o+w "${COPY}/shell/functions/aws.sh"
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    [[ ! -L "${COPY}/shell/loader.sh" ]]
    [[ -z "$(find "$COPY" -perm -o+w)" ]]
}

@test "an installed daemon that runs another script is reported" {
    echo "<string>${ROOT}/scripts/scheduled-update-daily.sh</string>" > "${TEST_HOME}/daemon.plist"
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"LaunchDaemon runs another script"* ]]
}

@test "the clone is dropped from the admin's git safe.directory, other entries kept" {
    bootstrap --relink
    HOME="$TEST_HOME" git config --global --add safe.directory /somewhere/else
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    [[ "$(HOME="$TEST_HOME" git config --global --get-all safe.directory)" == /somewhere/else ]]
}

@test "a second run changes nothing; an edited copy is refreshed and backed up" {
    bootstrap --admin --relink
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Admin copy already current"* ]]
    [[ ! -e "${TEST_HOME}/.dotfiles-backup" ]]
    echo "# mine" >> "${COPY}/dotfiles/shell/.zshrc"
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    [[ "$output" == *".zshrc"*"differ"* ]]
    cmp "${ROOT}/dotfiles/shell/.zshrc" "${COPY}/dotfiles/shell/.zshrc"
    grep -qx "# mine" "${TEST_HOME}"/.dotfiles-backup/*/ns-bootstrap/dotfiles/shell/.zshrc
}

@test "a clone holding a symlink is refused, and the last copy stays" {
    source "${ROOT}/install/lib/common.sh"
    source "${ROOT}/install/lib/dotfiles.sh"
    local src="${TEST_HOME}/clone"
    mkdir -p "${src}"/{dotfiles,install,packages,scripts,secrets,shell} "$COPY"
    echo old > "${COPY}/marker"
    ln -s /etc/hosts "${src}/shell/evil.sh"
    run install_admin_copy "$src" "$COPY"
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"${src}/shell/evil.sh"* ]]
    grep -qx old "${COPY}/marker"
    [[ "$(find "${TEST_HOME}/.local/share" -mindepth 1 -maxdepth 1 | wc -l)" -eq 1 ]]
}

@test "a macOS admin gets admin mode by itself when the clone is another account's" {
    [[ "$OSTYPE" == darwin* ]] || skip "two-account setups are macOS only"
    other_owner
    printf '#!/bin/sh\nexit 0\n' > "${TEST_HOME}/stubs/dseditgroup"
    chmod 755 "${TEST_HOME}"/stubs/*
    bootstrap --relink
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Admin mode: ${ROOT} belongs to another account"* ]]
    no_outside_links
}

@test "a non-admin account still links into the clone" {
    [[ "$OSTYPE" == darwin* ]] || skip "two-account setups are macOS only"
    other_owner
    printf '#!/bin/sh\nexit 67\n' > "${TEST_HOME}/stubs/dseditgroup"
    chmod 755 "${TEST_HOME}"/stubs/*
    bootstrap --relink
    [[ "$status" -eq 0 ]]
    [[ "$(readlink "${TEST_HOME}/.zshrc")" == "${ROOT}/dotfiles/shell/.zshrc" ]]
}

@test "an update agent that runs the clone's script is removed; an own one stays" {
    [[ "$OSTYPE" == darwin* ]] || skip "launchd is macOS only"
    local dir="${TEST_HOME}/Library/LaunchAgents" n
    mkdir -p "$dir"
    for n in old own; do
        /usr/libexec/PlistBuddy -c 'Add :ProgramArguments array' -c 'Add :ProgramArguments:0 string /bin/bash' \
            "${dir}/com.${n}.update-daily.plist" > /dev/null
    done
    /usr/libexec/PlistBuddy -c "Add :ProgramArguments:1 string ${ROOT}/scripts/x.sh" "${dir}/com.old.update-daily.plist"
    mkdir -p "${TEST_HOME}/own"
    /usr/libexec/PlistBuddy -c "Add :ProgramArguments:1 string ${TEST_HOME}/own/x.sh" "${dir}/com.own.update-daily.plist"
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    [[ ! -e "${dir}/com.old.update-daily.plist" ]]
    [[ -e "${dir}/com.own.update-daily.plist" ]]
}

@test "--admin is refused with the work profile" {
    [[ "$OSTYPE" == darwin* ]] || skip "the work profile is macOS only"
    bootstrap --admin --profile work --dry-run
    [[ "$status" -eq 2 ]]
    [[ "$output" == *"--admin does not combine with the work profile"* ]]
}

@test "--admin --dry-run names the copy and writes nothing" {
    bootstrap --admin --relink --dry-run
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Would copy: ${ROOT} -> ${COPY}"* ]]
    [[ ! -e "$COPY" ]]
}

@test "a login shell in admin mode sources nothing from the clone" {
    [[ "$OSTYPE" == darwin* ]] || skip "checks the macOS startup files"
    bootstrap --admin --relink
    [[ "$status" -eq 0 ]]
    mkdir -p "${TEST_HOME}/.oh-my-zsh" "${TEST_HOME}/.cache/ns-bootstrap"
    : > "${TEST_HOME}/.oh-my-zsh/oh-my-zsh.sh"
    # Pins already applied, so the shell does not go and fetch them.
    cp "${COPY}/packages/git-pins" "${TEST_HOME}/.cache/ns-bootstrap/git-pins.applied"
    run env -i HOME="$TEST_HOME" USER=test TERM=dumb PATH=/usr/bin:/bin zsh -o SOURCE_TRACE -lic exit
    [[ "$output" == *"<sourcetrace>"* ]]
    [[ "$output" == *"${TEST_HOME}/.zshrc:"* ]]
    [[ "$output" == *"${COPY}/shell/loader.sh"* ]]
    [[ "$output" != *"${ROOT}/"* ]]
}

@test "a mise config linked from elsewhere stops admin mode" {
    mkdir -p "${TEST_HOME}/.config/mise" "${BATS_TEST_TMPDIR}/o"
    echo '[settings]' > "${BATS_TEST_TMPDIR}/o/c.toml"
    ln -s "${BATS_TEST_TMPDIR}/o/c.toml" "${TEST_HOME}/.config/mise/config.toml"
    bootstrap --admin --relink
    [[ "$status" -ne 0 ]]
    [[ "$output" == *".config/mise/config.toml"* ]]
}

@test "admin mode refuses a Brewfile others can write, and takes a private one" {
    mkdir -p "${TEST_HOME}/.config/ns-bootstrap"
    echo 'brew "jq"' > "${TEST_HOME}/own.Brewfile"; chmod 666 "${TEST_HOME}/own.Brewfile"
    echo 'NS_BOOTSTRAP_BREWFILE_LOCAL=~/own.Brewfile' > "${TEST_HOME}/.config/ns-bootstrap/settings"
    bootstrap --admin --profile minimal --dry-run
    [[ "$status" -eq 2 && "$output" == *"another account can change"* ]]
    chmod 600 "${TEST_HOME}/own.Brewfile"
    bootstrap --admin --profile minimal --dry-run
    [[ "$status" -eq 0 ]]
}
