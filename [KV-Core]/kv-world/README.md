# kv-world

World rules for the KV server. Everything is switched in `config.lua`.

- **No wanted level.** Always 0, the stars are hidden and cops ignore the player.
- **PvP always on.** Friendly fire is forced on and re-applied regularly, so changing ped model never turns it off.
- **No emergency / military services.** All dispatch services are disabled (police, SWAT, ambulance, fire, army, helicopters, boats, roadblocks, gangs, bikers). Random cops stop spawning.
- **Models blocked.** Police, military, prison guard, paramedic / fire peds, plus police / military / ambulance / fire vehicles and ambient helicopters, are suppressed and removed if they appear (`Config.BlockedVehicles` / `Config.BlockedPeds`).
- Vehicles with a real player inside are never deleted.

## Install

1. Drop `kv-world` into your resources folder.
2. Add `ensure kv-world` to `server.cfg` (anywhere after `kv-core` is fine, it has no dependencies).
