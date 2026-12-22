#!/usr/bin/env bash
# The steps tests/install.sh runs as a normal user inside the container.
set -Eeuo pipefail
trap 'printf "Failed at line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"

claude="$HOME/.claude.json"
pitchfork="$HOME/.config/pitchfork/config.toml"

install() {
  # Chezmoi edits these two files in place. Start with real content in them, so
  # verify can tell that a machine's own settings survive.
  mkdir -p "$(dirname "$pitchfork")"
  cat > "$claude" << 'JSON'
{"oauthAccount": {"emailAddress": "smoke@example.com"}, "mcpServers": {"other": {"command": "keep-claude"}}}
JSON
  cat > "$pitchfork" << 'TOML'
[daemons.other]
run = "keep-pitchfork"
[daemons.tls]
run = "old-tls"
[slugs]
app = { dir = "/keep-slug", daemon = "dev" }
TOML

  curl -fsSL --retry 3 https://get.chezmoi.io -o /tmp/chezmoi-installer.sh
  sh /tmp/chezmoi-installer.sh -b "$HOME/.local/bin"
  bash /dotfiles/scripts/linux.sh
}

# The transcript's section and check lines, without tool versions.
progress() {
  sed -nE -e 's/^  (✓ (Gum|Zsh|Git|Mise)) {2,}.*/\1/p;t' -e 's/^  ((✓|!) )/\1/p;t' \
    -e '/^(▸ \[|✓ Setup complete|Open a new login session|Optional GitHub sign-in:)/p' "$1"
}

lacks() {
  if grep -qF "$1" "$2"; then
    echo "unexpected '$1' in $2" >&2
    return 1
  fi
}

verify() {
  gum --version
  git --version
  zsh --version
  mise --version
  gcc --version
  # A core install must not bring in the managed tools.
  if { MISE_AUTO_INSTALL=false gh --version || MISE_AUTO_INSTALL=false uv --version; } > /dev/null 2>&1; then
    echo 'the core install added managed tools' >&2
    exit 1
  fi

  [[ "$(getent passwd smoke | cut -d: -f7)" == "$(command -v zsh)" ]]
  [[ -s $HOME/.zshrc && -s $HOME/.config/mise/config.toml && -s $HOME/AGENTS.md ]]
  [[ -x $HOME/.config/mise/tasks/get-url ]]
  local kept rerun steps
  for kept in smoke@example.com keep-claude chrome-devtools-mcp-headless; do
    grep -qF "$kept" "$claude"
  done
  for kept in keep-pitchfork /keep-slug 'port = 9443'; do
    grep -qF "$kept" "$pitchfork"
  done
  lacks old-tls "$pitchfork"

  chezmoi --source /dotfiles --no-tty --error-on-conflict verify --exclude scripts
  # A second run of the scripts has nothing left to do.
  rerun="$(chezmoi --source /dotfiles --no-tty --error-on-conflict apply --include scripts)"
  [[ -z $rerun ]]

  local -a logs=(/tmp/dotfiles-setup-*.log)
  [[ ${#logs[@]} == 1 && "$(stat -c %a "${logs[0]}")" == 600 ]]
  steps="$(progress "${logs[0]}")"
  if [[ $steps != "$(< /source/tests/install-progress.txt)" ]]; then
    printf 'setup printed different steps than tests/install-progress.txt:\n%s\n' "$steps" >&2
    return 1
  fi
}

# In a terminal, setup prints color without probing the terminal's theme, whose
# replies can leak into the shell, and keeps escape codes out of the transcript.
terminal() {
  local shown
  shown="$(script -qec 'bash /source/tests/install-steps.sh probe' /dev/null)"
  [[ $shown == *$'\e[38;5;82m'* && $shown != *$'\e]11;'* && $shown != *$'\e[6n'* ]]
}

probe() {
  # shellcheck source=scripts/linux.sh
  source "$DOTFILES_DIR/scripts/linux.sh"
  # shellcheck disable=SC2034 # setup reads it
  INTERACTIVE=true
  LOG_FILE="$HOME/ui-transcript.log"
  exec > >(tee -a "$LOG_FILE") 2>&1
  ok 'Color probe' ready
  sleep 0.2
  grep -q 'Color probe' "$LOG_FILE"
  lacks $'\e' "$LOG_FILE"
}

"$1"
