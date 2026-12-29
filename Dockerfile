# syntax=docker/dockerfile:1
ARG BASE_IMAGE=codeberg.org/emersion/soju:latest
FROM ${BASE_IMAGE}
USER 0
RUN command -v soju && command -v sojuctl && command -v sojudb \
    && mkdir -p /config /run/soju && chown 99:100 /config
COPY --chmod=0555 entrypoint.sh /usr/local/bin/sojubox
WORKDIR /config
USER 99:100
ENV TZ=Etc/UTC
EXPOSE 6667/tcp 6697/tcp
STOPSIGNAL SIGTERM
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s \
  CMD sojuctl -config /config/config server status >/dev/null 2>&1 || exit 1
ENTRYPOINT ["/usr/local/bin/sojubox"]
CMD []
