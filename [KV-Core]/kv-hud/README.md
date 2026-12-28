# kv-hud

Custom HUD for the KV framework: health, shield, food, water, pma-voice level, speedometer and compass.
GTA's default health / armour bars next to the minimap are removed.

## Install

1. Drop `kv-hud` into your resources folder.
2. server.cfg (after kv-core and pma-voice):
```
ensure pma-voice
ensure kv-core
ensure kv-hud
```

## Commands

- `/hud` opens the editor. Drag the HUD anywhere on screen; everything else is in the side panel:
  squares / rings / bars, horizontal / vertical, separate sizes for the vitals, speedometer and compass, spacing, opacity, which gauges to show, colours,
  minimap mode (only in vehicles by default / always / hidden) and minimap shape (square / rounded / circle).
  Settings save automatically, per player, on their own PC. Press ESC or Done to close.
- `/togglehud` hides / shows the HUD and the minimap.

## Gauges

The default style is **squares**: each gauge is a square that fills from the bottom and drains as the value drops.
Rings and bars are still available in `/hud`.

- **Health / Shield**: from your ped. The shield gauge hides itself while you have no armour (can be turned off).
- **Food / Water**: from kv-core (`metadata.hunger` / `metadata.thirst`).
- **Voice**: from pma-voice (`LocalPlayer.state.proximity`). The fill sits low (25%) for Whisper, in the middle (50%) for
  Normal and full for Shout (set per level with `fill` in `Config.VoiceLevels`), and the square lights up while you talk.
  Without pma-voice it just shows a default level. `/hudvoice` prints what pma-voice reports if the level ever looks wrong.

## Speedometer + compass

- **Speedometer**: a small square in the middle of the screen, only shown while you are in a vehicle. It shows your
  speed (MPH or KM/H, colour of the unit and height / size can be changed in `/hud`) and a seatbelt symbol that is grey
  with the belt off and turns green with it on.
- **Seatbelt**: press **B** to buckle / unbuckle (players can rebind it in GTA's key settings, under FiveM). Buckling plays a
  click-clack, unbuckling plays a warning chime, and while driving without a belt the chime repeats every few seconds.
  While buckled you can't fly through the windscreen and can't leave the vehicle. Tune it in `Config.Seatbelt`
  (key, warning on/off, speed, volume, block exit, vehicle classes without belts). The sounds are generated in the HUD,
  so no audio files are needed. `exports['kv-hud']:IsSeatbeltOn()` tells other scripts the belt state.
- **Compass**: a scrolling strip at the top of the screen that follows where your camera is looking, with the
  heading in degrees underneath, then the street name (with the cross street when you're at a junction) and the area.
  Street names can be switched off separately in `/hud`; `Config.StreetInterval` sets how often they're looked up.
- Both can be switched off in `/hud`, each has its own size slider, and opacity follows the HUD slider. `Config.DriveInterval` sets the update rate.

## Circle / rounded minimap

GTA can't round its minimap without extra streamed files, so the circle and rounded shapes are drawn as a
mask over the normal minimap. If the edge isn't lined up with your map (different resolution / safezone),
use the **Map alignment** sliders in `/hud`.

## Config

`config.lua`: command names, update rate, voice distance labels, and `Config.Defaults` (what new players start with).

Client export: `exports['kv-hud']:SetHudVisible(true/false)`, `exports['kv-hud']:OpenEditor()`
