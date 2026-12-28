# kv-mechanic

Multiple mechanic shops, each with its own **customs bays, tills, respray booths and mechanic bags**, all placed in game with an **admin panel** (`/mechadmin`). Each shop has its own list of jobs that work there.

- **Bay**: drive in, stop, press **E** on the "!" > **Vehicle mods** or **Paint & colours**, print a receipt.
- **Till**: staff charge **mods** receipts.
- **Respray booth**: staff charge **respray** receipts, the order *processes* for 30 seconds, then ...
- **Mechanic bag**: ... staff collect one **spray can per colour** on the receipt.
- **Spray cans**: use a can next to the car in the booth: spray animation, a cloud of that colour, a progress bar, and the colour goes on the car.

## Install
1. Drop the `kv-mechanic` folder in `[KV-Core]` and add `ensure kv-mechanic` after `kv-core`, `kv-notify`, `kv-inventory` and `oxmysql`.
2. Add the items to `kv-core/shared/items.lua` (any lines under the other `Item(...)` lines):

```lua
Item('mech_receipt_mods', 'Mods Receipt', 5, { unique = true, description = 'Proof of a vehicle customisation order. Pay it at the till.' })
Item('mech_receipt_respray', 'Respray Receipt', 5, { unique = true, description = 'Proof of a vehicle respray order. Pay it at the respray booth.' })
Item('mech_spray_can', 'Spray Can', 5, { unique = true, useable = true, description = 'Use it next to the car in the respray booth.' })
```
   The spray can **must be usable** (`useable = true`, however your `Item()` helper spells it) or "Use" will not show in the inventory.
3. Copy `kv-mechanic/images/*.png` into `kv-inventory/html/images/` (the receipt + spray can pictures). kv-inventory takes its own copy of the item list when it starts, so restart kv-core / kv-inventory after adding the items.
4. Give yourself admin: in `server.cfg`

```
add_ace group.admin kv-mechanic.admin allow
```
   (kv-core groups listed in `Config.Admin.Groups` can also open it, if your kv-core has `HasPermission`.)
5. Restart. The tables `kv_mechanic_vehicles`, `kv_mechanic_orders`, `kv_mechanic_shops` and `kv_mechanic_locations` are created / upgraded automatically.
   **First start only:** the empty database is filled from `Config.SeedShops` (the five old bays with a till, booth and bag each). Their booth and bag positions are only offsets, move them with the admin panel.

## Admin panel (`/mechadmin`)
- **Shops** on the left: pick one, or **Create shop** (name + jobs).
- **Jobs**: comma separated, e.g. `mechanic, bennys`. Any player with one of those jobs can work at that shop (bay repairs, till, booth, bag, spray cans). A shop with no jobs falls back to `Config.DefaultJob`. Different shops can have different jobs.
- **Locations** of the selected shop, in four groups: **Customs bays, Tills, Respray booths, Mechanic bags**. You can have as many of each as you like.
  - **+ Add ... here** puts a new one where you are standing.
  - Edit label / X / Y / Z / radius, **Move here** (copies your position), **Go there** (teleports you), **Save**, **Delete**.
  - Coloured markers are drawn in the world while the panel is open so you can see every location and its radius.
- Changes apply **live for every player**, no restart. Every change is logged in the server console with the admin's name.

## Workflow: mods
1. Drive onto a bay, **E > Vehicle mods**, tick options, **Receipts** tab > **Print mods receipt** (parts fitted, receipt in inventory).
2. At a **till** (on foot, shop staff): **Open till > Open receipt stash**, drag the receipt in, close the inventory, type the customer's ID, **Charge**.

## Workflow: respray
1. Drive onto a bay, **E > Paint & colours**, pick primary / secondary / pearlescent / wheel colours, **Receipts** tab > **Print respray receipt**. *The paint is NOT put on the car yet.*
2. Drive the car into the **respray booth**.
3. Staff walk up on foot ("!" > **Open booth**) > **Open receipt stash**, drag the **respray receipt** in, close the inventory. The booth shows **READY TO PROCESS** (and warns if the car in the booth is not the plate on the receipt).
4. Type the customer's ID and **Charge**. The receipt is used up and the booth shows **PROCESSING** with a countdown (`Config.Booth.ProcessSeconds`, 30 by default), then **COMPLETE**. Closing and reopening the booth shows the same state.
5. At the **mechanic bag** (staff): the order shows *Processing 18s* until it is done, then **Collect spray cans**. You get **one can per colour on the receipt** - primary, secondary, pearlescent and wheel colour = 4 cans. Each can is named after its part and colour (swatch shown in the bag) and carries the order and plate.
6. Stand by the car in the booth and **Use** a can from the inventory. You play the spray animation with a can in hand, a cloud of that colour sweeps along the car, and a progress bar runs (`Config.Spray.Duration`). When it finishes the can is used up and **that colour goes on the car**. **Backspace** cancels and keeps the can. Repeat for each can.
   The colours are also saved per plate, so they come back after a restart.

## Anti-cheat / checks (all on the server)
Prices come from the config. Every receipt, charge, bag collection and spray is re-checked from the saved order: job at that shop, standing at that location, receipt in the stash, not already paid, plate of the car in the booth, customer online and close, money, the 30 s processing time really passed, the can is in the inventory and not used, the progress time really passed, the car is still in a booth. Orders and cans can only be paid / collected / sprayed once.

