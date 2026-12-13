# Secrets

Chezmoi stores secrets age-encrypted in this repo, so no secret server is
needed. Two files use it: the Caddy Cloudflare token and the `about-me` agent
skill. Never paste the age key or a token into chat.

## Restore on a new machine

`bootstrap.sh` asks for the key when the repo holds encrypted files. Paste the
`AGE-SECRET-KEY-...` line from Bitwarden; the input stays hidden. Press Enter to
skip, and chezmoi ignores the encrypted files (Caddy then does not start).

With `--yes` or no terminal, pass the key file instead:

```sh
DOTFILES_AGE_KEY_FILE=/path/to/age-key.txt bash <(curl -fsSL https://raw.githubusercontent.com/aria-amini/dotfiles/main/bootstrap.sh) --yes
```

Setup never overwrites an existing `chezmoi.toml`; it prints the settings to add.

On Windows, `bootstrap.ps1` does not ask. Save the key to
`~/.config/chezmoi/age-key.txt`, add the settings below to
`~/.config/chezmoi/chezmoi.toml` with the `recipient` that
`chezmoi age-keygen -y $HOME/.config/chezmoi/age-key.txt` prints, and run
`chezmoi apply`.

## First-time setup

Only for a brand-new key. If a key exists, keep it.

```sh
umask 077
mkdir -p ~/.config/chezmoi ~/.config/personal-secrets
chezmoi age-keygen --output ~/.config/chezmoi/age-key.txt
chezmoi edit-config
```

Back up the private key in Bitwarden, then add to the config:

```toml
encryption = "age" # Place before all TOML sections.

[age]
identity = "~/.config/chezmoi/age-key.txt"
recipient = "age1..." # Public key from the generated key file.
```

## Caddy token

Caddy needs a Cloudflare API token with `ariaamini.com` DNS Edit and Zone Read
for its wildcard certificate. Create `~/.config/personal-secrets/caddy.env`
(mode `600`):

```sh
export CF_API_TOKEN='your-token'
```

Encrypt it into the repo, then commit and push the new `.age` file through a PR:

```sh
chezmoi add --encrypt ~/.config/personal-secrets/caddy.env
```

To change it later:

```sh
chezmoi edit --apply ~/.config/personal-secrets/caddy.env
pitchfork restart global/tls -q
caddy-health
```

## About-me skill

The `about-me` skill holds personal facts for insurance, healthcare, and forms.
It applies only where the age key is set up, including Windows. Edit it with:

```sh
chezmoi edit --apply ~/.agents/skills/about-me/SKILL.md
```

Every skill under `~/.agents/skills` deploys read-only (`readonly_`), so an
agent that tries to edit a deployed copy fails instead of losing its change on
the next apply. Change the source and apply it.

## Security

The repo holds only ciphertext. The applied files and the age key are plaintext
on your machines, readable by any process under your account; only
`caddy-start` loads the token. Avoid `chezmoi diff`, `chezmoi cat`, and
`chezmoi decrypt` in agent sessions.
