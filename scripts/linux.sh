#!/usr/bin/env bash
# Sets up Arch or Ubuntu. bootstrap.sh clones the dotfiles, then runs this with:
#   DOTFILES_WITH                 services to install without asking
#   DOTFILES_ASSUME_YES           true to never ask
#   DOTFILES_SKIP_MANAGED_TOOLS   true to leave out the mise tools
set -Eeuo pipefail
STEP=start
trap 'echo "✗ Setup failed at: $STEP" >&2' ERR

DOTFILES_DIR="${DOTFILES_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"
# Keep mise from reading the config of the folder setup starts in.
cd "$HOME"

SERVICES=(docker tailscale pitchfork t3)
declare -A NAMES=([docker]=Docker [tailscale]=Tailscale [pitchfork]=Pitchfork [t3]='T3 Code')
# Containers have no systemd to run services with.
[[ -d /run/systemd/system ]] || SERVICES=()
NOTES=()
INTERACTIVE=false
if [[ -t 0 && -t 1 && ${DOTFILES_ASSUME_YES:-false} != true ]]; then
  INTERACTIVE=true
fi

# Output

# gum asks the terminal for its colors, and the replies can leak into the shell.
# It doesn't ask when TERM is screen. Version 2 asks anyway, and its menus ignore
# the space bar.
GUM_VERSION=0.17.0
gum() {
  TERM=screen-256color MISE_GUM_VERSION=$GUM_VERSION command gum "$@"
}

# Prints its last argument. The others are gum style flags.
say() {
  if [[ $INTERACTIVE == true ]]; then
    gum style "$@"
  else
    printf '%s\n' "${*: -1}"
  fi
}

section() {
  STEP="$1"
  say --margin '1 0 0 0' --bold --foreground 99 "▸ $1"
}

ok() {
  say --foreground 82 "$(printf '  ✓ %-22s %s' "$1" "${2:-}")"
}

warn() {
  say --foreground 214 "  ! $1"
  NOTES+=("$1")
}

# Runs a command behind a spinner, which prints its output only if it fails.
run() {
  local label="$1"
  STEP="$label"
  shift
  if [[ $INTERACTIVE == true ]]; then
    gum spin --show-error --title "  $label..." -- "$@"
  else
    printf '  %s...\n' "$label"
    "$@"
  fi
}

# The spinner would hide a password prompt, so ask before it starts.
ask_sudo() {
  sudo -n true 2> /dev/null && return
  [[ $INTERACTIVE == true ]] || { echo "✗ sudo needs a password. Run 'sudo -v', then rerun setup." >&2; return 1; }
  sudo -v
}

root() {
  local label="$1"
  shift
  # A caller that handles failure turns off errexit in here.
  ask_sudo || return
  run "$label" sudo "$@"
}

run_installer() {
  local script
  script="$(curl -fsSL --retry 3 "$2")"
  ask_sudo
  run "$1" sh -c "$script"
}

# The first version number a command prints, without letting mise install it.
version() {
  MISE_AUTO_INSTALL=false "$@" 2> /dev/null | grep -oEm1 '[0-9]+(\.[0-9]+)+' | head -n1 || true
}

# Menu

is_ready() {
  case "$1" in
  docker) systemctl is-enabled docker && id -nG "$USER" | grep -w docker ;;
  tailscale) systemctl is-enabled tailscaled && tailscale status ;;
  pitchfork) systemctl is-active caddy-lab ;;
  # The desktop app brings its own server and command.
  t3) [[ -f $HOME/.config/systemd/user/t3code.service || -x $HOME/.t3/bin/t3 ]] ;;
  esac > /dev/null 2>&1
}

row() {
  printf '%-20s %-28s %s' "$@"
}

# Prints the chosen steps, one per line.
choose_steps() {
  local header service tools missing
  tools="$(mise ls --global --no-header)"
  missing="$(grep -c '(missing)' <<< "$tools" || true)"
  tools="$(wc -l <<< "$tools")"
  local -a options=("$(row 'Developer tools' "$((tools - missing))/$tools installed" Sync)|tools")
  header="      $(row Tool 'Version / Status' Action)"
  for service in "${SERVICES[@]}"; do
    if is_ready "$service"; then
      header+=$'\n\e[38;5;82m'"    ✓ $(row "${NAMES[$service]}" "$(version "$service" --version)" Ready)"$'\e[0m'
    else
      options+=("$(row "${NAMES[$service]}" 'Not set up' Install)|$service")
    fi
  done
  gum choose --no-limit --selected '*' --label-delimiter '|' \
    --header "$header"$'\n\nChoose setup steps' \
    --cursor-prefix '[ ] ' --selected-prefix '[x] ' --unselected-prefix '[ ] ' "${options[@]}"
}

