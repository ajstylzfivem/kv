Config = {}

Config.Currency = '£'

-- Key used on the "!" alert. E opens the little box (Vehicle mods / Paint), Up / Down pick, Enter confirms.
Config.Key = 'E'

-- nil = anyone can use the bays. Set to e.g. 'mechanic' to only let that job use them.
Config.RequiredJob = nil

-- Job discounts on the total (0.25 = 25% off). Only used for jobs listed here.
Config.JobDiscount = { mechanic = 0.25 }

-- Labour fee is switched off (0)
Config.Labour = 0

-- Name options "Engine Block 1, 2, 3...", "Brakes 1, 2..." instead of GTA's own names (false = GTA names)
Config.NumberedMods = true

Config.MaxLines = 40            -- max lines in one order
Config.ActionCooldown = 800     -- ms between server actions (anti spam)
-- Two receipt items, add both to kv-core/shared/items.lua (see README)
Config.ReceiptItems = { mods = 'mech_receipt_mods', respray = 'mech_receipt_respray' }
Config.LegacyReceiptItem = 'mech_receipt'   -- old single item; receipts already printed with it still work at the till (set nil to ignore)

-- Load saved mods back onto vehicles (by plate) when you get in or drive near them
Config.ApplySavedMods = true

-- ---------------------------------------------------------------------------------------------
-- SHOPS + LOCATIONS
-- Shops and every location (customs bay, till, respray booth, mechanic bag) now live in the database and are
-- managed in game with the admin panel (/mechadmin) - create shops, add / move / delete locations, set which jobs work there.
-- Config.SeedShops is only used ONCE, to fill an empty database the first time the resource starts
-- (your old Config.Bays / Config.Till.Spots, plus a booth and a bag per shop). After that, use the admin panel.
-- ---------------------------------------------------------------------------------------------
Config.DefaultJob = 'mechanic'     -- jobs used by a shop that has no jobs set

Config.LocationKinds = {           -- order = order in the admin panel
    { kind = 'bay',   label = 'Customs bay',    radius = 3.2, colour = { 255, 178, 31 } },
    { kind = 'till',  label = 'Till',           radius = 1.6, colour = { 74, 222, 128 } },
    { kind = 'booth', label = 'Respray booth',  radius = 1.6, colour = { 244, 114, 182 } },
    { kind = 'service', label = 'Service bay', radius = 3.2, colour = { 34, 211, 238 } },
    { kind = 'stash', label = 'Job stash',      radius = 1.6, colour = { 251, 146, 60 } },
    { kind = 'bag',   label = 'Mechanic bag',   radius = 1.6, colour = { 96, 165, 250 } },
    { kind = 'boss',  label = 'Boss menu',      radius = 1.6, colour = { 167, 139, 250 } },
    { kind = 'blip',  label = 'Map blip',       radius = 1.0, colour = { 250, 204, 21 } },   -- only places a map icon
}
-- the same list keyed by kind (built below, do not edit)
for _, k in ipairs(Config.LocationKinds) do Config.LocationKinds[k.kind] = k end

Config.Stash = {
    Slots = 56,     -- slots in each shop's job stash (add the spot in /mechadmin > Job stashes)
    Key   = 'E',
}

Config.Admin = {
    Command = 'mechadmin',
    Ace     = 'kv-mechanic.admin',        -- add_ace group.admin kv-mechanic.admin allow
    Groups  = { 'god', 'admin' },         -- kv-core permission groups that can also open it (checked if kv-core supports it)
    MaxShops = 50,
    MaxLocationsPerShop = 40,
}

