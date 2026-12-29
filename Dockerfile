# syntax=docker/dockerfile:1
ARG BASE_IMAGE=codeberg.org/emersion/soju:latest
FROM ${BASE_IMAGE} AS upstream
FROM alpine:3.23 AS timezone
RUN apk add --no-cache tzdata

FROM busybox:1.37.0-musl
ENV PATH=/usr/local/bin:/usr/bin:/bin
COPY --from=timezone /usr/share/zoneinfo/ /usr/share/zoneinfo/
COPY --from=upstream / /opt/soju-upstream/
RUN mkdir -p /usr/local/bin && for tool in soju sojuctl sojudb; do \
      test -x "/opt/soju-upstream/$tool" && ln -s "/opt/soju-upstream/$tool" "/usr/local/bin/$tool" || exit 1; \
    done \
    && if [ -d /opt/soju-upstream/etc/ssl/certs ]; then \
      mkdir -p /etc/ssl/certs && cp -a /opt/soju-upstream/etc/ssl/certs/. /etc/ssl/certs/; \
    fi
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
