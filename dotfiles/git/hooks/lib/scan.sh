#!/usr/bin/env bash
# Shared helper: the gitleaks scan for pre-commit and pre-push. Installed by ns-bootstrap.
#
# gitleaks (8.30.1) exits 0 when the git it runs fails or prints an unexpected
# warning: it reports "0 commits scanned" and "no leaks found". So an exit of 0
# counts only when it reported no error. Otherwise the added lines are read with
# git here and scanned from stdin; there a file's path is unknown, so path rules
# in .gitleaks.toml do not apply.
#
# gitleaks skips files git takes for binary (gitleaks#2337), which includes
# UTF-16 text, so scan_binary reads the text in those.
#
# Not looked at: compressed files, commit and tag messages, file names, text
# files with an extension gitleaks skips (.bin), and whatever a repository's own
# .gitleaks.toml or a gitleaks:allow comment lets by.

# scan_binary GIT_COMMAND...: the text in the files that command calls binary.
# Returns as scan_secrets does.
scan_binary() {
    local entry last="" rc
    local -a paths=() batch codes
    while IFS= read -r -d '' entry; do
        last=$entry
        # git log puts a newline before the first entry of a commit
        case ${entry#$'\n'} in $'-\t-\t'*) paths+=(":(top,literal)${entry#*$'-\t-\t'}") ;; esac
    done < <("$@" --no-ext-diff --no-color --no-renames --numstat -z && printf 'done\0')
    [ "$last" = "done" ] || return 2
    while [ "${#paths[@]}" -gt 0 ]; do              # in batches: a command line has a limit
        batch=("${paths[@]:0:200}"); paths=("${paths[@]:200}")
        # Without its NULs, UTF-16 is plain text. Other bytes end a line, and
        # short runs are dropped, which leaves little of an image to scan.
        "$@" --no-ext-diff --no-color --no-renames -p --text -U0 -- "${batch[@]}" \
            | LC_ALL=C tr -d '\000' | LC_ALL=C sed -n 's/^+//p' \
            | LC_ALL=C tr -cs '[:print:]\t\n' '\n' | LC_ALL=C awk 'length >= 12' \
            | gitleaks stdin --no-banner --no-color --redact --log-level error -v --exit-code 9 >&2
        codes=("${PIPESTATUS[@]}"); rc=${codes[5]}
        if [ "$rc" -eq 9 ]; then
            echo "in a file git treats as binary, one of:" >&2
            printf '  %s\n' "${batch[@]#:(top,literal)}" | sort -u | head -20 >&2
            return 1
        fi
        [ "${codes[*]}" = "0 0 0 0 0 0" ] || return 2
    done
}

# scan_secrets staged | scan_secrets commits LOG_OPTS | scan_secrets blob SHA
# Returns 0 clean, 1 a secret was found (shown, redacted), 2 could not scan (reason shown).
scan_secrets() {
    local errors rc
    if [ "$1" = blob ]; then
        git cat-file blob "$2" | gitleaks stdin --no-banner --no-color --redact --log-level error -v --exit-code 9 >&2
        case "${PIPESTATUS[*]}" in "0 0") return 0 ;; "0 9") return 1 ;; *) return 2 ;; esac
    fi
    local -a scan=(gitleaks protect --staged) read_git=(git diff --cached)
    if [ "$1" = commits ]; then
        # remerge (git 2.35+) shows what a merge commit holds beyond the merge itself.
        set -- commits "--diff-merges=remerge --no-textconv $2"
        scan=(gitleaks detect --log-opts="$2")
        # shellcheck disable=SC2206  # LOG_OPTS is several arguments
        read_git=(git log --format= $2)
    fi
    # gitleaks runs git without --no-color (gitleaks#2281), and coloured output
    # parses to nothing: force colour off for its git, after any -c already given.
    # log.showRoot=false would hide a repository's first commit, and a low
    # core.bigFileThreshold makes ordinary files binary.
    local forced="'color.ui'='never' 'color.diff'='never' 'log.showRoot'='true' 'core.bigFileThreshold'='512m'"
    local -x GIT_CONFIG_PARAMETERS="${GIT_CONFIG_PARAMETERS:+$GIT_CONFIG_PARAMETERS }$forced"
    # Read .gitattributes from an empty tree: "binary", "-diff" and textconv hide lines.
    local -x GIT_ATTR_SOURCE
    GIT_ATTR_SOURCE=$(git hash-object -t tree /dev/null)
    { errors=$("${scan[@]}" --no-banner --no-color --redact --log-level error -v 2>&1 >&3); } 3>&2
    rc=$?
    if [ -z "$errors" ] && [ "$rc" -eq 1 ]; then return 1; fi
    if [ -z "$errors" ] && [ "$rc" -eq 0 ]; then scan_binary "${read_git[@]}"; return; fi
    [ "$rc" -eq 0 ] || printf '%s\n' "$errors" >&2

    # Exit 9 marks a finding, so that git failing (128) is not taken for one.
    "${read_git[@]}" --no-ext-diff --no-color -p -U0 | LC_ALL=C sed -n 's/^+//p' \
        | gitleaks stdin --no-banner --no-color --redact --log-level error -v --exit-code 9 >&2
    local -a codes=("${PIPESTATUS[@]}")
    [ "${codes[2]}" -ne 9 ] || return 1
    if [ "${codes[*]}" = "0 0 0" ]; then scan_binary "${read_git[@]}"; return; fi
    printf '%s\n' "$errors" >&2
    return 2
}
