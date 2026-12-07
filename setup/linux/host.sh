#!/usr/bin/env bash

# Host facts. Tests fake a host through the HOST_* paths.
: "${HOST_SYSTEMD_DIR:=/run/systemd/system}"
: "${HOST_OS_RELEASE:=/etc/os-release}"

host_has_systemd() {
  [[ -d $HOST_SYSTEMD_DIR ]]
}
