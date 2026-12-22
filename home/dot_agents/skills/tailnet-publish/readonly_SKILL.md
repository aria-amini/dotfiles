---
name: tailnet-publish
description:
  'Share a URL, file, or dev server with the user over the tailnet. Covers
  Tailscale Serve, Caddy, Pitchfork portless URLs, and port ownership. Read
  this before the user must load anything served from the home server.'
user-invocable: false
---

# tailnet-publish

The user's browser runs on another machine, so hand over a full HTTPS tailnet
URL, never a localhost one.

## Files and ad-hoc servers

Serve on loopback, then publish it on its own port with
`tailscale serve --bg --https=<port> <loopback-port>`. The host name is in
`tailscale status --json`.

- Pick a port in 8443–8499 that `tailscale serve status` shows is free. 8443 is
  T3 Code's, and a page published there would share its origin.
- Never use Serve's default, 443. Caddy owns it, so remove any Serve mapping
  you find there. Leave mappings on other ports to their owners.

## Dev servers

App dev servers get `https://<slug>.dev.ariaamini.com`. Caddy terminates TLS on
the Tailscale IP and proxies to Pitchfork on loopback port 9443, so the `:9443`
URLs that Pitchfork prints don't work from another machine.

`mise run bootstrap` registers an app's worktree. To register one by hand, put
`namespace = "<slug>"` at the top of its `pitchfork.local.toml`, then run
`pitchfork proxy add <slug> --daemon dev --dir <workspace-root>`. Without the
namespace, same-named folders in two repos share one URL target. A slug is one
DNS label, because the wildcard certificate covers one level: use
`app-worktree`, not `app.worktree`.

Caddy runs as the `caddy-lab` system service, which agents cannot change. To add
a site, edit `scripts/linux/caddy/Caddyfile.tmpl` in the dotfiles. Once it is on
`main`, the user applies it from the main checkout with
`sudo -v && scripts/bootstrap.sh --with pitchfork --yes`.
