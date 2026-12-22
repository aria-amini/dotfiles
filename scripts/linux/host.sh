#!/usr/bin/env bash

host_has_systemd() {
  [[ -d /run/systemd/system ]]
}

# Prints apt or pacman from the os-release family, so derivatives such as
# Linux Mint (ID_LIKE=ubuntu) and Omarchy (ID_LIKE=arch) take their base's path.
host_package_manager() (
  [[ -r /etc/os-release ]] || die 'cannot read /etc/os-release'
  # shellcheck source=/dev/null
  . /etc/os-release
  local family=" ${ID:-} ${ID_LIKE:-} "
  case "$family" in
  *' debian '* | *' ubuntu '*) printf 'apt' ;;
  *' arch '*) printf 'pacman' ;;
  *) die "unsupported Linux distribution: ${ID:-unknown} (expected Debian, Ubuntu, or Arch)" ;;
  esac
)
