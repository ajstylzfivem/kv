Config = {}

-- ---------------------------------------------------------------------------------------------
-- kv-vangelico: the robbery, start to finish
--   1. The front doors are locked. Hack the FRONT PANEL (side-panel hacking game, needs a Laptop) to unlock them.
--   2. Smash the glass cases with any weapon in your hands and grab jewelry. The alarm goes off and the police are told.
--   3. Hack the BACK PANEL (a harder game) to unlock the back doors.
--   4. Use a Drill on the SAFE (hold-to-drill game) and take Dirty Rolls and jewelry.
-- The shop then resets after Config.ResetMinutes.
--
-- Where everything is: the Grapeseed glass cases come from the MLO's own positions file. Everything else depends on the MLO you
-- run, so set it up in game once (see README: /vhsetup). What you set up is saved in data.json, so no config editing is needed.
-- ---------------------------------------------------------------------------------------------

Config.MinPolice = 0               -- on-duty police needed in the city before a store can be robbed (0 = always)
Config.ResetMinutes = 45           -- after this long (from the first hack) the store resets: doors lock, cases and safe refill
Config.CooldownMinutes = 30        -- cooldown between two robberies of the same store, counted from the moment the store resets (the end of the last one)
Config.CooldownDoorsOpen = true    -- during the cooldown the front + back doors stay unlocked (nothing can be robbed) and lock again when it ends
Config.InteractRadius = 1.4        -- how close you stand to a panel / case / safe to get the prompt
Config.AlertPolice = false          -- tell on-duty police when the alarm goes off
Config.AlertOnFailedHack = false    -- a failed hack on the FRONT panel also alerts the police
Config.AlarmSeconds = 45           -- how long the jewel store alarm rings after the first case is smashed (0 = no alarm)

-- Things the robbers need (inventory item names). Items that do not exist yet are registered by this resource (see Config.Items).
Config.Require = {
    hack = { item = 'hacking_device',      consume = false },   -- for both panels
    drill = { item = 'heist_drill', consume = false, breakChance = 0 },   -- breakChance 0-100: chance the drill is lost when the bit breaks
    cutter = { item = 'glasscutter', consume = false },                   -- for the glass cutter option (Paleto + Grapeseed)
}

-- The hacking game (a memory grid, opens as a panel on the right of the screen).
--   rounds = how many sequences, length = nodes in the first sequence (+growth each round), showMs = how long each node lights,
--   timeLimit = seconds to repeat each sequence, lives = wrong clicks allowed
Config.Hack = {
    front = { rounds = 3, length = 4, growth = 1, showMs = 650, timeLimit = 10, lives = 3 },
    back  = { rounds = 4, length = 5, growth = 1, showMs = 520, timeLimit = 9,  lives = 2 },
}

-- The drill game: hold the drill to progress, but it heats up. Let go to cool it. Overheat = a jam (lose progress + a life).
Config.Drill = { rate = 9.0, heat = 24.0, cool = 30.0, jamPenalty = 10, lives = 3 }   -- rate = % progress per second of drilling

-- Smashing a case: the animation time and what a weapon swing needs
Config.Smash = { Seconds = 4.5, NeedWeapon = true }
-- After the glass breaks you grab the jewelry: grabbing animation + a progress bar for this many seconds.
-- Moving away / getting hurt badly / dying cancels it and you get nothing. Cancel with the abort key (X).
Config.Grab = { Seconds = 30, Label = 'GRABBING JEWELRY' }
-- BIG STORE extras (stores with big / shelves / tills = true, i.e. Rockford Plaza)
--   Shelf: smash a wall display with a weapon, then grab the necklaces (progress bar). Loot table = Config.Loot.shelf.
--   Till : empty a cash register (progress bar, no weapon needed). Loot = Config.Loot.till. The shelf sets the alarm off, the till does not.
Config.Shelf = { Seconds = 22, Label = 'EMPTYING NECKLACE SHELF' }
Config.Till  = { Seconds = 14, Label = 'EMPTYING THE REGISTER' }
Config.Big   = { Shake = true, Banner = true }   -- camera shake on a smash + the "ACCESS GRANTED" banner in big stores

-- Glass cutter option (only in stores with `glasscutter = true` below: Paleto + Grapeseed). Stand at the pink diamond display, cut the glass
-- quietly (progress bar) and take the diamond. Needs Config.Require.cutter.item and the front doors unlocked. No alarm unless Alarm = true.
Config.GlassCutter = { Seconds = 25, Label = 'CUTTING GLASS', Alarm = false }
-- When a case is smashed the intact case model near it is swapped for its broken version (vanilla jewel store props). Remove a name
-- if your MLO's cases are a different prop; if the broken model does not exist nothing is swapped.
Config.CabModels = { 'des_jewel_cab', 'des_jewel_cab2', 'des_jewel_cab3', 'des_jewel_cab4' }
Config.CabSwapRadius = 1.3
-- Custom MLO glass (Falon Vangelico: falon_vangelico_c_jewsglass*). When a case is smashed the glass piece closest to it is hidden,
-- so you see the glass actually break. GlassHideRadius = how far from the registered case spot the glass piece may be.
Config.GlassModels = { 'falon_vangelico_c_jewsglass1', 'falon_vangelico_c_jewsglass2_2', 'falon_vangelico_c_jewsglass3', 'falon_vangelico_c_jewsglass4_3' }
Config.GlassHideRadius = 2.5

