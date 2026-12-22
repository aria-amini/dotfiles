#!/usr/bin/env bash

# Optional step catalog. Add a step here and define its label, probes, and phase below.
SETUP_STEPS=(docker tailscale pitchfork openbao t3)
T3_VERSION=0.1.7

setup_step_valid() {
  local step
  for step in "${SETUP_STEPS[@]}"; do
    [[ $1 != "$step" ]] || return 0
  done
  return 1
}

docker_installed() {
  command -v docker > /dev/null 2>&1
}

# Ubuntu derivatives report their own codename; Docker publishes the Ubuntu base codename.
ubuntu_codename() (
  # shellcheck source=/dev/null
  . "$HOST_OS_RELEASE"
  [[ ${ID:-} == ubuntu || ${ID_LIKE:-} == *ubuntu* ]] || die "Docker setup supports Ubuntu only (found ${ID:-unknown})"
  printf '%s' "${UBUNTU_CODENAME:-$VERSION_CODENAME}"
)

docker_engine_installed() {
  command -v dockerd > /dev/null 2>&1
}

# Ready means set up, not just installed. Omarchy ships Docker and pacman leaves
# services disabled, so an installed binary can still need its setup step.
docker_ready() {
  docker_installed || return 1
  docker_engine_installed || return 0
  id -nG "$USER" | grep -qw docker || return 1
  ! host_has_systemd || systemctl is-enabled --quiet docker
}

# An explicit --with request replaces the defaults for services. OpenBao, for
# the home server only, is never a default.
setup_step_default_selected() {
  local step="$1" requested="${2:-}"
  [[ $step != openbao ]] || [[ ,$requested, == *,openbao,* ]] || return 1
  [[ $step != mise_tools && -n $requested ]] || return 0
  [[ ,$requested, == *,"$step",* ]]
}

tailscale_installed() {
  command -v tailscale > /dev/null 2>&1 \
    || [[ "$(dpkg-query -W -f='${Status}' tailscale 2> /dev/null)" == 'install ok installed' ]]
}

tailscale_ready() {
  tailscale_installed || return 1
  if host_has_systemd; then
    systemctl is-enabled --quiet tailscaled || return 1
  fi
  tailscale status > /dev/null 2>&1
}

t3_service_installed() {
  [[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/t3code.service" ]]
}

setup_step_label() {
  case "$1" in
  mise_tools) printf 'Developer tools' ;;
  docker) printf 'Docker' ;;
  tailscale) printf 'Tailscale' ;;
  pitchfork) printf 'Pitchfork' ;;
  openbao) printf 'OpenBao' ;;
  t3) printf 'T3 Code' ;;
  esac
}

setup_step_installed() {
  case "$1" in
  docker) docker_ready ;;
  tailscale) tailscale_ready ;;
  pitchfork) [[ -n "$(setup_step_version pitchfork)" ]] ;;
  openbao) systemctl is-enabled --quiet openbao 2> /dev/null ;;
  t3) t3_service_installed ;;
  *) return 1 ;;
  esac
}

setup_step_version() {
  local field=1 line version
  local -a probe=() fields=()
  case "$1" in
  docker) probe=(docker --version); field=2 ;;
  tailscale) probe=(tailscale version); field=0 ;;
  pitchfork) probe=(pitchfork --version) ;;
  openbao) probe=(pacman -Q openbao) ;;
  t3)
    if [[ -f "$HOME/.t3/runtime/service-state.json" ]]; then
      probe=(jq -er '.activeVersion // empty' "$HOME/.t3/runtime/service-state.json")
    else
      probe=(t3 --version)
    fi
    field=0
    ;;
  *) return 0 ;;
  esac
  line="$(mise_probe "${probe[@]}" 2> /dev/null)" || return 0
  read -r -a fields <<< "$line"
  version="${fields[$field]:-}"
  [[ $version =~ ^v?[0-9] ]] || return 0
  printf '%s' "${version%,}"
}

phase_docker() {
  if ! docker_installed; then
    local manager
    manager="$(host_package_manager)" || return $?
    case "$manager" in
    apt) install_docker_apt ;;
    pacman) pacman_install 'Installing Docker' docker docker-buildx docker-compose ;;
    esac
  fi
  show_version Docker 2 docker --version
  if ! docker_engine_installed; then
    detail 'docker client only; skipping group and service setup'
    return
  fi
  if ! id -nG "$USER" | grep -qw docker; then
    run_task 'Adding user to docker group' --sudo usermod -aG docker "$USER"
    NOTES+=('Docker group: log out and back in to run docker without sudo')
  fi
  if host_has_systemd; then
    run_task 'Enabling Docker' --sudo systemctl enable --now docker
  else
    detail 'no systemd; start dockerd manually with: sudo dockerd'
  fi
}

