# kv-clothing

qb-clothing style clothing menu for the KV framework.

- **First spawn**: new characters land at LSIA, and as soon as the camera hands control back the creator opens
  (heritage, face, hair, eyes, brows/beard, makeup, skin, then clothes). Press **Confirm and continue** to save.
  Older characters that never used the menu get the creator once too (their old face is pre-filled).
- **Stores**: walk up to a store spot, kv-notify shows a small grey **!** above the heart, press **E** to show the "Open clothing menu" box, then press **Enter**. Every number in the menu can be typed. Saving charges `Config.ShopPrice` (0 = free). ESC / Cancel puts your old outfit back.
- **Hairdressers**: separate spots with their own blips (`Config.Barbers`), same flow (**!**, **E**, **Enter**). The menu is a Hair-only page: style, colour, highlights, eyebrows, plus facial and chest hair for male characters. `Config.BarberPrice` (0 = free).
- **/clothing** (admin): opens the shop menu anywhere, free. **/barber** (admin) does the same for the hairdresser menu.
- **/clothingpos**: prints your coordinates as `vec3(...)` to paste into `Config.Shops`.

- **Radial menu (kv-radial)**: adds a **General** option. Click it, then **Clothing**, to see the groups (Head, Upper body, Lower body, Hands), click a group to see its items, click an item to take it off. Items you are not wearing are greyed out and do nothing; taken-off items stay greyed out, click them again to put them back on. Each item plays a small animation (`Config.ClothingAnims`, off with `Config.ClothingAnimations = false`). This is temporary (nothing is saved); relogging or opening the clothing menu dresses you again. Needs the updated `kv-radial` with sub menu support. Start `kv-radial` and `kv-clothing` in any order.

## Install

1. Put `kv-clothing` in your resources folder and replace `kv-multicharacter` with the updated one.
2. server.cfg, before kv-multicharacter:
```
ensure kv-core
ensure kv-notify
ensure kv-clothing
ensure kv-multicharacter
```

## Side panel (rotate + poses)

The clothing menu has a panel on the left: **Rotate 40° (both ways)** and **Rotate 180°** turn your character, and the poses
(hands up, arms crossed, flex, guard stance, wave, salute) hold an animation while you look at your clothes. Click a pose again
or press **Relax** to stop. Everything is in `Config.Turns` and `Config.Poses`, so you can change the angles or add poses.
Dragging on the screen still turns the character freely.

## Addon clothing

The menu counts everything the game has for your ped, so streamed addon clothing, hair and props show up on their
own: every Style / Colour number goes up to the real count (type a number to jump, the arrows go one by one).
- Start your addon clothing resources **before** `kv-clothing` in server.cfg.
- `/clothingcounts` prints how many styles each part has (hair, masks, tops, pants, shoes, hats ...), so you can check a
  pack is loaded. Saved looks can hold drawables up to `KVSkin.MAX_DRAWABLE` (5000) in `skin.lua`.
- A saved addon item is never wiped just because its pack was not loaded when the menu opened.

## Tuning

- The "!" position lives in `kv-notify/client.lua` (`ALERT_POS`: `shiftX` pixels from screen centre, `bottom`). If you moved the HUD with `/hud`, nudge it there.
- `Config.Shops` / `Config.Barbers`: store and hairdresser spots. Stand where you want the prompt and run `/clothingpos`.
- `Config.Naked`: the drawable that means "nothing on" for each component (used by the radial Clothing option to tell what you are wearing).
- `Config.DefaultOutfit`: what a character wears before choosing anything.
- `Config.Camera`: distance and height for the Full / Head / Torso / Legs / Feet views.

## For other scripts

```lua
exports['kv-clothing']:OpenBarber()        -- hairdresser menu (same rule: saving needs a Config.Barbers spot, or /barber)
exports['kv-clothing']:OpenShop()          -- shop menu (saving is only accepted next to a Config.Shops spot, or via /clothing)
exports['kv-clothing']:ApplySkin(ped, skin, gender)
exports['kv-clothing']:ReloadSkin()        -- re-apply the saved look to your ped
```

The look is saved in `metadata.skin` (version 2 format, see `skin.lua`).