# Services

setup_docker() {
  if ! command -v docker > /dev/null; then
    if command -v pacman > /dev/null; then
      root 'Installing Docker' pacman -S --needed --noconfirm docker docker-buildx docker-compose
    else
      run_installer 'Installing Docker' https://get.docker.com
    fi
  fi
  root 'Enabling Docker' systemctl enable --now docker
  if ! id -nG "$USER" | grep -qw docker; then
    root 'Adding you to the docker group' usermod -aG docker "$USER"
    NOTES+=('Log in again to run Docker without sudo.')
  fi
}

setup_tailscale() {
  command -v tailscale > /dev/null || run_installer 'Installing Tailscale' https://tailscale.com/install.sh
  root 'Enabling Tailscale' systemctl enable --now tailscaled
  if ! sudo tailscale status > /dev/null 2>&1; then
    if [[ $INTERACTIVE == false ]] || ! sudo tailscale up; then
      warn "Tailscale isn't signed in. Run 'sudo tailscale up', then rerun setup."
      return
    fi
  fi
  root 'Letting you run Tailscale without sudo' tailscale set --operator="$USER"
  root 'Turning on Tailscale SSH' tailscale set --ssh \
    || warn "Tailscale SSH is off. Check the tailnet's access rules."
}

setup_pitchfork() {
  local ca="$HOME/.local/state/pitchfork/proxy/ca.pem" pitchfork
  run 'Installing Pitchfork' mise install pitchfork
  # Dev servers inherit its PATH, so don't start it through mise's shim.
  pitchfork="$(mise which pitchfork)"
  root 'Keeping your services running after logout' loginctl enable-linger "$USER"
  run 'Enabling Pitchfork at boot' "$pitchfork" boot enable
  "$pitchfork" supervisor status > /dev/null 2>&1 || run 'Starting Pitchfork' "$pitchfork" supervisor start
  # Pitchfork writes its certificate authority shortly after it starts.
  run "Waiting for Pitchfork's certificate" timeout 10 bash -c "until [[ -f '$ca' ]]; do sleep 0.5; done"
  if ! "$pitchfork" proxy status | grep 'Trusted: yes' > /dev/null; then
    root "Trusting Pitchfork's certificate" "$pitchfork" proxy trust
  fi
  setup_caddy "$ca"
}

# Caddy terminates TLS for the Pitchfork URLs and the other tailnet sites. It
# runs as the caddy-lab system service, under its own account, so agents (which
# run as the login user) cannot change its binary, config, certificates, or
# Cloudflare token. After changing a site, rerun this step:
# sudo -v && scripts/bootstrap.sh --with pitchfork --yes
setup_caddy() {
  local ca="$1" etc=/etc/caddy-lab source="$DOTFILES_DIR/scripts/linux/caddy" arch=amd64 tmp
  ask_sudo
  if ! sudo test -s $etc/cloudflare.env; then
    warn "Caddy needs a Cloudflare token. As root, write CF_API_TOKEN=<token> to $etc/cloudflare.env with mode 600, then rerun setup."
    return
  fi
  tmp="$(mktemp -d)"
  cp "$ca" "$tmp/pitchfork-ca.pem"
  chezmoi execute-template --source "$DOTFILES_DIR/home" < "$source/Caddyfile.tmpl" > "$tmp/Caddyfile"
  # Standard Caddy has no Cloudflare DNS plugin, so this comes from Caddy's own
  # download service, which compiles it in. That always serves the newest Caddy
  # and has no checksum to pin, so stop here unless it can read the config.
  [[ $(uname -m) != aarch64 ]] || arch=arm64
  run 'Downloading Caddy' curl -fsSL --retry 3 -o "$tmp/caddy" \
    "https://caddyserver.com/api/download?os=linux&arch=$arch&p=github.com/caddy-dns/cloudflare"
  chmod +x "$tmp/caddy"
  "$tmp/caddy" adapt --config "$tmp/Caddyfile" > /dev/null
  root 'Installing Caddy' install -D -t /usr/local/lib/caddy-lab "$tmp/caddy" "$source/start"
  root "Installing Caddy's config" install -D -m 644 -t $etc "$tmp/Caddyfile" "$tmp/pitchfork-ca.pem"
  root "Installing Caddy's service" install -D -m 644 -t /etc/systemd/system "$source/caddy-lab.service"
  root 'Reloading systemd' systemctl daemon-reload
  root 'Enabling Caddy' systemctl enable caddy-lab
  root 'Restarting Caddy' systemctl restart caddy-lab
  rm -r "$tmp"
}

