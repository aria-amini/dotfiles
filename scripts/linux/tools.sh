#!/usr/bin/env bash

managed_tool_names() {
  awk '
    FNR == 1 { tools = 0 }
    /^\[tools\.("[^"]+"|[A-Za-z0-9_-]+)\][[:space:]]*(#.*)?$/ {
      name = $0
      sub(/^\[tools\./, "", name)
      sub(/\].*$/, "", name)
      gsub(/"/, "", name)
      if (!seen[name]++) print name
    }
    /^\[tools\]/ { tools = 1; next }
    /^\[/ { tools = 0 }
    tools && /^[[:space:]]*("[^"]+"|[A-Za-z0-9_-]+)[[:space:]]*=/ {
      sub(/[[:space:]]*=.*/, "")
      gsub(/["[:space:]]/, "")
      if (!seen[$0]++) print
    }
  ' "$DOTFILES_DIR/mise-global/config.toml" "$DOTFILES_DIR"/mise-global/conf.d/*.toml
}

managed_tools_status() {
  local -a catalog=()
  mapfile -t catalog < <(managed_tool_names)
  local count=${#catalog[@]} tools name installed=0
  local -A available=()
  if ! command -v mise > /dev/null 2>&1; then
    printf '0/%s installed; install' "$count"
    return
  fi
  if ! tools="$(MISE_COLOR=false mise_probe mise ls --installed --no-header 2> /dev/null)"; then
    printf '?/%s installed; sync' "$count"
    return
  fi
  while read -r name _; do
    [[ -n $name ]] || continue
    available["$name"]=true
  done <<< "$tools"
  for name in "${catalog[@]}"; do
    [[ ${available[$name]:-false} == false ]] || installed=$((installed + 1))
  done
  if [[ $installed == "$count" ]]; then
    printf '%s/%s installed; sync' "$installed" "$count"
  else
    printf '%s/%s installed; install' "$installed" "$count"
  fi
}

git_at_least() {
  local have
  command -v git > /dev/null 2>&1 || return 1
  have="$(git --version 2> /dev/null | awk 'NR==1{print $3}')"
  [[ -n "$have" ]] || return 1
  [[ "$(printf '%s\n%s\n' "$have" "$1" | sort -V | head -n1)" == "$1" ]]
}

# System

phase_packages() {
  need_sudo
  local manager
  manager="$(host_package_manager)" || return $?
  case "$manager" in
  apt)
    local attempt
    for attempt in 1 2 3; do
      if run 'Updating package index' --sudo apt-get update; then
        break
      fi
      [[ $attempt != 3 ]] || return 1
      warn "apt-get update failed; retrying ($attempt/3)"
      sleep 2
    done
    apt_install 'Installing base packages' \
      software-properties-common xz-utils zsh curl ca-certificates libcap2-bin procps
    ;;
  pacman)
    pacman_install 'Installing base packages' \
      xz zsh curl ca-certificates libcap procps-ng
    ;;
  esac
  show_version Zsh 1 zsh --version
}

phase_git() {
  if ! git_at_least 2.41; then
    local manager
    manager="$(host_package_manager)" || return $?
    case "$manager" in
    apt)
      run 'Adding the Git repository' --sudo add-apt-repository -y ppa:git-core/ppa
      apt_install 'Installing Git from ppa:git-core' git
      ;;
    pacman) pacman_install 'Installing Git' git ;;
    esac
    git_at_least 2.41 || die 'git >= 2.41 required after install'
  fi
  show_version Git 2 git --version
}

phase_shell() {
  local zsh_path
  zsh_path="$(command -v zsh)"
  if [[ "$(getent passwd "$USER" | cut -d: -f7)" != "$zsh_path" ]]; then
    run 'Setting Zsh as the default shell' --sudo usermod -s "$zsh_path" "$USER"
    NOTES+=('Open a new login session to use Zsh.')
  fi
  # A lingering systemd user manager outlives logins and keeps the SHELL it
  # started with, and new desktop sessions inherit it. Point it at Zsh too.
  local manager_env
  if host_has_systemd && manager_env="$(systemctl --user show-environment 2> /dev/null)" \
    && ! grep -qxF "SHELL=$zsh_path" <<< "$manager_env"; then
    systemctl --user set-environment SHELL="$zsh_path"
  fi
  ok 'Login shell' 'Zsh'
}

