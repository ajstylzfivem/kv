# kv-sling

Shows the weapons a player is carrying (from `kv-inventory`) on their body: carbine / SMG across the
chest, shotgun / marksman rifle on the back, pistol on the right thigh, baton / torch / melee on the
belt. A weapon leaves the body when drawn and returns when holstered.

## Install

1. Put the `kv-sling` folder in your resources, after `kv-core` and `kv-inventory`.
2. `ensure kv-sling` in server.cfg (below `kv-inventory`).

No database and no extra setup: admins use KV's own permission system. By default every player's holstered weapons show; set
`Config.AllJobs = false` to limit it to `Config.Jobs` (police by default).

## How it works with KV

- `kv-inventory` only gives a weapon to the ped while it is equipped, so "carrying" is read from the
  player's live items, not from the game's weapon list.
- The drawn weapon is the one in the ped's hands; every other carried weapon in `Config.Weapons` is shown on the body (one per slot: chest, back, thigh, belt).
- Hidden when dead, logged out, or (if `AllJobs = false`) when the job is not allowed.
- If a weapon leaves the inventory (dropped, given, taken, stack emptied) it comes off the body straight away, as
  soon as kv-core pushes the inventory change, with a timer check every `Config.CheckInterval` ms as a backstop.
- Live player data is read with `KV.Functions.GetPlayerData()`. (`exports['kv-core']:GetCoreObject()` returns a
  copy of the KV table, so `KV.PlayerData` on it would be frozen at resource start.)

## Config highlights (`config.lua`)

- `Config.Jobs` / `Config.AllJobs` / `Config.RequireOnDuty`
- `Config.Weapons`: item name, slot (`chest`, `back`, `thigh`, `belt`), optional `bone`, and the default position / rotation
- `Config.HideInVehicle`, `Config.HideWhenRagdoll`
- `Config.EditCommand`, `Config.EditPermission`, `Config.Edit` (speeds, axis inversion)

Players can hide their own weapons with `/sling` (bind a key in Settings > Key Bindings > FiveM).
Other scripts can call `exports['kv-sling']:SetEnabled(true/false)`.

## Pistol lanyard

Police see a coiled cord from the thigh holster to the pistol grip while a pistol is drawn, visible to nearby players.
`/wire black`, `/wire yellow` or `/wire off` picks it. Set `wire = true` or `wire = false` on each entry in `Config.Weapons` to choose which weapons get one. Set `AllJobs = true` in `Config.Wire` to give it to everyone. Colours, jobs, attach points and length are in `Config.Wire`.

## Admin position editor

Needs the KV permission in `Config.EditPermission` (default `admin`, via the `kv.admin` ace).

1. Carry the weapon but don't draw it, then type `/slingedit` (or `/slingedit chest|back|thigh|belt`).
2. Move it with the keyboard:
   - Arrow keys: up/down and left/right (left/right is relative to the player)
   - PageUp / PageDown: forward / back
   - **Q / E** roll (lean), **R / F** pitch (tip), **Z / X** yaw (turn)
   - Holding CTRL also rotates with the arrows and PageUp / PageDown
   - SHIFT = faster, ALT = slower. You can still look around with the mouse.
3. **ENTER** saves it for everyone, permanently. **BACKSPACE** cancels.

Saved positions are stored per weapon in `positions.json` (written by the server, loaded on start) and
override the defaults in `config.lua`, so you never have to edit the config. `/slingreset <weapon_item|all>`
removes saved positions and goes back to the defaults. The server checks the permission and the values on
every save, so players cannot send their own.

The resource must be an ordinary folder (not zipped) and `positions.json` must be writable by the server.
If an arrow key moves the weapon the wrong way on your server, flip that axis in `Config.Edit.Invert`.

## If /slingedit does nothing

`/slingedit` always gets an answer within 3 seconds. What you see tells you the problem:

- **"no answer from the server script"**: `server.lua` is not running. After changing `fxmanifest.lua` (new
  `server_scripts`) FiveM needs `refresh` in the server console, then `restart kv-sling`. Make sure you
  replaced the whole folder, including `fxmanifest.lua` and `server.lua`. The console should print
  `[kv-sling] server script loaded` on start.
- **"You need admin permission (ace kv.admin)"**: your account is not an admin. Add, for example,
  `add_ace group.admin kv.admin allow` and `add_principal identifier.license:YOURLICENSE group.admin` to server.cfg.
- **"Carry a weapon (not drawn) first"**: holster the weapon and make sure it is a weapon listed in `Config.Weapons`
  that shows on your body.

## Note about kv-inventory's draw animation

`kv-inventory` plays a reach-for-the-back-pocket animation when drawing. For a chest carry that looks
slightly off. Setting `Config.DrawFromBack = false` in `kv-inventory/config.lua` makes weapons appear
in hand instantly instead (it applies to every weapon on the server).
