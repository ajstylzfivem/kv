local KV = exports['kv-core']:GetCoreObject()

local lastAction = {}
local dbReady = false

-- ---------------------------------------------------------------------------------------------
-- Database
-- ---------------------------------------------------------------------------------------------
local Shops, Locs = {}, {}     -- Shops[id] = { id, name, jobs } ; Locs = { { id, kind, label, coords, radius, shop } }

local function reloadLocations()
    local shops, locs = {}, {}
    for _, s in ipairs(MySQL.query.await('SELECT id, name, jobs FROM kv_mechanic_shops ORDER BY id') or {}) do
        shops[s.id] = { id = s.id, name = s.name, jobs = s.jobs or '' }
    end
    for _, l in ipairs(MySQL.query.await('SELECT id, shop_id, kind, label, x, y, z, radius FROM kv_mechanic_locations ORDER BY id') or {}) do
        local shop = shops[l.shop_id]
        if shop and Config.LocationKinds[l.kind] then
            locs[#locs + 1] = {
                id = l.id, kind = l.kind, label = l.label or '', coords = vec3(l.x + 0.0, l.y + 0.0, l.z + 0.0),
                radius = (tonumber(l.radius) or Config.LocationKinds[l.kind].radius) + 0.0, shop = shop,
            }
        end
    end
    for _, p in ipairs(MySQL.query.await('SELECT shop_id, prices FROM kv_mechanic_prices') or {}) do
        if shops[p.shop_id] then shops[p.shop_id].prices = json.decode(p.prices) end
    end
    for _, p in ipairs(MySQL.query.await('SELECT shop_id, data FROM kv_mechanic_discounts') or {}) do
        if shops[p.shop_id] then shops[p.shop_id].discounts = json.decode(p.data) end
    end
    for _, p in ipairs(MySQL.query.await('SELECT shop_id, data FROM kv_mechanic_service') or {}) do
        if shops[p.shop_id] then shops[p.shop_id].service = json.decode(p.data) end
    end
    Shops, Locs = shops, locs
end

CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_mechanic_vehicles` (
            `plate` varchar(12) NOT NULL,
            `props` longtext NOT NULL,
            `updated` int(11) NOT NULL,
            PRIMARY KEY (`plate`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_mechanic_orders` (
            `id` int(11) NOT NULL AUTO_INCREMENT,
            `citizenid` varchar(50) NOT NULL,
            `plate` varchar(12) NOT NULL,
            `bay` varchar(60) DEFAULT NULL,
            `lines` longtext NOT NULL,
            `subtotal` int(11) NOT NULL,
            `labour` int(11) NOT NULL,
            `discount` int(11) NOT NULL DEFAULT 0,
            `total` int(11) NOT NULL,
            `account` varchar(10) NOT NULL,
            `created` int(11) NOT NULL,
            `printed` int(11) NOT NULL DEFAULT 0,
            PRIMARY KEY (`id`),
            KEY `citizenid` (`citizenid`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_mechanic_shops` (
            `id` int(11) NOT NULL AUTO_INCREMENT,
            `name` varchar(60) NOT NULL,
            `jobs` varchar(120) NOT NULL DEFAULT '',
            PRIMARY KEY (`id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_mechanic_locations` (
            `id` int(11) NOT NULL AUTO_INCREMENT,
            `shop_id` int(11) NOT NULL,
            `kind` varchar(10) NOT NULL,
            `label` varchar(60) NOT NULL DEFAULT '',
            `x` double NOT NULL,
            `y` double NOT NULL,
            `z` double NOT NULL,
            `radius` double NOT NULL DEFAULT 2.0,
            PRIMARY KEY (`id`),
            KEY `shop_id` (`shop_id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    -- order columns (till + respray booth; added to existing installs too)
    local cols = {
        { 'paid',          'tinyint(1) NOT NULL DEFAULT 0' },
        { 'till_discount', 'int(11) NOT NULL DEFAULT 0' },
        { 'till_discount_name', 'varchar(40) DEFAULT NULL' },   -- which saved discount was used, if any
        { 'paid_total',    'int(11) NOT NULL DEFAULT 0' },
        { 'paid_method',   'varchar(10) DEFAULT NULL' },
        { 'paid_by',       'varchar(50) DEFAULT NULL' },
        { 'paid_customer', 'varchar(50) DEFAULT NULL' },
        { 'paid_at',       'int(11) NOT NULL DEFAULT 0' },
        { 'shop_id',       'int(11) DEFAULT NULL' },
        { 'booth_id',      'int(11) DEFAULT NULL' },
        { 'stage',         "varchar(12) NOT NULL DEFAULT 'new'" },   -- new -> processing -> complete (respray orders)
        { 'process_until', 'int(11) NOT NULL DEFAULT 0' },
        { 'cans',          'longtext DEFAULT NULL' },                -- json: one spray can per paint line, state none / given / used
    }
    for _, c in ipairs(cols) do
        local has = MySQL.scalar.await(
            'SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?',
            { 'kv_mechanic_orders', c[1] })
        if (tonumber(has) or 0) == 0 then
            MySQL.query.await(('ALTER TABLE `kv_mechanic_orders` ADD COLUMN `%s` %s'):format(c[1], c[2]))
        end
    end

    -- first start: fill the empty database from Config.SeedShops
    local count = tonumber(MySQL.scalar.await('SELECT COUNT(*) FROM kv_mechanic_shops')) or 0
    if count == 0 then
        for _, shop in ipairs(Config.SeedShops or {}) do
            local sid = MySQL.insert.await('INSERT INTO kv_mechanic_shops (name, jobs) VALUES (?, ?)', { shop.name, shop.jobs or '' })
            for _, l in ipairs(shop.locations or {}) do
                local kind = Config.LocationKinds[l.kind]
                if sid and kind then
                    MySQL.insert.await('INSERT INTO kv_mechanic_locations (shop_id, kind, label, x, y, z, radius) VALUES (?,?,?,?,?,?,?)',
                        { sid, l.kind, l.label or '', l.coords.x, l.coords.y, l.coords.z, l.radius or kind.radius })
                end
            end
        end
        print('^3[kv-mechanic]^7 first start: created the starter shops. Edit them in game with /' .. (Config.Admin.Command or 'mechadmin'))
    end

    -- restart (server or script): drop every order still on a respray booth, so the booth opens on its main page.
    -- Orders whose cans were already all handed out are kept, so those cans can still be sprayed.
    local dropped = MySQL.update.await([[
        DELETE FROM kv_mechanic_orders WHERE booth_id IS NOT NULL
        AND (stage IN ('cans','processing') OR (stage = 'complete' AND cans LIKE '%"state":"none"%'))
    ]])
    if (tonumber(dropped) or 0) > 0 then print(('^3[kv-mechanic]^7 restart: deleted %d respray booth order(s)'):format(dropped)) end

    MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_mechanic_prices (shop_id INT PRIMARY KEY, prices LONGTEXT NOT NULL)')
    MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_mechanic_discounts (shop_id INT PRIMARY KEY, data LONGTEXT NOT NULL)')
    MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_mechanic_service (shop_id INT PRIMARY KEY, data LONGTEXT NOT NULL)')
    reloadLocations()
    dbReady = true
    local shopCount = 0
    for _ in pairs(Shops) do shopCount = shopCount + 1 end
    print(('^2[kv-mechanic]^7 database ready (%d shops, %d locations)'):format(shopCount, #Locs))
end)

local function waitDb()
    local t = 0
    while not dbReady and t < 100 do Wait(100) t = t + 1 end
    return dbReady
end

-- ---------------------------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------------------------
-- register the items with kv-core (kv-inventory takes its own copy of the list at start, so they ALSO need to be in
-- kv-core/shared/items.lua, see README)
local function registerItems()
    local defs = {
        [Config.ReceiptItems.mods]    = { label = 'Mods Receipt',    description = 'Proof of a vehicle customisation order. Pay it at the till.', useable = false },
        [Config.ReceiptItems.respray] = { label = 'Respray Receipt', description = 'Proof of a vehicle respray order. Pay it at the respray booth.', useable = false },
        [Config.Spray.CanItem]        = { label = 'Spray Can',       description = 'Use it next to the car.', useable = true, image = 'mech_spray_can.png' },
    }
    for name, def in pairs(defs) do
        pcall(function()
            KV.Functions.AddItem(name, {
                name = name, label = def.label, weight = 5, type = 'item', image = def.image or (name .. '.png'),
                unique = true, useable = def.useable, shouldClose = true, description = def.description,
            })
        end)
    end
end
CreateThread(function() Wait(500) registerItems() end)
AddEventHandler('onResourceStart', function(res)
    if res == 'kv-core' then Wait(1500) registerItems() end
end)

local function clean(value, max)
    value = tostring(value or ''):gsub('%c', ' '):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')
    return value:sub(1, max or 60)
end

local function throttled(src)
    local now = GetGameTimer()
    if lastAction[src] and now - lastAction[src] < Config.ActionCooldown then return true end
    lastAction[src] = now
    return false
end

local function fmt(n) return Config.Currency .. KV.Shared.CommaValue(n) end

local function normPlate(p) return (tostring(p or ''):upper():gsub('^%s+', ''):gsub('%s+$', '')):sub(1, 12) end

local function jobName(Player)
    local job = Player.PlayerData.job
    return job and job.name or 'unemployed'
end

local function notify(src, text, kind) KV.Functions.Notify(src, text, kind or 'info', 5000) end

-- nearest location of a kind within its radius + extra (and, optionally, only ones a job can work at)
local function nearLoc(src, kind, extra, job)
    local pos = GetEntityCoords(GetPlayerPed(src))
    local best, bestD
    for _, l in ipairs(Locs) do
        if l.kind == kind and (not job or Mechanic.ShopHasJob(l.shop, job)) then
            local d = #(pos - l.coords)
            if d <= l.radius + (extra or 0.0) and (not bestD or d < bestD) then best, bestD = l, d end
        end
    end
    return best
end

Mechanic.NearLoc = nearLoc      -- used by service_server.lua

local function nearBay(src) return nearLoc(src, 'bay', 6.0) end

local function dateText(ts)
    return os.date('%d/%m/%Y %H:%M', ts)
end

-- an order is either a respray (paint lines) or mods (everything else)
local function kindOf(lines)
    for _, l in ipairs(lines or {}) do
        if tostring(l.key):sub(1, 6) == 'paint:' then return 'respray' end
    end
    return 'mods'
end

local function giveReceipt(Player, row, lines)
    local names = {}
    for _, l in ipairs(lines) do names[#names + 1] = l.label .. ': ' .. l.opt end
    local summary = table.concat(names, ', ')
    if #summary > 140 then summary = summary:sub(1, 137) .. '...' end
    local info = {
        order = '#' .. row.id,
        orderId = row.id,
        kind = kindOf(lines),
        type = kindOf(lines) == 'respray' and 'Respray receipt' or 'Mods receipt',
        plate = row.plate,
        total = fmt(row.total),
        date = dateText(row.created),
        items = summary,
    }
    return Player.Functions.AddItem(Config.ReceiptItems[kindOf(lines)], 1, nil, info)
end

local function orderPayload(row, lines)
    return {
        id = row.id, plate = row.plate, bay = row.bay, lines = lines, kind = kindOf(lines),
        subtotal = row.subtotal, labour = row.labour, discount = row.discount, total = row.total,
        account = row.account, date = dateText(row.created), printed = row.printed,
    }
end

-- ---------------------------------------------------------------------------------------------
-- Issue a receipt: no payment is taken here. Re-checks every line, prices it from the config,
-- saves the order and hands over a receipt item.
--   mods receipt    -> the parts are fitted to the car and saved per plate
--   respray receipt -> NOTHING is put on the car here. It is paid at the respray booth, processed, and the paint goes on
--                      when the staff use the spray cans.
-- ---------------------------------------------------------------------------------------------
KV.Functions.CreateCallback('kv-mechanic:issue', function(src, cb, data)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb({ ok = false, error = 'Could not find your character.' }) end
    if throttled(src) then return cb({ ok = false, error = 'Slow down a moment.' }) end
    if type(data) ~= 'table' or type(data.lines) ~= 'table' then return cb({ ok = false, error = 'Your order is empty.' }) end

    if Config.RequiredJob and jobName(Player) ~= Config.RequiredJob then
        return cb({ ok = false, error = 'Only ' .. Config.RequiredJob .. ' can use these bays.' })
    end

    local bay = nearBay(src)
    if not bay then return cb({ ok = false, error = 'You need to be on a mechanic bay.' }) end
    Mechanic.UsePrices(bay.shop.prices)

    local kind = data.kind
    if kind ~= 'mods' and kind ~= 'respray' then return cb({ ok = false, error = 'Unknown receipt type.' }) end

    local plate = normPlate(data.plate)
    if plate == '' then return cb({ ok = false, error = 'No vehicle plate found.' }) end

    if #data.lines < 1 or #data.lines > Config.MaxLines then
        return cb({ ok = false, error = 'Your order is empty or too big.' })
    end

    local seen, clean_lines, subtotal = {}, {}, 0
    for _, line in ipairs(data.lines) do
        local price, why = Mechanic.Price(line)
        if not price then return cb({ ok = false, error = 'Invalid item in your order (' .. tostring(why) .. ').' }) end
        local isPaint = line.key:sub(1, 6) == 'paint:'
        if isPaint ~= (kind == 'respray') then return cb({ ok = false, error = 'That item does not belong on this receipt.' }) end
        if not seen[line.key] then
            seen[line.key] = true
            subtotal = subtotal + price
            clean_lines[#clean_lines + 1] = {
                key = line.key, value = line.value, cat = line.cat and clean(line.cat, 20) or nil,
                label = clean(line.label, 40), opt = clean(line.opt, 60), idx = tonumber(line.idx) or 0, price = price,
            }
        end
    end

    local totals = Mechanic.Totals(subtotal, jobName(Player), Mechanic.ShopDiscounts(bay.shop))
    local now = os.time()
    local id = MySQL.insert.await(
        'INSERT INTO kv_mechanic_orders (citizenid, plate, bay, `lines`, subtotal, labour, discount, total, account, created, shop_id) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        { Player.PlayerData.citizenid, plate, bay.label, json.encode(clean_lines), totals.subtotal, totals.labour, totals.discount, totals.total, 'invoice', now, bay.shop.id })

    local row = { id = id, plate = plate, bay = bay.label, subtotal = totals.subtotal, labour = totals.labour,
        discount = totals.discount, total = totals.total, account = 'invoice', created = now, printed = 0 }

    -- the receipt is the only thing handed over, so if it can't be given nothing is fitted
    if not giveReceipt(Player, row, clean_lines) then
        MySQL.query('DELETE FROM kv_mechanic_orders WHERE id = ?', { id })
        return cb({ ok = false, error = 'Could not print the receipt (is the "' .. Config.ReceiptItems[kind] .. '" item added to kv-core? Is your inventory full?).' })
    end
    row.printed = 1
    MySQL.query('UPDATE kv_mechanic_orders SET printed = 1 WHERE id = ?', { id })

    local props
    if kind == 'mods' then
        -- remember the mods for this plate so they come back after a restart / respawn
        local saved = MySQL.single.await('SELECT props FROM kv_mechanic_vehicles WHERE plate = ?', { plate })
        props = saved and json.decode(saved.props) or {}
        for _, l in ipairs(clean_lines) do props[l.key] = l.value end
        MySQL.query('REPLACE INTO kv_mechanic_vehicles (plate, props, updated) VALUES (?,?,?)', { plate, json.encode(props), now })
    end

    cb({ ok = true, order = orderPayload(row, clean_lines), props = props })
end)

-- ---------------------------------------------------------------------------------------------
-- Repair: only staff of the shop. 'begin' checks job + bay and starts the clock, 'finish' only says ok once
-- the progress bar time has really passed.
-- ---------------------------------------------------------------------------------------------
local repairStart = {}

KV.Functions.CreateCallback('kv-mechanic:repair:begin', function(src, cb)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb({ ok = false, error = 'Could not find your character.' }) end
    if not Config.Repair.Enabled then return cb({ ok = false, error = 'Repairs are disabled.' }) end
    local bay = nearBay(src)
    if not bay then return cb({ ok = false, error = 'You need to be on a mechanic bay.' }) end
    if not Mechanic.ShopHasJob(bay.shop, jobName(Player)) then return cb({ ok = false, error = 'Only ' .. bay.shop.name .. ' staff can repair vehicles here.' }) end
    repairStart[src] = { at = GetGameTimer(), shop = bay.shop.id }
    cb({ ok = true, duration = Config.Repair.Duration })
end)

KV.Functions.CreateCallback('kv-mechanic:repair:finish', function(src, cb)
    local Player = KV.Functions.GetPlayer(src)
    local started = repairStart[src]
    repairStart[src] = nil
    if not Player or not started then return cb({ ok = false, error = 'No repair in progress.' }) end
    local shop = Shops[started.shop]
    if not shop or not Mechanic.ShopHasJob(shop, jobName(Player)) then return cb({ ok = false, error = 'Only staff can repair vehicles.' }) end
    if GetGameTimer() - started.at < Config.Repair.Duration - 1500 then return cb({ ok = false, error = 'That was too quick.' }) end
    cb({ ok = true })
end)

RegisterNetEvent('kv-mechanic:repair:cancel', function()
    repairStart[source] = nil
end)

-- ---------------------------------------------------------------------------------------------
-- STATIONS: the TILL (mods receipts) and the RESPRAY BOOTH (respray receipts)
-- Staff drag a receipt from their inventory into the station's stash (kv-inventory side panel, 1 slot),
-- close the inventory and the receipt is on the screen. They type the customer's player ID and charge.
-- While it sits in the stash the receipt lives in the staff member's metadata (like kv-jewelry's stashes):
-- it is given back if the screen is closed without a sale, and used up when the sale goes through.
-- Everything is re-checked from the saved order here, the screen is only a preview.
--
-- Booth only: charging a respray receipt starts PROCESSING (Config.Booth.ProcessSeconds), then the order is COMPLETE and the
-- spray cans can be collected at the mechanic bag.
-- ---------------------------------------------------------------------------------------------
local ST = {
    till  = { meta = 'mechanic_till',  kind = 'mods',    loc = 'till',  enabled = function() return Config.Till.Enabled end },
    booth = { meta = 'mechanic_booth', kind = 'respray', loc = 'booth', enabled = function() return Config.Booth.Enabled end },
}
local tilling = {}      -- [src] = station name while that player's receipt stash (inventory side panel) is open
local tillBusy = {}

local function canDiscount(Player, shop)
    if not Mechanic.JobIn(Config.Till.DiscountJob, jobName(Player)) then return false end
    -- the boss can limit till discounts to bosses (Mechanic.IsShopBoss lives in boss_server.lua)
    if shop and Mechanic.ShopDiscounts(shop).bossOnly then
        return Mechanic.IsShopBoss ~= nil and Mechanic.IsShopBoss(Player, shop) or false
    end
    return true
end

local function isReceiptItem(name)
    return name == Config.ReceiptItems.mods or name == Config.ReceiptItems.respray
        or (Config.LegacyReceiptItem ~= nil and name == Config.LegacyReceiptItem)
end

local function acceptsAt(st, name)
    for _, n in ipairs(Mechanic.StationAccepts(st)) do if n == name then return true end end
    return false
end

local function copyInfo(info)
    local c = {}
    for k, v in pairs(type(info) == 'table' and info or {}) do c[k] = v end
    return c
end

local function infoOf(it)
    return type(it) == 'table' and (it.info or it.metadata) or {}
end

local function orderIdOf(it)
    local info = infoOf(it)
    return tonumber(info.orderId) or tonumber(tostring(info.order or ''):match('#?(%d+)'))
end

local function inventoryItemAt(Player, slot)
    for _, it in pairs(Player.PlayerData.items or {}) do
        if it and it.slot == slot then return it end
    end
end

local function loadOrder(orderId)
    local row = orderId and MySQL.single.await('SELECT * FROM kv_mechanic_orders WHERE id = ?', { orderId })
    if not row then return end
    return row, json.decode(row.lines) or {}
end

local function isPaid(row) return row.paid == 1 or row.paid == true end

-- processing -> complete once the time is up
local function settle(row)
    if row.stage == 'processing' and (tonumber(row.process_until) or 0) <= os.time() then
        MySQL.update.await("UPDATE kv_mechanic_orders SET stage = 'complete' WHERE id = ? AND stage = 'processing'", { row.id })
        row.stage = 'complete'
    end
    return row
end

local function secsLeft(row) return math.max(0, (tonumber(row.process_until) or 0) - os.time()) end

local function lineHex(l)
    return type(l.value) == 'table' and Mechanic.ColourHex(l.cat, l.value.id) or nil
end

local function orderLinesPayload(row, lines)
    local out = {}
    for _, l in ipairs(lines) do out[#out + 1] = { label = l.label, opt = l.opt, price = l.price, hex = l.key:sub(1, 6) == 'paint:' and lineHex(l) or nil } end
    return {
        id = row.id, plate = row.plate, bay = row.bay, date = dateText(row.created), kind = kindOf(lines),
        lines = out, subtotal = row.subtotal, labour = row.labour, discount = row.discount, total = row.total,
    }
end

-- the (one) receipt sitting in this player's stash for a station
local function stashOf(Player, st)
    local md = Player.PlayerData.metadata or {}
    local raw = type(md[ST[st].meta]) == 'table' and md[ST[st].meta] or {}
    for _, e in ipairs(raw) do
        if type(e) == 'table' and isReceiptItem(e.name) then
            return { slot = 1, name = e.name, info = type(e.info) == 'table' and e.info or {} }
        end
    end
end

local function setStash(src, st, e)
    local P = KV.Functions.GetPlayer(src)
    if P then P.Functions.SetMetaData(ST[st].meta, e and { { slot = 1, name = e.name, info = e.info } } or {}) end
end

-- the receipt goes back into the inventory
local function returnReceipt(src, st)
    local P = KV.Functions.GetPlayer(src)
    if not P then return true end
    local e = stashOf(P, st)
    if not e then return true end
    if P.Functions.AddItem(e.name, 1, nil, e.info) then
        setStash(src, st, nil)
        return true
    end
    notify(src, 'You have no room for the receipt. Make some room and open it again.', 'error')
    return false
end

local function returnAll(src)
    returnReceipt(src, 'till')
    returnReceipt(src, 'booth')
    TriggerEvent('kv-mechanic:internal:returnCans', src)
end

local function activeBoothOrder(boothId)
    local row = MySQL.single.await(
        "SELECT * FROM kv_mechanic_orders WHERE booth_id = ? AND stage IN ('cans','processing','complete') AND paid_at >= ? ORDER BY id DESC LIMIT 1",
        { boothId, os.time() - (Config.Bag.MaxAgeHours or 24) * 3600 })
    if not row then return end
    settle(row)
    local cans = json.decode(row.cans or '[]') or {}
    local used, pending = 0, 0
    for _, c in ipairs(cans) do
        if c.state == 'used' then used = used + 1 elseif c.state == 'none' then pending = pending + 1 end
    end
    if row.stage == 'complete' and pending == 0 then return end   -- cans handed out: the booth is free again
    return {
        id = row.id, plate = row.plate, stage = row.stage, left = secsLeft(row), cans = #cans, used = used, pending = pending,
    }
end

-- what the screen needs. A receipt that can no longer be paid is handed back.
local function stState(src, st, loc)
    local P = KV.Functions.GetPlayer(src)
    local rules = Mechanic.ShopDiscounts(loc and loc.shop)
    local out = {
        ok = true, station = st, canDiscount = P and canDiscount(P, loc and loc.shop) or false,
        discounts = rules.presets, maxPercent = rules.maxPercent, named = rules.named, bossOnly = rules.bossOnly,
        allowCustom = rules.allowCustom, allowFlat = rules.allowFlat,
        processSeconds = Config.Booth.ProcessSeconds, shopName = loc and loc.shop.name or nil,
        giveEmpty = Config.Booth.GiveEmptyCans,
    }
    local e = P and stashOf(P, st)
    if e then
        local row, lines = loadOrder(orderIdOf(e))
        if row and kindOf(lines) == ST[st].kind and not isPaid(row) then
            out.order = orderLinesPayload(row, lines)
            out.stage = 'ready'
        else
            returnReceipt(src, st)
            notify(src, 'That receipt cannot be paid here (already paid or the wrong kind), so it was given back.', 'error')
        end
    end
    if st == 'booth' and not out.order and loc then
        local act = activeBoothOrder(loc.id)
        if act then out.active, out.stage, out.left = act, act.stage, act.left end
    end
    return out
end

-- player + station location, or an error through cb
local function stGuard(src, cb, st)
    local P = KV.Functions.GetPlayer(src)
    if not P then cb({ ok = false, error = 'Could not find your character.' }) return end
    local def = ST[st]
    if not def then cb({ ok = false, error = 'Unknown station.' }) return end
    if not def.enabled() then cb({ ok = false, error = 'This is switched off.' }) return end
    local loc = nearLoc(src, def.loc, 4.0)
    if not loc then cb({ ok = false, error = 'You need to be at the ' .. (st == 'booth' and 'respray booth' or 'till') .. '.' }) return end
    if not Mechanic.ShopHasJob(loc.shop, jobName(P)) then cb({ ok = false, error = 'Only ' .. loc.shop.name .. ' staff can use this.' }) return end
    return P, loc
end

-- opened from the "!" alert. A receipt left in the stash by a crash / relog comes back first.
KV.Functions.CreateCallback('kv-mechanic:st:open', function(src, cb, st)
    local P, loc = stGuard(src, cb, st)
    if not P then return end
    tilling[src] = nil
    returnReceipt(src, st)
    cb(stState(src, st, loc))
end)

-- "Open receipt stash": the client closes the screen and opens the inventory with the stash beside it
KV.Functions.CreateCallback('kv-mechanic:st:stash', function(src, cb, st)
    if not stGuard(src, cb, st) then return end
    tilling[src] = st
    cb({ ok = true })
end)

-- the inventory was closed: the screen comes back showing what is in the stash
KV.Functions.CreateCallback('kv-mechanic:st:stashClosed', function(src, cb, st)
    tilling[src] = nil
    local P = KV.Functions.GetPlayer(src)
    if not P or not ST[st] then return cb({ ok = false, error = 'Could not find your character.' }) end
    local loc = nearLoc(src, ST[st].loc, 4.0)
    if not loc or not Mechanic.ShopHasJob(loc.shop, jobName(P)) then
        returnReceipt(src, st)
        return cb({ ok = false, error = 'You walked away, the receipt was given back.' })
    end
    cb(stState(src, st, loc))
end)

-- "Take receipt back"
KV.Functions.CreateCallback('kv-mechanic:st:remove', function(src, cb, st)
    local P, loc = stGuard(src, cb, st)
    if not P then return end
    if not returnReceipt(src, st) then return cb({ ok = false, error = 'You have no room for the receipt.' }) end
    cb(stState(src, st, loc))
end)

-- the booth screen asks again when the processing timer runs out
KV.Functions.CreateCallback('kv-mechanic:st:refresh', function(src, cb, st)
    local P, loc = stGuard(src, cb, st)
    if not P then return end
    cb(stState(src, st, loc))
end)

-- the screen was closed without a sale
RegisterNetEvent('kv-mechanic:st:closed', function(st)
    local src = source
    if not ST[st] or tilling[src] then return end
    returnReceipt(src, st)
end)

-- after a relog / restart anything left in a stash comes back, and the shops arrive
RegisterNetEvent('kv-mechanic:server:ready', function()
    local src = source
    CreateThread(function() returnAll(src) end)
end)

AddEventHandler('onResourceStart', function(res)
    if res ~= GetCurrentResourceName() then return end
    Wait(2000)
    for _, id in ipairs(GetPlayers()) do returnAll(tonumber(id)) end
end)

-- ---- stash moves from the inventory panel (kv-inventory sends these) ----
local function stashIn(src, st, invSlot)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local item = inventoryItemAt(Player, invSlot)
    if not item then return end
    local wrong = st == 'booth' and 'Only a respray receipt can go in the booth. Mods receipts are paid at the till.'
        or 'Only a mods receipt can go in the till. Respray receipts are paid at the respray booth.'
    if not isReceiptItem(item.name) or not acceptsAt(st, item.name) then return notify(src, wrong, 'error') end

    local row, lines = loadOrder(orderIdOf(item))
    if not row then return notify(src, 'That receipt does not match an order.', 'error') end
    if kindOf(lines) ~= ST[st].kind then return notify(src, wrong, 'error') end
    if isPaid(row) then return notify(src, 'That receipt has already been paid.', 'error') end

    local existing = stashOf(Player, st)
    local name, info = item.name, copyInfo(item.info or item.metadata)
    if not Player.Functions.RemoveItem(name, 1, invSlot) then return end
    if existing then       -- swap
        local back = KV.Functions.GetPlayer(src)
        if not back.Functions.AddItem(existing.name, 1, nil, existing.info) then
            back.Functions.AddItem(name, 1, nil, info)
            return notify(src, 'You have no room to swap those.', 'error')
        end
    end
    setStash(src, st, { name = name, info = info })
end

local function stashOut(src, st)
    local P = KV.Functions.GetPlayer(src)
    if not P then return end
    local e = stashOf(P, st)
    if not e then return end
    if not P.Functions.AddItem(e.name, 1, nil, e.info) then
        return notify(src, 'You cannot carry it. Make some room first.', 'error')
    end
    setStash(src, st, nil)
end

local function handleMove(src, st, d)
    if type(d) ~= 'table' or tilling[src] ~= st or not KV.Functions.GetPlayer(src) then return end
    if not nearLoc(src, ST[st].loc, 4.0, jobName(KV.Functions.GetPlayer(src))) then return notify(src, 'You are too far away.', 'error') end
    local slot, toSlot = math.floor(tonumber(d.slot) or 0), math.floor(tonumber(d.toSlot) or 0)
    if d.from == 'inv' and d.to == 'panel' then
        if toSlot == 1 then stashIn(src, st, slot) end
    elseif d.from == 'panel' and d.to == 'inv' then
        if slot == 1 then stashOut(src, st) end
    end
    TriggerClientEvent('kv-inventory:client:sync', src)   -- puts the inventory grid back right if a move was refused
end

RegisterNetEvent('kv-mechanic:server:stashMove', function(d) handleMove(source, 'till', d) end)
RegisterNetEvent('kv-mechanic:server:boothMove', function(d) handleMove(source, 'booth', d) end)

-- ---- charge the customer ----
local function personName(P, id)
    local ci = P.PlayerData.charinfo
    if type(ci) == 'table' and (ci.firstname or ci.lastname) then
        local n = (((ci.firstname or '') .. ' ' .. (ci.lastname or '')):gsub('^%s+', ''):gsub('%s+$', ''))
        if n ~= '' then return n end
    end
    return GetPlayerName(id) or ('ID ' .. tostring(id))
end

-- one spray can per paint line of a respray order
local function makeCans(lines)
    local cans = {}
    for _, l in ipairs(lines) do
        if l.key:sub(1, 6) == 'paint:' then cans[#cans + 1] = { key = l.key, state = 'none' } end
    end
    return cans
end

KV.Functions.CreateCallback('kv-mechanic:st:pay', function(src, cb, data)
    if type(data) ~= 'table' then return cb({ ok = false, error = 'Nothing to charge.' }) end
    local st = data.st
    local Player, loc = stGuard(src, cb, st)
    if not Player then return end
    if tillBusy[src] then return cb({ ok = false, error = 'One moment...' }) end
    if throttled(src) then return cb({ ok = false, error = 'Slow down a moment.' }) end

    local e = stashOf(Player, st)
    if not e then return cb({ ok = false, error = st == 'booth' and 'Put a respray receipt in the booth first.' or 'Put a mods receipt in the till first.' }) end
    local orderId = orderIdOf(e)
    local row, lines = loadOrder(orderId)
    if not row then return cb({ ok = false, error = 'That order could not be found.' }) end
    if kindOf(lines) ~= ST[st].kind then return cb({ ok = false, error = 'That receipt is not paid here.' }) end
    if isPaid(row) then return cb({ ok = false, error = 'That receipt has already been paid.' }) end

    -- booth: the car on the receipt has to be in the booth
    if st == 'booth' and Config.Booth.NeedVehicle then
        local netId = tonumber(data.netId)
        local veh = netId and NetworkGetEntityFromNetworkId(netId) or 0
        if not veh or veh == 0 or not DoesEntityExist(veh) then
            return cb({ ok = false, error = "Drive the customer's car into the booth first." })
        end
        if #(GetEntityCoords(veh) - loc.coords) > loc.radius + 3.0 then
            return cb({ ok = false, error = 'That car is not in the booth.' })
        end
        if Config.Booth.RequirePlate and normPlate(GetVehicleNumberPlateText(veh)) ~= normPlate(row.plate) then
            return cb({ ok = false, error = ('The car in the booth is not %s.'):format(row.plate) })
        end
    end

    -- the customer, by player ID, standing close
    local cid = math.floor(tonumber(data.customer) or 0)
    if cid <= 0 then return cb({ ok = false, error = "Type the customer's player ID first." }) end
    local Customer = KV.Functions.GetPlayer(cid)
    if not Customer then return cb({ ok = false, error = 'No player with that ID is online.' }) end
    local cname = personName(Customer, cid)
    if cid ~= src then
        local d = #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(GetPlayerPed(cid)))
        if d > Config.Till.CustomerRadius then return cb({ ok = false, error = ('%s needs to be here to pay.'):format(cname) }) end
    end
    if Config.Till.OnlyOrderer and Customer.PlayerData.citizenid ~= row.citizenid then
        return cb({ ok = false, error = 'Only the player who made the order can pay for it.' })
    end

    -- discount (staff only), always recalculated here
    local tillDiscount, tillName = 0, nil
    local dmode = type(data.discount) == 'table' and data.discount.mode
    if dmode and dmode ~= 'none' then
        local rules = Mechanic.ShopDiscounts(loc.shop)
        if not canDiscount(Player, loc.shop) then
            return cb({ ok = false, error = rules.bossOnly and 'Only a boss can apply a discount here.' or 'Only staff can apply a discount.' })
        end
        local dvalue = tonumber(data.discount.value)
        if dmode == 'named' then
            -- a discount the boss saved (Friends, Family...): the percentage always comes from the shop, never from the client
            local pick
            for _, n in ipairs(rules.named or {}) do
                if n.id == tostring(data.discount.id or '') then pick = n break end
            end
            if not pick then return cb({ ok = false, error = 'That discount does not exist any more.' }) end
            tillName = tostring(pick.name):sub(1, 40)
            dmode, dvalue = 'percent', tonumber(pick.pct)
        elseif dmode == 'percent' and not rules.allowCustom then
            local preset = false
            for _, p in ipairs(rules.presets) do if p == dvalue then preset = true end end
            if not preset then return cb({ ok = false, error = 'Custom discounts are switched off.' }) end
        end
        local amount, reason = Mechanic.TillDiscount(row.total, dmode, dvalue, rules)
        if not amount then return cb({ ok = false, error = reason }) end
        tillDiscount = amount
    end
    local due = math.max(0, row.total - tillDiscount)

    -- cash first, then bank (like the other shops)
    local method
    if due > 0 then
        local m = Customer.PlayerData.money or {}
        if (m.cash or 0) >= due then method = 'cash'
        elseif (m.bank or 0) >= due then method = 'bank'
        else return cb({ ok = false, error = ('%s cannot afford %s.'):format(cname, fmt(due)) }) end
    end

    if st == 'booth' then
        local cur = activeBoothOrder(loc.id)
        if cur and (cur.stage ~= 'complete' or cur.pending > 0) then
            return cb({ ok = false, error = ('Finish order #%d (%s) first.'):format(cur.id, cur.plate) })
        end
    end

    tillBusy[src] = true
    local replied = false
    local function reply(res) if not replied then replied = true cb(res) end end
    local ok, err = pcall(function()
        -- claim the order first so it can never be paid twice. A respray order then waits for its empty spray cans.
        local now = os.time()
        local claimed
        if st == 'booth' then
            claimed = MySQL.update.await(
                "UPDATE kv_mechanic_orders SET paid = 1, till_discount = ?, till_discount_name = ?, paid_total = ?, paid_method = ?, paid_by = ?, paid_customer = ?, paid_at = ?, shop_id = ?, booth_id = ?, stage = 'cans', process_until = 0, cans = ? WHERE id = ? AND paid = 0",
                { tillDiscount, tillName or '', due, method or 'none', Player.PlayerData.citizenid, Customer.PlayerData.citizenid, now, loc.shop.id, loc.id,
                  json.encode(makeCans(lines)), orderId })
        else
            claimed = MySQL.update.await(
                'UPDATE kv_mechanic_orders SET paid = 1, till_discount = ?, till_discount_name = ?, paid_total = ?, paid_method = ?, paid_by = ?, paid_customer = ?, paid_at = ?, shop_id = ? WHERE id = ? AND paid = 0',
                { tillDiscount, tillName or '', due, method or 'none', Player.PlayerData.citizenid, Customer.PlayerData.citizenid, now, loc.shop.id, orderId })
        end
        if not claimed or claimed < 1 then return reply({ ok = false, error = 'That receipt has already been paid.' }) end

        local function undo(msg)
            MySQL.query("UPDATE kv_mechanic_orders SET paid = 0, till_discount = 0, till_discount_name = NULL, paid_total = 0, paid_method = NULL, paid_by = NULL, paid_customer = NULL, paid_at = 0, booth_id = NULL, stage = 'new', process_until = 0, cans = NULL WHERE id = ?", { orderId })
            reply({ ok = false, error = msg })
        end

        if due > 0 then
            local C = KV.Functions.GetPlayer(cid)
            if not C or C.PlayerData.citizenid ~= Customer.PlayerData.citizenid then return undo('The customer is not online any more.') end
            if not C.Functions.RemoveMoney(method, due, 'kv-mechanic-' .. st .. '-order-' .. orderId) then
                return undo('The payment did not go through.')
            end
            if Config.Till.PayStaff and C.PlayerData.citizenid ~= Player.PlayerData.citizenid then
                local S = KV.Functions.GetPlayer(src)
                if S then S.Functions.AddMoney('bank', due, 'kv-mechanic-income-' .. orderId) end
            end
        end

        setStash(src, st, nil)    -- the receipt is used up
        TriggerEvent('kv-mechanic:server:sale', {
            orderId = orderId, plate = row.plate, bay = row.bay, shop = loc.shop.id, station = st, staff = Player.PlayerData.citizenid,
            citizenid = Customer.PlayerData.citizenid, method = method or 'none', subtotal = row.subtotal, labour = row.labour,
            jobDiscount = row.discount, tillDiscount = tillDiscount, tillDiscountName = tillName, total = due,
        })
        if cid ~= src then notify(cid, ('You paid %s for order #%d (%s).'):format(fmt(due), orderId, row.plate), 'success') end
        local res = { ok = true, paid = due, discount = tillDiscount, discountName = tillName, customer = cname, method = method, station = st }
        if st == 'booth' then
            res.stage, res.left, res.orderId, res.plate = 'cans', 0, orderId, row.plate
            res.cans = #makeCans(lines)
        end
        reply(res)
    end)
    tillBusy[src] = nil
    if not ok then
        print('^1[kv-mechanic] pay error: ' .. tostring(err))
        reply({ ok = false, error = 'Something went wrong. Check the order and try again.' })
    end
end)

-- ---------------------------------------------------------------------------------------------
-- MECHANIC BAG: staff collect the spray cans of a processed respray order (one can per colour on the receipt:
-- primary, secondary, pearlescent, wheel colour...). Each can remembers its order, its part and its colour.
-- ---------------------------------------------------------------------------------------------
local collecting = {}

local function readCans(row) return json.decode(row.cans or '[]') or {} end

local function canTexts(lines, key)
    for _, l in ipairs(lines) do
        if l.key == key then return l.label, l.opt, lineHex(l), l end
    end
end

local function bagOrders(shopId)
    local since = os.time() - (Config.Bag.MaxAgeHours or 24) * 3600
    local rows = MySQL.query.await(
        "SELECT * FROM kv_mechanic_orders WHERE shop_id = ? AND stage IN ('processing','complete') AND paid_at >= ? ORDER BY id DESC LIMIT ?",
        { shopId, since, Config.Bag.ShowLast or 20 }) or {}
    local out = {}
    for _, row in ipairs(rows) do
        settle(row)
        local lines = json.decode(row.lines) or {}
        local cans, list, used, pending, given = readCans(row), {}, 0, 0, 0
        for _, c in ipairs(cans) do
            local label, opt, hex = canTexts(lines, c.key)
            list[#list + 1] = { key = c.key, label = label or c.key, opt = opt or '', hex = hex, state = c.state }
            if c.state == 'used' then used = used + 1 elseif c.state == 'given' then given = given + 1 else pending = pending + 1 end
        end
        if #cans == 0 or used < #cans then
            local stage = row.stage
            if stage == 'complete' and (given > 0 or used > 0) then stage = 'spraying' end
            out[#out + 1] = { id = row.id, plate = row.plate, stage = stage, left = secsLeft(row), cans = list, pending = pending }
        end
    end
    return out
end

local function bagGuard(src, cb)
    local P = KV.Functions.GetPlayer(src)
    if not P then cb({ ok = false, error = 'Could not find your character.' }) return end
    if not Config.Bag.Enabled then cb({ ok = false, error = 'The mechanic bag is switched off.' }) return end
    local loc = nearLoc(src, 'bag', 3.0)
    if not loc then cb({ ok = false, error = 'You need to be at the mechanic bag.' }) return end
    if not Mechanic.ShopHasJob(loc.shop, jobName(P)) then cb({ ok = false, error = 'Only ' .. loc.shop.name .. ' staff can use this.' }) return end
    return P, loc
end

KV.Functions.CreateCallback('kv-mechanic:bag:open', function(src, cb)
    local P, loc = bagGuard(src, cb)
    if not P then return end
    cb({ ok = true, shop = loc.shop.name, orders = bagOrders(loc.shop.id), processTotal = Config.Booth.ProcessSeconds })
end)

local function collectCans(P, loc, cb, orderId)
    orderId = math.floor(tonumber(orderId) or 0)
    if collecting[orderId] then return cb({ ok = false, error = 'One moment...' }) end
    collecting[orderId] = true
    local ok, err = pcall(function()
        local row, lines = loadOrder(orderId)
        if not row or tonumber(row.shop_id) ~= loc.shop.id or not isPaid(row) then
            return cb({ ok = false, error = 'That order is not at this shop.' })
        end
        settle(row)
        if row.stage == 'processing' then return cb({ ok = false, error = ('Still processing, %ds to go.'):format(secsLeft(row)) }) end
        if row.stage ~= 'complete' then return cb({ ok = false, error = 'That order is not ready.' }) end

        local cans, given = readCans(row), 0
        for _, c in ipairs(cans) do
            if c.state == 'none' then
                local label, opt, hex = canTexts(lines, c.key)
                local info = {
                    order = '#' .. row.id, orderId = row.id, key = c.key, plate = row.plate, part = label, colour = opt, hex = hex,
                    type = 'Spray can', description = ('%s: %s'):format(label or 'Paint', opt or ''),
                }
                if not P.Functions.AddItem(Config.Spray.CanItem, 1, nil, info) then break end
                c.state = 'given'
                given = given + 1
            end
        end
        MySQL.update.await('UPDATE kv_mechanic_orders SET cans = ? WHERE id = ?', { json.encode(cans), orderId })
        if given == 0 then return cb({ ok = false, error = 'Nothing to collect, or your inventory is full.' }) end
        local msg = ('Collected %d spray can%s. Use them next to the car.'):format(given, given > 1 and 's' or '')
        cb({ ok = true, msg = msg, shop = loc.shop.name, orders = bagOrders(loc.shop.id), processTotal = Config.Booth.ProcessSeconds })
    end)
    collecting[orderId] = nil
    if not ok then
        print('^1[kv-mechanic] bag error: ' .. tostring(err))
        cb({ ok = false, error = 'Something went wrong.' })
    end
end

KV.Functions.CreateCallback('kv-mechanic:bag:collect', function(src, cb, orderId)
    local P, loc = bagGuard(src, cb)
    if P then collectCans(P, loc, cb, orderId) end
end)

-- ---------------------------------------------------------------------------------------------
-- BOOTH: after charging, staff put one EMPTY spray can per colour into the slots. Closing the slots with all of them in
-- starts the processing timer. When it is done the filled cans are collected from the same booth screen.
-- An empty can is a spray can item with no order on it.
-- ---------------------------------------------------------------------------------------------
local canSlots = {}   -- [src] = { id = orderId, need = n, booth = locId } while the slots are open

local function isEmptyCan(it)
    return it and it.name == Config.Spray.CanItem and not infoOf(it).orderId
end

local function loadedCans(P)
    local md = P.PlayerData.metadata or {}
    return type(md.mechanic_cans) == 'table' and md.mechanic_cans or {}
end

local function saveLoaded(src, list)
    local P = KV.Functions.GetPlayer(src)
    if P then P.Functions.SetMetaData('mechanic_cans', list) end
end

local function emptyInfo()
    return { type = 'Spray can', description = 'Empty. Load it at the respray booth.' }
end

local function returnCans(src)
    local P = KV.Functions.GetPlayer(src)
    if not P then return end
    local keep = {}
    for _, e in ipairs(loadedCans(P)) do
        if not P.Functions.AddItem(Config.Spray.CanItem, 1, nil, emptyInfo()) then keep[#keep + 1] = e end
    end
    saveLoaded(src, keep)
end

-- the order at this booth that is waiting for cans
local function waitingOrder(loc)
    local act = loc and activeBoothOrder(loc.id)
    if act and act.stage == 'cans' then return act end
end

KV.Functions.CreateCallback('kv-mechanic:cans:get', function(src, cb)
    local P, loc = stGuard(src, cb, 'booth')
    if not P then return end
    if not Config.Booth.GiveEmptyCans then return cb({ ok = false, error = 'Empty cans are not handed out here.' }) end
    local act = waitingOrder(loc)
    if not act then return cb({ ok = false, error = 'No order is waiting for cans.' }) end
    local have = 0
    for _, it in pairs(P.PlayerData.items or {}) do if isEmptyCan(it) then have = have + 1 end end
    if have >= act.cans then return cb({ ok = false, error = 'You already have enough empty cans.' }) end
    for _ = 1, act.cans - have do
        if not P.Functions.AddItem(Config.Spray.CanItem, 1, nil, emptyInfo()) then break end
    end
    cb({ ok = true })
end)

KV.Functions.CreateCallback('kv-mechanic:cans:open', function(src, cb)
    local P, loc = stGuard(src, cb, 'booth')
    if not P then return end
    local act = waitingOrder(loc)
    if not act then return cb({ ok = false, error = 'No order is waiting for cans.' }) end
    returnCans(src)
    canSlots[src] = { id = act.id, need = act.cans, booth = loc.id }
    cb({ ok = true, need = act.cans })
end)

RegisterNetEvent('kv-mechanic:server:canMove', function(d)
    local src = source
    local open, P = canSlots[src], KV.Functions.GetPlayer(src)
    if not open or not P or type(d) ~= 'table' then return end
    local slot, toSlot = math.floor(tonumber(d.slot) or 0), math.floor(tonumber(d.toSlot) or 0)
    local list, at = {}, {}
    for _, e in ipairs(loadedCans(P)) do list[#list + 1] = e at[e.slot] = #list end

    if d.from == 'inv' and d.to == 'panel' then
        local item = inventoryItemAt(P, slot)
        if not isEmptyCan(item) then
            notify(src, 'Only empty spray cans go in these slots.', 'error')
        elseif toSlot >= 1 and toSlot <= open.need and not at[toSlot] and P.Functions.RemoveItem(Config.Spray.CanItem, 1, slot) then
            list[#list + 1] = { slot = toSlot, name = Config.Spray.CanItem }
            saveLoaded(src, list)
        end
    elseif d.from == 'panel' and d.to == 'inv' and at[slot] then
        if P.Functions.AddItem(Config.Spray.CanItem, 1, nil, emptyInfo()) then
            table.remove(list, at[slot])
            saveLoaded(src, list)
        end
    end
    TriggerClientEvent('kv-inventory:client:sync', src)
end)

KV.Functions.CreateCallback('kv-mechanic:cans:closed', function(src, cb)
    local open, P = canSlots[src], KV.Functions.GetPlayer(src)
    canSlots[src] = nil
    if not open or not P then return cb({ ok = false, error = 'Open the booth again.' }) end
    local loc = nearLoc(src, 'booth', 4.0, jobName(P))
    if not loc or loc.id ~= open.booth then
        returnCans(src)
        return cb({ ok = false, error = 'You walked away, the cans were given back.' })
    end

    local have, msg = #loadedCans(P), nil
    if have < open.need then
        returnCans(src)
        msg = ('The order needs %d spray cans, you added %d. They were given back.'):format(open.need, have)
    else
        local started = MySQL.update.await(
            "UPDATE kv_mechanic_orders SET stage = 'processing', process_until = ? WHERE id = ? AND stage = 'cans'",
            { os.time() + Config.Booth.ProcessSeconds, open.id })
        if started and started > 0 then
            saveLoaded(src, {})
            notify(src, ('Order processing. It takes %d seconds.'):format(Config.Booth.ProcessSeconds), 'info')
            local cid = P.PlayerData.citizenid
            SetTimeout(Config.Booth.ProcessSeconds * 1000 + 500, function()
                local row = loadOrder(open.id)
                if row then settle(row) end
                local now = KV.Functions.GetPlayer(src)
                if now and now.PlayerData.citizenid == cid then
                    notify(src, ('Order #%d is ready. Collect the spray cans at the respray booth.'):format(open.id), 'success')
                end
            end)
        else
            returnCans(src)
        end
    end
    local out = stState(src, 'booth', loc)
    out.msg = msg
    cb(out)
end)

KV.Functions.CreateCallback('kv-mechanic:cans:collect', function(src, cb)
    local P, loc = stGuard(src, cb, 'booth')
    if not P then return end
    local act = activeBoothOrder(loc.id)
    if not act then return cb({ ok = false, error = 'There is nothing to collect.' }) end
    collectCans(P, loc, function(res)
        if not res.ok then return cb(res) end
        local out = stState(src, 'booth', loc)
        out.msg = res.msg
        cb(out)
    end, act.id)
end)

AddEventHandler('kv-mechanic:internal:returnCans', returnCans)

-- ---------------------------------------------------------------------------------------------
-- SPRAYING: "Use" on a spray can. The server checks the can + order, the client plays the animation / cloud / progress bar,
-- and when the bar is done the server confirms (time really passed, the car in the booth is the right plate), uses up the can
-- and hands back the colour to put on the car.
-- ---------------------------------------------------------------------------------------------
local pendingSpray = {}

local function findCan(Player, orderId, key)
    for _, it in pairs(Player.PlayerData.items or {}) do
        if it and it.name == Config.Spray.CanItem then
            local info = infoOf(it)
            if tonumber(info.orderId) == orderId and info.key == key then return it end
        end
    end
end

local function useCan(src, item)
    local P = KV.Functions.GetPlayer(src)
    if not P then return end
    if pendingSpray[src] and GetGameTimer() - pendingSpray[src].started < (Config.Spray.Duration + 20000) then
        return notify(src, 'You are already spraying.', 'error')
    end
    pendingSpray[src] = nil

    local info = infoOf(item)
    local orderId, key = tonumber(info.orderId), tostring(info.key or '')
    if not orderId then return notify(src, 'This can is empty. Load it at the respray booth.', 'error') end
    local row, lines = loadOrder(orderId)
    if not row or not isPaid(row) then return notify(src, 'This spray can is not for a paid order.', 'error') end
    settle(row)
    if row.stage ~= 'complete' then return notify(src, 'That order is still processing.', 'error') end

    local staff = false
    for _, l in ipairs(Locs) do
        if l.shop.id == tonumber(row.shop_id) and Mechanic.ShopHasJob(l.shop, jobName(P)) then staff = true break end
    end
    if not staff then return notify(src, 'Only staff of the shop that took this order can use this can.', 'error') end

    local canOk = false
    for _, c in ipairs(readCans(row)) do if c.key == key and c.state == 'given' then canOk = true end end
    if not canOk then return notify(src, 'This spray can is already used up.', 'error') end

    local label, opt, hex = canTexts(lines, key)
    pendingSpray[src] = { orderId = orderId, key = key, started = GetGameTimer(), duration = Config.Spray.Duration, plate = row.plate }
    TriggerClientEvent('kv-mechanic:client:spray', src, {
        plate = row.plate, hex = hex, part = label, colour = opt, duration = Config.Spray.Duration,
    })
end

local function registerUseable()
    pcall(function()
        KV.Functions.CreateUseableItem(Config.Spray.CanItem, function(src, item) useCan(src, item) end)
    end)
end
CreateThread(function() Wait(800) registerUseable() end)
AddEventHandler('onResourceStart', function(res)
    if res == 'kv-core' then Wait(1500) registerUseable() end
end)

RegisterNetEvent('kv-mechanic:spray:cancel', function() pendingSpray[source] = nil end)

KV.Functions.CreateCallback('kv-mechanic:spray:finish', function(src, cb, netId)
    local P = KV.Functions.GetPlayer(src)
    local pend = pendingSpray[src]
    pendingSpray[src] = nil
    if not P or not pend then return cb({ ok = false, error = 'No spraying in progress.' }) end
    if GetGameTimer() - pend.started < pend.duration - 1500 then return cb({ ok = false, error = 'That was too quick.' }) end

    local veh = NetworkGetEntityFromNetworkId(tonumber(netId) or 0)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return cb({ ok = false, error = 'The car is gone.' }) end
    if normPlate(GetVehicleNumberPlateText(veh)) ~= normPlate(pend.plate) then return cb({ ok = false, error = 'That is not the car on the receipt.' }) end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(veh)) > Config.Spray.MaxVehicleDistance + 2.0 then
        return cb({ ok = false, error = 'You are too far from the car.' })
    end

    local result
    if collecting[pend.orderId] then return cb({ ok = false, error = 'One moment...' }) end
    collecting[pend.orderId] = true
    local ok, err = pcall(function()
        local row, lines = loadOrder(pend.orderId)
        if not row then return cb({ ok = false, error = 'That order could not be found.' }) end
        local cans, found = readCans(row), nil
        for _, c in ipairs(cans) do if c.key == pend.key and c.state == 'given' then found = c end end
        if not found then return cb({ ok = false, error = 'This spray can is already used up.' }) end

        local it = findCan(P, pend.orderId, pend.key)
        if not it or not P.Functions.RemoveItem(Config.Spray.CanItem, 1, it.slot) then
            return cb({ ok = false, error = 'You no longer have that spray can.' })
        end
        found.state = 'used'
        MySQL.update.await('UPDATE kv_mechanic_orders SET cans = ? WHERE id = ?', { json.encode(cans), pend.orderId })

        -- the colour: the line of the order, value as the paint menu applies it
        local label, opt, _, line = canTexts(lines, pend.key)
        local value = line and line.value
        local saved = MySQL.single.await('SELECT props FROM kv_mechanic_vehicles WHERE plate = ?', { normPlate(row.plate) })
        local props = saved and json.decode(saved.props) or {}
        props[pend.key] = value
        MySQL.query('REPLACE INTO kv_mechanic_vehicles (plate, props, updated) VALUES (?,?,?)', { normPlate(row.plate), json.encode(props), os.time() })

        local used = 0
        for _, c in ipairs(cans) do if c.state == 'used' then used = used + 1 end end
        result = { ok = true, key = pend.key, value = value, part = label, colour = opt, done = used >= #cans }
        cb(result)
    end)
    collecting[pend.orderId] = nil
    if not ok then
        print('^1[kv-mechanic] spray error: ' .. tostring(err))
        if not result then cb({ ok = false, error = 'Something went wrong.' }) end
    end
end)

-- ---------------------------------------------------------------------------------------------
-- ADMIN PANEL (/mechadmin): create shops, set their jobs, add / move / delete every location
-- ---------------------------------------------------------------------------------------------
local function isAdmin(src)
    if src == 0 then return true end
    if IsPlayerAceAllowed(src, Config.Admin.Ace) then return true end
    for _, g in ipairs(Config.Admin.Groups or {}) do
        local ok, res = pcall(function() return KV.Functions.HasPermission(src, g) end)
        if ok and res then return true end
    end
    return false
end

local function clientLocs()
    local out = {}
    for _, l in ipairs(Locs) do
        out[#out + 1] = {
            id = l.id, kind = l.kind, label = l.label, x = l.coords.x, y = l.coords.y, z = l.coords.z, radius = l.radius,
            shop = { id = l.shop.id, name = l.shop.name, jobs = l.shop.jobs, prices = l.shop.prices, discounts = l.shop.discounts, service = l.shop.service },
        }
    end
    return out
end

local function adminPayload()
    local shops, order = {}, {}
    for _, s in pairs(Shops) do order[#order + 1] = s end
    table.sort(order, function(a, b) return a.id < b.id end)
    for _, s in ipairs(order) do
        local locs = {}
        for _, l in ipairs(Locs) do
            if l.shop.id == s.id then
                locs[#locs + 1] = { id = l.id, kind = l.kind, label = l.label, x = l.coords.x, y = l.coords.y, z = l.coords.z, radius = l.radius }
            end
        end
        shops[#shops + 1] = { id = s.id, name = s.name, jobs = s.jobs, locations = locs }
    end
    local kinds = {}
    for _, k in ipairs(Config.LocationKinds) do kinds[#kinds + 1] = { kind = k.kind, label = k.label, radius = k.radius, colour = k.colour } end
    return { ok = true, shops = shops, kinds = kinds, defaultJob = Config.DefaultJob }
end

local function broadcastLocs()
    TriggerClientEvent('kv-mechanic:client:locs', -1, clientLocs())
end

-- used by boss_server.lua
Mechanic.IsAdmin = isAdmin
function Mechanic.Shops() return Shops end
function Mechanic.AtBoss(src, shopId)
    local pos = GetEntityCoords(GetPlayerPed(src))
    for _, l in ipairs(Locs) do
        if l.kind == 'boss' and l.shop.id == shopId and #(pos - l.coords) <= l.radius + 3.0 then return true end
    end
    return false
end
function Mechanic.Reload() reloadLocations() broadcastLocs() end

-- 'Mechanic, bennys!!' -> 'mechanic,bennys'
local function cleanJobs(v)
    local list = {}
    for raw in tostring(v or ''):gmatch('[^,]+') do
        local j = raw:gsub('[^%w_%-]', ''):lower()
        if j ~= '' then list[#list + 1] = j end
    end
    return table.concat(list, ','):sub(1, 120)
end

local function num(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= v or v == math.huge or v == -math.huge or v < lo or v > hi then return nil end
    return v
end

KV.Functions.CreateCallback('kv-mechanic:getLocs', function(src, cb)
    waitDb()
    cb(clientLocs())
end)

KV.Functions.CreateCallback('kv-mechanic:admin:open', function(src, cb)
    if not isAdmin(src) then return cb({ ok = false, error = 'You do not have permission to use the mechanic admin panel.' }) end
    if not waitDb() then return cb({ ok = false, error = 'The database is not ready yet.' }) end
    cb(adminPayload())
end)

KV.Functions.CreateCallback('kv-mechanic:admin:do', function(src, cb, d)
    if not isAdmin(src) then return cb({ ok = false, error = 'No permission.' }) end
    if type(d) ~= 'table' then return cb({ ok = false, error = 'Bad request.' }) end
    local who = GetPlayerName(src) or tostring(src)

    local res = { ok = true }
    local ok, err = pcall(function()
        local act = tostring(d.act or '')

        if act == 'shop:create' then
            local name = clean(d.name, 60)
            if name == '' then return cb({ ok = false, error = 'Give the shop a name.' }) end
            local n = 0
            for _ in pairs(Shops) do n = n + 1 end
            if n >= (Config.Admin.MaxShops or 50) then return cb({ ok = false, error = 'Too many shops.' }) end
            res.selectShop = MySQL.insert.await('INSERT INTO kv_mechanic_shops (name, jobs) VALUES (?, ?)', { name, cleanJobs(d.jobs) })
            res.msg = ('Shop "%s" created. Stand where you want each location and press "+ Add ... here".'):format(name)

        elseif act == 'shop:update' then
            local id = math.floor(tonumber(d.id) or 0)
            if not Shops[id] then return cb({ ok = false, error = 'Shop not found.' }) end
            local name = clean(d.name, 60)
            if name == '' then return cb({ ok = false, error = 'Give the shop a name.' }) end
            MySQL.update.await('UPDATE kv_mechanic_shops SET name = ?, jobs = ? WHERE id = ?', { name, cleanJobs(d.jobs), id })
            res.msg = 'Shop saved.'

        elseif act == 'shop:delete' then
            local id = math.floor(tonumber(d.id) or 0)
            if not Shops[id] then return cb({ ok = false, error = 'Shop not found.' }) end
            MySQL.update.await('DELETE FROM kv_mechanic_locations WHERE shop_id = ?', { id })
            MySQL.update.await('DELETE FROM kv_mechanic_shops WHERE id = ?', { id })
            res.msg = 'Shop deleted.'

        elseif act == 'loc:add' then
            local shopId = math.floor(tonumber(d.shopId) or 0)
            local kind = Config.LocationKinds[tostring(d.kind)]
            if not Shops[shopId] or not kind then return cb({ ok = false, error = 'Bad shop or location type.' }) end
            local count = 0
            for _, l in ipairs(Locs) do if l.shop.id == shopId then count = count + 1 end end
            if count >= (Config.Admin.MaxLocationsPerShop or 40) then return cb({ ok = false, error = 'That shop has too many locations.' }) end
            local x, y, z, r = num(d.x, -10000, 10000), num(d.y, -10000, 10000), num(d.z, -1000, 3000), num(d.radius, 0.5, 30)
            if not (x and y and z and r) then return cb({ ok = false, error = 'Bad coordinates or radius.' }) end
            MySQL.insert.await('INSERT INTO kv_mechanic_locations (shop_id, kind, label, x, y, z, radius) VALUES (?,?,?,?,?,?,?)',
                { shopId, kind.kind, clean(d.label, 60), x, y, z, r })
            res.msg = kind.label .. ' added where you stand.'

        elseif act == 'loc:update' then
            local id = math.floor(tonumber(d.id) or 0)
            local found
            for _, l in ipairs(Locs) do if l.id == id then found = l end end
            if not found then return cb({ ok = false, error = 'Location not found.' }) end
            local x, y, z, r = num(d.x, -10000, 10000), num(d.y, -10000, 10000), num(d.z, -1000, 3000), num(d.radius, 0.5, 30)
            if not (x and y and z and r) then return cb({ ok = false, error = 'Bad coordinates or radius.' }) end
            MySQL.update.await('UPDATE kv_mechanic_locations SET label = ?, x = ?, y = ?, z = ?, radius = ? WHERE id = ?', { clean(d.label, 60), x, y, z, r, id })
            res.msg = 'Location saved.'

        elseif act == 'loc:delete' then
            local id = math.floor(tonumber(d.id) or 0)
            MySQL.update.await('DELETE FROM kv_mechanic_locations WHERE id = ?', { id })
            res.msg = 'Location deleted.'

        else
            return cb({ ok = false, error = 'Unknown action.' })
        end

        print(('^3[kv-mechanic]^7 admin %s (%d): %s'):format(who, src, act))
        reloadLocations()
        broadcastLocs()
        local p = adminPayload()
        res.shops, res.kinds = p.shops, p.kinds
        cb(res)
    end)
    if not ok then
        print('^1[kv-mechanic] admin error: ' .. tostring(err))
        cb({ ok = false, error = 'Something went wrong.' })
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Saved mods per plate (applied by the client when the vehicle is nearby / driven)
-- ---------------------------------------------------------------------------------------------
KV.Functions.CreateCallback('kv-mechanic:getProps', function(src, cb, plate)
    plate = normPlate(plate)
    if plate == '' then return cb(nil) end
    local row = MySQL.single.await('SELECT props FROM kv_mechanic_vehicles WHERE plate = ?', { plate })
    cb(row and json.decode(row.props) or nil)
end)

exports('GetSavedProps', function(plate)
    local row = MySQL.single.await('SELECT props FROM kv_mechanic_vehicles WHERE plate = ?', { normPlate(plate) })
    return row and json.decode(row.props) or nil
end)

AddEventHandler('playerDropped', function()
    local src = source
    lastAction[src], repairStart[src], pendingSpray[src], tilling[src], tillBusy[src] = nil, nil, nil, nil, nil
end)
