# Tracks the latest RomM pre-release. Pinned by digest for reproducible builds.
ARG ROMM_VERSION="5.5.0-beta.3"
FROM ghcr.io/rommapp/romm:${ROMM_VERSION}@sha256:19e96bae5980e6a55a7ee2fe31382d40205b39984d0556e45efc1f17d8c83859

ARG BUILD_ARCH
ARG BUILD_VERSION="5.5.0-beta.3-1"

RUN \
  apk add --no-cache \
    curl \
    jq \
    mariadb-client

COPY run.sh /run.sh
COPY valkey.conf /usr/local/etc/valkey/valkey.conf

RUN \
  chmod 0755 /run.sh \
  && chmod 0644 /usr/local/etc/valkey/valkey.conf

LABEL \
  io.hass.type="app" \
  io.hass.arch="${BUILD_ARCH}" \
  io.hass.name="RomM (edge)" \
  io.hass.description="Pre-release builds of the RomM ROM manager and player" \
  io.hass.url="https://github.com/rigerc/ha-apps-next" \
  io.hass.version="${BUILD_VERSION}" \
  org.opencontainers.image.title="Home Assistant App: RomM (edge)" \
  org.opencontainers.image.description="Home Assistant packaging for RomM pre-releases" \
  org.opencontainers.image.source="https://github.com/rigerc/ha-apps-next" \
  org.opencontainers.image.version="${BUILD_VERSION}" \
  org.opencontainers.image.licenses="AGPL-3.0-only"

ENTRYPOINT ["/run.sh"]
