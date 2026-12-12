#!/bin/sh
# Start the virtual screen, the web viewer, the CDP relay, and Chromium, and
# restart Chromium if it exits (the agent or Aria may close its last window).
set -eu

export DISPLAY=:1
# TigerVNC's Xvnc is the screen and the VNC server in one, and it resizes
# the screen to fit the viewer. Matchbox keeps Chromium filling it.
Xvnc :1 -geometry 1440x900 -depth 24 -nolisten tcp -localhost \
  -rfbport 5900 -SecurityTypes None -AlwaysShared &
until [ -e /tmp/.X11-unix/X1 ]; do sleep 0.2; done
matchbox-window-manager -use_titlebar no &

# Restart a helper if it exits.
keep() { while true; do "$@" || true; sleep 2; done; }

# The viewer has no password. Aria reaches it over the tailnet; on the host
# it's on loopback. Inside, it listens on the internal network address only,
# not on loopback, where a page open in this Chromium could reach it (pages
# skip the proxy for loopback).
keep websockify --web /usr/share/novnc "$(hostname -i):6080" localhost:5900 &

# Headed Chromium only listens on loopback for CDP, so relay it to the
# internal network for Hermes.
keep socat TCP-LISTEN:9223,fork,reuseaddr TCP:127.0.0.1:9222 &

while true; do
  # Only this container uses the profile, so a lock left by an earlier
  # container is stale; Chromium would otherwise refuse to open it.
  rm -f /data/profile/SingletonLock /data/profile/SingletonCookie /data/profile/SingletonSocket
  chromium \
    --user-data-dir=/data/profile \
    --remote-debugging-port=9222 \
    --proxy-server=http://proxy:3128 \
    --no-sandbox --no-first-run --no-default-browser-check \
    --disable-dev-shm-usage --start-maximized \
    --test-type --hide-crash-restore-bubble \
    --disk-cache-size=268435456 --log-level=3 \
    about:blank || true
  sleep 2
done
