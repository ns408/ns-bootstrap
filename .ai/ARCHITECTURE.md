# ns-bootstrap Architecture

## High-Level Overview

```
┌─────────────────────────────────────────────────────────────────────┐
│                          ns-bootstrap                               │
│                                                                     │
│  Entry Point          Package Definitions       Runtime Shell       │
│  ─────────────        ──────────────────        ─────────────       │
│  install/             packages/                 shell/              │
│  bootstrap.sh   ───▶  Brewfile.{profile}        loader.sh     ◀───  │
│                        apt-packages.{profile}   functions/          │
│                        install-modern-tools.sh  aliases/            │
│                        install-ubuntu-extras.sh platform/           │
│                                                                     │
│  Dotfiles             Secrets                   Scheduled Updates   │
│  ────────             ───────                   ─────────────────   │
│  dotfiles/ ────▶ ~/   secrets/                  scripts/            │
│  symlinked            bootstrap-secrets.sh      launchd/ (macOS)    │
│                        ▼ 1Password / pass        none (Ubuntu)      │
│                        ~/.gitconfig                                 │
│                                                                     │
│  Git Hooks            CI                                            │
│  ─────────            ──                                            │
│  ~/.config/           .github/workflows/                            │
│  git/hooks/           lint.yml                                      │
│  (global)             bootstrap-test.yml                            │
│                        brew-check.yml                               │
└─────────────────────────────────────────────────────────────────────┘
```

---

## Bootstrap Execution Flow

```mermaid
flowchart TD
    A([./install/bootstrap.sh]) --> B{--dotfiles-only?}

    B -->|No| C[1. detect_os\nmacOS / Ubuntu]
    B -->|Yes| L

    C --> D[2. Select profile\nminimal / developer / cloud-engineer]
    D --> E[3. Check permissions\nHomebrew ownership]
    E --> F[4. Install packages\nbrew bundle / apt install]
    F --> G[5. install-modern-tools.sh\nripgrep fd fzf bat zoxide ...]
    G --> H{Ubuntu?}
    H -->|Yes| I[install-ubuntu-extras.sh\nAWS CLI v2, Docker Engine]
    H -->|No| J
    I --> J[6. Symlink dotfiles\n~/.zshrc, ~/.vimrc, ... ]
    J --> R{--relink?}
    R -->|Yes| S([Done\npaths re-pointed])
    R -->|No| L

    L[7. oh-my-zsh + plugins\nper user, not shared]
    L --> M[8. Global git hooks\ncopy dotfiles/git/hooks →\n~/.config/git/hooks]
    M --> N[9. bootstrap-secrets.sh\nsubstitute .gitconfig templates\n1Password or pass]
    N --> O[10. Scheduled updates\nmacOS: launchd daily job\nUbuntu: unattended-upgrades]
    O --> P[11. Verify\ncheck commands exist]
    P --> Q([Done])
```

---

## Shell Loading at Runtime

```mermaid
flowchart LR
    A([Shell opens]) --> B[~/.zshrc\ndotfiles/shell/.zshrc]
    B --> C[source loader.sh]
    C --> D[detect OS]
    D --> E[load config\n~/.config/ns-bootstrap/config]
    E --> F[load functions\nshell/functions/*.sh]
    F --> G[load platform\nshell/platform/macos/ or ubuntu/]
    G --> H[load aliases\nshell/aliases/*.sh]
    H --> I([Shell ready])

    B --> J[init plugins\noh-my-zsh, fzf, zoxide, atuin, starship]
```

---

## Package Profiles

```
                  minimal
                 ┌────────────────────────────────────────┐
                 │ git vim tmux curl wget jq ripgrep fd   │
                 │ fzf bat btop htop rsync gnupg2 unzip   │
                 │ gitleaks; osv-scanner trivy (Ubuntu)   │
                 └────────────────────────────────────────┘
                          │
                 developer (inherits minimal)
                 ┌────────────────────────────────────────┐
                 │ Python (pyenv/mise) Go Ruby Node       │
                 │ Docker / OrbStack  AWS CLI v2          │
                 │ git-delta lazygit  shellcheck          │
                 └────────────────────────────────────────┘
                          │
                 cloud-engineer (inherits developer)
                 ┌────────────────────────────────────────┐
                 │ Terraform  Kubernetes (kubectl/helm)   │
                 │ Azure CLI  skopeo  yamllint            │
                 │ Wireshark                              │
                 └────────────────────────────────────────┘
```

---

## Dotfiles Symlink Map

