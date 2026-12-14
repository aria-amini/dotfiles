# Dotfiles

Personal machine setup managed with chezmoi and mise.

## macOS and Linux

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/aria-amini/dotfiles/main/scripts/bootstrap.sh)
```

Press Enter at the age key prompt to skip encrypted files.
Append `--help` for options or `--dry-run` to preview setup.

## Windows

Enable Developer Mode so chezmoi can create symlinks. If `~/.claude/skills` is
a regular directory, move its contents into `~/.agents/skills` and remove the
empty directory first. Run the installer in PowerShell.

```powershell
irm https://raw.githubusercontent.com/aria-amini/dotfiles/main/scripts/bootstrap.ps1 | iex
```
