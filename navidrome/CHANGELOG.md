# Changelog

## 0.65.0-1

- Initial release packaging Navidrome 0.65.0.
- Read music libraries read-only from `/media` or `/share`.
- Persist the database, caches, plugins, and a generated password encryption
  key in the app data directory with cold backups.
- Load an optional `navidrome.toml` from the app configuration folder.
- Add a health watchdog and an enforced AppArmor profile.
- Publish signed `amd64` and `aarch64` images.
