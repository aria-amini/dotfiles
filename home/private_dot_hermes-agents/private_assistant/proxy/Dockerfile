# Squid built with OpenSSL, so it can read the site name (SNI) in each TLS
# handshake without decrypting it. Debian's default squid uses GnuTLS, which
# can't. Rebuild now and then for security updates:
#   docker compose build --pull proxy && docker compose up -d proxy
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0
RUN apt-get update \
  && apt-get install -y --no-install-recommends squid-openssl openssl \
  && rm -rf /var/lib/apt/lists/*
# Squid needs a certificate to peek at handshakes, but it never decrypts or
# signs anything (it only splices or terminates), so no client trusts this one
# and its key is useless to anyone else.
RUN openssl req -x509 -newkey rsa:2048 -nodes -days 36500 -subj /CN=hermes-proxy-unused \
    -keyout /etc/squid/peek.pem -out /etc/squid/peek.pem \
  && chown proxy:proxy /etc/squid/peek.pem && chmod 600 /etc/squid/peek.pem
# Squid drops to its proxy user, which can't write to the container's output,
# so it logs to files and tail streams them to the container log (journald).
RUN install -d -o proxy -g proxy /var/log/squid \
  && install -o proxy -g proxy /dev/null /var/log/squid/access.log \
  && install -o proxy -g proxy /dev/null /var/log/squid/cache.log
ENTRYPOINT ["sh", "-c", "tail -qF /var/log/squid/access.log /var/log/squid/cache.log & exec squid -f /etc/squid/hermes/squid.conf -NYC"]
