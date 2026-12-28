#!/usr/bin/env bash
# Dotfile helpers for bootstrap.sh. Source after common.sh (needs log_info).
#
# symlink_file SRC DEST: point DEST at SRC, moving any real file at DEST into
# BACKUP_DIR first. The caller sets BACKUP_DIR, BACKUP_CREATED (false) and
# LINKS_CHANGED (0); this updates the last two.
# shellcheck disable=SC2034  # BACKUP_CREATED and LINKS_CHANGED are read by the caller

symlink_file() {
    local src="$1"
    local dest="$2"

    # Skip if symlink already points to correct target
    if [[ -L "$dest" ]] && [[ "$(readlink "$dest")" == "$src" ]]; then
        log_info "Already linked: ${dest} -> ${src}"
        return 0
    fi

    if [[ -e "$dest" ]] && [[ ! -L "$dest" ]]; then
        if [[ "$BACKUP_CREATED" == false ]]; then
            mkdir -p "$BACKUP_DIR"
            BACKUP_CREATED=true
            log_info "Backup directory: ${BACKUP_DIR}"
        fi
        local backup_name
        backup_name=$(basename "$dest")
        log_info "Backing up existing ${dest} -> ${BACKUP_DIR}/${backup_name}"
        mv "$dest" "${BACKUP_DIR}/${backup_name}"
    fi

    if [[ -L "$dest" ]]; then
        rm "$dest"
    fi

    ln -s "$src" "$dest"
    LINKS_CHANGED=$((LINKS_CHANGED + 1))
    log_info "Linked: ${dest} -> ${src}"
}

# --- Admin mode: nothing loaded from another account's folder --------------
#
# In a two-account setup the clone belongs to the daily account, so a link into
# it lets anything running as the daily account run code as the admin. Admin
# mode copies what the shell loads to ADMIN_COPY, a folder the admin owns, and
# everything is linked into that copy instead.

owned_by_another() {       # DIR: true if DIR belongs to another account
    local owner
    owner="$(stat -c %u "$1" 2>/dev/null || stat -f %u "$1" 2>/dev/null)" || return 1
    [[ "$owner" != "$(id -u)" ]]
}

