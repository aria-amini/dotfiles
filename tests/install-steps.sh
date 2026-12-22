#!/usr/bin/env bash
# The steps tests/install.sh runs as a normal user inside the container.
set -Eeuo pipefail
trap 'printf "Failed at line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"

pitchfork="$HOME/.config/pitchfork/config.toml"

install() {
  # Chezmoi edits this file in place. Start with real content in it, so verify
  # can tell that a machine's own settings survive.
  mkdir -p "$(dirname "$pitchfork")"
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
  bash /dotfiles/scripts/linux.sh | tee /tmp/setup.log
}

lacks() {
  if grep -qF "$1" "$2"; then
    echo "unexpected '$1' in $2" >&2
    return 1
  fi
}

verify() {
  git --version
  zsh --version
  mise --version
  gcc --version
  # Setup was told to leave out the managed tools.
  if { MISE_AUTO_INSTALL=false gh --version || MISE_AUTO_INSTALL=false uv --version; } > /dev/null 2>&1; then
    echo 'setup installed managed tools' >&2
    exit 1
  fi

  [[ "$(getent passwd smoke | cut -d: -f7)" == "$(command -v zsh)" ]]
  [[ -s $HOME/.zshrc && -s $HOME/.config/mise/config.toml && -s $HOME/AGENTS.md ]]
  [[ -x $HOME/.config/mise/tasks/get-url ]]
  local kept rerun steps
  for kept in keep-pitchfork /keep-slug 'port = 9443'; do
    grep -qF "$kept" "$pitchfork"
  done
  lacks old-tls "$pitchfork"

  chezmoi --source /dotfiles --no-tty --error-on-conflict verify --exclude scripts
  # A second run of the scripts has nothing left to do.
  rerun="$(chezmoi --source /dotfiles --no-tty --error-on-conflict apply --include scripts)"
  [[ -z $rerun ]]

  # The section, check, and note lines, without tool versions.
  steps="$(grep -E '^(▸|✓|  ✓|  !|Restart|Sign in)' /tmp/setup.log | sed -E 's/ +[0-9.]*$//')"
  diff - <(echo "$steps") << 'EOF'
▸ System
  ✓ Zsh
  ✓ Git
  ✓ Mise
▸ Dotfiles
  ✓ Dotfiles               applied
✓ Setup complete
Restart to use Zsh everywhere.
EOF
}

# In a terminal, setup prints color without asking the terminal for its theme.
# The replies can leak into the shell.
terminal() {
  local shown
  shown="$(script -qec "bash -c 'source /dotfiles/scripts/linux.sh; ok Color'" /dev/null)"
  [[ $shown == *$'\e[38;5;82m'* && $shown != *$'\e]11;'* && $shown != *$'\e[6n'* ]]
}

"$1"
