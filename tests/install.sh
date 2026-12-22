#!/usr/bin/env bash
# Installs the dotfiles in a fresh container, without the mise tools, and checks
# the result.
# Usage: tests/install.sh arch|ubuntu
set -Eeuo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
case "${1:-}" in
arch)
  image=archlinux:latest
  # A full upgrade, never -Sy alone: setup installs from these databases.
  packages='pacman -Syu --noconfirm curl ca-certificates sudo'
  ;;
ubuntu)
  image=ubuntu:24.04
  packages='apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y curl ca-certificates sudo'
  ;;
*)
  echo 'usage: tests/install.sh arch|ubuntu' >&2
  exit 2
  ;;
esac

container="$(docker run --detach --rm --volume "$root:/source:ro" "$image" sleep infinity)"
trap 'docker rm --force "$container" > /dev/null' EXIT

docker exec "$container" bash -Eeuo pipefail -c "$packages
useradd --create-home --shell /bin/bash smoke
echo 'smoke ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/smoke
mkdir /dotfiles
cp -r /source/home /source/scripts /source/.chezmoiroot /source/mise-global /dotfiles/
chown -R smoke:smoke /dotfiles"

for step in install verify terminal; do
  docker exec --user smoke --env USER=smoke --env HOME=/home/smoke \
    --env DOTFILES_DIR=/dotfiles --env DOTFILES_SKIP_MANAGED_TOOLS=true \
    "$container" bash /source/tests/install-steps.sh "$step"
done
echo "✓ $1 install passed"