# Print each PATH under HOME that leads out of HOME, or to a file that another
# account (root aside) owns or that group or others can write. Fails if any does.
foreign_paths() {          # PATH...
    local p real home bad=0
    home="$(cd "$HOME" && pwd -P)"
    for p in "$@"; do
        p="${HOME}/${p}"
        [[ -e "$p" || -L "$p" ]] || continue
        if ! real="$(realpath "$p" 2>/dev/null)"; then
            echo "${p} -> $(readlink "$p") (dangling)"
            bad=1
        elif [[ "$real" != "${home}"/* ]]; then
            echo "${p} -> ${real} (outside your home)"
            bad=1
        elif [[ -n "$(find "$real" -maxdepth 0 \( ! -user "$(id -u)" ! -user 0 -o -perm -g+w -o -perm -o+w \))" ]]; then
            echo "${p}: another account owns it or can write to it"
            bad=1
        fi
    done
    return "$bad"
}

# Folders bootstrap writes through, and files a login shell, git, vim, tmux,
# npm or pip loads.
# shellcheck disable=SC2034  # read by the caller
ADMIN_FOLDERS=(.config .config/git .config/git/hooks .config/pip .config/atuin .config/mise .config/mise/conf.d .config/ns-bootstrap .local .local/share)
# shellcheck disable=SC2034
ADMIN_FILES=(.zshenv .zprofile .zshrc .zlogin .zshrc.local .oh-my-zsh .fzf.zsh .inputrc .vimrc .vim .tmux.conf .npmrc
    .gitconfig .gitignore_global .config/git/config .config/git/hooks .config/starship.toml .config/atuin/config.toml
    .config/pip/pip.conf .config/mise .config/mise/config.toml .config/mise/conf.d .config/ns-bootstrap/config .config/ns-bootstrap/settings .local/share/ns-bootstrap)

# Copy the parts of the clone at SRC that are used after bootstrap to DEST,
# writable by this account only. Prints what differs from the last copy, which
# moves to BACKUP_DIR.
install_admin_copy() {     # SRC DEST
    local src="$1" dest="$2" part tmp links
    mkdir -p "$(dirname "$dest")"
    tmp="$(mktemp -d "${dest}.XXXXXX")"
    for part in dotfiles install packages scripts secrets shell; do
        cp -R "${src}/${part}" "${tmp}/"
    done
    # A link would lead back out of the copy, to a file someone else may own.
    links="$(find "$tmp" -type l)"
    if [[ -n "$links" ]]; then
        log_error "The clone holds symlinks, which the admin copy must not follow:"
        echo "${links//"$tmp"/$src}"
        rm -rf "$tmp"
        return 1
    fi
    chmod -R go-w "$tmp"
    if [[ "$OSTYPE" == darwin* ]]; then chmod -RN "$tmp"; fi   # no inherited ACLs

    if [[ -L "$dest" ]]; then
        rm "$dest"
    elif [[ -d "$dest" ]]; then
        # Replaced even when the content matches: the comparison follows links
        # and ignores permissions, so either could have changed underneath.
        if diff -r "$dest" "$tmp" >/dev/null; then
            rm -rf "${dest:?}"
            mv "$tmp" "$dest"
            log_info "Admin copy already current: ${dest}"
            return 0
        fi
        log_info "Changed since the last admin copy:"
        diff -rq "$dest" "$tmp" | sed -e "s|${tmp}|${src}|g" -e 's/^/    /' || true
        if [[ "$BACKUP_CREATED" == false ]]; then
            mkdir -p "$BACKUP_DIR"
            BACKUP_CREATED=true
            log_info "Backup directory: ${BACKUP_DIR}"
        fi
        mv "$dest" "${BACKUP_DIR}/ns-bootstrap"
    fi
    mv "$tmp" "$dest"
    LINKS_CHANGED=$((LINKS_CHANGED + 1))
    log_info "Copied ${src} -> ${dest}"
}

# Remove update agents in DIR whose script is outside this account's home: an
# agent from an earlier run still points into the daily account's clone.
remove_foreign_agents() {  # DIR
    local plist script label
    for plist in "$1"/com.*.update-daily.plist "$1"/com.*.update-interactive.plist; do
        [[ -f "$plist" ]] || continue
        script="$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:1' "$plist" 2>/dev/null || true)"
        # By the script's real folder: a path can start with this home and still
        # lead through a link to the clone.
        [[ "$(cd "$(dirname "$script")" 2>/dev/null && pwd -P)" == "$(cd "$HOME" && pwd -P)"/* && ! -L "$script" ]] && continue
        label="$(basename "$plist" .plist)"
        launchctl bootout "gui/$(id -u)/${label}" 2>/dev/null || true
        rm -f "$plist"
        log_info "Removed update agent ${label}: it ran ${script:-an unknown script}"
    done
}

# --- Work profile: files on a company Mac stay where they are -------------
#
# ~/.zshrc and ~/.zprofile get one marked block at the top that sources
# ns-bootstrap's version; the lines already there run after it, so where both
# set something, theirs wins. Deleting the block undoes it. Other dotfiles are
# linked only where none exists yet, and npm and pip configs are copied in, so
# a tool that edits them edits your file, not the repo.

NS_BLOCK_BEGIN='# >>> ns-bootstrap >>>'
NS_BLOCK_END='# <<< ns-bootstrap <<<'

_ns_block() {          # SRC: the block that sources SRC
    printf '%s\n' "$NS_BLOCK_BEGIN" \
        "# Added by ns-bootstrap. Lines after this block run later, so they win." \
        "[[ -f \"$1\" ]] && source \"$1\"" \
        "$NS_BLOCK_END"
}

_ns_backup_copy() {    # FILE: copy FILE into this run's BACKUP_DIR
    if [[ "$BACKUP_CREATED" == false ]]; then
        mkdir -p "$BACKUP_DIR"
        BACKUP_CREATED=true
        log_info "Backup directory: ${BACKUP_DIR}"
    fi
    cp -p "$1" "${BACKUP_DIR}/$(basename "$1")"
    log_info "Backed up ${1} -> ${BACKUP_DIR}/$(basename "$1")"
}

# What source_block would do to DEST: create, insert, update, current,
# replace-link (DEST is ns-bootstrap's own symlink to SRC) or skip-link.
source_block_action() {    # DEST SRC
    local dest="$1" src="$2"
    if [[ -L "$dest" ]]; then
        [[ "$(readlink "$dest")" == "$src" ]] && echo replace-link || echo skip-link
    elif [[ ! -e "$dest" ]]; then
        echo create
    elif ! grep -qxF "$NS_BLOCK_BEGIN" "$dest"; then
        echo insert
    elif [[ "$(sed -n "\|^${NS_BLOCK_BEGIN}\$|,\|^${NS_BLOCK_END}\$|p" "$dest")" == "$(_ns_block "$src")" ]]; then
        echo current
    else
        echo update
    fi
}

source_block() {           # DEST SRC
    local dest="$1" src="$2" action tmp
    action="$(source_block_action "$dest" "$src")"
    case "$action" in
        current)
            log_info "Already sourced: ${dest} -> ${src}"
            return 0 ;;
        skip-link)
            log_warn "${dest} is a symlink to $(readlink "$dest"); left alone. To use ns-bootstrap's shell setup, add to its top:"
            _ns_block "$src" | sed 's/^/    /'
            return 0 ;;
    esac
    tmp="$(mktemp "${dest}.ns-bootstrap.XXXXXX")"
    case "$action" in
        create|replace-link)
            _ns_block "$src" > "$tmp" ;;
        insert)
            _ns_backup_copy "$dest"
            { _ns_block "$src"; echo ""; cat "$dest"; } > "$tmp" ;;
        update)
            _ns_backup_copy "$dest"
            # The block goes in through the environment: macOS awk refuses a
            # newline in a -v value.
            NS_BLOCK="$(_ns_block "$src")" awk -v begin="$NS_BLOCK_BEGIN" -v end="$NS_BLOCK_END" '
                $0 == begin { print ENVIRON["NS_BLOCK"]; skip = 1; next }
                skip && $0 == end { skip = 0; next }
                !skip { print }' "$dest" > "$tmp" ;;
    esac
    if [[ "$action" == replace-link ]]; then
        rm "$dest"
    fi
    if [[ -f "$dest" ]]; then
        cat "$tmp" > "$dest"    # rewrite in place: keeps the file's owner and mode
        rm -f "$tmp"
    else
        mv "$tmp" "$dest"
    fi
    LINKS_CHANGED=$((LINKS_CHANGED + 1))
    log_info "Sourced from ${dest} (${action}): ${src}"
}

# DEST stays if it is a file of your own; otherwise it is linked as usual.
keep_or_link() {           # SRC DEST
    if [[ -e "$2" && ! -L "$2" ]]; then
        log_info "Keeping your ${2}"
    else
        symlink_file "$1" "$2"
    fi
}

# DEST stays if it exists; otherwise SRC is copied in as a file you own.
# ns-bootstrap's own old symlink to SRC is replaced by the copy.
keep_or_copy() {           # SRC DEST
    if [[ -L "$2" && "$(readlink "$2")" == "$1" ]]; then
        rm "$2"
    fi
    if [[ -e "$2" || -L "$2" ]]; then
        log_info "Keeping your ${2}"
    else
        mkdir -p "$(dirname "$2")"
        cp "$1" "$2"
        LINKS_CHANGED=$((LINKS_CHANGED + 1))
        log_info "Copied ${1} -> ${2} (yours to edit)"
    fi
}

# --- Conflict report ------------------------------------------------------

# Variable and alias names a shell file sets: "var NAME" or "alias NAME".
# Variables count when exported, or assigned at the top level (not indented,
# so not a function's own). Search paths are left out: they add up rather
# than replace each other.
shell_names() {            # FILE...
    sed -nE \
        -e 's/^[[:space:]]*export[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)=.*/var \1/p' \
        -e 's/^([A-Za-z_][A-Za-z0-9_]*)\+?=.*/var \1/p' \
        -e 's/^[[:space:]]*alias[[:space:]]+(-[a-zA-Z]+[[:space:]]+)*([^=[:space:]]+)=.*/alias \2/p' \
        "$@" 2>/dev/null \
        | grep -vxE 'var (PATH|path|FPATH|fpath|MANPATH|manpath|INFOPATH|cdpath|CDPATH)' \
        | LC_ALL=C sort -u
}

# Names set both by ns-bootstrap's shell files and by files already on this
# Mac, one per line: "NAME<TAB>FILE<TAB>WINNER". zsh reads, in order:
# /etc/zshenv, ~/.zshenv, /etc/zprofile, ~/.zprofile (ns-bootstrap's block
# first), /etc/zshrc, ~/.zshrc (block first). The later setting wins.
work_conflicts() {         # ROOT HOME [ETC]
    local root="$1" home="$2" etc="${3:-/etc}" tmp entry file shown order ours name kind
    tmp="$(mktemp -d)"
    shell_names "${root}/dotfiles/shell/.zprofile" > "${tmp}/profile"
    shell_names "${root}/dotfiles/shell/.zshrc" "${root}"/shell/*.sh "${root}"/shell/aliases/*.sh \
        "${root}"/shell/functions/*.sh "${root}"/shell/platform/macos/*.sh > "${tmp}/rc"
    LC_ALL=C sort -u "${tmp}/profile" "${tmp}/rc" > "${tmp}/ours"
    # file and its place in zsh's order; ns-bootstrap's .zprofile is 4, .zshrc 7
    for entry in "${etc}/zshenv:1" "${home}/.zshenv:2" "${etc}/zprofile:3" "${home}/.zprofile:5" \
                 "${etc}/zshrc:6" "${home}/.zshrc:8"; do
        file="${entry%:*}" order="${entry##*:}"
        [[ -f "$file" ]] || continue
        # ns-bootstrap's own symlink from an earlier run is not someone else's file
        [[ -L "$file" && "$(readlink "$file")" == "${root}"/* ]] && continue
        shown="${file/#"$home"/\~}"
        shell_names "$file" | LC_ALL=C comm -12 - "${tmp}/ours" | while read -r kind name; do
            if grep -qxF "${kind} ${name}" "${tmp}/rc"; then ours=7; else ours=4; fi
            [[ "$kind" == alias ]] && name="alias ${name}"
            if [[ "$order" -gt "$ours" ]]; then
                printf '%s\t%s\t%s\n' "$name" "$shown" theirs
            else
                printf '%s\t%s\t%s\n' "$name" "$shown" ns-bootstrap
            fi
        done
    done
    rm -rf "$tmp"
}
