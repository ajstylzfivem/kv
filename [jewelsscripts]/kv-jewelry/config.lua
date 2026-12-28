Config = {}

-- a blip / bench / desk entry is either a vec3 or a table with `coords = vec3(...)`
function Config.Coords(e) return type(e) == 'table' and e.coords or e end

Config.Currency = '$'

-- Interaction (kv-notify): walk up, the small "!" shows, E opens the small box, Enter opens the bench.
Config.Key = 'E'
Config.InteractRadius = 2.0
Config.PromptText = "Open jeweller's bench"
Config.BossPromptText = 'Open boss menu'
-- Use /jewelrypos in game to print your coords (copy them into a shop below).
-- Blip defaults. Every blip of every shop uses these unless the blip overrides them (see Config.Shops).
Config.Blip = { enabled = true, sprite = 617, colour = 5, scale = 0.75, label = 'Jeweller' }
Config.RequireDuty = true      -- staff must be clocked on duty to use the bench
-- Staff have to type the customer's ID (the number shown for that player) before they can craft, repair or appraise. The order and the
-- ring are then tagged with that person's character name + citizen id, so you can always tell whose ring is whose (Orders tab,
-- the Repair / Appraise lists and the inventory tooltip). Set to false to make the ID optional.
Config.RequireCustomer = true

-- Shops. The blip, the bench and the front desk are separate things now, each one is its own list of coordinates:
--   blips   = map blips. Add as many as you like (an entrance, a second street...). Nothing to do with the bench.
--   benches = where the staff work (craft / repair / appraise / boss menu). Prompt: walk up, "!", E, then Enter.
--   bosses  = the boss menu (optional). Only the boss of the shop's job sees the prompt; it opens just the price menu.
--             A shop with no `bosses` keeps the Boss menu tab inside its benches instead.
--   desks   = the front desk stash. Customers drop their jewelry in, the staff take it out (see Config.Desk). Customers also pay till orders here.
--   tills   = the staff tills (optional). Staff open a till, build an order and send it to a customer by player ID (see Config.Till).
--   jobs    = which jobs run this shop (staff of other jobs cannot use the benches). Leave out = anyone can use the benches.
-- An entry can be a plain vec3(x, y, z), or a table when it needs its own settings:
--   blips   = { vec3(...), { coords = vec3(...), label = 'Vankov (back door)', sprite = 617, colour = 3, scale = 0.6 } }
-- Use /jewelrypos on the spot to print the coords.
Config.Shops = {
    {
        -- Each shop is locked to ITS OWN job: only `vankov` staff can use this shop's bench / boss office / till / front desk staff side,
        -- and everything they make (orders, prices, discounts, prepaid vouchers) belongs to `vankov` only. Do not list the same job on two shops.
        id = 'vangelico', label = 'Vankov Jewellery', jobs = { 'vankov' },
        blips   = { vec3(-1369.2565, -300.4360, 43.6969) },
        benches = { vec3(-1369.9629, -306.2155, 42.6956) },
        -- PLACEHOLDER: this is just next to the bench. Stand at the real front desk, use /jewelrypos and paste the coords here.
        desks   = { vec3(-1369.7745, -298.8143, 43.6969) },
        -- PLACEHOLDER: stand at the real till (behind the counter), use /jewelrypos and paste the coords here (more than one is fine).
        -- Only staff of this shop's jobs see the prompt.
        tills   = { vec3(-1370.4034, -301.1954, 43.6969) },
        -- PLACEHOLDER: stand in the boss's office, use /jewelrypos and paste the coords here (more than one is fine).
        bosses  = { vec3(-1361.4602, -302.7500, 43.6969) },
    },
    -- Use /jewelrypos at each spot, then paste the coords. One shop can accept several jobs: jobs = { 'jeweldragon', 'vankov' }
    -- (prices are still per job, see Config.Prices)
    {
        id = 'moreo', label = 'Moreo Jewellery', jobs = { 'moreo' },
        -- PLACEHOLDERS (0, 0, 0): stand at each spot in game, use /jewelrypos and paste the coords here. More than one of each is fine.
        blips   = { vec3(343.3432, -886.9981, 29.3495) },
        benches = { vec3(340.3404, -882.3262, 29.3771) },
        desks   = { vec3(345.2536, -885.3635, 29.3338) },
        bosses  = { vec3(337.3586, -893.0746, 29.3200) },
        tills = { vec3(343.1558, -885.3929, 29.3526) },   -- optional: the staff tills
    },
    -- { id = 'jeweldragon', label = 'Jewel Dragon', jobs = { 'jeweldragon' }, blips = { }, benches = { }, desks = { } },
}