```
Repo                              Home directory
────────────────────────────────  ─────────────────────────────────
dotfiles/shell/.zshrc         ──▶ ~/.zshrc
dotfiles/shell/.zprofile      ──▶ ~/.zprofile
dotfiles/vim/.vimrc           ──▶ ~/.vimrc
dotfiles/misc/.inputrc        ──▶ ~/.inputrc
dotfiles/tmux/.tmux.conf      ──▶ ~/.tmux.conf
dotfiles/npm/.npmrc           ──▶ ~/.npmrc
dotfiles/git/.gitignore_global──▶ ~/.gitignore_global
dotfiles/starship/starship.toml─▶ ~/.config/starship.toml
dotfiles/atuin/config.toml    ──▶ ~/.config/atuin/config.toml

Templates (not symlinked — processed by bootstrap-secrets.sh):
dotfiles/git/.gitconfig.template     ──▶ ~/.gitconfig
dotfiles/git/.gitconfig-work.template──▶ ~/.gitconfig-work
```

---

## Secrets System

```mermaid
flowchart TD
    A([get_secret / set_secret]) --> B{secrets_available?}
    B -->|1password| C[op CLI\n1Password vault]
    B -->|pass| D[pass\n~/.password-store]
    B -->|keychain| E[macOS Keychain\nsecurity CLI]
    B -->|none| F[env vars / prompt]

    C --> G([value returned])
    D --> G
    E --> G
    F --> G

    H([bootstrap-secrets.sh]) --> I[read from provider]
    I --> J[substitute placeholders\n.gitconfig.template]
    J --> K([~/.gitconfig written])
```

**1Password structure (macOS):** one secure note per tool, holding its Git identities and
service tokens.

---

## Git Hooks (Defense-in-Depth)

```
Every commit on every repo
        │
        ▼
~/.config/git/hooks/          ← global (core.hooksPath)
├── pre-commit                ← gitleaks scan + delegate to repo .pre-commit-config.yaml
├── pre-push                  ← gitleaks range-scan of commits being pushed; publish gate
│                               where git config names it; OSV-Scanner and Trivy
│                               report (never block) on the pushed tree, in
│                               pinned, offline containers where Docker runs
├── prepare-commit-msg        ← strip AI trailers (early)
├── commit-msg                ← strip AI trailers (final)
└── lib/                      ← helpers the hooks source
    ├── scan.sh               ← the gitleaks scan, for pre-commit and pre-push
    ├── chain.sh              ← runs the repository's own hooks and Git LFS's
    └── strip-ai-trailers.sh  ← for the message hooks

A repository that sets its own core.hooksPath replaces these hooks entirely
(git uses one hooks folder), so it loses the gitleaks scans. Keep repos on the
global folder; CI's gitleaks job is the backstop either way.

gitleaks-missing policy: pre-commit warns (fail-open), pre-push blocks (fail-closed).
Publish gate named in git config but missing: pre-push blocks (fail-closed).
OSV-Scanner or Trivy missing (no Docker, no native binary): pre-push says the
scan was skipped and carries on.

AI tools stripped: Claude · Copilot · GPT · OpenAI · Anthropic · Gemini
                   Codeium · Cursor · Windsurf · Codex · Aider · Cody
(also "Generated with <tool>" footers and robot-emoji lines)
```

---

## Two-Account macOS Setup

```
┌─────────────────────────┐    ┌─────────────────────────┐
│ Admin account (<admin>) │    │ Daily account (<daily>) │
│                         │    │                         │
│  bootstrap.sh --admin   │    │  bootstrap.sh           │
│  (full install, copies) │    │  --dotfiles-only        │
│                         │    │                         │
│  Owns Homebrew          │    │  No package install     │
│  Installs packages      │    │  Symlinks dotfiles      │
│  Runs launchd agents    │    │  Sets up secrets        │
│  System updates         │    │  Day-to-day dev work    │
└──────────┬──────────────┘    └────────────┬────────────┘
           │                               │
           └──────────┬────────────────────┘
                      │
                      ▼
          /Users/<daily>/repos/
          (ACL: staff group r/w, inherited)
          ├── ns-bootstrap/
          └── ... (all repos)
```

The daily account can edit the clone, so the admin must not load anything from it. `--admin` copies the clone to the admin's own `~/.local/share/ns-bootstrap/` and links to that; the LaunchDaemon runs a root-owned script outside the clone. See README, "Two-Account Setup".

---

## Scheduled Updates

Two tiers, split by execution context (what can run without a human/session),
not by clock:

```
UNATTENDED (scheduled) ─── update-brew-daily ── 07:00 ───────────────
          brew update + upgrade (formulae only) + cleanup
          Headless-safe, system-wide. The only auto-scheduled tier.

ON-DEMAND (run yourself) ─ update-my-system ────────────────────────
          Needs a logged-in GUI session (and sometimes sudo):
          ├── brew update + upgrade (formulae)
          ├── brew upgrade --cask (GUI apps)
          ├── mas upgrade        (App Store — needs signed-in GUI session)
          ├── mise upgrade (per-user tools)
          ├── oh-my-zsh and plugins to their pinned commits
          ├── Microsoft AutoUpdate
          └── softwareupdate --list (install stays manual: update-macos-install)

Platform agents (daily tier only):
  macOS  → ~/Library/LaunchAgents/com.ns-bootstrap.update-daily.plist
  Ubuntu → none of its own: unattended-upgrades, run as root by apt's timer
```