phase_mise() {
  if ! command -v mise > /dev/null 2>&1; then
    run_script 'Installing mise' https://mise.run sh
  fi
  export PATH="$HOME/.local/share/mise/shims:$PATH"
  show_version Mise 0 mise --version
}

phase_github_notice() {
  mise_probe gh --version > /dev/null 2>&1 || return 0
  mise_probe gh auth status > /dev/null 2>&1 || NOTES+=('Optional GitHub sign-in: gh auth login --web')
}

# Dotfiles

phase_nix() {
  if ! command -v nix > /dev/null 2>&1; then
    # The managed zshrc already provides the Nix PATH.
    run_script 'Installing Nix' https://nixos.org/nix/install sh --no-daemon --no-modify-profile
  fi
  if [[ -e "$HOME/.nix-profile/etc/profile.d/nix.sh" ]]; then
    # shellcheck source=/dev/null
    . "$HOME/.nix-profile/etc/profile.d/nix.sh"
  fi
  command -v nix > /dev/null 2>&1 || die 'nix not on PATH after install'
  show_version Nix 2 nix --version
}

phase_mise_tools() {
  if [[ $SKIP_MANAGED_TOOLS == true ]]; then
    detail 'Managed tools skipped (debug)'
    return
  fi
  run 'Installing managed tools' --live mise install
  ok 'Managed tools' 'up to date'
  build_caddy_cf
}

# Caddy with the Cloudflare DNS plugin, built from the pinned module in
# scripts/linux/caddy-cf. go.sum pins every dependency, so the build never trusts
# an on-demand binary. A stamp of the module's files skips unchanged rebuilds.
: "${CADDY_CF_DIR:=$HOME/.local/share/caddy-cf}"
build_caddy_cf() {
  local source="$DOTFILES_DIR/scripts/linux/caddy-cf" stamp first_port
  stamp="$(cat "$source/go.mod" "$source/go.sum" "$source/main.go" | sha256sum)"
  stamp="${stamp%% *}"
  if [[ -x $CADDY_CF_DIR/caddy-cf && $(cat "$CADDY_CF_DIR/stamp" 2> /dev/null) == "$stamp" ]]; then
    ok 'Caddy' 'up to date'
    return
  fi
  mkdir -p "$CADDY_CF_DIR"
  # go build -C keeps mise out of the repo, whose mise.toml may be untrusted.
  run 'Building Caddy from source' env GOFLAGS=-mod=readonly GOTOOLCHAIN=local \
    mise exec go -- go build -C "$source" -trimpath -ldflags='-s -w' \
    -o "$CADDY_CF_DIR/caddy-cf.new" . || return $?
  first_port="$(sysctl -n net.ipv4.ip_unprivileged_port_start)"
  if ((first_port > 443)); then
    run 'Allowing Caddy to bind port 443' --sudo \
      setcap cap_net_bind_service=+ep "$CADDY_CF_DIR/caddy-cf.new" || return $?
  fi
  mv -f "$CADDY_CF_DIR/caddy-cf.new" "$CADDY_CF_DIR/caddy-cf"
  printf '%s\n' "$stamp" > "$CADDY_CF_DIR/stamp"
  ok 'Caddy' 'built from source'
}

phase_dotfiles() {
  # shellcheck disable=SC2016,SC2153
  run 'Applying dotfiles' env DOTFILES_PROFILE="$PROFILE" DOTFILES_SKIP_MANAGED_TOOLS="$SKIP_MANAGED_TOOLS" bash -Eeuo pipefail -c '
    DOTFILES_DIR="$1"
    source "$DOTFILES_DIR/scripts/common.sh"
    apply_dotfiles
  ' _ "$DOTFILES_DIR" || return $?
  ok 'Dotfiles' 'applied'
}