-- Front desk stash. Players walk up to a desk (kv-notify prompt), press E, and the inventory opens with the desk stash beside it.
-- Customers drag their rings in to hand them over and can only take their OWN pieces back out. Staff of that shop (on duty when
-- Config.RequireDuty is on) can take anything out. What is in the stash is saved in the database, so it survives restarts.
-- A shop can have its own `deskSlots = n` in Config.Shops.
Config.Desk = {
    Title = 'Front desk',
    Prompt = 'Open front desk',
    Slots = 20,             -- boxes in the stash
    MaxPerPlayer = 6,       -- most pieces one customer can have sitting in a desk at once (0 = no limit)
    Radius = 2.0,
}

-- Tills. Staff walk up to a till (kv-notify prompt, staff only), a tablet comes out and the till opens. They build an order:
-- crafting, appraisals, repairs, gems and pieces from their own inventory (each one is a category in the till's left menu), type the customer's player ID and optionally apply one of the boss's
-- discounts (boss menu). The customer gets a "Pay order" option under "Open front desk" and pays it there.
--   * Appraisals / repairs paid at the till are PREPAID: when staff then process the pieces at the bench with the same customer ID,
--     nothing is charged again (it uses the prepaid voucher).
--   * A sold piece moves from the staff member's inventory to the customer's when they pay.
--   * The money goes to the staff member's bank (Config.Prices.PayStaff), like the rest of the shop.
Config.Till = {
    Prompt = 'Open till',
    PayPrompt = 'Pay order',          -- the customer's option under the front desk prompt
    Radius = 1.6,
    OrderSeconds = 300,               -- how long an order waits for the customer before it runs out
    MaxQty = 10,                      -- most crafts / appraisals / repairs of one kind on one order
    MaxLines = 12,
    MaxPending = 3,                   -- unpaid orders one staff member can have at once
    Anim = {                          -- the tablet the staff member holds while the till is open
        dict = 'amb@code_human_in_bus_passenger_idles@female@tablet@base', clip = 'base',
        prop = 'prop_cs_tablet', bone = 28422,
        pos = vec3(0.0, -0.03, 0.0), rot = vec3(20.0, -90.0, 0.0),
    },
}

-- Discounts: the BOSS makes them in the boss menu (a name and a % off the whole order); staff pick one at the till.
Config.Discounts = { MaxPerJob = 10, MaxPercent = 90 }

-- What a piece sells for at the till: Base[kind] x Metal[metal] + Gem[gem]. That is only the SUGGESTED price: staff can type any
-- price they like (0 to Max) for each piece when they add it to an order.
Config.Sale = {
    Max   = 1000000,        -- the most staff can ask for one piece
    Base  = { ring = 500, engagement = 2500, wedding = 1500, necklace = 900, bracelet = 800, earrings = 600 },
    Metal = { rusty = 0.4, silver = 1.0, gold = 2.0, platinum = 3.5 },
    Gem   = { ruby = 300, sapphire = 300, emerald = 300, diamond = 1000 },
}

-- Prices. The BOSS of a job (a grade with isboss = true, see Config.Jobs) changes these at the bench: Boss tab. Every job has its own
-- prices, so Vankov can charge 250 for an appraisal while Jewel Dragon charges 400. A price is per piece, set per kind of jewelry.
-- Default = what a job charges until its boss changes it (the boss's changes are saved in the database).
--   craft    = charged when staff start crafting a piece
--   appraise = charged for every piece put in the appraisal stash
--   gem      = EXTRA charged when a piece is crafted with that gem (on top of the craft price). Staff can also sell it at the till as a
--              prepaid gem, like appraisals. The boss sets each gem's price in the boss menu.
--   repair   = charged for every piece put in the repair stash (the Polishing Cloth is still used up on top of this)
-- Who pays: when staff type a customer ID, the CUSTOMER is charged (cash first, then bank) and the money goes to the staff member's bank.
-- The customer has to be within CustomerRadius of the staff member. With no customer ID the staff member pays it themselves.
-- Repairs are priced the same way now (the old Config.Repair.Fee is gone, its 100 is the default repair price above).
Config.Prices = {
    Default = {
        craft    = { ring = 300, engagement = 1000, wedding = 700, necklace = 450, bracelet = 400, earrings = 300 },   -- what a customer pays at the till to have a piece crafted
        appraise = { ring = 250, engagement = 250, wedding = 250, necklace = 250, bracelet = 250, earrings = 250 },
        repair   = { ring = 100, engagement = 100, wedding = 100, necklace = 100, bracelet = 100, earrings = 100 },
        gem      = { ruby = 300, sapphire = 300, emerald = 300, diamond = 1000 },   -- extra charge for setting that gem in a piece (per gem id)
    },
    Max = 100000,           -- the boss cannot set a price above this
    -- false = NOTHING is charged at the bench: putting pieces in the appraisal / repair stash or starting a craft is free.
    -- Money is only taken at the till (staff build an order, the customer pays it at the front desk).
    -- true = the old behaviour: the bench charges the boss's prices too (till vouchers pay for them first).
    ChargeAtBench = false,
    ChargeCustomer = true,  -- false = staff always pay the price themselves
    PayStaff = true,        -- the money the customer pays goes to the staff member (bank)
    CustomerRadius = 10.0,
}

-- Jobs. kv-jewelry registers these with kv-core when it starts (nothing to edit in kv-core). Give a player one with the
-- usual set job command, e.g. /setjob <id> jewelryshop 0. Add one per jeweller, the name must match the `jobs` of a station.
-- Hiring (boss menu > Hire): the boss types a player ID, picks a rank and the player gets the boss's own job at that rank.
-- The rank list comes from the `grades` of the boss's job below (a boss can only hire into their OWN job).
Config.Hire = {
    Enabled = true,
    Radius = 10.0,               -- the new hire has to be this close to the boss
    AllowBossRank = false,       -- false = the boss rank (isboss = true) cannot be handed out from the menu (set it with the set job command)
    TakeFromOtherJobs = false,   -- false = only people who are unemployed (FreeJobs) or already in this job can be hired / re-ranked
    FreeJobs = { 'unemployed' }, -- jobs that count as "no job" (the job name kv-core gives to jobless players)
}

-- (jewelryshop is the old generic job, no shop uses it any more: Vankov is `vankov`, Moreo is `moreo`. Kept so existing characters keep a valid job.)
Config.Jobs = {
    vankov = { label = 'Vankov', defaultDuty = true, offDutyPay = false, grades = {
        ['0'] = { name = 'Apprentice', payment = 45 }, ['1'] = { name = 'Vankov Jeweller', payment = 70 }, ['2'] = { name = 'Vankov Manager', payment = 80 },['3'] = { name = 'VankovOwner', payment = 95, isboss = true } } },
    moreo = { label = 'Moreo Jewellery', defaultDuty = true, offDutyPay = false, grades = {
        ['0'] = { name = 'Apprentice', payment = 45 }, ['1'] = { name = 'Moreo Jeweller', payment = 70 }, ['2'] = { name = 'Moreo Manager', payment = 80 }, ['3'] = { name = 'Owner', payment = 95, isboss = true } } },
}

-- Timers (minutes). These are real-time and keep running while you are offline.
-- The BOSS of each job can change the crafting time and the repair time of every kind of piece (boss menu > Times). These two numbers
-- are only what a job uses until its boss changes it: crafting = Config.Kinds[kind].minutes or CraftMinutes (metal / gem extras are added
-- on top), repairing = RepairMinutes. `Times.Min` / `Times.Max` are the limits a boss can set (minutes).
Config.Times = { Min = 1, Max = 720 }
Config.CraftMinutes  = 30      -- base time to craft a piece (each kind / metal / gem can add more, see below)
Config.RepairMinutes = 30      -- time to repair a piece
Config.MaxJobs = 3             -- how many crafts / repairs a player can have going at once
Config.NotifyWhenReady = false  -- "your order is ready" notification while you are online (off)

-- Appraisal: reveals the quality grade and the traits of a piece (hidden pieces give NO bonuses until appraised).
-- Staff click Appraise at the bench, which opens the appraisal stash next to their inventory: `Slots` boxes (5). They drag up to 5
-- pieces in and close the inventory: that starts ONE order for all of them (the price is charged per piece, then). It takes `Minutes` of
-- real time for the whole batch, then all the pieces are collected from Orders in one go, already appraised (every grade and % is
-- rolled at that moment, one time only).
-- `Minutes` is the default time; the boss can set an appraisal time per kind of piece in the boss menu > Times (a batch is ready when its slowest piece is).
Config.Appraisal = { Minutes = 30, Title = 'Appraisal stash', Slots = 5 }   -- the price per piece is in Config.Prices

-- false (default) = crafted pieces come out UNAPPRAISED and must go through the bench appraisal stash (random grade + trait %).
-- true = every piece (crafted, /jewelrygive, /giveitem) ALWAYS comes with its appraisal already done: the grade and the trait %s are
-- rolled the moment the piece exists, and pieces that were still unappraised are appraised when the resource starts. The bench
-- Appraise tab then has nothing left to do. false = old behaviour (pieces come out unappraised and need the jeweller).
Config.AlwaysAppraised = false

-- Repair: pieces lose condition while worn. At 0% they are "broken" and give no bonuses until repaired.
-- Works like the appraisal: Repair tab > Open repair stash, drag up to `Slots` pieces in, close the inventory. One order, one timer
-- (Config.RepairMinutes) for the whole batch. The price (Config.Prices, set by the boss) and the materials are PER PIECE. Collect everything from Orders.
Config.Repair = { Materials = { polishing_cloth = 1 }, Title = 'Repair stash', Slots = 5 }
Config.Wear = { PerHour = 3.0 }          -- % of condition lost per hour a piece is worn (0 = never wears)

-- The jewelry pouch (radial menu > General > Jewelry pouch) opens next to the inventory as a small stash. Drag pieces in
-- from the inventory; whatever sits in the pouch is worn and shows as a small square above the health icon.
-- `Slots` is how many slots it has. EVERY slot takes ANY piece (ring, necklace, bracelet or earrings, in any mix: five rings,
-- two necklaces and three bracelets, whatever you like). Worn bonuses still add up to each trait's `cap`.
Config.Pouch = {
    Id = 'kv_jewelry',
    Title = 'Jewelry pouch',
    Slots = 5,
}
Config.Radial = { Parent = 'general', Label = 'Jewelry pouch', Order = 40 }   -- which radial menu entry it sits in (id or label of the ring item)

-- Where the small squares sit (same anchor as the kv-notify "!" box, a bit higher). Players can nudge it with
-- /jewelryhud <shiftX> <bottom>  (e.g. /jewelryhud -599 108), saved on their own PC. /jewelryhud reset puts it back.
-- Each square shows the piece's strength % (how high its trait rolls are) as a bar that rises from the bottom, with the % under it.
-- Each square takes the colour of the piece's MAIN trait (the one closest to the top of its own range) and fills up to that %
-- (the roll against the trait's maximum). The number under it is that fill %; ShowBonus = true shows the bonus itself (e.g. 2.4%) instead.
Config.Hud = { shiftX = -599, bottom = 100, size = 34, gap = 8, ShowBonus = false }

-- What can be made --------------------------------------------------------------------------------
-- minutes = optional own craft time for that kind (default Config.CraftMinutes)
-- traits  = which traits a piece of that kind can roll
Config.KindOrder = { 'ring', 'engagement', 'wedding', 'necklace', 'bracelet', 'earrings' }
-- group = the heading the kind sits under in the till (Rings holds the ring, the engagement ring and the wedding ring)
Config.Kinds = {
    ring       = { label = 'Ring',            plural = 'Rings',             item = 'jewelry_ring',       icon = 'ring',       group = 'Rings',     traits = { 'hardening', 'revitalising', 'civility', 'endurance', 'fleet', 'focus', 'charisma' } },
    engagement = { label = 'Engagement Ring', plural = 'Engagement rings',  item = 'jewelry_engagement', icon = 'engagement', group = 'Rings',     minutes = 45, traits = { 'hardening', 'revitalising', 'civility', 'endurance', 'fleet', 'focus', 'charisma' } },
    wedding    = { label = 'Wedding Ring',    plural = 'Wedding rings',     item = 'jewelry_wedding',    icon = 'wedding',    group = 'Rings',     minutes = 40, traits = { 'hardening', 'revitalising', 'civility', 'endurance', 'fleet', 'focus', 'charisma' } },
    necklace   = { label = 'Necklace',        plural = 'Necklaces',         item = 'jewelry_necklace',   icon = 'necklace',   group = 'Necklaces', traits = { 'hardening', 'revitalising', 'civility', 'endurance', 'fleet', 'focus', 'charisma' } },
    bracelet   = { label = 'Bracelet',        plural = 'Bracelets',         item = 'jewelry_bracelet',   icon = 'bracelet',   group = 'Bracelets', traits = { 'hardening', 'revitalising', 'civility', 'endurance', 'fleet', 'focus', 'charisma' } },
    earrings   = { label = 'Earrings',        plural = 'Earrings',          item = 'jewelry_earrings',   icon = 'earrings',   group = 'Earrings',  traits = { 'hardening', 'revitalising', 'civility', 'endurance', 'fleet', 'focus', 'charisma' } },
}

-- Metals: `item` is the material used up, `amount` per kind, `luck` pushes the roll toward better grades,
-- `extra` = extra crafting minutes on top of the base time.
-- `power` = how far the random trait % is pushed up (or down) its range for that ring. It is only a shift: every trait % is still
-- rolled at random, so a rusty ring can get lucky and a platinum one can disappoint, but on average better rings roll higher.
-- Rusty < Silver < Gold < Ruby (a gem, any metal) < Platinum. Metal power + gem power are added together.
-- `maxStrength` = the strength ceiling of the metal (0-1 of every trait's range): rusty rings can never be better than 10%, silver 20%,
-- gold 55%, platinum 75%. Every trait roll is scaled into 0..maxStrength (gems cannot push a ring past its metal's ceiling).
Config.MetalOrder = { 'rusty', 'silver', 'gold', 'platinum' }
Config.Metals = {
    rusty    = { label = 'Rusty',    item = 'rusty_scrap',    itemLabel = 'Rusty Scrap',    luck = -1, power = -0.15, extra = -10, color = '#a8623a', maxStrength = 0.10, amount = { ring = 2, engagement = 2, wedding = 2, necklace = 3, bracelet = 3, earrings = 2 } },
    silver   = { label = 'Silver',   item = 'silver_ingot',   itemLabel = 'Silver Ingot',   luck = 0, power = 0.00,  extra = 0,  color = '#c9d3e0', maxStrength = 0.20, amount = { ring = 1, engagement = 1, wedding = 1, necklace = 2, bracelet = 2, earrings = 1 } },
    gold     = { label = 'Gold',     item = 'gold_ingot',     itemLabel = 'Gold Ingot',     luck = 1, power = 0.08,  extra = 10, color = '#f2c14e', maxStrength = 0.55, amount = { ring = 1, engagement = 1, wedding = 1, necklace = 2, bracelet = 2, earrings = 1 } },
    platinum = { label = 'Platinum', item = 'platinum_ingot', itemLabel = 'Platinum Ingot', luck = 2, power = 0.15,  extra = 20, color = '#9fe3ff', maxStrength = 0.75, amount = { ring = 1, engagement = 1, wedding = 1, necklace = 2, bracelet = 2, earrings = 1 } },
}

-- Gems (optional): a piece with a gem has better odds. `diamond` is the item already in kv-core.
Config.GemOrder = { 'ruby', 'sapphire', 'emerald', 'diamond' }
Config.Gems = {
    ruby     = { label = 'Ruby',     item = 'ruby',     luck = 1, power = 0.05, extra = 5,  color = '#ff4d5e', amount = { ring = 1, engagement = 1, wedding = 1, necklace = 1, bracelet = 2, earrings = 2 } },
    sapphire = { label = 'Sapphire', item = 'sapphire', luck = 1, power = 0.05, extra = 5,  color = '#4da3ff', amount = { ring = 1, engagement = 1, wedding = 1, necklace = 1, bracelet = 2, earrings = 2 } },
    emerald  = { label = 'Emerald',  item = 'emerald',  luck = 1, power = 0.05, extra = 5,  color = '#4cc980', amount = { ring = 1, engagement = 1, wedding = 1, necklace = 1, bracelet = 2, earrings = 2 } },
    diamond  = { label = 'Diamond',  item = 'diamond',  luck = 2, power = 0.08, extra = 10, color = '#e8f6ff', amount = { ring = 1, engagement = 1, wedding = 1, necklace = 1, bracelet = 2, earrings = 2 } },
}

-- Quality grades, worst to best. They are rolled when the piece is APPRAISED (not when it is crafted), so every appraisal is a
-- surprise. `weight` = base odds, `traits` = {min, max} traits rolled, `power` = {low, high}: how far up each trait's range
-- (min..max below) the random % lands (0 = bottom of the range, 1 = top). Metal / gem `luck` shifts the odds toward better grades.
Config.LuckFactor = 0.35
-- Every piece gets at least the grade's minimum number of traits (`traits = { min, max }` below), then each further trait up to the
-- grade's maximum is only rolled with this chance (0.5 = 50%). Flawed / Standard 1-2, Fine 2-3, Exquisite 2-4, Flawless 3-4.
Config.ExtraTraitChance = 0.5
Config.Grades = {
    { name = 'Flawed',    weight = 22, traits = { 1, 2 }, power = { 0.00, 0.35 }, color = '#9aa1b0' },
    { name = 'Standard',  weight = 40, traits = { 1, 2 }, power = { 0.15, 0.55 }, color = '#f3f5f9' },
    { name = 'Fine',      weight = 24, traits = { 2, 3 }, power = { 0.35, 0.75 }, color = '#6fdc9c' },
    { name = 'Exquisite', weight = 11, traits = { 2, 4 }, power = { 0.55, 0.92 }, color = '#6aa8ff' },
    { name = 'Flawless',  weight = 3,  traits = { 3, 4 }, power = { 0.80, 1.00 }, color = '#e0a3ff' },
}

-- Traits. `color` is the colour of the worn square for a piece whose strongest trait it is (hardening blue, revitalising green).
-- Each one rolls a random % between `min` and `max` (see grade `power` above). Worn pieces add up, capped by `cap`.
--   hardening    body armour: ceiling = % x Config.Hardening.ArmourPerPercent, refills by % x RegenPerPercent (see Config.Hardening)
--   revitalising regenerates this % of your max health, and the higher the %, the faster it ticks (see Config.RegenSpeedPerPercent)
--   civility     stress falls by this many points every minute
--   focus        shortens your jail time by this % (see Config.Jail)
--   charisma     shortens your jail time by this % too (adds to focus, see Config.Jail)
--   fleet        (shown as Agility) run speed + the % (capped by MaxRunBoost)
--   endurance    (shown as Stamina) stamina refills by the % every second while you sprint
Config.TraitOrder = { 'hardening', 'revitalising', 'civility', 'endurance', 'fleet', 'focus', 'charisma' }
Config.Traits = {
    hardening    = { label = 'Hardening',    desc = 'Gives you body armour that refills over time.',      min = 1,   max = 8,  cap = 25, color = '#4da3ff' },
    revitalising = { label = 'Revitalising', desc = 'Slowly regenerates your health.',               min = 0.5, max = 3,  cap = 8, color = '#4cc980' },
    civility     = { label = 'Civility',     desc = 'Keeps you calm: stress falls over time.',       min = 0.5, max = 3,  cap = 8, color = '#c58bff' },
    focus        = { label = 'Focus',        desc = 'Shortens your jail time.',                      min = 1,   max = 6,  cap = 15, color = '#ff8a3d' },
    charisma     = { label = 'Charisma',     desc = 'Talks your way into a shorter jail sentence.',  min = 1,   max = 6,  cap = 15, color = '#ffe14d' },
    fleet        = { label = 'Agility',       desc = 'Run a little faster.',                          min = 1,   max = 6,  cap = 15, color = '#ff7eb6' },
    endurance    = { label = 'Stamina',      desc = 'Your stamina refills while you sprint.',        min = 1,   max = 5,  cap = 12, color = '#ffffff' },
}
Config.MaxReduction = 0.5
Config.MaxRunBoost = 0.15

-- Hardening = BODY ARMOUR. While you wear hardening, your armour slowly climbs all the way up to MaxArmour (100). The higher the worn
-- hardening % (added up, capped by the trait cap), the faster it climbs: you gain hardening% x RegenPerPercent armour every
-- ArmourInterval ms. A 4% ring = 2 armour every 3 s (about 2.5 min to 100), a 12% set = about 50 s. Armour from vests is never taken away.
Config.Hardening = { MaxArmour = 100, RegenPerPercent = 0.5, ArmourInterval = 3000, ReducesDamage = false }   -- ReducesDamage = also cut damage taken by the %

-- Revitalising: heals this % of max health per tick, and the higher the %, the faster the ticks come:
-- tick time = RegenInterval / (1 + % x RegenSpeedPerPercent). 3% = a tick every ~3.4 s, 8% every ~2.3 s.
Config.RegenInterval = 5000
Config.RegenSpeedPerPercent = 0.15

-- Civility works like hardening: it keeps going all the way (stress down to 0) and the worn % sets the speed. Every Interval ms:
-- stress falls by civility% x CivilityPerPercent. (3% civility = 1.5 stress every 10 s.)
Config.Rates = { Interval = 10000, CivilityPerPercent = 0.5 }

-- Focus + Charisma shorten jail time: the worn focus % and charisma % ADD together (each is already capped by its trait cap) and the
-- total is capped by MaxReduction (%). Your jail script calls the server export  exports['kv-jewelry']:ReduceJailTime(src, time)
-- with the sentence and uses the number it returns, or  exports['kv-jewelry']:GetJailReduction(src)  for the % itself.
Config.Jail = { MaxReduction = 50 }

-- Fleet (agility): you do not get the full speed straight away. While you run, the boost builds up slowly to the worn fleet %
-- (a higher % builds faster too) and fades quickly when you stop. RampSeconds = time to reach the full boost at 1% per second.
Config.Fleet = { RampSeconds = 8, FadeSeconds = 2 }

-- Items. kv-jewelry registers these with kv-core when it starts (nothing to edit in kv-core). The inventory pictures
-- are in this resource's `images` folder: copy them into kv-inventory/html/images.
Config.Items = {
    rusty_scrap    = { label = 'Rusty Scrap',    weight = 250, description = 'Corroded old metal. Makes rusty jewelry, the weakest kind.' },
    silver_ingot   = { label = 'Silver Ingot',   weight = 300, description = 'Refined silver. Used for jewelry.' },
    gold_ingot     = { label = 'Gold Ingot',     weight = 400, description = 'Refined gold. Used for jewelry.' },
    platinum_ingot = { label = 'Platinum Ingot', weight = 400, description = 'Refined platinum. Used for jewelry.' },
    ruby           = { label = 'Ruby',           weight = 20,  description = 'A cut ruby.' },
    sapphire       = { label = 'Sapphire',       weight = 20,  description = 'A cut sapphire.' },
    emerald        = { label = 'Emerald',        weight = 20,  description = 'A cut emerald.' },
    polishing_cloth = { label = 'Polishing Cloth', weight = 50, description = 'Used to repair jewelry.' },
    jewelry_ring     = { label = 'Ring',     weight = 30, unique = true, useable = true, description = 'Use it to put it on / take it off. Appraise it at the jeweller.' },
    jewelry_necklace = { label = 'Necklace', weight = 60, unique = true, useable = true, description = 'Use it to put it on / take it off. Appraise it at the jeweller.' },
    jewelry_bracelet = { label = 'Bracelet', weight = 50, unique = true, useable = true, description = 'Use it to put it on / take it off. Appraise it at the jeweller.' },
    jewelry_earrings = { label = 'Earrings', weight = 30, unique = true, useable = true, description = 'Use it to put it on / take it off. Appraise it at the jeweller.' },
    jewelry_engagement = { label = 'Engagement Ring', weight = 30, unique = true, useable = true, description = 'Use it to put it on / take it off. Appraise it at the jeweller.' },
    jewelry_wedding    = { label = 'Wedding Ring',    weight = 30, unique = true, useable = true, description = 'Use it to put it on / take it off. Appraise it at the jeweller.' },
}

-- ---------------------------------------------------------------------------------------------
-- One item per piece type (generated). Every kind + metal (+ gem) now has its own item, so you get "Gold Ring",
-- "Silver Ring", "Rusty Ring", "Platinum Ring", and with a gem "Gold Ruby Ring", "Silver Sapphire Ring", "Platinum Diamond Necklace"...
-- Item names: jewelry_<metal>_<kind> and jewelry_<metal>_<gem>_<kind>, e.g. jewelry_gold_ring, jewelry_gold_ruby_ring.
-- Crafting hands out the matching item, so it can be given / traded / dropped like any other item (/giveitem works too).
-- Metal and gem are still saved on the piece itself, so appraising, wearing and repairing work exactly as before.
-- The old generic items (jewelry_ring, jewelry_necklace, ...) are kept, so pieces that already exist keep working.
-- Pictures: every variant uses its kind's picture (jewelry_ring.png ...). To give one its own, drop <item name>.png in
-- kv-inventory/html/images and set `image = '<item name>.png'` on it below (or just name the file after the item and
-- remove the `image` line it gets here).
-- ---------------------------------------------------------------------------------------------
Config.PieceItems = {}        -- item name -> { kind, metal, gem }
Config.PieceItemList = {}     -- every item name that is a jewelry piece (generated variants + the old generic ones)

function Config.PieceItem(kind, metalId, gemId)
    local name = gemId and ('jewelry_%s_%s_%s'):format(metalId, gemId, kind) or ('jewelry_%s_%s'):format(metalId, kind)
    if Config.PieceItems[name] then return name end
    return Config.Kinds[kind] and Config.Kinds[kind].item   -- unknown combination: fall back to the generic item
end

do
    for _, kindId in ipairs(Config.KindOrder) do
        local k = Config.Kinds[kindId]
        Config.PieceItemList[#Config.PieceItemList + 1] = k.item
        local base = Config.Items[k.item]
        for _, metalId in ipairs(Config.MetalOrder) do
            local m = Config.Metals[metalId]
            local gems = { false }
            for _, g in ipairs(Config.GemOrder) do gems[#gems + 1] = g end
            for _, gemId in ipairs(gems) do
                local g = gemId and Config.Gems[gemId]
                local name = gemId and ('jewelry_%s_%s_%s'):format(metalId, gemId, kindId) or ('jewelry_%s_%s'):format(metalId, kindId)
                local label = ('%s %s%s'):format(m.label, g and (g.label .. ' ') or '', k.label)
                local desc = g and ('A %s %s set with a %s. '):format(m.label:lower(), k.label:lower(), g.label:lower())
                    or ('A %s %s. '):format(m.label:lower(), k.label:lower())
                Config.PieceItems[name] = { kind = kindId, metal = metalId, gem = gemId or nil }
                Config.PieceItemList[#Config.PieceItemList + 1] = name
                Config.Items[name] = {
                    label = label, weight = base.weight + (g and 5 or 0), unique = true, useable = true,
                    image = 'jewelry_' .. kindId .. '.png',
                    description = desc .. 'Use it to put it on / take it off. Appraise it at the jeweller.',
                }
            end
        end
    end
end
