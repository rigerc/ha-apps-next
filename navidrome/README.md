# Home Assistant App: Navidrome

Navidrome is a self-hosted music server and streamer. It indexes your music
collection and serves it to a modern web player and to any Subsonic or
OpenSubsonic compatible mobile and desktop app.

This app packages Navidrome 0.65.0 for Home Assistant. It reads music
read-only from `/media` or `/share`, keeps its database and caches in the app's
private data directory, and includes ffmpeg for on-the-fly transcoding.

The web interface is available through the **Open Web UI** button on port
`4533`. Subsonic clients connect to the same address.

## First login

Navidrome has no default account. On first launch, open the web interface and
create the initial administrator account.

This is an unofficial package and is not sponsored or endorsed by the
Navidrome project.