Config.SeedShops = {
    { name = 'Benny\'s Customs', jobs = 'mechanic', locations = {
        { kind = 'bay',   label = 'Benny\'s Bay',   coords = vec3(-211.55, -1324.05, 30.89) },
        { kind = 'till',  label = 'Benny\'s Till',  coords = vec3(-205.55, -1324.05, 30.89) },
        { kind = 'booth', label = 'Benny\'s Respray Booth', coords = vec3(-217.55, -1324.05, 30.89) },
        { kind = 'bag',   label = 'Benny\'s Mechanic Bag',  coords = vec3(-205.55, -1318.05, 30.89) },
    } },
    { name = 'Burton Customs', jobs = 'mechanic', locations = {
        { kind = 'bay',   label = 'Burton Customs',       coords = vec3(-337.38, -136.92, 38.57) },
        { kind = 'till',  label = 'Burton Customs Till',  coords = vec3(-331.38, -136.92, 38.57) },
        { kind = 'booth', label = 'Burton Respray Booth', coords = vec3(-343.38, -136.92, 38.57) },
        { kind = 'bag',   label = 'Burton Mechanic Bag',  coords = vec3(-331.38, -130.92, 38.57) },
    } },
    { name = 'Airport Customs', jobs = 'mechanic', locations = {
        { kind = 'bay',   label = 'Airport Customs',       coords = vec3(-1155.54, -2007.18, 12.74) },
        { kind = 'till',  label = 'Airport Customs Till',  coords = vec3(-1149.54, -2007.18, 12.74) },
        { kind = 'booth', label = 'Airport Respray Booth', coords = vec3(-1161.54, -2007.18, 12.74) },
        { kind = 'bag',   label = 'Airport Mechanic Bag',  coords = vec3(-1149.54, -2001.18, 12.74) },
    } },
    { name = 'Sandy Shores Customs', jobs = 'mechanic', locations = {
        { kind = 'bay',   label = 'Sandy Shores Bay',      coords = vec3(1175.04, 2640.2, 37.75) },
        { kind = 'till',  label = 'Sandy Shores Till',     coords = vec3(1181.04, 2640.2, 37.75) },
        { kind = 'booth', label = 'Sandy Respray Booth',   coords = vec3(1169.04, 2640.2, 37.75) },
        { kind = 'bag',   label = 'Sandy Mechanic Bag',    coords = vec3(1181.04, 2646.2, 37.75) },
    } },
    { name = 'Paleto Bay Customs', jobs = 'mechanic', locations = {
        { kind = 'bay',   label = 'Paleto Bay Customs',    coords = vec3(110.8, 6626.4, 31.8) },
        { kind = 'till',  label = 'Paleto Bay Till',       coords = vec3(116.8, 6626.4, 31.8) },
        { kind = 'booth', label = 'Paleto Respray Booth',  coords = vec3(104.8, 6626.4, 31.8) },
        { kind = 'bag',   label = 'Paleto Mechanic Bag',   coords = vec3(116.8, 6632.4, 31.8) },
    } },
}

-- ---------------------------------------------------------------------------------------------
-- REPAIR
-- A damaged vehicle on a bay shows "Repair vehicle" on the alert INSTEAD of Vehicle mods / Paint.
-- Only staff of the shop (the jobs set on the shop in the admin panel) can repair; they can stand next to a customer's car on the bay and use the alert.
-- ---------------------------------------------------------------------------------------------
Config.Repair = {
    Enabled   = true,
    Duration  = 10000,        -- ms the progress bar takes
    Threshold = 990,          -- body / engine / petrol tank health below this (max 1000) counts as damaged
    Cancel    = 177,          -- control to cancel (177 = Backspace)
}

