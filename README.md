# Dotfiles

Personal machine setup managed with chezmoi and mise.

## Install

macOS and Linux (Ubuntu, Debian, or Arch and its derivatives such as Omarchy;
setup picks apt or pacman from `/etc/os-release`):

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/aria-amini/dotfiles/main/bootstrap.sh)
```

Setup asks for the age key that decrypts secrets (see
[secrets](docs/secrets.md)); press Enter to skip it. On macOS it also opens a
browser to sign in to GitHub. Linux reminds you to run `gh auth login --web`.

Windows (PowerShell), with Developer Mode on (Settings > System > Advanced > For
developers) so chezmoi can link `~/.claude/skills` to `~/.agents/skills`. If
`~/.claude/skills` is already a folder, move its contents into
`~/.agents/skills` and delete it first.

```powershell
irm https://raw.githubusercontent.com/aria-amini/dotfiles/main/bootstrap.ps1 | iex
```

## Options

Pass options after the command, for example `--profile core --yes`. Run
`bootstrap.sh --help` for the full list.

- `--profile core` (Linux) installs base packages, Nix, the dotfiles, and the
  login shell. `full`, the default, also installs the mise tools and the
  `gh stack` extension.
- `--with docker,tailscale,pitchfork,t3,hermes` (Linux full) adds optional
  steps. `hermes`, for the home server only, blocks the Hermes agent
  containers from the LAN and the tailnet, turns on expiry for
  `hermes-grant` site grants, and deletes medical, payment, and email chats
  with the assistant after 30 days. It needs `ufw` and `ufw-docker`, and the
  menu never selects it by default.
- `--skip-managed-tools` (Linux) skips the mise tools and `gh stack`.

If the `gh stack` install fails, apply stops. Fix the cause and rerun setup or
`chezmoi apply`.

## Hosts

`home/.chezmoitemplates/host-kind` sorts machines into `mac`, `linux` (the home
server), `windows`, and `other`. Ignore rules and `TAILSCALE_IP` depend on it.

## Agent browser

On Windows and the home server, chezmoi sets the `chrome-devtools` MCP server
in `~/.claude.json` and leaves the rest of the file alone. The `browser` skill
explains its use.

- **Home server:** the `agent-browser.target` user units run a headful
  Chromium on a virtual display (Xvfb `:99`) with its own persistent profile,
  DevTools on `127.0.0.1:9222`, and a noVNC viewer on `127.0.0.1:6080` that
  Tailscale Serve publishes on `:8445`. `run_onchange_after_agent_browser.sh`
  installs a pinned noVNC and starts them. It skips the start when
  `xorg-server-xvfb`, `chromium`, `x11vnc`, or mise's `uv` is missing, or when
  no user session is running, and doesn't rerun on its own. Fix the cause,
  then run `systemctl --user daemon-reload` and
  `systemctl --user enable --now agent-browser.target`. Sign in to sites
  through the viewer once; agents keep those sign-ins. The MCP launcher checks
  for the agent browser once, when a session starts; if it is down then, the
  session uses a headless Playwright Chromium with a throwaway profile
  (`npx playwright install chromium`) until you start a new one.
- **Windows:** attaches to your running Helium browser and its sign-ins. Update
  Helium to 144 or later, turn on remote debugging at
  `chrome://inspect/#remote-debugging`, and start a new Claude Code session.
  Helium asks before each agent connects. A connected agent can act in every tab
  and signed-in site, so allow it only for a browser task you started.

## T3 browser on Linux

The optional `t3` step runs `t3 browser setup`, which installs the browser
libraries and AppArmor rule Ubuntu needs. To run it on an existing install:

```sh
sudo env "PATH=$PATH" "T3CODE_HOME=${T3CODE_HOME:-$HOME/.t3}" t3 browser setup
```

`T3CODE_HOME` must stay explicit, or sudo looks under `/root/.t3`.
