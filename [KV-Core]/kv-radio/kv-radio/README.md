# kv-radio

pma-voice radio for kv-framework. Radial menu channels, up/down keys, a handheld radio screen, a radio list on the right and `/rn` for call signs.

## Install
1. Put the `kv-radio` folder in your resources.
2. server.cfg, in this order: `ensure pma-voice`, `ensure kv-core`, `ensure kv-notify`, `ensure kv-radial`, `ensure kv-radio`
3. Talking uses pma-voice's own radio key (default CAPS LOCK).

## Channels
| Group | Channels | Who |
|---|---|---|
| PD | PD Main, PD Tac 1-3 | police |
| EMS | EMS Tac 1-3, Search & Rescue | ambulance |
| Shared | EMS Main, Fire Main, Recovery Main | police, ambulance, fire (Recovery also mechanic) |

Radial menu: hold F1 > Radio > PD / EMS / Shared > pick a channel. "Radio off" appears while you are connected.
Everything is in `config.lua` (channel numbers, labels, jobs). Fire Main needs a `fire` job in `kv-core/shared/jobs.lua`.

## Community channels (everyone)
Anyone can use channels 1 to 180. Press HOME (or type `/ch`) to open the handheld, type the channel number on the keyboard (it shows on the green screen of the radio picture) and press Enter to join. Esc or Back closes it. The red button on the radio disconnects you from every radio you are on (normal and secondary) and closes the handheld. `/ch <number>` tunes straight away and `/ch off` leaves. They are not in the radial menu. People on one get the handheld and the radio list on the right like everyone else. Page Up / Page Down step through the numbers when you are on a community channel or have no job channels. Settings: `Config.Community`.

## Radio item
Using the `radio` item in the inventory opens the handheld so you can type a channel and press Enter. For that, the radio item in `kv-core/shared/items.lua` must be `useable = true` (the patched file is included next to this zip). Set `Config.RequireRadioItem = true` if players should need the item to use the radio at all.

## Keys and commands
- PAGE UP / PAGE DOWN: next / previous channel (Off > PD Main > ... > Recovery Main > Off for jobs; Off > 1 > ... > 180 > Off for the community). Rebind in GTA settings > Key Bindings > FiveM.
- `/rn <name>`: set your radio name, e.g. `/rn Adam-12 Smith`. `/rn reset` goes back to "J. Smith". Saved with the character.
- `/radioui`: keep the handheld on screen (otherwise it pops up for a few seconds when you change channel or someone talks).

## Notes
- Needs to be on duty (`Config.RequireDuty`). Clock off or change job and you are taken off the radio within 10 seconds.
- `Config.RequireRadioItem = true` makes the `radio` item from kv-core required.
- The server checks the job on every join, and also registers a pma-voice channel check as a backstop.

## Secondary radio (needs the updated pma-voice)
The PD / EMS / Fire folders on the Radio page are called **Secondary**. A secondary channel is a second radio on top of your normal one:
you stay connected to your normal channel (talk on it with pma-voice's normal radio key)  and you also hear and can talk on the secondary channel.
- Pick a channel inside the Secondary folder to join it. "Secondary off" appears in that folder while you are on one. Joining or leaving the normal radio never changes your secondary channel, and the other way round.
- Talk on the secondary with its own key: **Caps Lock** by default, listed as "(kv-radio) Radio: talk on secondary radio" in GTA settings > Key Bindings > FiveM (change the default with `Config.SecondaryKey`; players who already saved a binding keep theirs).
- You can only transmit on one radio at a time.
- Replace your `pma-voice` resource with the one in `pma-voice.zip` (it adds `client/module/radio2.lua` and `server/module/radio2.lua` and a few small edits). Without it secondary joins print an error on the server.
- Bottom right of the screen (pma-voice's voice info) shows `<channel> Mhz [Secondary]` under your normal `[Radio]` line while you are on a secondary channel, and it lights up while you transmit on it.
- The handheld screen and the radio list on the right still show your normal channel only.
- Which folders are secondary is set by `secondary = true` on the group in `config.lua`.