-- ---------------------------------------------------------------------------------------------
-- SERVICE
-- Crashes wear a car's service condition (100% = fresh). It is saved per plate, and the normal repair does NOT restore it.
-- A car is serviced by shop staff on a SERVICE BAY (/mechadmin), using materials from their own inventory.
-- ---------------------------------------------------------------------------------------------
Config.Service = {
    Enabled       = true,
    SaveDamage    = true,     -- remember body / engine damage, burst tyres, doors and windows per plate
    ShowLight     = true,     -- service light above the speedometer (set false if your HUD draws its own)
    WearPerDamage = 0.2,      -- % of condition lost per point of body + engine damage (raise it = cars need servicing sooner)
    MinHit        = 1.0,      -- damage smaller than this is ignored
    DueAt         = 80,       -- amber light at or below this %
    UrgentAt      = 25,       -- red light + the engine keeps cutting out at or below this %
    ServiceBelow  = 95,       -- can be serviced below this % (or when the car is visibly damaged)
    Duration      = 30000,    -- ms one part takes (the progress bar)
    Cancel        = 177,      -- Backspace
    Stall = {
        MinGap = 8,           -- seconds between cut outs when the car is almost dead (0%)
        MaxGap = 25,          -- seconds between cut outs when the car has only just become urgent
        Off    = 3,           -- seconds the engine stays dead each time
    },
    SkipClasses = { 13, 14, 15, 16, 21 },   -- cycles, boats, helicopters, planes, trains never need a service
    ForgetDays  = 90,         -- saved condition is removed after this many days without change (0 = never)
    MaxAmount   = 100,        -- the most of one material a boss can ask for
    MaxItems      = 15,       -- the most different items one service can use
    -- Each part has its own condition and its own materials. wear = how fast it wears (1.0 = normal).
    -- Bosses can change the materials per part in the boss menu (Service tab).
    -- name must match an item in kv-core/shared/items.lua
    Parts = {
        { id = 'engine', label = 'Engine', wear = 1.0, materials = {
            { name = 'aluminum', amount = 8 }, { name = 'scrap_metal', amount = 8 }, { name = 'steel', amount = 8 } } },
        { id = 'radiator', label = 'Radiator', wear = 1.2, materials = {
            { name = 'scrap_metal', amount = 8 }, { name = 'aluminum', amount = 8 }, { name = 'steel', amount = 8 } } },
        { id = 'brakes', label = 'Brakes', wear = 0.8, materials = {
            { name = 'iron', amount = 6 }, { name = 'steel', amount = 4 }, { name = 'rubber', amount = 2 } } },
        { id = 'suspension', label = 'Suspension', wear = 1.1, materials = {
            { name = 'steel', amount = 8 }, { name = 'iron', amount = 4 }, { name = 'rubber', amount = 4 } } },
        { id = 'transmission', label = 'Transmission', wear = 0.7, materials = {
            { name = 'steel', amount = 6 }, { name = 'aluminum', amount = 4 }, { name = 'engine_oil', amount = 2 } } },
        { id = 'tyres', label = 'Tyres', wear = 0.9, materials = {
            { name = 'rubber', amount = 8 }, { name = 'steel', amount = 2 } } },
    },
}

-- ---------------------------------------------------------------------------------------------
-- TILL
-- Tills are locations of a shop (admin panel). Staff of that shop walk up on foot and the "!" shows -> Open till.
--   1. press "Open receipt stash": the inventory opens with a 1 slot stash beside it
--   2. drag a MODS receipt in from your inventory (respray receipts are refused), then close the inventory
--   3. the till comes back with the receipt on it: the price, a discount, and the customer's player ID
--   4. type the customer's ID and press Charge. They must be standing close (CustomerRadius).
-- The receipt is used up when the sale goes through. Closing the till without charging gives it back to you.
-- Add / move tills in the admin panel (/mechadmin).
-- ---------------------------------------------------------------------------------------------
Config.Till = {
    Enabled        = true,
    DiscountJob    = nil,        -- nil = any staff of the shop can discount. Or a job name / list of jobs, e.g. { 'mechanic' }
    Discounts      = { 5, 10, 15, 20, 25 },   -- quick percent buttons
    MaxPercent     = 100,         -- no till discount (percent or flat) can take off more than this % of the bill
    AllowCustom    = true,       -- custom % box
    AllowFlat      = true,       -- flat amount box
    CustomerRadius = 10.0,       -- the customer has to be this close to the staff member to be charged
    PayStaff       = true,       -- the money the customer pays goes to the staff member's bank (false = it just disappears)
    OnlyOrderer    = false,      -- true = only the player who made the order can be charged for its receipt
    StashTitle     = 'Till receipt',
    Key            = 'E',
}


