# Dotfiles

Personal machine setup managed with chezmoi and mise.

## Bootstrap

Run the bootstrap script for your OS. The shell script detects the OS and runs
`setup/linux.sh` or `setup/darwin.sh`.

macOS and Linux:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/aria-amini/dotfiles/main/bootstrap.sh)
```

Windows (PowerShell):

Turn on Developer Mode first (Settings > System > Advanced > For developers).
Chezmoi links `~/.claude/skills` to `~/.agents/skills`, and Windows lets a normal account create symbolic links only in Developer Mode.
If `~/.claude/skills` already exists as a folder, move its contents into `~/.agents/skills` and remove it before you apply.

```powershell
irm https://raw.githubusercontent.com/aria-amini/dotfiles/main/bootstrap.ps1 | iex
```

## Options

Pass bootstrap options after the command:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/aria-amini/dotfiles/main/bootstrap.sh) --profile core --yes
```

Run `bootstrap.sh --help` to list options.

Linux core installs base packages, bootstrap tools, Nix, dotfiles, and the login shell.
Linux full also installs managed tools.
Use `--skip-managed-tools` to skip the managed tool catalog and the plugin during setup.
Select optional steps with `--with docker,tailscale,pitchfork,t3,wsl_interop` on the full profile.
The `wsl_interop` step turns off Windows PATH interop and Windows drive automount. It applies to WSL only and needs `wsl.exe --shutdown` to take effect.

Without a terminal, a target that changed since Chezmoi last wrote it stops the apply.
The failure names no file. Rerun `chezmoi apply` in a terminal to review each conflict,
or rerun bootstrap with `--skip-conflicts` to skip every conflicted target and apply the rest.

Full-profile plugin failures stop apply. Correct the failure, then repeat setup or Chezmoi apply to retry.
Direct Linux Chezmoi apply installs the plugin unless `DOTFILES_PROFILE=core` or `DOTFILES_SKIP_MANAGED_TOOLS=true`.

## Caddy credential

Caddy loads its Cloudflare token from `~/.config/personal-secrets/caddy.env`. Chezmoi stores that file age-encrypted.
See [the credential guide](docs/secrets.md) for setup and restore steps.

## Host kinds

Chezmoi derives a host kind in `home/.chezmoitemplates/host-kind`. The kinds are `mac`, `wsl`, `linux` (the Lima VM), `windows`, and `other`.
Ignore rules and `TAILSCALE_IP` read the host kind. WSL skips the Caddy and Pitchfork config files.

### Agent browser

On Windows and the Lima VM, Chezmoi manages one key in `~/.claude.json`: the `chrome-devtools` MCP server.
Claude Code keeps sign-in and session state in the rest of that file, so the modify template passes everything else through.
The `browser` skill tells agents how to use it. Windows deploys only that skill from `~/.agents/skills`, plus `about-me` once the age key is set up, through the same `~/.claude/skills` link as the VM.

On the VM, `~/.local/bin/chrome-devtools-mcp-headless` starts the newest Playwright Chromium headless, with a throwaway profile.
Install the browser once with `npx playwright install chromium`.

On Windows, the server attaches Claude Code to your running Helium browser, with its sign-ins.
Turn it on once per machine:

1. Update Helium to version 144 or later.
2. Open `chrome://inspect/#remote-debugging` in Helium and turn on remote debugging.
3. Start a new Claude Code session. Helium asks you to allow each new agent connection.

While a connection is open, the agent can read and act in every tab and signed-in site in that profile.
Allow it only when you started a browser task.

On WSL, the setup menu does not preselect Docker. Docker Desktop provides the client.
To install the Docker engine, select Docker in the menu or pass `--with docker`.

### T3 browser on Linux

The optional T3 setup step also runs `t3 browser setup` on runtimes that support
it. This installs the browser libraries and the browser-specific AppArmor rule
needed on Ubuntu hosts that restrict unprivileged user namespaces. It leaves the
system-wide restriction enabled and is safe to repeat.

For an existing installation, run:

```sh
sudo env "PATH=$PATH" "T3CODE_HOME=${T3CODE_HOME:-$HOME/.t3}" t3 browser setup
```

Keep `T3CODE_HOME` explicit under sudo: the dotfiles launcher otherwise looks for
its active runtime under `/root/.t3`.
