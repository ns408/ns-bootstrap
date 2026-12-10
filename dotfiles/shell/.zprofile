# ─── .zprofile ─────────────────────────────────────────────────
# Runs ONCE per login session. Environment variables & PATH only.

# ─── Homebrew (architecture-aware) ─────────────────────────────
if [ "$(arch)" = "arm64" ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
else
    eval "$(/usr/local/bin/brew shellenv)"
fi

# ─── Setup Directory ──────────────────────────────────────────
# Points to the ns-bootstrap repo. Override in ~/.zshenv if cloned elsewhere.
export NS_BOOTSTRAP_DIR="${NS_BOOTSTRAP_DIR:-${HOME}/ns-bootstrap}"

# ─── Environment Variables ─────────────────────────────────────
export EDITOR="code --wait"
export VISUAL="code --wait"
export LANG="en_US.UTF-8"
export LC_ALL="en_US.UTF-8"

# Python: uv never downloads an interpreter, so it uses one already installed,
# including any it downloaded earlier (UV_NO_MANAGED_PYTHON=1 rules those out
# too). Override once: UV_PYTHON_DOWNLOADS=automatic uv ...
export UV_PYTHON_DOWNLOADS=never

# ─── TLS-inspecting proxy ─────────────────────────────────────
# Once update-ca-bundle has written the CAs this Mac trusts to a file, tools
# with their own CA list (Python, uv and other OpenSSL users) use it too.
# Delete the file to stop; an SSL_CERT_FILE you set yourself wins.
_ns_ca="${NS_BOOTSTRAP_CA_BUNDLE:-${HOME}/.config/ns-bootstrap/ca-bundle.pem}"
[[ -z "${SSL_CERT_FILE:-}" && -f "$_ns_ca" ]] && export SSL_CERT_FILE="$_ns_ca"
unset _ns_ca

# ─── Go ───────────────────────────────────────────────────────
export PATH="${HOME}/go/bin:${PATH}"

# ─── PATH (deduplicated) ──────────────────────────────────────
typeset -U PATH
export PATH="${HOME}/bin:${HOME}/.local/bin:${PATH}"

# ─── mise (polyglot version manager for Node, Python, Ruby) ──
command -v mise &>/dev/null && eval "$(mise activate zsh)"