-- ---------------------------------------------------------------------------------------------
-- RESPRAY BOOTH
--   1. the customer's car is driven into the booth
--   2. staff walk up on foot ("!" -> Open booth), open the receipt stash and drag the RESPRAY receipt in, close the inventory
--   3. the booth screen says "Ready to process and charge": type the customer's ID and charge
--   4. the order goes from PROCESSING to COMPLETE (ProcessSeconds)
--   5. staff collect the spray cans at the mechanic bag (one can per colour on the receipt)
--   6. staff stand by the car, use the cans from their inventory: spray animation + cloud + progress bar, then the colour goes on the car
-- ---------------------------------------------------------------------------------------------
Config.Booth = {
    Enabled        = true,
    ProcessSeconds = 30,        -- processing -> complete (starts once the empty cans are in)
    GiveEmptyCans  = false,     -- true = booth button that hands out empty cans (false = staff get them some other way)
    NeedVehicle    = false,     -- false: the booth works on its own, the car can be anywhere
    RequirePlate   = true,      -- the car in the booth has to be the plate on the receipt to charge
    StashTitle     = 'Respray receipt',
    Key            = 'E',
}

Config.Bag = {
    Enabled = false,            -- off: everything happens at the respray booth
    Key     = 'E',
    ShowLast = 20,              -- how many recent orders the bag lists
    MaxAgeHours = 24,           -- orders older than this are not listed any more
}

Config.Spray = {
    CanItem     = 'mech_spray_can',
    Duration    = 12000,        -- ms the progress bar takes for ONE can
    Cancel      = 177,          -- Backspace
    MaxVehicleDistance = 5.0,   -- stay this close to the car while spraying
    CanProp     = 'prop_cs_spray_can',
    Anim        = { dict = 'switch@franklin@lamar_tagging_wall', clip = 'lamar_tagging_wall_loop_lamar' },
    Ptfx        = { asset = 'scr_playerlamgraff', name = 'scr_lamgraff_paint_spray', scale = 1.0,
                    offset = vec3(0.0, 0.0, 0.07), rot = vec3(0.0, 0.0, 0.0) },   -- where / which way the mist leaves the can,
    FallbackColour = '#9aa4b2',
}

Config.Blips = { enabled = true, sprite = 72, colour = 5, scale = 0.7, label = 'Customs' }

-- Max speed (m/s) to count as "parked on the bay"
Config.MaxSpeed = 2.0

-- ---------------------------------------------------------------------------------------------
-- PRICES
--   mod[modType]   price = base + step * optionIndex      (option index 0 = first upgrade, -1 = stock = free)
--   toggle[type]   flat price to fit it
--   simple[key]    flat price (or per option, see `step`)
--   wheels[type]   flat price per wheel type, wheelDefault otherwise
--   paint[cat]     flat price per colour of that category
-- ---------------------------------------------------------------------------------------------
Config.Prices = {
    mod = {
        [11] = { base = 2500, step = 1500 },   -- Engine
        [12] = { base = 1800, step = 1000 },   -- Brakes
        [13] = { base = 2200, step = 1200 },   -- Transmission
        [15] = { base = 1600, step = 900 },    -- Suspension
        [16] = { base = 3000, step = 2000 },   -- Armour
        [14] = { base = 400,  step = 0 },      -- Horn
        [0]  = { base = 900,  step = 60 },     -- Spoiler
        [1]  = { base = 1100, step = 60 },     -- Front bumper
        [2]  = { base = 1000, step = 60 },     -- Rear bumper
        [3]  = { base = 700,  step = 40 },     -- Side skirts
        [4]  = { base = 800,  step = 50 },     -- Exhaust
        [5]  = { base = 1300, step = 50 },     -- Roll cage
        [6]  = { base = 500,  step = 40 },     -- Grille
        [7]  = { base = 1200, step = 60 },     -- Bonnet
        [8]  = { base = 450,  step = 30 },     -- Left fender
        [9]  = { base = 450,  step = 30 },     -- Right fender
        [10] = { base = 650,  step = 40 },     -- Roof
    },
    modDefault = { base = 600, step = 40 },   -- any other mod slot an addon vehicle has (trim, interior, livery mod...)
    extra = 150,                              -- vehicle extras (the 'Extra 1..12' switches)
    toggle = { [18] = 6500, [20] = 450, [22] = 900 },   -- Turbo, Tyre smoke, Xenon
    simple = {
        tyres    = 1200,   -- custom tyres
            neon     = 1800,   -- underglow kit
        neoncol  = 150,    -- underglow colour
        xenoncol = 250,    -- xenon colour
        tint     = 350,    -- window tint
        plate    = 200,    -- plate style
        livery   = 1400,   -- livery
    },
    wheelDefault = 1800,
    wheels = { [0] = 1500, [1] = 1800, [2] = 2000, [3] = 1900, [4] = 1700, [5] = 2100, [6] = 1200, [7] = 3200, [8] = 3800, [9] = 4500, [10] = 3000, [11] = 2600, [12] = 2800 },
    paint = {
        classic = 1200, metallic = 1800, pearl = 2500, matte = 2200,
        metals = 3200, chrome = 8000, util = 900, worn = 700, wheel = 600,
    },
}

