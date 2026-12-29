# ns-bootstrap

[![Lint](https://github.com/ns408/ns-bootstrap/actions/workflows/lint.yml/badge.svg?branch=main)](https://github.com/ns408/ns-bootstrap/actions/workflows/lint.yml)

Cross-platform system bootstrap for macOS and Ubuntu 24.04, both using zsh.

## Table of Contents

- [Quick Start](#quick-start)
- [Profiles](#profiles)
- [Work Profile](#work-profile)
- [Architecture](#architecture)
- [Structure](#structure)
- [Documentation](#documentation)
- [Secrets](#secrets)
- [Modern CLI Tools](#modern-cli-tools)
- [Shell](#shell)
- [macOS Initial Setup](#macos-initial-setup)
- [Platform Compatibility](#platform-compatibility)
- [Breaking Changes](#breaking-changes)
- [License](#license)

## Quick Start

```bash
git clone https://github.com/ns408/ns-bootstrap.git ~/ns-bootstrap
cd ~/ns-bootstrap
./install/bootstrap.sh                  # Full install (admin)
./install/bootstrap.sh --dotfiles-only  # Dotfiles only (non-admin)
./install/bootstrap.sh --relink         # Re-point symlinks after moving the repo
./install/bootstrap.sh --admin          # Admin account of a two-account Mac: own copies, no links into the clone
./install/bootstrap.sh --dry-run        # Preview what would be installed
```

An unknown option or profile name stops with exit status 2 before anything changes; `--help` lists the options.

## Profiles

| Profile | Includes |
|---------|----------|
| **minimal** | Core CLI tools, modern replacements (ripgrep, fd, fzf, bat, zoxide), browsers, utilities |
| **developer** | Minimal + languages (Python, Go, Ruby), Docker, OrbStack, AWS CLI, dev tools |
| **cloud-engineer** | Developer + Terraform, Azure CLI, Kubernetes, security tools, Wireshark |
| **work** | A company-managed Mac (macOS only): open-source command-line tools only, keeping the company's own settings. See [Work Profile](#work-profile). |

Settings that adjust any profile are listed in [docs/settings.md](docs/settings.md).

## Work Profile

For a Mac your employer manages. It installs nothing personal and nothing that needs a business licence, and it moves, replaces or deletes none of the files IT may have set up.

**Before the first run**

- Ask IT whether you may run your own Homebrew. The work profile does not install Homebrew (that means running its install script from the internet): install it from the signed `.pkg` on Homebrew's GitHub releases page, or let IT provide it. If Homebrew belongs to another account, the run stops without changing anything; `./install/bootstrap.sh --dotfiles-only --profile work` then sets up the shell and git only.
- Run `./install/bootstrap.sh --profile work --dry-run` and read it. It lists each file and what would happen to it, and names the variables and aliases set both by ns-bootstrap and by the shell files already on the Mac, with which one wins (never their values).

**What it does**

| | |
|---|---|
| Packages | `packages/Brewfile.work`: 19 open-source formulae from homebrew/core (git, gh, gitleaks, pre-commit, git-lfs, the modern CLI tools, mise, uv, podman). No casks, App Store apps, taps, messaging, VPN or scanning tools. Add the company's preferred apps with `NS_BOOTSTRAP_BREWFILE_LOCAL`. |
| `~/.zshrc`, `~/.zprofile` | One marked block at the top sources ns-bootstrap's; the lines already there run after it, so where both set something, the company's wins. |
| `~/.npmrc`, `pip.conf` | Kept if present; otherwise ns-bootstrap's is copied in, as a file you own. |
| Other dotfiles | Kept if present; otherwise linked. |
| Git identity | The work name, email and signing (none, an SSH key file, 1Password or GPG) go in `~/.config/ns-bootstrap/gitconfig`, included from `~/.config/git/config`. `~/.gitconfig` is never written, and git reads it after, so IT's proxy, CA and credential settings win. 1Password is optional. |
| Git hooks | Set in `~/.config/git/config`, and each repository's own hooks and Git LFS's still run. If IT has set `core.hooksPath`, it is left alone. |
| Updates | No daily agent, no analytics; `update-my-system` upgrades formulae only. |

Every file that changes is backed up to `~/.dotfiles-backup/<timestamp>/` first. A second run changes nothing, and the Mac is remembered as work, so a plain `./install/bootstrap.sh` stays on it.

**Undo it**

1. Delete the block between `# >>> ns-bootstrap >>>` and `# <<< ns-bootstrap <<<` in `~/.zshrc` and `~/.zprofile`.
2. In `~/.config/git/config`, remove `core.hooksPath`, `ns-bootstrap.chainRepoHooks` and the `include.path` for `~/.config/ns-bootstrap/gitconfig`.
3. Restore anything else from `~/.dotfiles-backup/`, and delete `~/.config/ns-bootstrap/`.

## Architecture

```mermaid
flowchart TD
    A([bootstrap.sh]) --> B[detect OS]
    B --> C[select profile<br/>minimal · developer · cloud-engineer]
    C --> D[install packages<br/>brew bundle / apt]
    D --> E[install modern tools<br/>ripgrep fd fzf bat zoxide ...]
    E --> F[symlink dotfiles<br/>.zshrc .vimrc .gitconfig ...]
    F --> G[install git hooks<br/>secret scan · AI trailer strip]
    G --> H[init secrets<br/>1Password / pass]
    H --> I[schedule updates<br/>launchd on macOS]

    F -.->|on shell open| J[loader.sh]
    J --> K[functions/ aliases/ platform/]
```

See [.ai/ARCHITECTURE.md](.ai/ARCHITECTURE.md) for detailed diagrams covering profiles, secrets, git hooks, two-account setup, and CI.

## Structure

```
dotfiles/          # Config templates (.gitconfig, .zshrc, starship.toml, etc.)
shell/             # Functions, aliases, platform-specific scripts
packages/          # Brewfiles (macOS) and apt-packages (Ubuntu)
install/           # Bootstrap installer and tool scripts
secrets/           # Secrets management bootstrap
scripts/           # Scheduled updates, launchd agents
.ai/               # Project documentation and knowledge base
  CONTEXT.md       #   Project conventions and structure
  ARCHITECTURE.md  #   System architecture diagrams
  knowledge/       #   Domain knowledge (macOS, shell, security, etc.)
```

## Documentation

The `.ai/` directory contains structured project documentation and domain knowledge accumulated while building this repo:

| File | Topics |
|------|--------|
| [macos-admin.md](.ai/knowledge/macos-admin.md) | Two-account setup, launchd, Homebrew patterns, App Store CLI |
| [shell-cross-platform.md](.ai/knowledge/shell-cross-platform.md) | Bash/zsh portability, compinit, template variables |
| [secrets-management.md](.ai/knowledge/secrets-management.md) | 1Password structured items, pass, abstraction patterns |
| [scheduled-updates.md](.ai/knowledge/scheduled-updates.md) | launchd/systemd timers, tmux sessions, log management |
| [security-hardening.md](.ai/knowledge/security-hardening.md) | Git hooks, gitleaks, npm security, SSH signing |
| [modern-cli-tools.md](.ai/knowledge/modern-cli-tools.md) | Tool migration guide, fzf/atuin/mise integration |

## Secrets

Secrets are managed via 1Password CLI (macOS) or pass (Ubuntu). No secrets are stored in this repo.

```bash
source shell/functions/secrets.sh
get_secret "git/email-personal"
set_secret "github/token" "ghp_..."
```

## Modern CLI Tools

| Traditional | Modern | Description |
|-------------|--------|-------------|
| grep | ripgrep (`rg`) | Faster recursive search |
| find | `fd` | Simpler syntax, respects .gitignore |
| cat | `bat` | Syntax highlighting, line numbers |
| ls | `eza` | Colors, git status, tree view |
| cd | zoxide (`z`) | Jump by frecency |
| top | `btop` | Visual process/resource monitor |
| du | `dust` | Intuitive disk usage |
| diff | `delta` | Side-by-side git diffs |
| dig | `doggo` | DNS with DoH/DoT, colored output |
| curl | `httpie` | Human-friendly HTTP client |
| Ctrl+R | `atuin` | Full-text history search, cross-machine sync |

Run `modern-tools-help` for a full reference.

## Shell

Both macOS and Ubuntu use zsh with the same stack:

- **Framework:** Oh-My-Zsh (plugins, completions, git aliases). Oh-My-Zsh, its add-on plugins and the vim plugins are checked out at commits pinned in `packages/git-pins`. A monthly workflow proposes moving each pin to the commit its upstream branch held 14 days earlier, by GitHub's push records, and holds back any repository whose branch was force-pushed. After you merge a bump and `git pull` the clone, each account applies the new pins the next time it opens a shell (an [admin account](#two-account-setup) runs `--admin --relink` first).
- **Prompt:** Starship (Rust-based, cross-shell, context-aware)
- **History:** Atuin (SQLite-backed, fuzzy search, encrypted sync)
- **Enhancements:** zsh-autosuggestions, zsh-syntax-highlighting, fzf-tab

**Python:** pip refuses to install outside a virtualenv (`dotfiles/pip/pip.conf`, linked into `~/.config/pip/`); override a single command with `PIP_REQUIRE_VIRTUALENV=0`. An existing `pip.conf` of your own is kept, not replaced. uv is set never to download a Python of its own (`UV_PYTHON_DOWNLOADS=never`); override with `UV_PYTHON_DOWNLOADS=automatic`.

Ubuntu specifics: zsh is installed via apt and set as the default shell via `usermod`.
Dotfiles used: `dotfiles/shell/.zshrc.ubuntu` and `dotfiles/shell/.zprofile.ubuntu`
(same as macOS but without macOS-only plugins and with Linux PATH setup).

## macOS Initial Setup

### Two-Account Setup

This repo is designed for a two-account macOS workflow:

- **Admin account** — installs Homebrew packages, system updates, and privileged operations
- **Daily account** — non-admin, used for day-to-day development work

Shared files (repositories, data, configs) live in one directory both accounts can reach, readable by the `staff` group they both belong to.

**Shared directory permissions** — Run once from the admin account to grant the `staff` group (which both accounts belong to) full read/write access with inheritance:

```bash
sudo chmod -R +a \
  "group:staff allow list,add_file,search,add_subdirectory,delete_child,readattr,writeattr,readextattr,writeextattr,readsecurity,file_inherit,directory_inherit" \
  /Users/<daily>/repos
```

**Bootstrap workflow:**

```bash
# 1. As admin account: full install (packages + dotfiles + secrets), as copies
./install/bootstrap.sh --admin

# 2. As daily account — dotfiles only (symlinks + oh-my-zsh + secrets)
./install/bootstrap.sh --dotfiles-only
```

**Admin mode:** the daily account can edit the clone, so anything the admin loads from it lets a program running as the daily account run code as the admin. `--admin` copies what the shell loads to `~/.local/share/ns-bootstrap/`, owned by the admin, and links the dotfiles, `NS_BOOTSTRAP_DIR` and the git hooks to that copy. It also takes the clone out of the admin's git `safe.directory` and removes an update agent that ran the clone's script. It turns itself on when a macOS admin runs bootstrap from a clone another account owns.

- **Taking an update:** the copy does not follow the clone. After pulling, read the changes, then run `./install/bootstrap.sh --admin --relink` from the admin account. It lists the files that differ from the last copy and moves that copy to `~/.dotfiles-backup/`. It stops with an error if a startup, git, vim, tmux, npm or pip file still leads to another account.
- **What is left:** that command runs the clone's own `bootstrap.sh` as the admin, so review the clone before each run, or run it from a clone the admin fetched for itself.
- **Checking it:** as the admin, this lists every file a login shell sources; none should be in the daily account's home.

  ```bash
  zsh -o SOURCE_TRACE -lic exit 2>&1 | sed -n 's/^+\(.*\):[0-9]*> <sourcetrace>.*/\1/p' | sort -u | while read -r f; do realpath "$f"; done
  ```

**Moving the repo:** every account carries its own symlinks into the repo, so moving the clone orphans each of them. Run the relink **from each account** — an account cannot see, let alone repair, links inside another account's `700` directories (`~/.config/atuin/` is one), and a dangling link makes tools that create their config on first run fail with a confusing `No such file or directory`.

```bash
# 1. Move the clone, then from the new location, once per account:
./install/bootstrap.sh --relink   # re-points symlinks + NS_BOOTSTRAP_DIR, no prompts
#    (admin account: --admin --relink; a LaunchDaemon installed as below does not use the clone)

# 2. Open a new login shell in each account to confirm it starts clean.
```

### Scheduled Updates

On macOS, bootstrap installs one scheduled job (launchd). On Ubuntu there is none of its own: daily security updates come from Ubuntu's `unattended-upgrades`, which bootstrap installs and apt's own timer runs as root.

| Schedule | What | Requires |
|----------|------|----------|
| 07:00 daily | Homebrew formulae, and casks unless `NS_BOOTSTRAP_DAILY_SCOPE=formulae` | No interaction |

`update-my-system` (casks, mise, App Store, `softwareupdate`) is **on demand**: nothing schedules it, so run it yourself when you are at the machine. The App Store and macOS updates need an active GUI session, some casks prompt for sudo, and macOS installs can reboot. Pinned oh-my-zsh and plugins don't depend on it: each account applies new pins the next time it opens a shell.

**Two accounts:** the default daily job is a LaunchAgent in `~/Library/LaunchAgents/`, and a LaunchAgent only runs while its owner is logged in to the GUI. If the account that owns Homebrew is not your daily login, as in the two-account setup above, install the LaunchDaemon from `scripts/launchd-daemon/` instead. It runs as the Homebrew owner whoever is logged in, and bootstrap warns when it detects this mismatch.

<a id="install-the-launchdaemon"></a>
**Install the LaunchDaemon:** the job runs a root-owned copy of `scripts/launchd-daemon/update-daily.sh` in `/Library/Application Support/ns-bootstrap/`, which loads nothing from the clone. It still follows `NS_BOOTSTRAP_DAILY_UPDATE` and `NS_BOOTSTRAP_DAILY_SCOPE` in the Homebrew owner's `~/.config/ns-bootstrap/settings`. From the admin account, run `--admin --relink` first, so that these files come from the admin's own copy and cannot change between reading and installing. Read `update-daily.sh` and the plist template there, then (run them again to install a later version):

```bash
cd ~/.local/share/ns-bootstrap
dir="/Library/Application Support/ns-bootstrap"
plist=/Library/LaunchDaemons/com.ns-bootstrap.update-daily.plist
sudo launchctl bootout system/com.ns-bootstrap.update-daily   # an error here means it was not loaded
sudo install -d -o root -g wheel -m 755 "$dir"
sudo install -o root -g wheel -m 755 scripts/launchd-daemon/update-daily.sh "$dir/update-daily.sh"
sed -e "s|\${HOMEBREW_PREFIX}|$(brew --prefix)|g" \
    -e "s|\${UPDATE_RUN_AS_USER}|$(whoami)|g" \
    -e "s|\${UPDATE_RUN_AS_HOME}|${HOME}|g" \
    scripts/launchd-daemon/com.ns-bootstrap.update-daily.daemon.plist.template | sudo tee "$plist" > /dev/null
sudo chown root:wheel "$plist" && sudo chmod 644 "$plist"
sudo launchctl enable system/com.ns-bootstrap.update-daily
sudo launchctl bootstrap system "$plist"   # runs the update once now, then daily at 07:00
```

**Note:** `mas` (Mac App Store) and `softwareupdate` require an active Aqua/GUI session and will not work via `su` or SSH.

To run updates manually:

```bash
update-brew-daily    # Quick — formulae only
update-my-system     # Full — casks, mise, pinned omz and plugins, softwareupdate list
update-macos-install # Manual — install macOS updates (may reboot)
```

### Hostname Configuration

```bash
YOUR_HOSTNAME="my-hostname"
sudo scutil --set HostName "$YOUR_HOSTNAME"
sudo scutil --set ComputerName "$YOUR_HOSTNAME"
sudo scutil --set LocalHostName "$YOUR_HOSTNAME"
```

### Essential System & Developer Setup

- **Update macOS:** `sudo softwareupdate -i -a --restart`
- **Xcode CLI Tools:** `xcode-select --install`
- **Trackpad/Mouse:** Adjust tracking speed, tap to click, natural scrolling
- **Keyboard:** Set key repeat rate, enable Full Keyboard Access
- **Finder:** Show all extensions and hidden files (`Cmd+Shift+.`)
- **Clear Dock:** `defaults write "com.apple.dock" "persistent-apps" -array && killall Dock`
- **Enable Firewall:** `sudo defaults write /Library/Preferences/com.apple.alf globalstate -int 1`
- **Enable FileVault:** `sudo fdesetup enable`
- **Disable Homebrew Analytics:** `brew analytics off`

### Remote Desktop (Ubuntu, optional)

Not part of the default bootstrap. `install/ubuntu/install-remote-desktop.sh`
sets up an `xrdp` server, then restricts port 3389 to your local subnet via
`ufw`. If it has to enable `ufw`, it allows SSH first so it can't lock you out;
an already-active `ufw` keeps its existing SSH rules:

```bash
bash install/ubuntu/install-remote-desktop.sh          # interactive (XFCE)
bash install/ubuntu/install-remote-desktop.sh --yes    # no prompt
DESKTOP=gnome bash install/ubuntu/install-remote-desktop.sh      # opt into GNOME
SUBNET=10.0.0.0/24 bash install/ubuntu/install-remote-desktop.sh  # override subnet
```

- **Desktop:** defaults to lightweight **XFCE** (most reliable over RDP). GNOME
  is opt-in via `DESKTOP=gnome`.
- **GPU acceleration:** the script disables xorgxrdp glamor (forces software
  rendering) so the X backend works on any GPU. GNOME Shell crashes on software
  GL, so `DESKTOP=gnome` only works on hosts with functioning GPU acceleration;
  everywhere else stick with the XFCE default.
- **Session fallback:** in the XFCE path the script pins the system default
  session manager to XFCE. If `~/.xsession` ever goes missing, xrdp would
  otherwise fall back to GNOME and black-screen/crash on a GPU-less host; pinning
  prevents that silent fallback.
- **Subnet:** auto-detected; override with `SUBNET=<cidr>` for multi-NIC hosts.
  The script refuses an auto-detected subnet that isn't a private range
  (RFC1918 or CGNAT), so a public IP on the NIC can't expose RDP by accident.
- **Polkit:** the script installs an override that silences the Ubuntu 24.04
  "authentication required to create a color profile" popups over RDP.
- **One session per user:** do not stay logged into the physical console as the
  same user you RDP in as. GNOME/XFCE refuse two simultaneous sessions and you
  get a black screen or crash (`loginctl list-sessions` to check).
- **Untrusted network:** prefer an SSH tunnel over the LAN rule:
  `ssh -L 3389:localhost:3389 user@host`, then point your RDP client at
  `localhost:3389`.

## Platform Compatibility

| Platform | Architecture | Status |
|----------|-------------|--------|
| macOS (Apple Silicon) | ARM64 | Tested |
| Ubuntu 24.04 LTS | ARM64 | Tested |
| macOS (Intel) | x86_64 | Expected to work, untested |
| Ubuntu 24.04 LTS | x86_64 | Expected to work, untested |

## Breaking Changes

This is a personal setup, public for reference, with no compatibility promise: if you depend on it, fork it or pin a commit. Changes that alter an already-bootstrapped machine migrate it automatically when bootstrap runs again, never overwrite configuration you own, and are marked **Breaking** in their pull request. The work profile never replaces `~/.zshrc`, `~/.zprofile`, `~/.npmrc`, `pip.conf` or `~/.gitconfig`; it adds a marked block, an include line, or a copy you own.

## License

[MIT](LICENSE)
