#!/usr/bin/env bash

# Host facts. Tests fake a host through the HOST_* paths.
: "${HOST_SYSTEMD_DIR:=/run/systemd/system}"
: "${HOST_OS_RELEASE:=/etc/os-release}"
: "${HOST_PACMAN_SYNC_DIR:=/var/lib/pacman/sync}"

host_has_systemd() {
  [[ -d $HOST_SYSTEMD_DIR ]]
}

# Prints apt or pacman from the os-release family, so derivatives such as
# Linux Mint (ID_LIKE=ubuntu) and Omarchy (ID_LIKE=arch) take their base's path.
host_package_manager() (
  [[ -r $HOST_OS_RELEASE ]] || die "cannot read $HOST_OS_RELEASE"
  # shellcheck source=/dev/null
  . "$HOST_OS_RELEASE"
  local family=" ${ID:-} ${ID_LIKE:-} "
  case "$family" in
  *' debian '* | *' ubuntu '*) printf 'apt' ;;
  *' arch '*) printf 'pacman' ;;
  *) die "unsupported Linux distribution: ${ID:-unknown} (expected Debian, Ubuntu, or Arch)" ;;
  esac
)