Config.WheelTypes = {
    [0] = 'Sport', [1] = 'Muscle', [2] = 'Lowrider', [3] = 'SUV', [4] = 'Offroad', [5] = 'Tuner',
    [6] = 'Bike', [7] = 'High End', [8] = 'Benny\'s Original', [9] = 'Benny\'s Bespoke',
    [10] = 'Open Wheel', [11] = 'Street', [12] = 'Track',
}

Config.TyreSmoke = { 'White' }   -- (colour is the GTA default, kept simple)

Config.NeonColours = {
    { name = 'White', r = 222, g = 222, b = 255 }, { name = 'Blue', r = 2, g = 21, b = 255 },
    { name = 'Electric Blue', r = 3, g = 83, b = 255 }, { name = 'Mint Green', r = 0, g = 255, b = 140 },
    { name = 'Lime Green', r = 94, g = 255, b = 1 }, { name = 'Yellow', r = 255, g = 255, b = 0 },
    { name = 'Golden Shower', r = 255, g = 150, b = 0 }, { name = 'Orange', r = 255, g = 62, b = 0 },
    { name = 'Red', r = 255, g = 1, b = 1 }, { name = 'Pony Pink', r = 255, g = 50, b = 100 },
    { name = 'Hot Pink', r = 255, g = 5, b = 190 }, { name = 'Purple', r = 35, g = 1, b = 255 },
    { name = 'Blacklight', r = 15, g = 3, b = 255 },
}

Config.XenonColours = {
    [-1] = 'Default', [0] = 'White', [1] = 'Blue', [2] = 'Electric Blue', [3] = 'Mint Green', [4] = 'Lime Green',
    [5] = 'Yellow', [6] = 'Golden Shower', [7] = 'Orange', [8] = 'Red', [9] = 'Pony Pink', [10] = 'Hot Pink',
    [11] = 'Purple', [12] = 'Blacklight',
}

Config.Tints  = { [0] = 'None', [1] = 'Pure Black', [2] = 'Dark Smoke', [3] = 'Light Smoke', [4] = 'Stock', [5] = 'Limo', [6] = 'Green' }
Config.Plates = { [0] = 'Blue on White 1', [1] = 'Yellow on Black', [2] = 'Yellow on Blue', [3] = 'Blue on White 2', [4] = 'Blue on White 3', [5] = 'Yankton' }

-- ===========================================================================================
-- Shared helpers (client + server). The server uses these to re-check and re-price every order,
-- so the client can never decide its own price.
-- ===========================================================================================
Mechanic = {}

local function isInt(v, lo, hi)
    return type(v) == 'number' and v == math.floor(v) and v >= lo and v <= hi
end

function Mechanic.PaintCat(id)
    for _, c in ipairs(Config.Paints or {}) do
        if c.id == id then return c end
    end
end

local colourSets = {}
function Mechanic.ColourOk(catId, colourId)
    local set = colourSets[catId]
    if not set then
        set = {}
        local cat = Mechanic.PaintCat(catId)
        for _, c in ipairs(cat and cat.colours or {}) do set[c.id] = c end
        colourSets[catId] = set
    end
    return set[colourId]
end

function Mechanic.ColourName(colourId)
    for _, cat in ipairs(Config.Paints or {}) do
        for _, c in ipairs(cat.colours) do
            if c.id == colourId then return c.name end
        end
    end
end

