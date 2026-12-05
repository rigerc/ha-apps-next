# Changelog

## 5.5.0-beta.3-1

- Initial edge release packaging the RomM 5.5.0-beta.3 pre-release.
- Use a separate `romm_edge` database, `/share/romm-edge` storage, and host
  port `8081` by default so the app can run alongside stable RomM.
- Support upstream's move to s6-overlay process supervision in the AppArmor
  profile.
- Pre-release migrations are one-way. Never point this app at the stable RomM
  database or storage.
