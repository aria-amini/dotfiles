# A visible Chromium for the Hermes assistant, on a virtual screen that Aria
# can watch and click through a web viewer (CAPTCHAs, sign-ins, 2FA). Hermes
# drives it over CDP on the agents' internal network.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

RUN apt-get update \
  && apt-get install -y --no-install-recommends \
    chromium fonts-dejavu-core fonts-liberation fonts-noto-color-emoji matchbox-window-manager \
    novnc socat tigervnc-standalone-server tini websockify \
  && rm -rf /var/lib/apt/lists/* \
  && useradd --create-home --uid 1000 browser

# No Chrome sign-in, sync, saved passwords or cards (the Hermes vault and
# Link handle those), no extensions, and no file:// pages.
# The viewer page replaces noVNC's own interface at the root URL.
COPY viewer.html /usr/share/novnc/index.html
COPY policy.json /etc/chromium/policies/managed/hermes.json
COPY --chmod=755 start.sh /usr/local/bin/start-browser
USER browser
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/start-browser"]