-- Returns the price of one order line, or nil + reason when the line is not valid.
-- line = { key = 'mod:11', value = 2, cat = 'matte' (paint only) }
function Mechanic.Price(line)
    if type(line) ~= 'table' or type(line.key) ~= 'string' then return nil, 'bad line' end
    local key, v = line.key, line.value
    local kind, rest = key:match('^(%a+):?(.*)$')

    if kind == 'mod' then
        local n = tonumber(rest)
        local p = n and (Config.Prices.mod[n] or ((n >= 25 and n <= 48) and Config.Prices.modDefault or nil))
        if not p or not isInt(v, -1, 250) then return nil, 'bad mod' end
        if v == -1 then return 0 end
        return p.base + p.step * v

    elseif kind == 'extra' then
        local n = tonumber(rest)
        if not n or not isInt(n, 0, 20) or not (v == -1 or v == 0) then return nil, 'bad extra' end
        return v == -1 and 0 or Config.Prices.extra

    elseif kind == 'toggle' then
        local p = Config.Prices.toggle[tonumber(rest) or -1]
        if not p or not (v == -1 or v == 0) then return nil, 'bad toggle' end
        return v == -1 and 0 or p

    elseif kind == 'paint' then
        if rest ~= 'primary' and rest ~= 'secondary' and rest ~= 'pearl' and rest ~= 'wheel' then return nil, 'bad paint' end
        if type(v) ~= 'table' or not isInt(v.id, 0, 255) then return nil, 'bad colour' end
        local cat = Mechanic.PaintCat(line.cat)
        if not cat then return nil, 'bad category' end
        if rest == 'pearl' or rest == 'wheel' then
            if cat.target ~= rest then return nil, 'bad category' end
        elseif cat.target then
            return nil, 'bad category'
        end
        if not Mechanic.ColourOk(cat.id, v.id) then return nil, 'bad colour' end
        return Config.Prices.paint[cat.id] or 1000

    elseif key == 'wheels' then
        if type(v) ~= 'table' or not isInt(v.type, 0, 12) or not isInt(v.idx, -1, 500) then return nil, 'bad wheels' end
        if v.idx == -1 then return 0 end
        return Config.Prices.wheels[v.type] or Config.Prices.wheelDefault

    elseif key == 'tyres' or key == 'neon' then
        if not (v == -1 or v == 0) then return nil, 'bad value' end
        return v == -1 and 0 or Config.Prices.simple[key]

    elseif key == 'neoncol' then
        if not isInt(v, 1, #Config.NeonColours) then return nil, 'bad value' end
        return Config.Prices.simple.neoncol
    elseif key == 'xenoncol' then
        if not isInt(v, -1, 12) then return nil, 'bad value' end
        return v == -1 and 0 or Config.Prices.simple.xenoncol
    elseif key == 'tint' then
        if not isInt(v, 0, 6) then return nil, 'bad value' end
        return v == 0 and 0 or Config.Prices.simple.tint
    elseif key == 'plate' then
        if not isInt(v, 0, 5) then return nil, 'bad value' end
        return Config.Prices.simple.plate
    elseif key == 'livery' then
        if not isInt(v, -1, 100) then return nil, 'bad value' end
        return v == -1 and 0 or Config.Prices.simple.livery
    end
    return nil, 'unknown key'
end

-- subtotal of the parts / paint, labour, job discount and final total
function Mechanic.Totals(subtotal, jobName, rules)
    local labour = (subtotal > 0) and Config.Labour or 0
    local job = tostring(jobName or ''):lower()
    local pct
    if rules and type(rules.jobs) == 'table' then pct = (tonumber(rules.jobs[job]) or 0) / 100       -- the shop's own discounts (boss menu)
    else pct = Config.JobDiscount and Config.JobDiscount[jobName] or 0 end
    local discount = math.floor((subtotal + labour) * pct)
    return { subtotal = subtotal, labour = labour, discount = discount, total = subtotal + labour - discount }
end

-- Till discount on top of the bill. mode = 'percent' (1..MaxPercent) or 'flat' (a whole amount).
-- Returns the amount taken off, or nil + reason. Never more than MaxPercent of the bill.
function Mechanic.TillDiscount(base, mode, value, rules)
    base = math.floor(tonumber(base) or 0)
    if mode == nil or mode == 'none' then return 0 end
    if type(value) ~= 'number' or value ~= value or value <= 0 then return nil, 'Enter a discount above 0.' end
    local maxPct = rules and tonumber(rules.maxPercent) or Config.Till.MaxPercent
    local allowFlat = rules and rules.allowFlat
    if allowFlat == nil then allowFlat = Config.Till.AllowFlat end
    local cap = math.floor(base * maxPct / 100)
    if mode == 'percent' then
        if value > maxPct then return nil, ('The most you can take off is %d%%.'):format(maxPct) end
        return math.min(math.floor(base * value / 100), cap)
    elseif mode == 'flat' then
        if not allowFlat then return nil, 'Flat discounts are switched off.' end
        value = math.floor(value)
        if value > cap then return nil, ('The most you can take off is %s (%d%%).'):format(Config.Currency .. cap, maxPct) end
        return value
    end
    return nil, 'Unknown discount type.'
end

-- Item names the till stash accepts (mods receipts only; the old single receipt item still works)
function Mechanic.TillAccepts()
    local list = { Config.ReceiptItems.mods }
    if Config.LegacyReceiptItem then list[#list + 1] = Config.LegacyReceiptItem end
    return list
end

-- ---------------------------------------------------------------------------------------------
-- Jobs / stations / colours (shared)
-- ---------------------------------------------------------------------------------------------
-- 'mechanic, bennys' -> { mechanic = true, bennys = true }
function Mechanic.JobSet(jobs)
    local set, any = {}, false
    for j in tostring(jobs or ''):gmatch('[^,%s]+') do set[j:lower()] = true any = true end
    if not any then set[tostring(Config.DefaultJob or 'mechanic'):lower()] = true end
    return set
end

-- can a player with this job work at this shop? (shop = { jobs = 'mechanic, bennys' })
function Mechanic.ShopHasJob(shop, job)
    if not shop then return false end
    return Mechanic.JobSet(shop.jobs)[tostring(job or ''):lower()] == true
end

-- spec = nil (anyone) | 'job' | { 'job1', 'job2' }
function Mechanic.JobIn(spec, job)
    if spec == nil then return true end
    job = tostring(job or ''):lower()
    if type(spec) == 'table' then
        for _, j in ipairs(spec) do if tostring(j):lower() == job then return true end end
        return false
    end
    return tostring(spec):lower() == job
end

-- item names the receipt stash of a station accepts: the till takes MODS receipts, the booth takes RESPRAY receipts
function Mechanic.StationAccepts(st)
    if st == 'booth' then return { Config.ReceiptItems.respray } end
    return Mechanic.TillAccepts()
end

-- colour of a line's paint (for the spray can) : cat id + colour id -> '#rrggbb'
function Mechanic.ColourHex(catId, colourId)
    local c = Mechanic.ColourOk(catId, colourId)
    return c and c.hex or nil
end

-- ---------------------------------------------------------------------------------------------
-- BOSS MENU (/mechboss). Prices above are the defaults, each shop's boss can override them.
-- ---------------------------------------------------------------------------------------------
Config.Boss = {
    Command = 'mechboss',
    Ranks = { { name = 'Trainee' }, { name = 'Mechanic' }, { name = 'Boss', boss = true } },  -- starting ranks for a shop
    MaxPrice = 1000000,
    MaxJobDiscount = 75,      -- the most a boss can give one job off the whole order (%)
    MaxTillPercent = 100,     -- the most a boss can set as the till's maximum discount (%)
    MaxPresets = 8,           -- quick discount buttons on the till
    MaxJobs = 30,             -- job discounts per shop
    MaxNamed = 12,            -- saved (named) discounts per shop, e.g. Friends 15%
    MaxNameLen = 24,
}

local function copy(t)
    if type(t) ~= 'table' then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copy(v) end
    return out
end
local DefaultPrices = copy(Config.Prices)

-- 'mod.11.base' -> the table holding it + the last key
function Mechanic.PriceSlot(root, path)
    local t, last = root, nil
    for part in tostring(path):gmatch('[^.]+') do
        if last ~= nil then t = type(t) == 'table' and t[last] or nil end
        last = tonumber(part) or part
    end
    if type(t) == 'table' and type(t[last]) == 'number' then return t, last end
end

-- the untouched default of one price path ('mod.11.base'), used by the boss menu's reset button
function Mechanic.DefaultPrice(path)
    local t, k = Mechanic.PriceSlot(DefaultPrices, path)
    return t and t[k] or nil
end

-- ---------------------------------------------------------------------------------------------
-- Per shop discounts, edited by the boss. Config.JobDiscount / Config.Till.* above are only the starting values.
--   jobs        = { mechanic = 25 }  % off the whole order for anyone with that job (at the bay)
--   presets     = { 5, 10, 15 }      quick % buttons on the till
--   maxPercent  = 100                no till discount can take off more than this % of the bill
--   allowCustom / allowFlat          custom % box / flat amount box on the till
--   bossOnly                         only bosses may give till discounts (saved ones included)
--   named       = { { id, name, pct } }  saved discounts (Friends 15%, Family 25%...) staff pick on the till's Discounts tab
-- ---------------------------------------------------------------------------------------------
function Mechanic.DiscountDefaults()
    local jobs = {}
    for j, f in pairs(Config.JobDiscount or {}) do jobs[tostring(j):lower()] = math.floor((tonumber(f) or 0) * 100 + 0.5) end
    return {
        jobs = jobs,
        presets = copy(Config.Till.Discounts or {}),
        maxPercent = Config.Till.MaxPercent or 100,
        allowCustom = Config.Till.AllowCustom ~= false,
        allowFlat = Config.Till.AllowFlat ~= false,
        bossOnly = false,
        named = {},                  -- saved discounts: { { id = 'friends', name = 'Friends', pct = 15 } }
    }
end

-- the discounts a shop really uses: its saved ones on top of the defaults
function Mechanic.ShopDiscounts(shop)
    local d = Mechanic.DiscountDefaults()
    local o = shop and shop.discounts
    if type(o) ~= 'table' then return d end
    if type(o.jobs) == 'table' then d.jobs = o.jobs end
    if type(o.presets) == 'table' then d.presets = o.presets end
    if type(o.named) == 'table' then d.named = o.named end
    if tonumber(o.maxPercent) then d.maxPercent = tonumber(o.maxPercent) end
    for _, k in ipairs({ 'allowCustom', 'allowFlat', 'bossOnly' }) do
        if type(o[k]) == 'boolean' then d[k] = o[k] end
    end
    return d
end

-- what one service costs at a shop: the boss's own list, or the config defaults if the boss never saved one
function Mechanic.ServicePart(id)
    for _, p in ipairs(Config.Service.Parts) do if p.id == id then return p end end
end

function Mechanic.ServiceAmounts(shop, partId)
    local part = Mechanic.ServicePart(partId)
    if not part then return {} end
    local saved = shop and type(shop.service) == 'table' and shop.service[partId] or nil
    if type(saved) ~= 'table' then saved = nil end
    local known, out, extra = {}, {}, {}
    for _, m in ipairs(part.materials) do
        known[m.name] = true
        local amount = m.amount
        if saved then amount = tonumber(saved[m.name]) or 0 end
        if amount > 0 then out[#out + 1] = { name = m.name, label = m.name, amount = amount } end
    end
    for name, amount in pairs(saved or {}) do
        if not known[name] and (tonumber(amount) or 0) > 0 then extra[#extra + 1] = name end
    end
    table.sort(extra)
    for _, name in ipairs(extra) do out[#out + 1] = { name = name, label = name, amount = tonumber(saved[name]) } end
    return out
end

-- 0 = fine, 1 = due (amber), 2 = urgent (red, engine cuts out)
function Mechanic.ServiceLevel(health)
    if health <= Config.Service.UrgentAt then return 2 end
    if health <= Config.Service.DueAt then return 1 end
    return 0
end

-- make Config.Prices the prices of one shop (call straight before pricing)
function Mechanic.UsePrices(overrides)
    local p = copy(DefaultPrices)
    for path, value in pairs(overrides or {}) do
        local t, k = Mechanic.PriceSlot(p, path)
        if t then t[k] = value end
    end
    Config.Prices = p
end
