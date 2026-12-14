// Caddy with the Cloudflare DNS plugin, the same program xcaddy generates.
// go.mod pins both versions and go.sum pins the hash of every dependency.
package main

import (
	caddycmd "github.com/caddyserver/caddy/v2/cmd"

	_ "github.com/caddy-dns/cloudflare"
	_ "github.com/caddyserver/caddy/v2/modules/standard"
)

func main() {
	caddycmd.Main()
}