## Controls in the bay menu
| Key | Does |
|---|---|
| Up / Down | move |
| Enter | open a part / tick or untick an option |
| Left / Right | in a colour list: switch Primary / Secondary |
| Backspace / Esc | back (closes at the first screen) |
| Tab | jump to **Receipts** |
| Q / E | previous / next tab |

Highlighting an option previews it live on the car. Closing without printing a receipt reverts everything.

## Repairing crashed vehicles
If the car on a bay is damaged the alert shows **Repair vehicle** instead of Vehicle mods / Paint. Only **staff of that shop** (its jobs) can repair; they can sit in the car or stand next to it on foot and press **E**. A progress bar runs for `Config.Repair.Duration`. **Backspace** cancels.

## Addon cars
Works with addon / custom vehicles because everything is read from the model itself. The car's `vehicles.meta` needs a mod kit (`<modKits><Item>0_default_modkit</Item></modKits>`), otherwise GTA reports no mods. Paint always works.

## Config (`config.lua`)
- `Config.DefaultJob`, `Config.LocationKinds` (default radius + admin colour per kind), `Config.Admin` (command, ace, groups), `Config.SeedShops` (first start only).
- `Config.Till` (discounts, max %, customer radius, pay staff...), `Config.Booth` (`ProcessSeconds`, `NeedVehicle`, `RequirePlate`), `Config.Bag`, `Config.Spray` (can item, duration, animation, particle, prop).
- `Config.Till.DiscountJob`: `nil` = any staff of the shop can discount; or a job name / list of jobs.
- `Config.JobDiscount`: discount on the order for the job of the player who orders (add more jobs here).
- `Config.RequiredJob`: `nil` = anyone can use the bays; set a job name to restrict ordering.
- Prices, neon / xenon / tint lists. `colours.lua`: every paint colour.

## Exports / events
- Client: `OpenMods()`, `OpenPaint()`, `OpenTill()`, `OpenBooth()`, `OpenBag()`.
- Server: `exports['kv-mechanic']:GetSavedProps(plate)`.
- Sales: `AddEventHandler('kv-mechanic:server:sale', function(sale) ... end)` - `sale` has `orderId, plate, bay, shop, station ('till' or 'booth'), staff, citizenid, method, subtotal, labour, jobDiscount, tillDiscount, total`.
- Old `/tillpos` and `/mechpos` still print your coords.

## Upgrading from 1.x
`Config.Bays`, `Config.Till.Spots`, `Config.Till.Job` and `Config.Repair.Job` are gone: locations live in the database (admin panel) and jobs are set per shop. Respray receipts no longer fit the paint when printed, they go through the booth and spray cans.

## Boss menu: discounts

Bosses edit discounts per shop in the **Discounts** tab (`/mechboss` or E at the boss spot). They are stored in `kv_mechanic_discounts` (created automatically); `Config.JobDiscount` and `Config.Till` only provide the starting values for shops that have never saved any.

- **Job discounts**: % off the whole order for anyone with that job when they order at a bay (capped by `Config.Boss.MaxJobDiscount`).
- **Till discounts**: the maximum a staff member can take off a bill, the quick % buttons, whether custom % and flat amounts are allowed, and an "only bosses can discount" switch.
- "Reset to defaults" deletes the shop's saved discounts.

### Saved discounts and the Discounts tab on the till / respray booth

- Bosses create **saved discounts** (name + %, e.g. Friends 15%, Mechanic workers 30%) in the boss menu, Discounts tab.
- The till and the respray booth share one screen. When a receipt is on it there is a **Discounts** tab at the top left: saved discounts, quick buttons and the custom % / flat boxes all live there. The tab shows the amount taken off once one is applied.
- The server always takes the percentage of a saved discount from the shop's own list (the client only sends its id), and the max discount, "allow custom", "allow flat" and "only bosses can discount" rules still apply.
- The name of the discount used is stored in `kv_mechanic_orders.till_discount_name` (added automatically) and sent as `tillDiscountName` in the `kv-mechanic:server:sale` event.

## Service system
- Job stash: `/mechadmin` > pick a shop > **Job stashes** > add one. One shared stash per shop, for its staff.
- Crash damage lowers a car's **service condition** (saved per plate). Repairing the bodywork does not restore it.
- At `Config.Service.DueAt` (80%) the HUD shows an amber service light. At `UrgentAt` (25%) it turns red and the engine keeps cutting out.
- `/mechadmin` > pick a shop > **Service bays** > **+ Add service bay here**.
- Six parts (engine, radiator, brakes, suspension, transmission, tyres), each with its own condition and materials. The worst part sets the HUD light.
- Shop staff get out, stand by the car, press **E** > **Inspect vehicle** and service one part at a time. A parts stash opens beside the inventory: put the materials in and close it, then a 30 second progress bar runs.
- Bosses choose the materials for each part in the boss menu, **Service** tab.
- Admin testing: sit in a car and type `/setservice 20` or `/setservice 20 radiator`.
- Items: add `rubber` and `engine_oil` to `kv-core/shared/items.lua`, copy their images to `kv-inventory/html/images`, then restart.
- The service light is drawn by this resource (`Config.Service.ShowLight`).
