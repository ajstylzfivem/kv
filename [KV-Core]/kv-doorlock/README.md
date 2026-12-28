# kv-doorlock

Aim a pistol at a door, click, and it becomes a lock. Manage every door in game.

## Install
1. Put `kv-doorlock` in your resources folder and add `ensure kv-doorlock` after `oxmysql` and `kv-core`.
2. Give admins access (either one):
   - `add_ace group.admin kv-doorlock.admin allow`
   - or be in a kv-core permission group listed in `Config.Admin.Groups` (default `god`, `admin`)
3. Start the server. The tables `kv_doorlock` and `kv_doorlock_categories` are created automatically.

## Using it
- `/doorlock` (or **F7**) opens the manager. Admins only.
- **+ Add door** -> name it, pick a category and a door type -> **Pick with pistol**.
  Take out a pistol, aim (right mouse) at the door, **left click**. The door outlines in white when it can be picked.
  Double doors need two clicks (one per half). Backspace cancels. No bullets are fired while picking.
- Close sliding doors and garage doors before picking them: they are saved where they stand.
- Walk up to a door: a white padlock shows on it. **E** locks / unlocks (rebind in FiveM Settings > Key Bindings).
- In the manager you can lock / unlock, go to, edit and remove any door, and add / rename / delete categories.

## Access rules (per door)
Job (with minimum grade), key item, or citizen ID. Any one match is enough.
Leave all three empty and anyone can lock / unlock that door. Admins bypass every door (`Config.Admin.Bypass`).

## Door types
Single, Double (two objects), Sliding (automatic doors), Garage (garage doors and gates).
Auto-lock (seconds) relocks a door by itself after it was unlocked.

## For other scripts
```lua
exports['kv-doorlock']:IsDoorLocked(id)          -- true / false / nil
exports['kv-doorlock']:SetDoorLocked(id, true)   -- lock (false = unlock)
```
