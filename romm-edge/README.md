# Home Assistant App: RomM (edge)

> **Pre-release software.** This app tracks the latest RomM beta, currently
> 5.5.0-beta.3. Expect bugs and breaking changes. Use the stable **RomM** app
> for a library you depend on.

RomM is a self-hosted ROM manager and player for organizing, enriching,
browsing, and playing a game collection.

This app packages the full RomM pre-release image for Home Assistant. It uses
the Home Assistant MariaDB service with its own `romm_edge` database, stores
user-managed data below `/share/romm-edge`, and persists its internal Valkey
data in the app's private data directory. It can run alongside the stable
RomM app.

The web interface is available through the **Open Web UI** button on host
port `8081`.

## First login

RomM does not have a default username or password. On first launch, complete
the setup wizard and choose the credentials for the initial account. This
first account is created with the administrator role.
