#!/bin/bash
# Sets up macOS. bootstrap.sh clones the dotfiles, then runs this.
set -euo pipefail

DOTFILES_DIR="${DOTFILES_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"
cd "$HOME"
unattended=false
if [[ ${DOTFILES_ASSUME_YES:-false} == true || ! -t 0 || ! -t 1 ]]; then
  unattended=true
fi

# Apple's command line tools provide git and a compiler.
if ! xcode-select -p &> /dev/null; then
  xcode-select --install
  echo 'Accept the dialog. Setup continues when the install finishes.' >&2
  until xcode-select -p &> /dev/null; do sleep 5; done
fi

command -v mise &> /dev/null || curl -fsSL https://mise.run | sh

# Before the dotfiles, because Vite+ adds a line to .zshrc and .zshenv. This uses
# the repo's tool list until the dotfiles link it into place.
export MISE_CONFIG_DIR="$DOTFILES_DIR/mise-global"
mise install --quiet

# git and gh stack use gh to sign in to GitHub.
if ! gh auth status &> /dev/null; then
  if [[ $unattended == true ]]; then
    echo "Sign in to GitHub: gh auth login --web" >&2
  else
    gh auth login --web --git-protocol https
  fi
fi

if [[ $unattended == true ]]; then
  # With no input, this stops at a file you changed and names it.
  chezmoi --source "$DOTFILES_DIR" --no-tty apply < /dev/null
else
  chezmoi --source "$DOTFILES_DIR" apply
fi
