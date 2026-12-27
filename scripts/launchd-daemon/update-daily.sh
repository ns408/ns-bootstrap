#!/bin/bash
# Daily Homebrew update for the LaunchDaemon: formulae, and casks too unless
# NS_BOOTSTRAP_DAILY_SCOPE=formulae. No sudo, no interaction.
#
# Installed root-owned in /Library/Application Support/ns-bootstrap/ and run
# as the Homebrew owner. It must source nothing from the repository: the daily
# account can edit the repository, so anything read from there as code would
# run as the admin. Hence the copy of the settings lookup below, which
# tests/daemon-update.bats holds to install/lib/settings.sh.
#
# Runs under macOS's own Bash 3.2, so no Homebrew file is needed to start.
set -euo pipefail

SETTINGS_FILE="${HOME}/.config/ns-bootstrap/settings"
PROFILE_FILE="${HOME}/.config/ns-bootstrap/profile"
LOG_DIR="${HOME}/.local/log"

# KEY PERSONAL_DEFAULT WORK_DEFAULT: the environment, then the settings file
# (read, never sourced), then the default for the remembered profile.
setting() {
    local key="$1" value profile=""
    value="$(printenv "$key" || true)"
    if [[ -z "$value" && -f "$SETTINGS_FILE" ]]; then
        value="$(sed -n "s/^[[:space:]]*${key}[[:space:]]*=[[:space:]]*//p" "$SETTINGS_FILE" \
            | tail -n 1 | sed -e 's/[[:space:]]#.*$//' -e 's/[[:space:]]*$//' -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/")"
    fi
    if [[ -z "$value" ]]; then
        if [[ -f "$PROFILE_FILE" ]]; then read -r profile < "$PROFILE_FILE" || true; fi
        if [[ "$profile" == work ]]; then value="$3"; else value="$2"; fi
    fi
    echo "$value"
}

if [[ "$(setting NS_BOOTSTRAP_DAILY_UPDATE on off)" == off ]]; then
    echo "NS_BOOTSTRAP_DAILY_UPDATE=off; skipping"
    exit 0
fi
scope="$(setting NS_BOOTSTRAP_DAILY_SCOPE all formulae)"

mkdir -p "$LOG_DIR"
{
    echo "=== Brew Daily Update: $(date) ==="
    echo "Script: $0 (scope: ${scope})"
    brew update || true
    if [[ "$scope" == formulae ]]; then
        brew upgrade --formula
    else
        brew upgrade
    fi
    echo "=== Done: $(date) ==="
} 2>&1 | tee -a "${LOG_DIR}/brew-daily-$(date +%Y%m%d).log"

# Prune logs older than 14 days
find "$LOG_DIR" -name "brew-daily-*.log" -mtime +14 -delete 2>/dev/null
