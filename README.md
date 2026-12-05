# Home Assistant Apps

This repository contains Home Assistant apps distributed as signed,
multi-architecture container images.

## Included apps

### RomM

RomM is a self-hosted ROM manager and player. The app packages stable RomM
5.4.1 with:

- Browser-based EmulatorJS and Ruffle playback.
- Automatic Home Assistant MariaDB service discovery.
- Persistent library and application data below `/share/romm`.
- Signed `amd64` and `aarch64` images published to GHCR.

Install and start the official Home Assistant MariaDB app before starting
RomM.

### RomM (edge)

Pre-release builds of RomM, currently 5.5.0-beta.3, for trying new features
before they reach the stable app. It uses its own `romm_edge` database,
`/share/romm-edge` storage, and host port `8081`, so it can run alongside
stable RomM. Never point it at the stable app's database or storage:
pre-release migrations cannot be undone.

### Navidrome

Navidrome is a self-hosted music server and streamer. The app packages stable
Navidrome 0.65.0 with:

- A modern web player and a Subsonic/OpenSubsonic API for mobile and desktop
  clients.
- Read-only music libraries from `/media` or `/share`.
- Private SQLite state, caches, and a generated password encryption key in the
  app data directory with cold backups.
- Optional advanced settings through `navidrome.toml`.
- Signed `amd64` and `aarch64` images published to GHCR.

This is an unofficial package and is not sponsored or endorsed by the
Navidrome project.

## Installation

1. In Home Assistant, open **Settings** > **Apps** > **App Store**.
2. Open the repository menu and add:
   `https://github.com/rigerc/ha-apps-next`
3. Select the app to install.
4. For RomM or RomM (edge), install and start the official MariaDB app first.
5. For Navidrome, put music below `/media/music` or set `music_folder`.
6. Start the selected app and choose **Open Web UI**.

See each app's documentation for storage, configuration, networking, backup,
and upgrade details.
