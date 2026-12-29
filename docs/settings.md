# Settings

ns-bootstrap reads a small set of settings. This page lists them all, and it is the contract for anything that configures a machine from outside the repository, such as a private machine-config repository: write the files named here, and never edit the clone.

## Where a setting comes from

Each setting is taken from the first place that has it:

1. the environment (an exported, non-empty variable);
2. `~/.config/ns-bootstrap/settings`;
3. the default for the profile.

`~/.config/ns-bootstrap/settings` is a file you own and ns-bootstrap never writes. Each line is `KEY=value`; quotes are optional, `#` starts a comment, and the last line for a key wins. The file is read, never run, so `$(...)` in it stays text. Start from [settings.example](settings.example).

A bad value stops `bootstrap.sh` with exit status 2 and names the setting.

## Bootstrap and updates

| Setting | Values | Personal default | Work default | Effect |
|---|---|---|---|---|
| `NS_BOOTSTRAP_EXTRA_APPS` | `on`, `off` | `on` | `off` (cannot be `on`) | Installs the apps in `packages/Brewfile.self-updating` (browsers, messaging, VPNs, 1Password and others), which then update themselves. |
| `HOMEBREW_BUNDLE_CASK_SKIP` | app names, separated by spaces | unset | unset | Apps `bootstrap.sh` leaves out, from any list. It removes nothing already installed. Homebrew's own variable. |
| `NS_BOOTSTRAP_DAILY_UPDATE` | `on`, `off` | `on` | `off` | Installs the daily update LaunchAgent, or removes it. The daily job also checks this each time it runs. |
| `NS_BOOTSTRAP_DAILY_SCOPE` | `all`, `formulae` | `all` | `formulae` | `formulae` upgrades Homebrew formulae only, leaving casks, App Store and Microsoft apps alone, in the daily job and in `update-my-system`. |
| `NS_BOOTSTRAP_BREWFILE_LOCAL` | a path | unset | unset | A Brewfile of your own (apps the company prefers, say), installed after the profile's. A leading `~/` is expanded. |
| `HOMEBREW_NO_ANALYTICS` | any value | unchanged | `1` | Turns Homebrew analytics off. Homebrew's own variable. |

## Secrets and git identity

| Setting | Values | Default | Effect |
|---|---|---|---|
| `NS_BOOTSTRAP_OP_VAULT` | a vault name | `Personal` | The 1Password vault for the `ns-bootstrap` item. A business account's own vault is usually `Employee`. |
| `NS_BOOTSTRAP_OP_ACCOUNT` | an account | unset | Which 1Password account `op` uses (set as `OP_ACCOUNT`). |
| `NS_BOOTSTRAP_SECRETS_PROVIDER` | `none`, `1password` | `none` (work only) | Work: `1password` also keeps the work name, email and key in the item's `Git Work` section. A failing `op` only warns. |
| `NS_BOOTSTRAP_GIT_CONFIG_MODE` | `managed`, `external` | `managed` (work only) | `managed` sets up the work identity; `external` leaves identity configuration to you. |
| `NS_BOOTSTRAP_GIT_NAME`, `NS_BOOTSTRAP_GIT_EMAIL` | text | unset (work only) | The work identity, so `secrets/work-secrets.sh --yes` needs no prompts. |
| `NS_BOOTSTRAP_GIT_SIGNING` | `none`, `ssh-file`, `1password`, `gpg` | `none` (work only) | How work commits are signed. |
| `NS_BOOTSTRAP_GIT_SIGNING_KEY` | key file, public key, or GPG key ID | unset (work only) | The key for the signing method. |

### Externally managed Git identities

If Git identities are routed by directory or maintained elsewhere, set
`NS_BOOTSTRAP_GIT_CONFIG_MODE=external` in the settings file or environment.
The work identity setup then does not prompt, write its Git identity file, or
add an include. Configure and maintain the routes, signing, and any `ghq` roots
separately. Bootstrap's Git hooks are configured independently of this setting.

External mode does not remove an existing ns-bootstrap include or identity file:
check effective settings with `git config --show-origin --get user.email` in
each relevant repository and review any existing include before changing it.
Git's `includeIf gitdir:` matches the Git directory, which can be in a different
location from a linked worktree's checkout. Verify worktrees and unmatched
repositories as well as ordinary repositories.

In managed mode, work identity setup refuses conditional Git includes visible
from the home directory, even if they are unrelated to identity. An automated
bootstrap with both identity values set checks before making changes; an
interactive setup checks when the identity step runs. The check is conservative
but not exhaustive: repository-specific configuration and includes nested
behind conditions not active from home may not be visible. Check effective
settings in each repository before committing. A Git inspection error stops
managed identity setup rather than assuming it is safe.

## Git keys

These are git settings, read by the global hooks each time they run, so they can be set globally or per repository with `git config`.

| Key | Default | Effect |
|---|---|---|
| `ns-bootstrap.chainRepoHooks` | `false`; `true` on work | Each global hook also runs the repository's own hook of the same name, and Git LFS's where the repository has LFS objects. |
| `ns-bootstrap.stripAiTrailers` | `true` | Set `false` where a repository or employer requires AI-disclosure trailers. |
| `ns-bootstrap.pushScanners` | `true` | Set `false` to skip OSV-Scanner and Trivy on push. gitleaks always runs. |
| `publish-boundary.gate` | unset | A publish gate for pre-push to run; see the comments in `dotfiles/git/hooks/pre-push`. |

## Files ns-bootstrap reads and writes in your home directory

| File | Written by | Holds |
|---|---|---|
| `~/.config/ns-bootstrap/settings` | you | The settings above. |
| `~/.zshrc.local` | you | Personal shell additions, sourced last by ns-bootstrap's `.zshrc`. |
| `~/.config/ns-bootstrap/config` | bootstrap | Machine values, such as where the clone is. |
| `~/.config/ns-bootstrap/profile` | bootstrap | `work`, on a Mac set up with the work profile. Delete it to choose another profile. |
| `~/.config/ns-bootstrap/gitconfig` | `secrets/work-secrets.sh` | The work git identity and shared git settings, included from `~/.config/git/config`. |

A machine-config repository therefore needs only to write `~/.config/ns-bootstrap/settings` and `~/.zshrc.local`, then run `bootstrap.sh`.
