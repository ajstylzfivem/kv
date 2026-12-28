# kv-inventory

Custom inventory UI for the KV framework.

## Install

1. Drop `kv-core`, `kv-notify` and `kv-inventory` into `resources/[kv]/`
2. server.cfg (after kv-core and kv-notify):
```
ensure kv-notify
ensure kv-core
ensure kv-inventory
```
3. Press **TAB** in game (rebind it under Settings > Key Bindings > FiveM). Press **TAB** again (or ESC) to close it. Default key is in `config.lua`.
   The GTA weapon wheel and number-key weapon select are disabled so this replaces the default inventory.

## Using it

- **Slots 1-6** (top row of the inventory) are numbered. Press **1-6** in game to use the item in that slot. There is no on-screen hotbar.

- **Ctrl + left click** an item to quick move it: inventory -> first free matching slot of an open side panel (e.g. the Front desk), or dropped on the floor when no side panel is open; side panel -> inventory; Ground panel -> inventory.
- **Drag** an item to another slot to move, swap or stack it.
- **Drag it outside the panel** (or onto the Ground panel) to drop it on the floor. Every drop shows as a backpack (`Config.AllDropsAreBackpacks`).
- **Picking up:** stand next to a dropped item and press **TAB**. A second **Ground** panel opens beside your inventory; drag items from it into your inventory. There is no press-E prompt.
- **Right-click** an item for **Use / Give / Split**.
  - Split and Give open a slider + number box (plus 1 / Half / Max buttons).
  - Split puts the chosen amount into a new stack in the first free slot.
  - Give hands the amount to the nearest player (within `Config.GiveDistance`).
- **Pen icon** (top of the panel): slot size, gap between slots, panel opacity (default fully transparent), accent / panel / slot colours.
  Saved per player on their own PC.

## Weapons and ammo

- **Use** a weapon item (or press its slot key 1-6) to equip it, use it again to holster it. Every weapon gets its own serial number and remembers the rounds loaded in it.
- **Press R** in game to reload. Rounds are taken from the matching ammo item in your inventory (1 ammo item = 1 round) and the gun reloads. No ammo item = no reload.
- Using an ammo item from the inventory does the same as pressing R.
- Weapon -> ammo item mapping is `Config.WeaponAmmo` in `config.lua`. Weapons not listed there (knife, bat, flashlight...) are melee.
- Dropping or giving a loaded weapon keeps its loaded rounds and serial.

## Items and the usable option

All items live in `kv-core/shared/items.lua` (food, drinks, medical, tools, documents, valuables, ammo, weapons).
Every item has a `useable` flag:

```lua
Item('burger', 'Burger', 250, { useable = true,  effect = { hunger = 45, anim = 'eat' } })
Item('lockpick', 'Lockpick', 300, { })               -- useable = false: can be carried, moved, given, dropped, not used
```

- `useable = true`  -> the **Use** button works, and keys 1-6 work.
- `useable = false` -> the **Use** button is greyed out and the tooltip says *Usable: No*.
- The flag is read live, so flipping it applies to items players already own.
- `effect` is what using it does: `hunger`, `thirst`, `stress`, `health`, `armor`, `repair`, `anim` (`eat` / `drink` / `heal` / `smoke`), `message`, `remove = false` (don't consume).
  Items with `useable = true` and an `effect` register themselves automatically (kv-core `server/usables.lua`).
- Items that other resources handle (phone, radio, lockpick...) stay `useable = false` until that resource registers them with `KV.Functions.CreateUseableItem`, then flip them to `true`.
- Add your own by copying a line. Test with `/giveitem [id] [item] [amount]`.

## Item images (custom PNGs)

1. Save a PNG for each item in `html/images/`, named after the item's `image` field (`water.png`)
   or, if that file is missing, after the item name. Transparent PNGs around 128x128 or 256x256 look best.
2. Restart the resource. That's it.

Items with no image file show **No image found** in the slot. To load images from another resource,
change `Config.ImagePath` in `config.lua`.

## Exports

Client: `OpenInventory()`, `CloseInventory()`, `IsInventoryOpen()`, `OpenWithPanel(panel)`, `UpdatePanel(panel)`

**Side panel (stash style grid beside the inventory)**, used by kv-jewelry's pouch:
```lua
exports['kv-inventory']:OpenWithPanel({
    id = 'my_panel', title = 'My panel', event = 'my-res:server:panelMove',   -- server event that receives the moves
    slots = { { label = 'Ring', accepts = { 'jewelry_ring' } }, ... },        -- one entry per slot, accepts = item names allowed
    items = { { slot = 1, name = 'jewelry_ring', label = 'Ring', image = 'jewelry_ring.png', amount = 1, weight = 30, info = {} } },
    hint = 'Footer text',
})
```
Dragging in / out / between slots (and right-click / double-click on a panel item) calls
`TriggerServerEvent(event, { from = 'inv' | 'panel', slot = n, to = 'inv' | 'panel', toSlot = n })`. The owning resource moves the item
and the panel is refreshed with `UpdatePanel(...)`. The panel closes with the inventory.
Server: `exports['kv-inventory']:CreateDrop('water', 3, vec3(x, y, z), info)`

## Notes

- Items on the floor are in memory: they are lost on a resource restart and expire after `Config.DropLifetime` minutes.
- Uses kv-core's public API only (`SetInventory`, `AddItem`, `RemoveItem`, `UseItem`), so kv-core needs no changes.
- Usable items are the ones with `useable = true` in kv-core's `shared/items.lua`.
- **Ammo changed:** 1 ammo item is now 1 round (it used to be 12). Existing ammo stacks are worth fewer rounds.
