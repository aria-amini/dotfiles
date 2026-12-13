#!/usr/bin/env bash

# Optional step catalog. Add a step here and define its label, probes, and phase below.
SETUP_STEPS=(docker tailscale pitchfork t3 hermes)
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

# An explicit --with request replaces the defaults for services. The Hermes
# firewall is only for the home server, so it is never selected by default.
setup_step_default_selected() {
  local step="$1" requested="${2:-}"
  [[ $step != mise_tools ]] || return 0
  [[ -n $requested || $step == hermes ]] || return 0
  [[ ,$requested, == *,"$step",* ]]
}

# Hermes agent containers use subnets inside this range (see
# ~/.hermes-agents/*/compose.yaml). Its route rules keep them off the LAN,
# the tailnet, and cloud metadata while leaving the internet open, and an
# input rule keeps them off this host's own services.
HERMES_AGENT_SUBNET=172.30.8.0/21
HERMES_BLOCKED_NETWORKS=(10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10 169.254.0.0/16)
HERMES_RULE_COMMENT='hermes agents: no LAN or tailnet'

# Reading UFW rules needs root, so this reports ready only when sudo is cached.
hermes_ready() {
  local rules
  rules="$(sudo -n ufw status 2> /dev/null)" || return 1
  grep -q '^Status: active' <<< "$rules" || return 1
  [[ $(grep -c "$HERMES_RULE_COMMENT" <<< "$rules") -gt ${#HERMES_BLOCKED_NETWORKS[@]} ]]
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
  t3) printf 'T3 Code' ;;
  hermes) printf 'Hermes agent firewall' ;;
  esac
}

setup_step_installed() {
  case "$1" in
  docker) docker_ready ;;
  tailscale) tailscale_ready ;;
  pitchfork) [[ -n "$(setup_step_version pitchfork)" ]] ;;
  t3) t3_service_installed ;;
  hermes) hermes_ready ;;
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
    run 'Installing Pitchfork prerequisite' --live mise install pitchfork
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

# UFW only filters container traffic once ufw-docker routes Docker's forward
# chain through it, which Omarchy sets up.
phase_hermes() {
  if ! command -v ufw > /dev/null 2>&1 || ! command -v ufw-docker > /dev/null 2>&1; then
    die 'The Hermes agent firewall needs ufw and ufw-docker'
  fi
  # Rules added to an inactive UFW block nothing.
  sudo ufw status | grep -q '^Status: active' \
    || die 'UFW is off, so the Hermes agent firewall would do nothing. Turn it on with: sudo ufw enable'
  detail "Blocking Hermes agent containers ($HERMES_AGENT_SUBNET) from private networks"
  local dst
  for dst in "${HERMES_BLOCKED_NETWORKS[@]}"; do
    run_task "Blocking Hermes agents from $dst" --sudo \
      ufw route deny from "$HERMES_AGENT_SUBNET" to "$dst" comment "$HERMES_RULE_COMMENT"
  done
  # First, so it beats any allow rule (such as SSH from anywhere).
  run_task 'Blocking Hermes agents from this host' --sudo \
    ufw insert 1 deny in from "$HERMES_AGENT_SUBNET" comment "$HERMES_RULE_COMMENT"
  if host_has_systemd; then
    run_task 'Enabling expiry of Hermes site grants' systemctl --user enable --now hermes-grant-prune.timer \
      || warn 'Run after chezmoi apply: systemctl --user enable --now hermes-grant-prune.timer'
    run_task 'Enabling deletion of old Hermes chats' systemctl --user enable --now hermes-chat-prune.timer \
      || warn 'Run after chezmoi apply: systemctl --user enable --now hermes-chat-prune.timer'
  fi
  NOTES+=($'Start a Hermes agent:\n  docker compose -f ~/.hermes-agents/<agent>/compose.yaml up -d')
}
