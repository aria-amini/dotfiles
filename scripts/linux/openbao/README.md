# OpenBao on the home server

The setup's `openbao` step (`--with openbao`) runs OpenBao as the Arch
package's `openbao` system service, at `https://vault.ariaamini.com` on the
tailnet. Agents run as the login user, so they can reach it only through its
API, where approvals apply.

The unseal key lives in Bitwarden and on paper, never on this machine. There
is no standing root token. For admin work, `with-root` makes a temporary one
from the unseal key, runs one command, and revokes it. It works only through
`/var/lib/openbao/admin.sock`, which only root can open; OpenBao refuses root
generation on its network listener.

## After every boot

OpenBao starts sealed. Open `https://vault.ariaamini.com/ui/` and paste the
unseal key, or run `BAO_ADDR=https://vault.ariaamini.com bao operator unseal`
(it prompts for the key).

## Backups

`openbao-snapshot.timer` saves a Raft snapshot daily to
`/var/lib/openbao-snapshots` and keeps two weeks. Snapshots stay encrypted, so
restoring one needs the unseal key. They are only on this machine until an
off-site copy is set up.

The job needs a token in `/etc/openbao/snapshot.token`. To make one, run as
root with the unseal key at hand:

    sudo /usr/local/lib/openbao/with-root sh -c '
      umask 077
      bao policy write snapshot <dotfiles>/scripts/linux/openbao/snapshot-policy.hcl &&
      bao token create -orphan -policy=snapshot -period=168h -display-name=snapshot -field=token \
        > /etc/openbao/snapshot.token.new &&
      mv /etc/openbao/snapshot.token.new /etc/openbao/snapshot.token'

The token is periodic: each daily run renews it, so it expires only if backups
stop for a week. Check the job with `systemctl status openbao-snapshot`.

## Restore

With OpenBao running and unsealed:
`sudo /usr/local/lib/openbao/with-root bao operator raft snapshot restore -force <file>.snap`. Unsealing afterwards
needs the unseal key that was current when the snapshot was taken.

Then run `sudo systemctl start openbao-snapshot`. If it fails, the restored data
predates the backup token: make a new one as above.
