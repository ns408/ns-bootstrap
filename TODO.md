# TODO

Tracking future improvements and automation opportunities.

## GitHub Actions — Recurring Maintenance

- [x] **Brewfile staleness checker** (done 2026-11-28, PR #63, `fbec51b`). Monthly `brew-check.yml` runs `scripts/check-brewfile.sh` on each profile and fails when an entry is gone, disabled, deprecated, renamed or from an untrusted tap, quoting brew's reason
- [x] **Oh-My-Zsh plugin version check** (done 2026-12-27). Git Pin Bump starts Bootstrap Test on each bump branch, which loads `.zshrc.ubuntu` interactively and fails when oh-my-zsh reports a plugin not found. The same step now checks that every plugin the macOS `.zshrc` names exists at the pinned commit, since that file is never loaded on the runner
- [x] **Pinned version tracker** — Monthly `pin-check.yml` keeps one issue open while cargo-binstall's pin lags upstream (proposing attestation-verified digests) or the vendored AWS CLI key is within 60 days of expiry. Tools installed at latest (atuin, mise, doggo) have no pin to track; see Ubuntu tool drift below
- [x] **Ubuntu tool drift** — atuin joined the other Rust tools on cargo-binstall, and `update-my-system` upgrades everything in `packages/binstall-tools.ubuntu`, the same list bootstrap installs from. Bootstrap Test runs the updater and checks it reinstalls nothing
- [x] **apt package audit** (covered, 2026-11-29). Bootstrap Test installs every Ubuntu profile on `ubuntu:24.04` on the 1st and 15th of each month, and bootstrap installs each `apt-packages.*` list in one `apt install` under `set -euo pipefail`, so a removed or renamed package fails that run. apt publishes no deprecation notice to warn on earlier
- [ ] **Starship config validator** — Check `starship.toml` modules against the latest Starship schema for deprecated keys
- [ ] **ShellCheck severity escalation** — Gradually tighten ShellCheck from `warning` to `info` as issues are resolved
- [ ] **macOS version compatibility** — Test bootstrap on latest macOS runner to catch Homebrew/Xcode CLI tools changes early

## Features

- [x] **Dotfile diff preview** (done 2026-02-14, `f5d3a32`). `bootstrap.sh --dry-run` shows what each step would change without modifying anything, pinned by the goldens in `tests/fixtures/`
- [ ] **Restore from backup** — `bootstrap.sh --restore <timestamp>` to roll back dotfiles from `~/.dotfiles-backup/`
- [ ] **Profile upgrade path** — Allow upgrading from `minimal` to `developer` without re-running the full bootstrap
- [ ] **Ubuntu SSH commit signing fallback** — When `op-ssh-sign` is absent, fall back to `ssh-keygen` (uses SSH agent) or GPG signing using the existing `pass` GPG key, rather than disabling signing entirely

## Security

- [x] **Supply chain audit for git-cloned plugins** — Oh-My-Zsh, its four add-on plugins and both vim plugins are pinned by full commit SHA in `packages/git-pins`, and bootstrap, `update-my-system` and each account's next shell after a pin change check out exactly those commits. `git-pin-bump.yml` proposes moving each pin monthly to the commit its branch held 14 days earlier. It goes by GitHub's push records, because commit dates can be backdated, which is why Dependabot's submodule cooldown doesn't fit here
- [x] **Binary provenance verification** — On Ubuntu: Terraform, the AWS CLI, mise and Helm are checked against signatures from pinned keys; gitleaks against its published checksums; cargo-binstall against a pinned checksum; eza comes from a signed apt repo pinned to that one package; doggo from snap, which checks store signatures itself. atuin and the other Rust tools are release binaries fetched by cargo-binstall, and no vendor install scripts are run any more. macOS installs through Homebrew
- [ ] **GitHub Actions for dependency scanning** — Force-pushes and rewritten history are now caught: `git-pin-bump.yml` holds a pin back and flags it when either happens. Still open: checking the pinned repos for known vulnerabilities or signs of a compromised maintainer
- [x] **Homebrew formula audit** (done 2026-11-28, PR #63). Every Brewfile entry installs from Homebrew's own taps except `hashicorp/tap/terraform`: HashiCorp's own tap, reviewed and marked `trusted: true` for that one formula. Brew Bundle Check fails on any tap entry not marked trusted
- [ ] **npm audit integration** — Even with `ignore-scripts=true`, run `npm audit` periodically on any Node projects bootstrapped by mise
- [x] **Shell function injection review** (reviewed 2026-11-29, no change needed). The init scripts of brew, mise, fzf, zoxide, atuin and starship (and thefuck, on first use) only set variables, key bindings and prompt hooks: no network calls, no background jobs. Their binaries live in the admin-owned Homebrew prefix, and mise, starship, atuin and zoxide run again at every prompt or command anyway, so caching the init output would not reduce what runs. atuin is local-only (`auto_sync = false`, no sync login). mise trusts a `.mise.toml` by path, so a trusted repo's changed config loads without asking; its `paranoid` mode (trust by content) was considered and dropped: the setting belongs to ns-machine-config's global mise config, every repo here is the owner's own, and it would need `mise trust` again after every config edit, which agent sessions cannot answer

## Tool Candidates

Tools reviewed but not yet installed — candidates for adding to Brewfile profiles.
Source: https://www.linkedin.com/posts/alexandre-zajac_22-terminal-tools-that-99-of-engineers-dont-activity-7432824336312512512-bMNO

- [ ] **lazygit** — Full terminal Git UI; stage individual hunks, interactive rebase, branch management
- [ ] **ncdu** — Interactive TUI disk usage analyzer; find what's eating disk in seconds
- [ ] **entr** — Run commands automatically when files change; ideal for instant test feedback loops
- [ ] **pv** — Pipe viewer; shows progress, speed, and ETA for any piped data transfer
- [ ] **ti** — Text-mode Git interface; browse commits, diffs, and blame without leaving the terminal
- [ ] **mcfly** — Replaces Ctrl+R with a neural-network-powered history search trained on context
- [ ] **gron** — Makes JSON greppable by flattening to `path = value` format
- [ ] **glow** — Renders Markdown in the terminal; read project docs from the CLI

## Housekeeping

- [ ] **Secrets rotation reminder** — GitHub Action to open an issue quarterly reminding to rotate API tokens
- [x] **README badge** (done 2026-12-27). The README shows the Lint workflow's status for `main`
- [ ] **Bats test coverage** — Add tests for `install-modern-tools.sh`, `bootstrap-secrets.sh`, and shell functions
