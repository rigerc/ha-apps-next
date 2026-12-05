# RomM (edge) app tests

Build and run the Docker smoke and database-upgrade suite:

```bash
docker build \
  --build-arg BUILD_ARCH=amd64 \
  --build-arg BUILD_VERSION=5.5.0-beta.3-1 \
  --tag local/ha-addon-romm-edge:5.5.0-beta.3-1 \
  romm-edge
romm-edge/tests/smoke.sh local/ha-addon-romm-edge:5.5.0-beta.3-1
```

The suite starts MariaDB 11.4 with binary logging, publishes its connection
through a minimal Supervisor-compatible service endpoint, and checks fresh
startup, the web and heartbeat endpoints, option mapping, secret handling,
Valkey and file persistence, clean shutdown, and direct host-port access.
Option mapping is read from s6-overlay's container environment, which the
pre-release uses to supervise RomM's services.

It also starts the published stable `5.1.0-1` Home Assistant app with a
`{platform}/roms` library, seeds three ROMs, then upgrades the same database
and storage with the edge image. The test verifies that the library layout is
declared in `config.yml` with a backup of the previous file, the pre-release
Alembic head, preserved data, generated facet rows, virtual collection rows,
and the trigger-maintained update paths.

When moving to a new pre-release, update `EXPECTED_VERSION` and the expected
Alembic revision in `smoke.sh`.

On an AppArmor-capable Linux host, run the same suite under enforcement:

```bash
sudo romm-edge/tests/local-apparmor.sh local/ha-addon-romm-edge:5.5.0-beta.3-1
```
