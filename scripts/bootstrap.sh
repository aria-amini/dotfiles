#!/usr/bin/env bash
# Installs chezmoi, clones the dotfiles, and runs this system's setup script.
set -euo pipefail

usage='Usage: bootstrap.sh [options]

  --with SERVICES   Linux services to install without asking:
                    docker,tailscale,pitchfork,t3
  --branch BRANCH   branch to clone on a new machine
  --yes             never ask, and skip anything that needs a sign-in'

branch=''
while (($#)); do
  case "$1" in
  --with) export DOTFILES_WITH="${2:?needs a list of services}"; shift ;;
  --branch) branch="${2:?needs a branch name}"; shift ;;
  --yes) export DOTFILES_ASSUME_YES=true ;;
  -h | --help) echo "$usage"; exit ;;
  *) echo "$usage" >&2; exit 2 ;;
  esac
  shift
done

case "$(uname -s)" in
Linux) setup=linux.sh ;;
Darwin) setup=darwin.sh ;;
*) echo 'On Windows, run bootstrap.ps1 in PowerShell.' >&2; exit 1 ;;
esac

export PATH="$HOME/.local/bin:$PATH"
command -v chezmoi > /dev/null || curl -fsSL https://get.chezmoi.io | sh -s -- -b "$HOME/.local/bin"

# Git may not be installed yet, so chezmoi clones with its own.
chezmoi init --use-builtin-git=true ${branch:+--branch "$branch"} aria-amini
DOTFILES_DIR="$(chezmoi execute-template '{{ .chezmoi.workingTree }}')"
export DOTFILES_DIR
bash "$DOTFILES_DIR/scripts/$setup"
