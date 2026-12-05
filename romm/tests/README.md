# RomM app tests

Build and run the Docker smoke and database-upgrade suite:

```bash
docker build \
  --build-arg BUILD_ARCH=amd64 \
  --build-arg BUILD_VERSION=5.4.1-1 \
  --tag local/ha-addon-romm:5.4.1-1 \
  romm
romm/tests/smoke.sh local/ha-addon-romm:5.4.1-1
```

The suite starts MariaDB 11.4 with binary logging, publishes its connection
through a minimal Supervisor-compatible service endpoint, and checks fresh
startup, the web and heartbeat endpoints, option mapping, secret handling,
Valkey and file persistence, clean shutdown, and direct host-port access.

It also starts the published `5.1.0-1` Home Assistant app with a
`{platform}/roms` library, seeds three ROMs, then upgrades the same database
and storage with the candidate image. The test verifies that the library
layout is declared in `config.yml` with a backup of the previous file, Alembic
revision `0153`, preserved data, generated facet rows, virtual collection rows,
and the trigger-maintained update paths.

The full-options run uses a hand-edited `config.yml` with a `{platform}/roms`
library and checks that the layout is appended without losing user settings
or comments.

On an AppArmor-capable Linux host, run the same suite under enforcement:

```bash
sudo romm/tests/local-apparmor.sh local/ha-addon-romm:5.4.1-1
```