-- What you get. `rolls` = {min, max} how many items are picked from the list. Each entry: item, amount {min, max}, chance (weight).
Config.Loot = {
    -- Glass cases give necklaces and earrings (the jewelry_<metal>[_<gem>]_<kind> items from items.lua).
    -- Every case rolls a random number of pieces (`pieces`), and every piece rolls its own kind, metal and gem.
    -- A piece is the item  jewelry_<metal>_<gem>_<kind>  (or jewelry_<metal>_<kind> with no gem), e.g. jewelry_gold_ruby_necklace.
    -- Numbers are weights (higher = more common). Remove a line to stop that metal / gem / kind from dropping.
    case = {
        pieces = { 2, 5 },                -- {min, max} pieces per smashed case
        kinds  = { necklace = 50, earrings = 50 },
        metals = { rusty = 30, silver = 35, gold = 25, platinum = 10 },
        gems   = { none = 50, ruby = 15, sapphire = 12, emerald = 12, diamond = 11 },
        items = {},                       -- optional extra normal items on top, same format as the safe list below
        rolls = { 0, 0 },
    },
    -- Necklace shelf (big store): only necklaces, and the good stuff. Same format as Config.Loot.case.
    shelf = {
        pieces = { 3, 6 },
        kinds  = { necklace = 100 },
        metals = { silver = 20, gold = 45, platinum = 35 },
        gems   = { none = 25, ruby = 20, sapphire = 18, emerald = 17, diamond = 20 },
    },
    till = { dirty = { item = 'dirty_roll', amount = { 2, 6 } } },   -- cash from a register
    diamond = { item = 'pink_diamond', amount = { 1, 1 } },   -- what the glass cutter gives
    safe = {
        dirty = { item = 'dirty_roll', amount = { 8, 15 } },   -- the dirty rolls
        rolls = { 2, 4 },
        items = {
            { item = 'goldbar',        amount = { 1, 1 }, chance = 10 },
            { item = 'diamond',        amount = { 1, 3 }, chance = 25 },
            { item = 'rolex',          amount = { 1, 3 }, chance = 25 },
            { item = 'stolen_jewelry', amount = { 2, 5 }, chance = 40 },
        },
    },
}

-- Items this resource adds (only if kv-core does not have them yet). Pictures: drop <item>.png into kv-inventory/html/images.
Config.Items = {
    dirty_roll     = { label = 'Dirty Roll',     weight = 150, description = 'A thick roll of dirty cash. Needs washing.' },
    stolen_jewelry = { label = 'Stolen Jewelry', weight = 60,  description = 'Jewelry taken from a case. A fence will buy it.' },
    pink_diamond   = { label = 'Pink Diamond',   weight = 100, description = 'A flawless pink diamond. Worth a fortune to the right buyer.' },
    glasscutter    = { label = 'Glass Cutter',   weight = 800, description = 'Cuts through display glass quietly.' },
    heist_drill    = { label = 'Heist Drill',    weight = 2500, description = 'A heavy duty drill for safes.' },
}

-- The stores. `mlo` is only a label so you know which MLO it belongs to; `center` is the middle of the store (used to find out which
-- store you are standing in, and for the setup command).
--   glass     = default glass cases (world coords). /vhadd glass adds more, saved ones replace these.
Config.Locations = {
    rockford = {
        label = 'Vangelico (Rockford Plaza)', mlo = 'falon-vangelico',
        center = vec3(-622.0, -231.5, 38.05), radius = 30.0,
        big = true,        -- the big flagship store: gold theme, banner, camera shake, richer loot
        shelves = true,    -- necklace shelf robbing (wall displays): register them in /vhmenu
        tills = true,      -- cash register robbing: register them in /vhmenu
        glass = {},
    },
    paleto = {
        label = 'Vangelico (Paleto Bay)', mlo = 'gigz_jewel_free_heist (paleto)', glasscutter = true,
        center = vec3(-375.10, 6051.21, 30.67), radius = 25.0,
        glass = {},
    },
    grapeseed = {
        label = 'Vangelico (Grapeseed)', mlo = 'gigz_jewel_free_heist (grapeseed)', glasscutter = true,
        center = vec3(1642.38, 4881.07, 41.33), radius = 25.0,
        -- from GIGZ_JEWEL_HEIST_POSITIONS.txt (world positions of the des_jewel_cab props)
        glass = {
            vec3(1646.352, 4879.657, 41.741),
            vec3(1647.596, 4881.687, 41.749),
            vec3(1647.504, 4882.331, 41.749),
            vec3(1648.789, 4882.516, 41.749),
        },
    },
}
Config.LocationOrder = { 'rockford', 'paleto', 'grapeseed' }

-- Setup permission (kv-core permission level needed for /vhmenu /vhsetup /vhadd /vhclear /vhreset)
Config.SetupPermission = 'admin'

-- Weapon registration mode (/vhmenu -> "Register with weapon"): aim any weapon at a door or a case and click.
--   Distance = how far the crosshair reaches, DoorMaxWidth = anything wider than this is treated as a building, not a door
Config.Setup = { Distance = 25.0, DoorMaxWidth = 6.0, RestrictToStore = false }
-- RestrictToStore = false: doors and cases can be registered ANYWHERE, so any MLO works. Move a store to where your MLO is with the
-- "Store location" card in /vhmenu (stand inside the store, press the button): that is where alerts, the alarm and Teleport go.
