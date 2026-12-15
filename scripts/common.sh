#!/usr/bin/env bash

fetch() {
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 10 "$@"
}

apply_dotfiles() {
  local -a args=(--source "$DOTFILES_DIR")
  local unattended=false rc=0
  if [[ ${DOTFILES_ASSUME_YES:-false} == true || ! -t 0 || ! -t 1 ]]; then
    unattended=true
    args+=(--no-tty --error-on-conflict)
  fi
  args+=(apply)
  printf 'chezmoi %s\n' "${args[*]}"
  chezmoi "${args[@]}" || rc=$?
  # --error-on-conflict stops without naming the file, so point to the fix.
  if [[ $rc != 0 && $unattended == true ]]; then
    echo "If a file changed since chezmoi last wrote it, run 'chezmoi --source \"$DOTFILES_DIR\" apply' in a terminal to review each conflict." >&2
  fi
  return "$rc"
}
