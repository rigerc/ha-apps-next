# Home Assistant App: Navidrome

## About

Navidrome is a self-hosted music server with a web player, smart playlists,
multi-user and multi-library support, transcoding, and a Subsonic/OpenSubsonic
API for mobile and desktop clients.

This app runs Navidrome 0.65.0. It reads music from Home Assistant's `/media`
or `/share` folders and never writes to them.

## Installation

1. Put your music below `/media/music`, for example through the Samba or
   Media Browser upload features, or choose another folder with
   `music_folder`.
2. Install Navidrome from this repository.
3. Review the configuration and start the app.
4. Select **Open Web UI** and create the administrator account.

The first scan of a large library can take a while. Progress is shown in the
web interface and the app log.

## Storage layout

| Location | Contents | Access |
| --- | --- | --- |
| `/media`, `/share` | Your music libraries | Read-only |
| App data (`/data`) | Database, caches, plugins, encryption key | Private |
| App configuration folder (`/config`) | Optional `navidrome.toml` | Read by the app |

Additional libraries can be added from Navidrome's **Libraries** settings using
any path below `/media` or `/share`.

The password encryption key is generated on first start and kept with the
database. Both are required to restore user logins, so always back up and
restore them together through the app backup.

## Configuration

### `music_folder`

Directory used for Navidrome's default library. It must be below `/media` or
`/share` and must not be a link that points elsewhere. If it does not exist yet,
the app starts with an empty library and logs a warning.

Default: `/media/music`

### `log_level`

Navidrome log level: `error`, `warn`, `info`, `debug`, or `trace`.

Default: `info`

### `scan_on_startup`

Scan the library every time the app starts.

Default: `true`

### `watch_music_folder`

Watch the library for file changes and rescan automatically a few seconds
after a change. Disable this for very large libraries on network storage where
file watching is unreliable, and use `scan_schedule` instead.

Default: `true`

### `scan_schedule`

Optional periodic scan, as a cron expression (`0 3 * * *`) or an interval
(`@every 6h`). Leave it empty to rely on startup scans and file watching.

### `base_url`

Optional path such as `/music`, or a full public URL such as
`https://example.com/music`, for serving Navidrome behind a reverse proxy
under a sub-path. Share links use the full URL when one is given.

When a path is set, the web interface moves to that path. The **Open Web UI**
button still opens the root URL, which redirects to the interface.

### `enable_insights_collector`

Send anonymous usage statistics to the Navidrome project. See upstream's
insights documentation for the collected data.

Default: `true`

### `lastfm_api_key` and `lastfm_secret`

Optional Last.fm API credentials. They enable Last.fm scrobbling and artist
biographies. Each user still links their own Last.fm account in Navidrome's
personal settings.

### Advanced settings with `navidrome.toml`

Any other [Navidrome configuration option][navidrome-config] can be set in a
`navidrome.toml` file in this app's configuration folder. On the Home
Assistant host this folder is
`/addon_configs/<repository>_navidrome`. It is visible in the File editor and
Samba apps. Restart the app after changing the file.

Example:

```toml
UIWelcomeMessage = "Welcome to our music server"
EnableSharing = false

[Scanner]
PurgeMissing = "always"
```

Options set in the Home Assistant configuration take precedence over the same
settings in `navidrome.toml`. Storage paths, the network port, and the password
encryption key are always managed by the app.

## Networking

Navidrome listens on container port `4533`. Change the host-side port from the
app's **Network** section if `4533` is already in use. Subsonic clients use
`http://<home-assistant-host>:4533` as the server address.

This app uses a direct web UI rather than Home Assistant ingress. Navidrome
needs a fixed base path, and mobile Subsonic clients need direct access to
the API anyway.

For access from outside your network, put Navidrome behind an HTTPS reverse
proxy and set `base_url` if it is served under a sub-path.

## Moving from a standalone Navidrome install

1. Stop the existing Navidrome server.
2. Install and start this app once, then stop it.
3. Copy the old data folder's contents (`navidrome.db`, `cache`, and
   `plugins`) into the stopped app container's `/data/navidrome` directory,
   replacing the new files. For example, run `docker cp` from the Advanced SSH
   app with protection mode disabled.
4. Point `music_folder` at the same music, mounted below `/media` or `/share`.
   If paths differ from the old install, update the library paths in
   Navidrome's settings.
5. Start the app.

If the old server used the default password encryption key, passwords are
re-encrypted with the app's key on first start. If it used a custom
`PasswordEncryptionKey`, put that value in `/data/password_encryption_key`
before starting. Otherwise users must reset their passwords.

## Backup and restore

The app uses cold backups, so Navidrome is stopped while its database is
copied. App backups contain the database, caches, plugins, and encryption key.
Music in `/media` and `/share` is not part of the app backup.

## Troubleshooting

- **The app does not start:** check the log for a rejected option, such as
  `music_folder` outside `/media` or `/share`.
- **The library is empty:** confirm that the music folder exists and contains
  supported audio files, then start a full scan from the web interface.
- **Users cannot log in after a restore:** the database was restored without
  its matching `password_encryption_key`. Restore both from the same backup.
- **Port already in use:** change the host port in the app's Network section.

[navidrome-config]: https://www.navidrome.org/docs/usage/configuration-options/
