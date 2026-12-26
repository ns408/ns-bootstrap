#!/usr/bin/env bash
# Shared helper: the gitleaks scan for pre-commit and pre-push. Installed by ns-bootstrap.
#
# gitleaks (8.30.1) exits 0 when the git it runs fails or prints an unexpected
# warning: it reports "0 commits scanned" and "no leaks found". So an exit of 0
# counts only when it reported no error. Otherwise the added lines are read with
# git here and scanned from stdin; there a file's path is unknown, so path rules
# in .gitleaks.toml do not apply.

# scan_secrets staged | scan_secrets commits LOG_OPTS
# Returns 0 clean, 1 a secret was found (shown, redacted), 2 could not scan (reason shown).
scan_secrets() {
    local errors rc
    local -a scan=(gitleaks protect --staged) read_git=(git diff --cached)
    if [ "$1" = commits ]; then
        scan=(gitleaks detect --log-opts="$2")
        # shellcheck disable=SC2206  # LOG_OPTS is several arguments
        read_git=(git log -p $2)
    fi
    # gitleaks runs git without --no-color (gitleaks#2281), and coloured output
    # parses to nothing: force colour off for its git, after any -c already given.
    local nocolor="'color.ui'='never' 'color.diff'='never'"
    { errors=$(GIT_CONFIG_PARAMETERS="${GIT_CONFIG_PARAMETERS:+$GIT_CONFIG_PARAMETERS }$nocolor" \
        "${scan[@]}" --no-banner --no-color --redact --log-level error -v 2>&1 >&3); } 3>&2
    rc=$?
    if [ -z "$errors" ] && [ "$rc" -le 1 ]; then return "$rc"; fi
    [ "$rc" -eq 0 ] || printf '%s\n' "$errors" >&2

    # Exit 9 marks a finding, so that git failing (128) is not taken for one.
    "${read_git[@]}" --no-ext-diff --no-color -U0 | LC_ALL=C sed -n 's/^+//p' \
        | gitleaks stdin --no-banner --no-color --redact --log-level error -v --exit-code 9 >&2
    local -a codes=("${PIPESTATUS[@]}")
    [ "${codes[2]}" -ne 9 ] || return 1
    [ "${codes[*]}" != "0 0 0" ] || return 0
    printf '%s\n' "$errors" >&2
    return 2
}
