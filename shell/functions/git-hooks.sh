#!/usr/bin/env bash
# install-repo-hooks: install a repository's own pre-commit hooks while a
# global core.hooksPath is set. pre-commit and prek both refuse then, since git
# runs the global hooks instead of the repository's; ns-bootstrap's global
# hooks run the repository's own when ns-bootstrap.chainRepoHooks is true.

install-repo-hooks() {
    local root scope n
    if ! root=$(git rev-parse --show-toplevel 2>/dev/null); then
        echo "install-repo-hooks: not in a git repository" >&2
        return 1
    fi
    if [[ ! -f "${root}/.pre-commit-config.yaml" && ! -f "${root}/.pre-commit-config.yml" ]]; then
        echo "install-repo-hooks: no .pre-commit-config.yaml in ${root}; nothing to install" >&2
        return 1
    fi

    scope=$(git config --show-scope --get core.hooksPath 2>/dev/null | cut -f1)

    # A mise shim answers to command -v even where no version is pinned, so
    # check that prek actually runs here.
    if prek --version >/dev/null 2>&1; then
        if [[ "$scope" == global || "$scope" == system ]]; then
            prek install --force "$@" || return
        else
            prek install "$@" || return
        fi
    elif command -v pre-commit >/dev/null 2>&1; then
        # pre-commit has no override, so hide core.hooksPath from this one
        # command, adding to any GIT_CONFIG_* entries already set.
        n=${GIT_CONFIG_COUNT:-0}
        env "GIT_CONFIG_COUNT=$((n + 1))" "GIT_CONFIG_KEY_${n}=core.hooksPath" "GIT_CONFIG_VALUE_${n}=" \
            pre-commit install "$@" || return
    else
        echo "install-repo-hooks: neither prek nor pre-commit is available here" >&2
        return 1
    fi

    if [[ "$scope" == global || "$scope" == system ]] \
        && [[ "$(git config --type=bool --get ns-bootstrap.chainRepoHooks 2>/dev/null)" != true ]]; then
        echo "install-repo-hooks: git runs only the hooks in $(git config --get core.hooksPath)." >&2
        echo "  If they are ns-bootstrap's, have them run this repository's too:" >&2
        echo "  git config --global ns-bootstrap.chainRepoHooks true" >&2
    fi
}
