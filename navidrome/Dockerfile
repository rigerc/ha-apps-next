# The upstream image is used instead of the Home Assistant base image because
# it ships Navidrome's own native libraries plus the ffmpeg and mpv builds that
# upstream tests against. It is pinned by digest for reproducible builds.
ARG NAVIDROME_VERSION="0.65.0"
FROM docker.io/navidrome/navidrome:${NAVIDROME_VERSION}@sha256:9e53a54af883627d7c4ca54a7a11c804e4b89844544eb715656fa93badce0ce4

ARG BUILD_ARCH
ARG BUILD_VERSION="0.65.0-1"
ARG BUILD_COMMIT="unknown"

RUN \
  apk add --no-cache \
    bash \
    jq

COPY run.sh /run.sh

RUN chmod 0755 /run.sh

LABEL \
  io.hass.type="app" \
  io.hass.arch="${BUILD_ARCH}" \
  io.hass.name="Navidrome" \
  io.hass.description="Self-hosted music server and streamer for Home Assistant" \
  io.hass.url="https://github.com/rigerc/ha-apps-next" \
  io.hass.version="${BUILD_VERSION}" \
  org.opencontainers.image.title="Home Assistant App: Navidrome" \
  org.opencontainers.image.description="Home Assistant packaging for Navidrome" \
  org.opencontainers.image.source="https://github.com/rigerc/ha-apps-next" \
  org.opencontainers.image.revision="${BUILD_COMMIT}" \
  org.opencontainers.image.version="${BUILD_VERSION}" \
  org.opencontainers.image.licenses="GPL-3.0-only" \
  org.opencontainers.image.base.name="docker.io/navidrome/navidrome:0.65.0" \
  org.opencontainers.image.base.digest="sha256:9e53a54af883627d7c4ca54a7a11c804e4b89844544eb715656fa93badce0ce4"

ENTRYPOINT ["/run.sh"]