install_docker_apt() {
  local codename
  codename="$(ubuntu_codename)"
  run_task 'Creating the Docker key directory' --sudo install -m 0755 -d /etc/apt/keyrings
  run_task 'Downloading the Docker key' --sudo curl -fsSL --retry 3 \
    https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  run_task 'Setting Docker key permissions' --sudo chmod a+r /etc/apt/keyrings/docker.asc
  run_task 'Adding the Docker repository' --sudo tee /etc/apt/sources.list.d/docker.list \
    <<< "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${codename} stable"
  run_task 'Updating the Docker package index' --sudo apt-get update
  apt_install 'Installing Docker' \
    docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
}

phase_tailscale() {
  if ! host_has_systemd; then
    detail 'no systemd; skipping Tailscale service setup'
    return
  fi
  need_sudo
  if ! tailscale_installed; then
    local manager
    manager="$(host_package_manager)" || return $?
    case "$manager" in
    apt) run_script 'Installing Tailscale' https://tailscale.com/install.sh sh ;;
    pacman) pacman_install 'Installing Tailscale' tailscale ;;
    esac
  fi
  show_version Tailscale 0 tailscale version
  run_task 'Enabling tailscaled' --sudo systemctl enable --now tailscaled
  if root_plain tailscale status > /dev/null 2>&1; then
    ok 'Tailscale authenticated'
  elif [[ $INTERACTIVE == true ]]; then
    detail 'Open the Tailscale login link below (timeout: 3 minutes)'
    if ! root_plain timeout 180 tailscale up; then
      warn "tailscale auth not completed; run 'sudo tailscale up' after install"
      return
    fi
  else
    warn "tailscale not authenticated; run 'sudo tailscale up' after install"
    return
  fi
  run_task 'Enabling Tailscale SSH' --sudo tailscale set --ssh=true || warn 'Tailscale SSH not enabled; check tailnet ACLs'
  run_task 'Setting Tailscale operator' --sudo tailscale set --operator="$USER" || warn 'Tailscale operator not set'
}

phase_pitchfork() {
  if ! host_has_systemd; then
    detail 'no systemd; skipping Pitchfork URL setup'
    return
  fi
  if [[ $SKIP_MANAGED_TOOLS == true ]]; then
    run 'Installing Pitchfork prerequisites' --live mise install pitchfork go
  fi
  detail 'Pitchfork installs a boot service and a local TLS certificate authority'
  local pitchfork_bin ca
  pitchfork_bin="$(mise which pitchfork)"
  ca="${XDG_STATE_HOME:-$HOME/.local/state}/pitchfork/proxy/ca.pem"
  run_task 'Enabling user service lingering' --sudo loginctl enable-linger "$USER"
  run_task 'Enabling the Pitchfork boot service' "$pitchfork_bin" boot enable
  if ! "$pitchfork_bin" supervisor status > /dev/null 2>&1; then
    run_task 'Starting the Pitchfork supervisor' "$pitchfork_bin" supervisor start
  fi
  # The supervisor writes the proxy CA asynchronously after start.
  for _ in {1..20}; do
    [[ -f $ca ]] && break
    sleep 0.5
  done
  [[ -f $ca ]] || die "Pitchfork did not generate its CA certificate at $ca"
  if ! "$pitchfork_bin" proxy status | grep -q 'Trusted: yes'; then
    run_task 'Trusting the Pitchfork CA' --sudo "$pitchfork_bin" proxy trust
  fi
  install_system_caddy "$ca"
}

# Caddy terminates TLS for the Pitchfork URLs and the other tailnet sites. It
# runs as the caddy-lab system service, under its own account, so agents (which
# run as the login user) cannot change its binary, config, certificates, or
# Cloudflare token. Changing a site means rerunning this step:
# sudo -v && scripts/bootstrap.sh --with pitchfork --yes
CADDY_LAB_LIB=/usr/local/lib/caddy-lab
CADDY_LAB_ETC=/etc/caddy-lab

