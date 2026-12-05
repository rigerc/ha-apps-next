# Home Assistant App: RomM (edge)

> **Pre-release software.** This app tracks the latest RomM beta, currently
> 5.5.0-beta.3. Pre-release builds can contain bugs, change behavior between
> releases, and apply database migrations that cannot be undone. Use the
> stable **RomM** app for a library you depend on.

## About

RomM is a self-hosted ROM manager and player with library scanning, metadata
downloads, artwork management, browser-based play, and a responsive web UI.

This app runs the full RomM 5.5.0-beta.3 image. It discovers the Home
Assistant MariaDB service automatically and keeps RomM files under
`/share/romm-edge` by default.

## Before installation

Install, configure, and start the official Home Assistant **MariaDB** app.
RomM requires the `mysql` service it provides. The RomM app creates its own
database with the service credentials; no database password needs to be copied
into the RomM configuration.

## Running alongside stable RomM

The edge app is fully separate from the stable RomM app by default:

| Setting | Stable RomM | RomM (edge) |
| --- | --- | --- |
| Database | `romm` | `romm_edge` |
| Storage | `/share/romm` | `/share/romm-edge` |
| Host port | `8080` | `8081` |

Never set the edge app's `database_name` or `storage_path` to the stable
app's values. Pre-release migrations change the database in ways the stable
release cannot read, and there is no downgrade path. To try the edge app with
an existing collection, copy the files into `/share/romm-edge/library` and let
it build its own database.

## Installation

1. Install and start the Home Assistant MariaDB app.
2. Install RomM (edge) from this repository.
3. Review the RomM app configuration and start the app.
4. Select **Open Web UI**.
5. Complete RomM's setup wizard and scan the library.

The initial start can take longer while RomM creates its database and runs
migrations.

## Storage layout

The default `storage_path` is `/share/romm-edge`. The app creates:

- `/share/romm-edge/library` for ROMs and firmware.
- `/share/romm-edge/assets` for saves, states, screenshots, and uploaded files.
- `/share/romm-edge/resources` for downloaded artwork and metadata.
- `/share/romm-edge/config/config.yml` for advanced RomM configuration.
- `/share/romm-edge/sync` for RomM synchronization data.

The authentication secret and embedded Valkey data are stored privately under
`/data`. Valkey uses append-only persistence so sessions and queued work survive
ordinary app restarts.

See RomM's folder-structure documentation before populating `library`.
RomM uses the `roms/{platform}/{game}` layout unless `config.yml` declares
another one under `filesystem.structure`. When the app finds an existing
`{platform}/roms` library without a declared layout, it adds the matching
declaration to `config.yml` before RomM starts and keeps the previous file as
`config.yml.bak`. A `config.yml` that already has a `filesystem` section is
never rewritten; the log then explains what to add.

## Configuration

### `storage_path`

Writable directory below `/share` used as `ROMM_BASE_PATH`.

Default: `/share/romm-edge`

### `database_name`

MariaDB database created and used by RomM. The name may contain letters,
numbers, and underscores.

Default: `romm_edge`

### `base_url`

Optional public URL used by RomM when generating invite links, QR codes, OIDC
redirects, and other absolute links. Set it to the URL users actually use,
including HTTPS and a non-default port when applicable.

Example: `https://romm.example.com`

### `log_level`

RomM runtime log level: `DEBUG`, `INFO`, `WARNING`, `ERROR`, or `CRITICAL`.

Default: `INFO`

### Scan options

- `enable_rescan_on_filesystem_change` watches the library for changes.
- `enable_scheduled_rescan` enables cron-based rescans.
- `enable_scheduled_cleanup_orphaned_resources` removes downloaded resources
  that are no longer associated with a game on RomM's cleanup schedule.
- `scheduled_rescan_cron` sets the rescan schedule.

The default schedule is `0 3 * * *`.

### `session_secure_cookie`

Marks RomM session and CSRF cookies as secure. Enable this only when RomM is
served through an HTTPS endpoint. Browsers do not send secure cookies over a
plain HTTP connection.

Default: `false`

### Playback and display options

- `kiosk_mode` enables RomM's read-only kiosk mode.
- `disable_emulator_js` disables EmulatorJS browser playback.
- `disable_ruffle_rs` disables Ruffle browser playback.

### Browser players

- `disable_jsdos` disables the js-dos DOS player.
- `disable_pico8` disables the PICO-8 player.
- `disable_easyrpg` disables the EasyRPG player.

### Performance

- `web_server_concurrency` sets the number of API worker processes.
- `scan_workers` sets the number of parallel library scan workers.

Both accept `1` to `8` and default to `2`. Upstream defaults to `4` for each,
which needs noticeably more memory. Raise them on hosts with spare CPU and
memory, or lower them on small single-board computers.

### Metadata providers

`hasheous_api_enabled` is enabled by default. These optional credentials can
enable additional metadata providers:

- `igdb_client_id`
- `igdb_client_secret`
- `screenscraper_user`
- `screenscraper_password`
- `retroachievements_api_key`
- `steamgriddb_api_key`
- `mobygames_api_key`

Secrets are passed to RomM without being written to its logs.

## Networking

RomM listens on container port `8080`, published on host port `8081` by
default. Change the host-side port from the Home Assistant app's Network
section if `8081` is already occupied.

This app uses a direct web UI rather than Home Assistant ingress. RomM relies
on root-relative API and WebSocket routes and does not document deployment
under the dynamic URL prefix used by ingress.

Emulator streaming is not supported by this Home Assistant app. Upstream's
streaming feature requires a separate broker and emulator containers.

## Backup and restore

Back up all three parts of the installation:

1. The RomM app data, which contains the authentication secret and Valkey data.
2. The `/share/romm-edge` directory.
3. The MariaDB app data containing the RomM database.

The app uses cold backups so RomM is stopped while its private data is copied.
For a consistent full restore, keep the RomM app data, `/share/romm-edge`, and the
MariaDB backup from the same Home Assistant backup.

Before upgrading RomM, create a full Home Assistant backup and review the
upstream RomM release notes. The first start after each pre-release update applies
database migrations that rewrite the games table and can take 15 to 20
minutes for large libraries. Turn off the app's **Watchdog** toggle for the
first start so Home Assistant does not restart RomM before the web interface
is back, and do not stop the app while migrations are running.

If a reverse proxy or CDN caches responses, purge its cache once after the
upgrade. A stale `index.html` can refer to frontend bundles that are no longer
present in the new image.

## Reverse proxies and other origins

RomM trusts `X-Forwarded-For` only from loopback and private network
addresses, which covers proxies running as Home Assistant apps or elsewhere on
your local network. Cross-origin browser requests are denied, so a
browser-based client hosted on a different origin cannot call the RomM API.

## Troubleshooting

- **MariaDB service unavailable:** confirm the official MariaDB app is running
  and has completed startup.
- **Invalid storage path:** `storage_path` must be below `/share`.
- **Web UI does not open:** inspect the app log for migration errors, then check
  that the configured host port is available.
- **Generated links use the wrong address:** set `base_url` to the public URL.
- **RomM exits with a library layout error:** declare `filesystem.structure`
  in `config.yml` as described in the log and the storage layout section.
- **Blank or broken UI after upgrading:** purge the reverse proxy or CDN cache,
  then reload the browser.
