# The snapshot token's only permission. The default policy lets it renew itself.
path "sys/storage/raft/snapshot" {
  capabilities = ["read"]
}