install_system_caddy() {
  local ca="$1" source="$DOTFILES_DIR/scripts/linux/caddy" staging
  local token="$HOME/.config/personal-secrets/caddy.env"
  need_sudo || return $?
  if ! root_plain test -s "$CADDY_LAB_ETC/cloudflare.env"; then
    if [[ ! -s $token ]]; then
      warn "Caddy not set up: add $token with a line: export CF_API_TOKEN=<Cloudflare API token>, then rerun"
      return
    fi
    # The token moves to a root-only file; the agent-readable copy goes away.
    staging="$(umask 077 && mktemp -d "${TMPDIR:-/tmp}/caddy-lab-XXXXXX")"
    (
      unset CF_API_TOKEN
      # shellcheck source=/dev/null
      source "$token"
      [[ -n ${CF_API_TOKEN:-} ]] || die "$token sets no CF_API_TOKEN"
      printf 'CF_API_TOKEN=%s\n' "$CF_API_TOKEN" > "$staging/cloudflare.env"
    ) || return $?
    run_task 'Installing the Cloudflare token' --sudo install -D -m 0600 "$staging/cloudflare.env" "$CADDY_LAB_ETC/cloudflare.env"
    rm -rf -- "$staging" "$token"
  fi
  build_caddy_cf || return $?
  staging="$(mktemp -d "${TMPDIR:-/tmp}/caddy-lab-XXXXXX")"
  chezmoi execute-template --source "$DOTFILES_DIR/home" \
    < "$source/Caddyfile.tmpl" > "$staging/Caddyfile" || return $?
  run_task 'Installing the Caddy config' --sudo install -D -m 0644 "$staging/Caddyfile" "$CADDY_LAB_ETC/Caddyfile"
  rm -rf -- "$staging"
  run_task 'Installing the Pitchfork CA for Caddy' --sudo install -D -m 0644 "$ca" "$CADDY_LAB_ETC/pitchfork-ca.pem"
  run_task 'Installing the Caddy launcher' --sudo install -D -m 0755 "$source/start" "$CADDY_LAB_LIB/start"
  run_task 'Installing the Caddy service' --sudo install -D -m 0644 "$source/caddy-lab.service" /etc/systemd/system/caddy-lab.service
  run_task 'Reloading systemd' --sudo systemctl daemon-reload
  run_task 'Enabling Caddy' --sudo systemctl enable caddy-lab
  run_task 'Restarting Caddy' --sudo systemctl restart caddy-lab
}

# Caddy with the Cloudflare DNS plugin, built from the pinned module in
# scripts/linux/caddy-cf. go.sum pins every dependency, so the build never trusts
# an on-demand binary. A root-owned stamp of the module's files skips unchanged
# rebuilds.
build_caddy_cf() {
  local source="$DOTFILES_DIR/scripts/linux/caddy-cf" stamp build
  stamp="$(cat "$source/go.mod" "$source/go.sum" "$source/main.go" | sha256sum)"
  stamp="${stamp%% *}"
  if [[ -x $CADDY_LAB_LIB/caddy && $(cat "$CADDY_LAB_LIB/stamp" 2> /dev/null) == "$stamp" ]]; then
    ok 'Caddy' 'up to date'
    return
  fi
  build="$(mktemp -d "${TMPDIR:-/tmp}/caddy-cf-XXXXXX")"
  # go build -C keeps mise out of the repo, whose mise.toml may be untrusted.
  run 'Building Caddy from source' env GOFLAGS=-mod=readonly GOTOOLCHAIN=local \
    mise exec go -- go build -C "$source" -trimpath -ldflags='-s -w' \
    -o "$build/caddy" . || return $?
  printf '%s\n' "$stamp" > "$build/stamp"
  run 'Installing Caddy' --sudo install -D -m 0755 "$build/caddy" "$CADDY_LAB_LIB/caddy" || return $?
  run 'Recording the Caddy build' --sudo install -m 0644 "$build/stamp" "$CADDY_LAB_LIB/stamp" || return $?
  rm -rf -- "$build"
  ok 'Caddy' 'built from source'
}

# OpenBao runs as the Arch package's openbao system service, so agents reach it
# only through its API, where approvals apply. It starts sealed after every
# boot; unseal it with the key kept off this machine.
OPENBAO_SOURCE_DIR=scripts/linux/openbao

