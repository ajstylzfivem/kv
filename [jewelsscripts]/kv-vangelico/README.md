# kv-vangelico

A Vangelico robbery for the **Falon Vangelico** (Rockford Plaza) and the **Gigz Jewel** (Paleto Bay + Grapeseed) MLOs.

1. **Front doors are locked.** Hack the front panel (needs a **Laptop**) with the side-panel hacking game to unlock them.
2. **Smash the glass cases with a weapon** (any weapon in your hands) and take jewelry. The jewel store alarm rings and on-duty police get a blip.
3. **Hack the back door panel** (harder game) to unlock the back doors.
4. **Drill the safe** (needs a **Heist Drill**, hold-to-drill game) and take **Dirty Rolls** and jewelry.
5. The store resets by itself (`Config.ResetMinutes`). Then a **30 minute cooldown** (`Config.CooldownMinutes`) starts: the doors stay **unlocked** the whole time (`Config.CooldownDoorsOpen`) but nothing can be robbed. When it ends the doors lock again.

**Glass cutter (Paleto + Grapeseed):** a quiet alternative: stand at the pink diamond display, cut the glass with a **Glass Cutter** (progress bar, `Config.GlassCutter`) and take a **Pink Diamond**. Set the spot once in `/vhmenu` (card *Glass cutter spot*, stand in front of the display). Needs the front doors unlocked. Give a cutter with `/giveitem <id> glasscutter 1`.

## Install

1. Drop `kv-vangelico` in your resources folder. Make sure the MLOs (`falon-vangelico`, `gigz_jewel_free_heist`) are started.
2. server.cfg, after kv-core and kv-notify:
```
ensure falon-vangelico
ensure gigz_jewel_free_heist
ensure kv-vangelico
```
3. Items: `dirty_roll`, `stolen_jewelry` and `heist_drill` are registered automatically (pictures: drop `<item>.png` into kv-inventory/html/images). The hack needs `laptop` (already in kv-core). Change what is needed / given in `config.lua`. Loot also uses `goldchain`, `rolex`, `diamond`, `goldbar` from kv-core. Give players a drill with `/giveitem <id> heist_drill 1`.

## One-time setup in game (important)

Nothing is locked until you register it: the MLO files only contain models, so the doors, cases, panels and safe are registered once in game. Needs the `admin` permission (`Config.SetupPermission`). Everything is saved in `data.json`.

Open the admin menu with **`/vhmenu`**. Each store (Rockford, Paleto, Grapeseed) has its own tab with its own progress, so you set them up one at a time.

**Doors and glass cases: with a weapon**
1. Pick the store tab, press **Register with weapon** on *Front doors*, *Glass cases* or *Back doors*. The menu closes.
2. Take out any weapon (a pistol is fine) and hold **right mouse** to aim. The thing under the crosshair is outlined and marked.
3. **Left click** to register it. Click a registered one again to remove it. Nothing is fired and nobody is hurt, the weapon is only a pointer.
4. **Double doors:** tick *Double door* in the menu (or press **Z** while registering). Aim at one leaf and both leaves are outlined: one click locks and unlocks them together, and they count as one entry (tagged DOUBLE).
5. **X** goes back to the menu. Registered doors lock straight away, so you can see it working.

Green dots and labels in the world show what is already registered for that store (cases, front doors, back doors, panels, safe).

**Front panel, back panel and safe: where you stand**
Walk to the spot where the hack / drill prompt should be, open `/vhmenu`, pick the store and press **Set to my position** on that card.

The menu also has **Go** (teleport to a point), **Remove / Clear all**, **Restore defaults** (Grapeseed cases from the MLO file), **Teleport here** and **Reset robbery** per store. A store is ready when all 6 parts are set; the tab shows what is still missing.

The old chat commands still work as a fallback: `/vhadd <store> <point>`, `/vhclear <store> <point>`, `/vhstatus`, `/vhreset <store>`.

## The big store (Rockford Plaza)

Rockford has extra things to rob (`shelves = true`, `tills = true` on the store in `config.lua`):

- **Necklace shelves:** smash a wall necklace display with a weapon, then grab the necklaces (`Config.Shelf`, loot in `Config.Loot.shelf`: only necklaces, gold / platinum / gems, 3 to 6 pieces). It sets the alarm off.
- **Cash registers:** empty the till, no weapon needed (`Config.Till`, loot in `Config.Loot.till`: Dirty Rolls). Silent.
- Register them in `/vhmenu` on the Rockford tab: stand at each wall display / register and press **Add at my position** on the *Necklace shelves* / *Registers* cards.
- Big stores also get the gold theme, camera shake on a smash and the ACCESS GRANTED banner (`Config.Big`). Every store gets the new progress bar and the haul card showing what you took, coloured by rarity.

## Using a different MLO

Doors and glass cases can be registered **anywhere** (`Config.Setup.RestrictToStore = false`), so any MLO works. Pick any of the three store tabs for it, press **Set to my position** on *Store location* while standing inside the store (this is where the police blip, the alarm and Teleport go), then register the doors, cases, panels and safe as described above. Rename or add stores in `Config.Locations` / `Config.LocationOrder`; `glasscutter = true` on a store enables the glass cutter option there. If the glass of your MLO does not visibly break, put its model names in `Config.GlassModels`.

## Things to know

- **Cases:** when a case is smashed the intact case model near it is swapped for the vanilla broken one (`des_jewel_cab*_end`). If your MLO uses a different prop the case stays visible but the loot and animation still work. Edit `Config.CabModels`.
- **Doors** are found by aiming at them, so they must be real door objects (thin, under `Config.Setup.DoorMaxWidth`). If the crosshair only ever finds the wall, that door is not an object in your MLO and needs a different door resource. They use the game's door system: they are locked (held shut) until the panel is hacked, then unlocked until the store resets.
- **Hack game:** a 4x4 grid; watch the lit nodes, repeat them. Front: 3 rounds, back: 4 rounds and faster. `Config.Hack`.
- **Drill game:** hold to drill (button or SPACE), the bit heats up, let go to cool; overheating jams it (lose progress and a life), 3 jams and the bit snaps. `Config.Drill`, `Config.Require.drill.breakChance`.
- The server hands out a ticket for each step and checks distance, items, store stage and a minimum time, so skipping a step or finishing instantly is refused.
- Police: `Config.MinPolice` (on-duty `leo` jobs), alerts via `Config.AlertPolice`.

## Restarts
Doors always come back locked after a server or script restart: the robbery state is not saved, so every store starts fresh, and when the script stops its doors are left registered and **locked** (they are no longer removed, which used to leave them open until the script loaded again).
