# Egress proxy: the only way out for the Pi container. Domain allowlist, no caching, no TLS
# interception (tunnels only to the ports in ports.txt), runs as an unprivileged user.
ARG BASE_IMAGE=ubuntu:24.04
FROM ${BASE_IMAGE}
RUN apt-get update \
 && apt-get install -y --no-install-recommends squid-openssl ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && rm -f /etc/squid/squid.conf
COPY squid.conf /etc/squid/squid.conf
COPY allowlist.txt ports.txt /etc/squid/
COPY conf.d/00-empty.conf /etc/squid/conf.d/00-empty.conf
RUN squid -k parse -f /etc/squid/squid.conf
USER proxy
EXPOSE 3128
ENTRYPOINT ["squid", "-N", "-f", "/etc/squid/squid.conf"]