phase_openbao() {
  if ! host_has_systemd; then
    detail 'no systemd; skipping OpenBao'
    return
  fi
  local manager source="$DOTFILES_DIR/$OPENBAO_SOURCE_DIR" staging
  manager="$(host_package_manager)" || return $?
  if [[ $manager != pacman ]]; then
    detail 'OpenBao setup supports Arch only'
    return
  fi
  pacman_install 'Installing OpenBao' openbao
  show_version OpenBao 1 pacman -Q openbao
  staging="$(mktemp -d "${TMPDIR:-/tmp}/openbao-XXXXXX")"
  chezmoi execute-template --source "$DOTFILES_DIR/home" \
    < "$source/openbao.hcl.tmpl" > "$staging/openbao.hcl" || return $?
  run_task 'Installing the OpenBao config' --sudo install -m 0640 -o root -g openbao "$staging/openbao.hcl" /etc/openbao/openbao.hcl
  rm -rf -- "$staging"
  run_task 'Installing the OpenBao helpers' --sudo install -D -m 0755 -t /usr/local/lib/openbao "$source/snapshot" "$source/with-root"
  run_task 'Installing the snapshot service' --sudo install -m 0644 "$source/openbao-snapshot.service" "$source/openbao-snapshot.timer" /etc/systemd/system/
  run_task 'Reloading systemd' --sudo systemctl daemon-reload
  run_task 'Enabling OpenBao' --sudo systemctl enable --now openbao openbao-snapshot.timer
  NOTES+=("OpenBao starts sealed after each boot: unseal it at https://$(chezmoi execute-template --source "$DOTFILES_DIR/home" '{{ .proxy.vault }}')/ui/ with the key from Bitwarden")
  if ! root_plain test -s /etc/openbao/snapshot.token; then
    NOTES+=("OpenBao backups need a token: see $OPENBAO_SOURCE_DIR/README.md")
  fi
}

setup_t3_browser() {
  local active runtime_home runtime_bin
  active="$(setup_step_version t3)"
  runtime_home="$HOME/.t3"
  runtime_bin="$runtime_home/runtime/versions/$active/t3"
  if [[ -z $active || ! -x $runtime_bin ]]; then
    detail 'T3 runtime is not available; skipping browser setup'
    return
  fi
  # Older runtimes predate this command; upgrading T3 enables host provisioning.
  if ! "$runtime_bin" browser setup --help > /dev/null 2>&1; then
    detail 'This T3 runtime has no browser setup command; upgrade T3 to enable its browser'
    return
  fi
  # sudo changes HOME to /root. Keep the user's runtime/data path explicit so
  # setup installs the browser-specific AppArmor profile for the right instance.
  run_task 'Preparing the T3 browser sandbox and libraries' --sudo \
    env "PATH=$PATH" "T3CODE_HOME=$runtime_home" \
    "$runtime_bin" browser setup --base-dir "$runtime_home"
}

phase_t3() {
  if ! host_has_systemd; then
    detail 'no systemd; skipping T3 Code'
    return
  fi
  if [[ $SKIP_MANAGED_TOOLS == true ]]; then
    run 'Installing T3 Code prerequisites' --live mise install node jq
  fi
  detail 'T3 Code installs a systemd user service for pairing remote devices'
  local node_bin_dir
  node_bin_dir="$(dirname "$(mise -C "$DOTFILES_DIR" which node)")"
  if [[ ! -x /usr/bin/g++ ]]; then
    local manager
    manager="$(host_package_manager)" || return $?
    case "$manager" in
    apt) run_task 'Installing build tools' --sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y build-essential ;;
    pacman)
      pacman_install 'Installing build tools' base-devel
      ok 'Installing build tools'
      ;;
    esac
  fi
  local fresh=false
  t3_service_installed || fresh=true
  # An unresolved active version means a broken service, so reinstall to repair it.
  if [[ $fresh == true || -z "$(setup_step_version t3)" ]]; then
    run_task 'Installing T3 Code' env PATH="$node_bin_dir:/usr/bin:/bin" CC=/usr/bin/gcc CXX=/usr/bin/g++ \
      NPM_CONFIG_CACHE="$HOME/.cache/npm-t3" "$node_bin_dir/npx" --yes "t3@$T3_VERSION" service install
  fi
  if [[ $fresh == true ]]; then
    NOTES+=($'Pair a device:\n  t3 pair --tailscale --tailscale-serve-port 8443\n  then scan the QR code')
  fi
  setup_t3_browser
}