Why mas / casks / macOS installs are NOT auto-scheduled: `mas` needs an
interactive App Store session, some casks prompt for sudo, and macOS installs
can reboot. These belong in the on-demand `update-my-system`, run when you are
at the machine.

### Multi-account caveat (brew owner != GUI login user)

A per-user LaunchAgent only runs while its owner is logged in at the GUI. If the
account that owns Homebrew is not your daily GUI login (a two-account admin/dev
split), the daily LaunchAgent never fires. Use the opt-in LaunchDaemon instead:

```
scripts/launchd-daemon/com.ns-bootstrap.update-daily.daemon.plist.template
```

It runs on schedule as the brew owner regardless of who is logged in (install
commands: README, "Install the LaunchDaemon"). `bootstrap` warns when it
detects this mismatch, and removes orphaned update agents left by a prior
install or a project rename.

---

## CI/CD

```
Push / PR ──▶ lint.yml
              ├── ShellCheck (all .sh files)
              ├── zsh -n (.zshrc, .zprofile)
              └── bats tests/

Fortnightly ─▶ bootstrap-test.yml
  Ubuntu matrix (3 profiles):
              ├── apt install + modern tools + dotfiles
              └── verify: git jq curl rg fd fzf bat

  macOS smoke:
              ├── bash -n / zsh -n (syntax)
              ├── bats tests/
              └── ./bootstrap.sh --dry-run --profile minimal

Monthly ────▶ brew-check.yml
              └── Validate all Brewfiles
```

---

## Directory Reference

```
ns-bootstrap/
├── install/
│   ├── bootstrap.sh              # Main entry point
│   ├── lib/common.sh             # Logging, OS detection
│   ├── lib/dotfiles.sh           # symlink_file; for work, the source block, keep-or-link and conflict report
│   ├── lib/template.sh           # process_template (bootstrap-secrets.sh)
│   ├── lib/settings.sh           # settings: environment, then ~/.config/ns-bootstrap/settings, then profile default
│   ├── common/install-modern-tools.sh
│   ├── common/install-binstall-tools.sh  # Rust CLI tools on Ubuntu, from each project's own release
│   ├── common/sync-git-pins.sh   # oh-my-zsh and plugins to their pinned commits
│   ├── keys/*.asc                # vendored signing keys (AWS CLI, Helm)
│   └── ubuntu/install-{ubuntu-extras,remote-desktop}.sh
├── packages/
│   ├── Brewfile.{minimal,developer,cloud-engineer,work,self-updating}
│   ├── apt-packages.{minimal,developer,cloud-engineer}
│   ├── binstall-tools.ubuntu     # Rust CLI tools fetched by cargo-binstall
│   └── git-pins                  # pinned commits: oh-my-zsh, zsh and vim plugins
├── dotfiles/
│   ├── shell/{.zshrc,.zprofile}{,.ubuntu}
│   ├── git/{.gitconfig.template,.gitconfig-work.template,.gitignore_global,hooks/}
│   ├── vim/.vimrc
│   ├── misc/.inputrc
│   ├── tmux/.tmux.conf
│   ├── starship/starship.toml
│   ├── npm/.npmrc
│   ├── pip/pip.conf              # refuses pip installs outside a virtualenv
│   └── atuin/config.toml
├── shell/
│   ├── loader.sh
│   ├── apply-git-pins.zsh        # applies pin changes at the next shell start
│   ├── functions/{aws,secrets,system,docker,network,ssh,...}.sh
│   ├── aliases/{general,modern-tools}.sh
│   └── platform/{macos,ubuntu}/
├── secrets/
│   ├── bootstrap-secrets.sh
│   └── .env.template
├── scripts/
│   ├── scheduled-update-daily.sh         # macOS daily job
│   ├── bump-git-pins.sh                  # proposes pin moves (14-day cooldown)
│   ├── check-scanner-pins.sh             # proposes scanner bumps for Pin Check
│   ├── check-brewfile.sh                 # fails Brew Bundle Check on stale entries
│   ├── launchd/*.plist.template          # daily LaunchAgent (default)
│   ├── launchd-daemon/*.daemon.plist.template  # opt-in LaunchDaemon (multi-account)
│   └── launchd-daemon/update-daily.sh    # its standalone script, installed root-owned
├── tests/*.bats                  # bats unit tests
├── tests/fixtures/               # goldens: rendered gitconfigs, dry-run output
├── .gitleaksignore               # reviewed gitleaks false positives in history
└── .github/workflows/
    ├── lint.yml                  # ShellCheck, zsh syntax, bats, secret scan
    ├── bootstrap-test.yml        # full bootstrap on Ubuntu, macOS smoke test
    ├── brew-check.yml            # Brewfile packages still exist
    ├── package-parity.yml        # macOS and Ubuntu tool lists match
    ├── pin-check.yml             # pinned versions and vendored keys
    └── git-pin-bump.yml          # monthly pin bump proposal
```