setup_t3() {
  local t3="$HOME/.local/bin/t3"
  run_installer 'Installing T3 Code' https://t3.codes/install.sh
  run "Installing T3 Code's service" "$t3" service install
  # sudo changes HOME, so name the folder that holds this user's T3 data.
  root "Preparing T3 Code's browser" "$t3" browser setup --base-dir "$HOME/.t3"
  NOTES+=($'Pair a device, then scan the QR code:\n  t3 pair --tailscale --tailscale-serve-port 8443')
}

main() {
  local step choice zsh with="${DOTFILES_WITH:-}"
  local -a steps=()
  [[ ${DOTFILES_SKIP_MANAGED_TOOLS:-false} == true ]] || steps=(tools)
  for step in ${with//,/ }; do
    [[ -v NAMES[$step] ]] || { echo "unknown service: $step" >&2; exit 2; }
    steps+=("$step")
  done

  command -v mise > /dev/null || curl -fsSL https://mise.run | sh
  # Use the repo's tool list until the dotfiles link it into place.
  export MISE_CONFIG_DIR="$DOTFILES_DIR/mise-global"
  mise install --quiet "gum@$GUM_VERSION"
  say --border double --border-foreground 212 --padding '1 3' --margin '1 0' \
    --align center --width 44 $'dotfiles\ngithub.com/aria-amini/dotfiles'
  if [[ $INTERACTIVE == true && -z $with ]]; then
    choice="$(choose_steps)"
    mapfile -t steps <<< "$choice"
  fi

  section System
  if command -v pacman > /dev/null; then
    # No -y: refreshing without a full upgrade can leave Arch partly upgraded.
    root 'Installing base packages' pacman -S --needed --noconfirm base-devel git zsh
  else
    root 'Updating the package index' apt-get -o Acquire::Retries=3 update
    root 'Installing base packages' env DEBIAN_FRONTEND=noninteractive \
      apt-get install -y build-essential git zsh
  fi
  zsh="$(command -v zsh)"
  if [[ "$(getent passwd "$USER" | cut -d: -f7)" != "$zsh" ]]; then
    root 'Making Zsh your login shell' usermod -s "$zsh" "$USER"
    NOTES+=('Restart to use Zsh everywhere.')
  fi
  ok Zsh "$(version zsh --version)"
  ok Git "$(version git --version)"
  ok Mise "$(version mise --version)"

  # Before the dotfiles, because Vite+ adds a line to .zshrc and .zshenv.
  if [[ " ${steps[*]} " == *' tools '* ]]; then
    section 'Developer tools'
    mise install
    ok 'Developer tools' 'up to date'
    gh auth status > /dev/null 2>&1 || NOTES+=('Sign in to GitHub: gh auth login --web')
  else
    # The gh-stack script reads this.
    export DOTFILES_SKIP_MANAGED_TOOLS=true
  fi

  section Dotfiles
  if [[ $INTERACTIVE == true ]]; then
    chezmoi --source "$DOTFILES_DIR" apply
  else
    # With no input, this stops at a file you changed and names it.
    chezmoi --source "$DOTFILES_DIR" --no-tty apply < /dev/null
  fi
  unset MISE_CONFIG_DIR
  ok Dotfiles applied

  for step in "${steps[@]}"; do
    [[ -v NAMES[$step] ]] || continue
    section "${NAMES[$step]}"
    "setup_$step"
    ok "${NAMES[$step]}" "$(version "$step" --version)"
  done

  say --border rounded --border-foreground 82 --padding '0 3' --margin '1 0' '✓ Setup complete'
  for step in "${NOTES[@]}"; do
    say --foreground 214 "$step"
  done
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main
fi
