# Navidrome app tests

Build and run the Docker smoke and migration suite:

```bash
docker build \
  --build-arg BUILD_ARCH=amd64 \
  --build-arg BUILD_VERSION=0.65.0-1 \
  --tag local/ha-addon-navidrome:0.65.0-1 \
  navidrome
navidrome/tests/smoke.sh local/ha-addon-navidrome:0.65.0-1
```

The suite generates small tagged audio fixtures with the image's ffmpeg and
mounts `/media` and `/share` read-only, as Home Assistant does. It checks:

- A fresh install, the `/ping` watchdog, and access through the host port.
- Administrator creation, Subsonic authentication, and library scanning.
- Persistence of the database and password encryption key across a restart
  and a cold-backup restore.
- Every option mapping, `base_url` routing, and loading of an optional
  `/config/navidrome.toml`. App options must take precedence over that file.
- Rejection of invalid options, including paths and links that escape
  `/media` or `/share`.
- That secrets never appear in the logs.
- Migration of a standalone Navidrome 0.64.2 data directory, including
  re-encryption of existing passwords with the generated key.

On an AppArmor-capable Linux host, run the same suite under enforcement:

```bash
navidrome/tests/local-apparmor.sh local/ha-addon-navidrome:0.65.0-1
```

The driver refuses to run when AppArmor is disabled, loads an isolated copy of
`navidrome/apparmor.txt`, verifies that each container is confined, and fails
on any kernel denial for that profile.
