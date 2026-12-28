local KV = exports['kv-core']:GetCoreObject()

local records = {}      -- [serial] = { serial, kind, metal, gem, grade, traits = { [trait] = percent, _v = 2 }, appraised, cond, created }
local dirty = {}        -- serials whose condition changed and still has to be saved
local busy = {}         -- [src] = true while a bench action runs (stops double clicks / duplicate collects)
local wearing = {}      -- [src] = true while the player wears something (the wear / bonus loop only looks at these)
local fxCache = {}      -- [src] = { [trait] = level } what the worn pieces give right now
local stashing = {}     -- [src] = { mode = 'appraise'|'repair', customer } while a stash is open for that player
local kindByItem = {}   -- item name -> kind id
local prices = {}       -- [job][service][kind] = price the boss set (falls back to Config.Prices.Default)
local desking = {}      -- [src] = shop id while that player has a front desk stash open
local uiMode = {}       -- [src] = 'bench' | 'boss': which kind of spot the player opened the menu at
local deskBusy = {}     -- [shop id] = true while a desk move runs
local discounts = {}    -- [job] = { { id, label, percent }, ... } made by the boss, applied by staff at the till
local tillAccess, dropOrders   -- defined with the till code further down
for id, k in pairs(Config.Kinds) do kindByItem[k.item] = id end
for name, v in pairs(Config.PieceItems) do kindByItem[name] = v.kind end   -- every gold / silver / ruby ... piece item

math.randomseed(os.time() + GetGameTimer())

-- ---------------------------------------------------------------------------------------------
-- Items: registered with kv-core at start, jewelry pieces are "useable" = put on / take off
-- ---------------------------------------------------------------------------------------------
local toggleWear   -- defined below
local returnStash   -- defined below (puts pieces left in an appraisal / repair stash back in the inventory)

local function registerItems()
    for name, def in pairs(Config.Items) do
        pcall(function()
            KV.Functions.AddItem(name, {
                name = name, label = def.label, weight = def.weight, type = 'item', image = def.image or (name .. '.png'),
                unique = def.unique or false, useable = def.useable or false, shouldClose = true,
                description = def.description or '',
            })
        end)
    end
    for item in pairs(kindByItem) do
        KV.Functions.CreateUseableItem(item, function(src, it)
            if toggleWear then toggleWear(src, it and it.info and it.info.serial) end
        end)
    end
end

CreateThread(function() Wait(500); registerItems() end)
AddEventHandler('onResourceStart', function(res)
    if res == 'kv-core' then Wait(1500); registerItems() end
end)

-- ---------------------------------------------------------------------------------------------
-- Database
-- ---------------------------------------------------------------------------------------------
CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_jewelry` (
            `serial` varchar(16) NOT NULL,
            `kind` varchar(20) NOT NULL,
            `metal` varchar(20) NOT NULL,
            `gem` varchar(20) DEFAULT NULL,
            `grade` varchar(20) NOT NULL,
            `traits` text NOT NULL,
            `appraised` tinyint(1) NOT NULL DEFAULT 0,
            `cond` float NOT NULL DEFAULT 100,
            `maker` varchar(50) DEFAULT NULL,
            `created` int(11) NOT NULL,
            `customer` varchar(120) DEFAULT NULL,
            `customer_cid` varchar(50) DEFAULT NULL,
            PRIMARY KEY (`serial`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    -- tables made by an older version get the two customer columns added once
    if not MySQL.single.await("SHOW COLUMNS FROM `kv_jewelry` LIKE 'customer'") then
        MySQL.query.await('ALTER TABLE `kv_jewelry` ADD COLUMN `customer` varchar(120) DEFAULT NULL, ADD COLUMN `customer_cid` varchar(50) DEFAULT NULL')
    end
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_jewelry_jobs` (
            `id` int(11) NOT NULL AUTO_INCREMENT,
            `citizenid` varchar(50) NOT NULL,
            `kind` varchar(10) NOT NULL,
            `label` varchar(80) NOT NULL,
            `payload` text NOT NULL,
            `finish` int(11) NOT NULL,
            `notified` tinyint(1) NOT NULL DEFAULT 0,
            `created` int(11) NOT NULL,
            PRIMARY KEY (`id`),
            KEY `citizenid` (`citizenid`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_jewelry_prices` (
            `job` varchar(50) NOT NULL,
            `service` varchar(10) NOT NULL,
            `kind` varchar(20) NOT NULL,
            `price` int(11) NOT NULL DEFAULT 0,
            PRIMARY KEY (`job`, `service`, `kind`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_jewelry_desk` (
            `id` int(11) NOT NULL AUTO_INCREMENT,
            `shop` varchar(50) NOT NULL,
            `slot` int(11) NOT NULL,
            `name` varchar(50) NOT NULL,
            `info` text NOT NULL,
            `owner_cid` varchar(50) NOT NULL,
            `owner_name` varchar(120) DEFAULT NULL,
            `created` int(11) NOT NULL,
            PRIMARY KEY (`id`),
            UNIQUE KEY `shop_slot` (`shop`, `slot`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_jewelry_discounts` (
            `id` int(11) NOT NULL AUTO_INCREMENT,
            `job` varchar(50) NOT NULL,
            `label` varchar(40) NOT NULL,
            `percent` int(11) NOT NULL,
            PRIMARY KEY (`id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_jewelry_vouchers` (
            `job` varchar(50) NOT NULL,
            `cid` varchar(50) NOT NULL,
            `service` varchar(10) NOT NULL,
            `kind` varchar(20) NOT NULL,
            `qty` int(11) NOT NULL DEFAULT 0,
            PRIMARY KEY (`job`, `cid`, `service`, `kind`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    for _, r in ipairs(MySQL.query.await('SELECT id, job, label, percent FROM kv_jewelry_discounts ORDER BY id') or {}) do
        discounts[r.job] = discounts[r.job] or {}
        table.insert(discounts[r.job], { id = r.id, label = r.label, percent = tonumber(r.percent) or 0 })
    end
    for _, r in ipairs(MySQL.query.await('SELECT job, service, kind, price FROM kv_jewelry_prices') or {}) do
        prices[r.job] = prices[r.job] or {}
        prices[r.job][r.service] = prices[r.job][r.service] or {}
        prices[r.job][r.service][r.kind] = tonumber(r.price) or 0
    end
    print('^2[kv-jewelry]^7 database ready')
end)

-- ---------------------------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------------------------
local function notify(src, text, kind) KV.Functions.Notify(src, text, kind or 'info', 5000) end
local function money(n) return Config.Currency .. KV.Shared.CommaValue(n) end
local function pieceName(rec)
    local m = Config.Metals[rec.metal]
    return ('%s %s'):format(m and m.label or '?', Config.Kinds[rec.kind] and Config.Kinds[rec.kind].label or 'Jewelry')
end

-- Customer: staff type the customer's ID at the bench; the order and the ring get tagged with that character
local function personName(Player, id)
    local ci = Player.PlayerData.charinfo
    if type(ci) == 'table' and (ci.firstname or ci.lastname) then
        local n = (((ci.firstname or '') .. ' ' .. (ci.lastname or '')):gsub('^%s+', ''):gsub('%s+$', ''))
        if n ~= '' then return n end
    end
    return GetPlayerName(id) or ('ID ' .. tostring(id))
end

-- returns the customer table, or false when the ID is optional and empty, or nil + why not
local function resolveCustomer(raw)
    if (raw == nil or raw == '') and not Config.RequireCustomer then return false end
    local id = math.floor(tonumber(raw) or 0)
    if id <= 0 then return nil, "Type the customer's ID first." end
    local P = KV.Functions.GetPlayer(id)
    if not P then return nil, 'No player with that ID is online.' end
    return { id = id, cid = P.PlayerData.citizenid, name = personName(P, id) }
end

local function applyCustomer(rec, c)
    if type(c) == 'table' then rec.customer, rec.customerCid = c.name, c.cid end
end

local function toRecord(row)
    local ok, traits = pcall(json.decode, row.traits or '{}')
    traits = ok and type(traits) == 'table' and traits or {}
    local appraised = row.appraised == 1 or row.appraised == true
    if traits._v ~= 2 then
        -- old piece: traits were levels I-V. Appraised ones become a % at that point of the range, unappraised ones are rolled at appraisal
        local conv = { _v = 2 }
        if appraised then
            for _, id in ipairs(Config.TraitOrder) do
                local lvl, def = tonumber(traits[id]), Config.Traits[id]
                if lvl and def then conv[id] = math.floor((def.min + (def.max - def.min) * math.min(1, lvl / 3)) * 10 + 0.5) / 10 end
            end
        end
        traits = conv
    end
    return {
        serial = row.serial, kind = row.kind, metal = row.metal, gem = row.gem, grade = row.grade,
        traits = traits, appraised = appraised,
        cond = tonumber(row.cond) or 100, created = row.created,
        customer = row.customer, customerCid = row.customer_cid,
    }
end

local function getRecord(serial)
    if type(serial) ~= 'string' or serial == '' then return nil end
    if records[serial] then return records[serial] end
    local row = MySQL.single.await('SELECT * FROM kv_jewelry WHERE serial = ?', { serial })
    if not row then return nil end
    records[serial] = toRecord(row)
    return records[serial]
end

local function saveRecord(rec)
    MySQL.update('UPDATE kv_jewelry SET grade = ?, traits = ?, appraised = ?, cond = ?, customer = ?, customer_cid = ? WHERE serial = ?',
        { rec.grade, json.encode(rec.traits), rec.appraised and 1 or 0, rec.cond, rec.customer, rec.customerCid, rec.serial })
    dirty[rec.serial] = nil
end

local SERIAL_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
local function newSerial()
    for _ = 1, 20 do
        local s = 'JW-'
        for _ = 1, 6 do
            local i = math.random(#SERIAL_CHARS)
            s = s .. SERIAL_CHARS:sub(i, i)
        end
        if not records[s] and not MySQL.scalar.await('SELECT 1 FROM kv_jewelry WHERE serial = ?', { s }) then return s end
    end
    return 'JW-' .. tostring(os.time()):sub(-6)
end

local function pctText(v) return ('+%.1f%%'):format(v) end

local function traitString(rec)
    local out = {}
    for _, id in ipairs(Config.TraitOrder) do
        local v = rec.traits[id]
        if v then out[#out + 1] = ('%s %s'):format(Config.Traits[id].label, pctText(v)) end
    end
    if #out == 0 then return 'None' end
    -- every trait the piece rolled is listed next to the first one ("Agility +1.5% + Hardening +3.2%"),
    -- and a piece with two or more gets a count tag so it is obvious at a glance
    local text = table.concat(out, ' + ')
    if #out > 1 then text = ('%s  (%d traits)'):format(text, #out) end
    return text
end

local function traitList(rec)
    local out = {}
    for _, id in ipairs(Config.TraitOrder) do
        local v = rec.traits[id]
        if v then
            out[#out + 1] = { id = id, label = Config.Traits[id].label, desc = Config.Traits[id].desc, value = v, roman = pctText(v) }
        end
    end
    return out
end

-- what the inventory tooltip shows (the real data is the database record)
local function buildInfo(rec)
    -- the tooltip only shows what the piece does (its traits). `serial` has to stay: it is how the piece is found again.
    return {
        serial = rec.serial,
        traits = rec.appraised and traitString(rec) or 'Unknown',
    }
end

-- rolls the grade + traits (with random %) of a piece when it is appraised
local function roll(kind, metalId, gemId)
    local luck = (Config.Metals[metalId] and Config.Metals[metalId].luck or 0) + (gemId and Config.Gems[gemId] and Config.Gems[gemId].luck or 0)
    local total, weights = 0, {}
    for i, g in ipairs(Config.Grades) do
        local w = math.max(0.05, g.weight * (1 + luck * Config.LuckFactor * (i - 1)))   -- never 0 or negative (rusty rings have bad luck)
        weights[i] = w
        total = total + w
    end
    local r, pick = math.random() * total, #Config.Grades
    for i, w in ipairs(weights) do
        r = r - w
        if r <= 0 then pick = i break end
    end
    local grade = Config.Grades[pick]

    -- better rings push every trait % higher up its range; the % itself is still random
    local shift = (Config.Metals[metalId] and Config.Metals[metalId].power or 0) + (gemId and Config.Gems[gemId] and Config.Gems[gemId].power or 0)

    local pool = {}
    for _, id in ipairs(Config.Kinds[kind].traits) do
        if Config.Traits[id] then pool[#pool + 1] = id end
    end
    for i = #pool, 2, -1 do
        local j = math.random(i)
        pool[i], pool[j] = pool[j], pool[i]
    end
    -- the grade's minimum number of traits is certain, every extra one up to the grade's maximum is a chance
    local count = math.max(1, grade.traits[1])
    for _ = count + 1, grade.traits[2] do
        if math.random() < (Config.ExtraTraitChance or 0.5) then count = count + 1 end
    end
    count = math.min(#pool, count)
    local traits = {}
    traits._v = 2
    for i = 1, count do
        local def = Config.Traits[pool[i]]
        local p = grade.power[1] + (grade.power[2] - grade.power[1]) * math.random()
        p = math.max(0, math.min(1, p + shift))
        p = p * math.max(0, math.min(1, (Config.Metals[metalId] and Config.Metals[metalId].maxStrength) or 1))   -- the metal's ceiling
        traits[pool[i]] = math.floor((def.min + (def.max - def.min) * p) * 10 + 0.5) / 10
    end
    return grade.name, traits
end

-- gives ONE trait to a piece that was appraised with none (old Flawed rolls): keeps its grade, rolls the % the same way roll() does
local function rollTrait(kind, metalId, gemId, gradeName)
    local grade
    for _, g in ipairs(Config.Grades) do if g.name == gradeName then grade = g end end
    grade = grade or Config.Grades[1]
    local shift = (Config.Metals[metalId] and Config.Metals[metalId].power or 0) + (gemId and Config.Gems[gemId] and Config.Gems[gemId].power or 0)
    local pool = {}
    for _, id in ipairs(Config.Kinds[kind].traits) do
        if Config.Traits[id] then pool[#pool + 1] = id end
    end
    if #pool == 0 then return nil end
    local id = pool[math.random(#pool)]
    local def = Config.Traits[id]
    local p = grade.power[1] + (grade.power[2] - grade.power[1]) * math.random()
    p = math.max(0, math.min(1, p + shift))
    p = p * math.max(0, math.min(1, (Config.Metals[metalId] and Config.Metals[metalId].maxStrength) or 1))
    return id, math.floor((def.min + (def.max - def.min) * p) * 10 + 0.5) / 10
end

local function createRecord(kind, metalId, gemId, maker, serial, customer)
    local grade, traits, appraised = 'Unappraised', { _v = 2 }, false   -- rolled at appraisal
    if Config.AlwaysAppraised then grade, traits = roll(kind, metalId, gemId); appraised = true end   -- always appraised from the start
    local rec = {
        serial = serial or newSerial(), kind = kind, metal = metalId, gem = gemId, grade = grade,
        traits = traits, appraised = appraised, cond = 100, created = os.time(),
        customer = type(customer) == 'table' and customer.name or nil, customerCid = type(customer) == 'table' and customer.cid or nil,
    }
    MySQL.insert.await(
        'INSERT INTO kv_jewelry (serial, kind, metal, gem, grade, traits, appraised, cond, maker, created, customer, customer_cid) VALUES (?, ?, ?, ?, ?, ?, ?, 100, ?, ?, ?, ?)',
        { rec.serial, kind, metalId, gemId, grade, json.encode(traits), appraised and 1 or 0, maker, rec.created, rec.customer, rec.customerCid })
    records[rec.serial] = rec
    return rec
end

-- pieces that were already appraised with NO traits (the old Flawed grade could roll none) get one trait, keeping their grade
CreateThread(function()
    Wait(3500)
    local rows = MySQL.query.await('SELECT serial, kind, metal, gem, grade, traits FROM kv_jewelry WHERE appraised = 1') or {}
    local n = 0
    for _, row in ipairs(rows) do
        local ok, traits = pcall(json.decode, row.traits or '{}')
        traits = ok and type(traits) == 'table' and traits or {}
        local has = false
        for _, id in ipairs(Config.TraitOrder) do if traits[id] then has = true break end end
        if not has and Config.Kinds[row.kind] and Config.Metals[row.metal] then
            local id, val = rollTrait(row.kind, row.metal, row.gem, row.grade)
            if id then
                traits._v = 2
                traits[id] = val
                MySQL.update.await('UPDATE kv_jewelry SET traits = ? WHERE serial = ?', { json.encode(traits), row.serial })
                local live = records[row.serial]
                if live then live.traits = traits end
                n = n + 1
            end
        end
    end
    if n > 0 then print(('[kv-jewelry] gave a trait to %d appraised piece(s) that had none'):format(n)) end
end)

-- Config.AlwaysAppraised: pieces made before it was switched on get their appraisal too (rolled once, saved, never rerolled)
CreateThread(function()
    Wait(3000)
    if not Config.AlwaysAppraised then return end
    local rows = MySQL.query.await('SELECT serial, kind, metal, gem FROM kv_jewelry WHERE appraised = 0') or {}
    local n = 0
    for _, row in ipairs(rows) do
        if Config.Kinds[row.kind] and Config.Metals[row.metal] then
            local grade, traits = roll(row.kind, row.metal, row.gem)
            MySQL.update.await('UPDATE kv_jewelry SET grade = ?, traits = ?, appraised = 1 WHERE serial = ? AND appraised = 0',
                { grade, json.encode(traits), row.serial })
            local live = records[row.serial]
            if live and not live.appraised then live.grade, live.traits, live.appraised = grade, traits, true end
            n = n + 1
        end
    end
    if n > 0 then print(('[kv-jewelry] appraised %d existing piece(s) (Config.AlwaysAppraised)'):format(n)) end
end)

local function findItem(Player, serial)
    if type(serial) ~= 'string' then return nil end
    for _, it in ipairs(Player.PlayerData.items or {}) do
        if kindByItem[it.name] and type(it.info) == 'table' and it.info.serial == serial then return it end
    end
    return nil
end

-- changes what the inventory tooltip shows for a piece (writes the whole inventory back, kv-core owns the real one)
local function setItemInfo(src, serial, info)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    for _, it in ipairs(Player.PlayerData.metadata and Player.PlayerData.metadata.jewelry_pouch or {}) do
        if type(it.info) == 'table' and it.info.serial == serial then
            it.info = info
            Player.Functions.SetMetaData('jewelry_pouch', Player.PlayerData.metadata.jewelry_pouch)
            return
        end
    end
    local items = Player.PlayerData.items or {}
    for _, it in ipairs(items) do
        if kindByItem[it.name] and type(it.info) == 'table' and it.info.serial == serial then
            it.info = info
            Player.Functions.SetInventory(items)
            return
        end
    end
end

-- admin /giveitem pieces have no record yet: give them one so they behave like crafted ones
local function adoptAll(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local items, changed = Player.PlayerData.items or {}, false
    for _, it in ipairs(items) do
        local kind = kindByItem[it.name]
        if kind then
            local serial = type(it.info) == 'table' and it.info.serial
            -- the item name says what the piece is (jewelry_gold_ruby_ring = gold + ruby); only the old generic items fall back to plain silver
            local def = Config.PieceItems[it.name]
            if not (serial and getRecord(serial)) then
                local rec = createRecord(kind, def and def.metal or 'silver', def and def.gem or nil, Player.PlayerData.citizenid, serial)
                it.info = buildInfo(rec)
                changed = true
            else
                local i = it.info
                local cur = getRecord(serial)
                -- pieces spawned before this fix were all recorded as silver: an UNAPPRAISED piece is put right to match its item
                -- (an appraised one keeps what it rolled)
                if cur and def and not cur.appraised and (cur.metal ~= def.metal or (cur.gem or false) ~= (def.gem or false)) then
                    cur.metal, cur.gem = def.metal, def.gem
                    MySQL.update('UPDATE kv_jewelry SET metal = ?, gem = ? WHERE serial = ?', { def.metal, def.gem, cur.serial })
                end
                if i.metal ~= nil or i.gem ~= nil or i.quality ~= nil or i.condition ~= nil or i.customer ~= nil
                    or (cur and i.traits ~= buildInfo(cur).traits) then
                    it.info = buildInfo(getRecord(serial))   -- old tooltip had lots of lines: keep only the traits
                    changed = true
                end
            end
        end
    end
    if changed then Player.Functions.SetInventory(items) end
end

local function charge(Player, fee, reason)
    if fee <= 0 then return true end
    if (Player.PlayerData.money.cash or 0) >= fee then return Player.Functions.RemoveMoney('cash', fee, reason) end
    if (Player.PlayerData.money.bank or 0) >= fee then return Player.Functions.RemoveMoney('bank', fee, reason) end
    return false
end

local function tally(Player)
    local counts = {}
    for _, it in ipairs(Player.PlayerData.items or {}) do counts[it.name] = (counts[it.name] or 0) + (it.amount or 1) end
    return counts
end

-- may this player use the shop's benches? (job + duty, see Config.Shops / Config.RequireDuty)
local function jobAllowed(Player, shop)
    local jobs = shop.jobs
    if type(jobs) ~= 'table' or #jobs == 0 then return true end
    local job = Player.PlayerData.job or {}
    for _, name in ipairs(jobs) do
        if job.name == name then
            if Config.RequireDuty and not job.onduty then return false, 'You need to be on duty to use the bench.' end
            return true
        end
    end
    return false, 'Only jewellery staff can use this bench.'
end

-- returns true + the shop, or false + why not. `mode` = 'bench' or 'boss' (default: where the player opened the menu)
local function stationAccess(src, mode)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return false, 'Your character is not ready yet.' end
    mode = mode or uiMode[src] or 'bench'
    local c = GetEntityCoords(GetPlayerPed(src))
    local why
    for _, shop in ipairs(Config.Shops) do
        for _, b in ipairs((mode == 'boss' and shop.bosses or shop.benches) or {}) do
            if #(c - Config.Coords(b)) <= Config.InteractRadius + 6.0 then
                local ok, reason = jobAllowed(Player, shop)
                if ok then return true, shop end
                why = why or reason
            end
        end
    end
    return false, why or 'You are too far from the bench.'
end

-- ---------------------------------------------------------------------------------------------
-- Prices (per job, set by the boss) + who pays
-- ---------------------------------------------------------------------------------------------
local SERVICES = { 'craft', 'appraise', 'repair' }   -- priced per kind of piece; 'gem' is priced per gem (see priceTable)

local function jobName(Player) return (Player.PlayerData.job or {}).name or '' end

local function isBoss(Player)
    local job = Player.PlayerData.job or {}
    if not (Config.Jobs and Config.Jobs[job.name]) then return false end
    return (job.isboss or (type(job.grade) == 'table' and job.grade.isboss)) and true or false
end

-- may this player change prices from where they stand? (boss grade, at a boss spot, or at a bench of a shop that has no boss spot)
local function bossHere(src, Player)
    if not isBoss(Player) then return false end
    local ok, shop = stationAccess(src)
    if not ok then return false end
    return (uiMode[src] == 'boss') or #(shop.bosses or {}) == 0
end

local function getPrice(job, service, kind)
    local v = prices[job] and prices[job][service] and prices[job][service][kind]
    if v ~= nil then return v end
    local d = Config.Prices.Default[service]
    return math.max(0, math.floor(tonumber(d and d[kind]) or 0))
end

local function priceTable(job)
    local out = {}
    for _, service in ipairs(SERVICES) do
        out[service] = {}
        for _, kind in ipairs(Config.KindOrder) do out[service][kind] = getPrice(job, service, kind) end
    end
    out.gem = {}
    for _, gemId in ipairs(Config.GemOrder) do out.gem[gemId] = getPrice(job, 'gem', gemId) end
    return out
end

-- Times (minutes) per job and per kind of piece, set by the boss. Stored in kv_jewelry_prices as service 'ctime' (crafting) / 'atime' (appraisal) / 'rtime' (repair).
local function getTime(job, service, kind)
    local v = prices[job] and prices[job][service] and prices[job][service][kind]
    if v ~= nil then return math.max(1, v) end
    if service == 'ctime' then
        return math.max(1, math.floor(tonumber(Config.Kinds[kind] and Config.Kinds[kind].minutes or Config.CraftMinutes) or 30))
    end
    if service == 'atime' then
        return math.max(1, math.floor(tonumber(Config.Appraisal.Minutes) or 30))
    end
    return math.max(1, math.floor(tonumber(Config.RepairMinutes) or 30))
end

local function timesTable(job)
    local out = { craft = {}, appraise = {}, repair = {} }
    for _, kind in ipairs(Config.KindOrder) do
        out.craft[kind] = getTime(job, 'ctime', kind)
        out.appraise[kind] = getTime(job, 'atime', kind)
        out.repair[kind] = getTime(job, 'rtime', kind)
    end
    return out
end

-- Discounts: the boss makes them in the boss menu, staff pick one at the till (a % off the whole order)
local function discountsFor(job) return discounts[job] or {} end
local function findDiscount(job, id)
    for _, d in ipairs(discountsFor(job)) do
        if d.id == id then return d end
    end
end

-- Prepaid vouchers: an appraisal / repair / gem paid at the till is saved for that customer (per job, service and kind of piece).
-- When staff start that service at the bench with the same customer ID, the voucher pays for the piece instead of charging again.
local function vouchersFor(job, cid)
    local out = {}
    for _, r in ipairs(MySQL.query.await('SELECT service, kind, qty FROM kv_jewelry_vouchers WHERE job = ? AND cid = ? AND qty > 0', { job, cid }) or {}) do
        out[r.service .. ':' .. r.kind] = tonumber(r.qty) or 0
    end
    return out
end
local function addVoucher(job, cid, service, kind, qty)
    MySQL.query.await('INSERT INTO kv_jewelry_vouchers (job, cid, service, kind, qty) VALUES (?, ?, ?, ?, ?) ON DUPLICATE KEY UPDATE qty = qty + VALUES(qty)', { job, cid, service, kind, qty })
end
local function useVoucher(job, cid, service, kind, qty)
    MySQL.query.await('UPDATE kv_jewelry_vouchers SET qty = GREATEST(qty - ?, 0) WHERE job = ? AND cid = ? AND service = ? AND kind = ?', { qty, job, cid, service, kind })
end

-- what a piece sells for at the till (Config.Sale)
local function salePrice(rec)
    local S = Config.Sale
    local v = (S.Base[rec.kind] or 0) * (S.Metal[rec.metal] or 1) + (rec.gem and (S.Gem[rec.gem] or 0) or 0)
    return math.max(0, math.floor(v + 0.5))
end

-- who pays `amount`? the customer when staff typed an ID (and the customer is close and can afford it), otherwise the staff member.
-- returns the paying Player, or nil + why not
local function payerFor(src, Player, customer, amount)
    if amount <= 0 then return Player end
    local payer = Player
    if Config.Prices.ChargeCustomer and type(customer) == 'table' and customer.id and customer.id ~= src then
        local P = KV.Functions.GetPlayer(customer.id)
        if not P or P.PlayerData.citizenid ~= customer.cid then return nil, 'The customer is not online any more.' end
        local d = #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(GetPlayerPed(customer.id)))
        if d > (Config.Prices.CustomerRadius or 10.0) then return nil, ('%s needs to be at the counter to pay.'):format(customer.name or 'The customer') end
        payer = P
    end
    local who = payer == Player and 'You cannot' or ((customer and customer.name or 'The customer') .. ' cannot')
    if (payer.PlayerData.money.cash or 0) < amount and (payer.PlayerData.money.bank or 0) < amount then
        return nil, ('%s afford %s.'):format(who, Config.Currency .. KV.Shared.CommaValue(amount))
    end
    return payer
end

-- takes the money from `payer` (see payerFor) and pays the staff member when somebody else paid
local function takePayment(payer, Player, amount, reason)
    if amount <= 0 then return true end
    local P = KV.Functions.GetPlayer(payer.PlayerData.source) or payer   -- always fetch fresh, the objects go stale after inventory changes
    if not charge(P, amount, reason) then return false end
    if payer.PlayerData.citizenid ~= Player.PlayerData.citizenid and Config.Prices.PayStaff then
        local S = KV.Functions.GetPlayer(Player.PlayerData.source)
        if S then S.Functions.AddMoney('bank', amount, reason .. '-income') end
    end
    return true
end

-- register the jobs with kv-core
local function registerJobs()
    for name, def in pairs(Config.Jobs or {}) do
        pcall(function() KV.Functions.AddJob(name, def) end)
    end
end
CreateThread(function() Wait(500); registerJobs() end)
AddEventHandler('onResourceStart', function(res)
    if res == 'kv-core' then Wait(1500); registerJobs() end
end)

-- ---------------------------------------------------------------------------------------------
-- Jewelry pouch: Config.Pouch.Slots slots (5), each takes any piece. What sits in the pouch is what you are wearing.
-- It is stored in the player's metadata (`jewelry_pouch`) as { { slot = 1, name = 'jewelry_ring', info = {...} }, ... },
-- so the pieces leave the normal inventory while they are in it and are saved with the character.
-- ---------------------------------------------------------------------------------------------
local POUCH = 'jewelry_pouch'

local function pouchOf(Player)
    local md = Player.PlayerData.metadata or {}
    local list = type(md[POUCH]) == 'table' and md[POUCH] or {}
    local out = {}
    for _, e in ipairs(list) do
        if type(e) == 'table' and tonumber(e.slot) and kindByItem[e.name] then
            local info = type(e.info) == 'table' and e.info or {}
            local rec = info.serial and getRecord(info.serial)
            if rec then info = buildInfo(rec) end   -- keeps the tooltip in step with the saved record
            out[#out + 1] = { slot = tonumber(e.slot), name = e.name, info = info }
        end
    end
    return out
end

local function pouchAt(list, slot)
    for i, e in ipairs(list) do
        if e.slot == slot then return e, i end
    end
end

local function savePouch(src, list)
    local Player = KV.Functions.GetPlayer(src)
    if Player then Player.Functions.SetMetaData(POUCH, list) end
end

-- every pouch slot takes any piece; Config.Pouch.Slots is just how many slots there are
local POUCH_SLOTS = type(Config.Pouch.Slots) == 'table' and #Config.Pouch.Slots or math.max(1, math.floor(tonumber(Config.Pouch.Slots) or 5))

local function wornSerials(Player)
    local out = {}
    for _, e in ipairs(pouchOf(Player)) do
        if e.info.serial then out[#out + 1] = e.info.serial end
    end
    return out
end

local function findInPouch(Player, serial)
    for _, e in ipairs(pouchOf(Player)) do
        if e.info.serial == serial then return e end
    end
end

-- how good a piece is, 0-100: the average position of its trait %s inside each trait's range (an unappraised piece has none)
local function strengthPct(rec)
    if not rec.appraised then return nil end
    local sum, n = 0, 0
    for _, id in ipairs(Config.TraitOrder) do
        local v, def = rec.traits[id], Config.Traits[id]
        if v and def then
            n = n + 1
            sum = sum + math.max(0, math.min(1, (v - def.min) / math.max(0.0001, def.max - def.min)))
        end
    end
    if n == 0 then return 0 end
    return math.floor(sum / n * 100 + 0.5)
end

-- builds what the client needs (the little squares + bonus levels) and sends it
local function refresh(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local out, fx = {}, {}
    for _, e in ipairs(pouchOf(Player)) do
        local rec = e.info.serial and getRecord(e.info.serial)
        if rec then
            -- the square's colour = the piece's PRIMARY trait: the FIRST one it has, in Config.TraitOrder (the same order the tooltip lists them).
            -- Hardening + Revitalising shows blue (Hardening), Revitalising + Civility shows green (Revitalising). The fill and number follow that trait too.
            local topTrait, topRatio, topVal
            if rec.appraised then
                for _, id in ipairs(Config.TraitOrder) do
                    local v, def = rec.traits[id], Config.Traits[id]
                    if v and def then
                        topTrait, topRatio, topVal = id, v / def.max, v
                        break
                    end
                end
            end
            out[#out + 1] = {
                trait = topTrait, traitLabel = topTrait and Config.Traits[topTrait].label or nil, traitColor = topTrait and Config.Traits[topTrait].color or nil,
                serial = rec.serial, kind = rec.kind, metal = rec.metal, gem = rec.gem,
                grade = rec.appraised and rec.grade or nil, broken = rec.cond <= 0,
                pct = strengthPct(rec), hudPct = topRatio and math.min(100, math.floor(topRatio * 100 + 0.5)) or nil, hudVal = topVal, cond = math.floor(rec.cond + 0.5), appraised = rec.appraised and true or false,
            }
            if rec.appraised and rec.cond > 0 then
                for _, id in ipairs(Config.TraitOrder) do if rec.traits[id] then fx[id] = (fx[id] or 0) + rec.traits[id] end end
            end
        end
    end
    for id, v in pairs(fx) do fx[id] = math.min(v, Config.Traits[id].cap) end
    fxCache[src] = fx
    wearing[src] = #out > 0 or nil
    TriggerClientEvent('kv-jewelry:client:refresh', src, out, fx)
end

local function copyInfo(info)
    local c = {}
    for k, v in pairs(type(info) == 'table' and info or {}) do c[k] = v end
    return c
end

local function inventoryItemAt(Player, slot)
    for _, it in ipairs(Player.PlayerData.items or {}) do
        if it.slot == slot then return it end
    end
end

-- inventory slot -> pouch slot (swaps with what is already there)
local function moveIn(src, invSlot, toSlot)
    adoptAll(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local item = inventoryItemAt(Player, invSlot)
    if not item then return end
    local kind = kindByItem[item.name]
    if not kind then return notify(src, 'Only jewelry fits in the pouch.', 'error') end
    local rec = type(item.info) == 'table' and getRecord(item.info.serial)
    if not (rec and rec.appraised) then
        return notify(src, 'That piece has to be appraised at the jeweller before it can go in the pouch.', 'error')
    end
    if toSlot < 1 or toSlot > POUCH_SLOTS then return end

    local list = pouchOf(Player)
    local existing = pouchAt(list, toSlot)
    local name, info = item.name, copyInfo(item.info)
    if not Player.Functions.RemoveItem(name, 1, invSlot) then return end
    if existing then
        local back = KV.Functions.GetPlayer(src)
        if not back.Functions.AddItem(existing.name, 1, nil, existing.info) then
            back.Functions.AddItem(name, 1, nil, info)
            return notify(src, 'You have no room to swap those.', 'error')
        end
        existing.name, existing.info = name, info
    else
        list[#list + 1] = { slot = toSlot, name = name, info = info }
    end
    savePouch(src, list)
    refresh(src)
end

-- pouch slot -> back into the inventory
local function moveOut(src, slot)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local list = pouchOf(Player)
    local e, idx = pouchAt(list, slot)
    if not e then return end
    if not Player.Functions.AddItem(e.name, 1, nil, e.info) then
        return notify(src, 'You cannot carry it. Make some room first.', 'error')
    end
    table.remove(list, idx)
    savePouch(src, list)
    refresh(src)
end

-- pouch slot -> another pouch slot (any slot, they all take any piece; moving onto a filled slot swaps)
local function moveWithin(src, from, to)
    local Player = KV.Functions.GetPlayer(src)
    if not Player or from == to then return end
    if to < 1 or to > POUCH_SLOTS then return end
    local list = pouchOf(Player)
    local a = pouchAt(list, from)
    if not a then return end
    local b = pouchAt(list, to)
    if b then
        a.slot, b.slot = to, from
    else
        a.slot = to
    end
    savePouch(src, list)
    refresh(src)
end

RegisterNetEvent('kv-jewelry:server:pouchMove', function(d)
    local src = source
    if type(d) ~= 'table' or not KV.Functions.GetPlayer(src) then return end
    local slot, toSlot = math.floor(tonumber(d.slot) or 0), math.floor(tonumber(d.toSlot) or 0)
    if d.from == 'inv' and d.to == 'panel' then
        if toSlot >= 1 and toSlot <= POUCH_SLOTS then moveIn(src, slot, toSlot) end
    elseif d.from == 'panel' and d.to == 'inv' then
        if slot >= 1 and slot <= POUCH_SLOTS then moveOut(src, slot) end
    elseif d.from == 'panel' and d.to == 'panel' then
        if slot >= 1 and slot <= POUCH_SLOTS and toSlot >= 1 and toSlot <= POUCH_SLOTS then moveWithin(src, slot, toSlot) end
    end
    TriggerClientEvent('kv-inventory:client:sync', src)   -- puts the inventory grid back right if a move was refused
end)

-- "Use" on a piece in the inventory: it goes into the first free matching pouch slot
toggleWear = function(src, serial)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    adoptAll(src)
    Player = KV.Functions.GetPlayer(src)
    local item = findItem(Player, serial)
    local rec = item and getRecord(serial)
    if not rec then return notify(src, 'That piece of jewelry is not in your inventory.', 'error') end

    if not rec.appraised then
        return notify(src, 'That piece has to be appraised at the jeweller before you can wear it.', 'error')
    end
    local list = pouchOf(Player)
    for slot = 1, POUCH_SLOTS do
        if not pouchAt(list, slot) then
            moveIn(src, item.slot, slot)
            return notify(src, ('You put on the %s.'):format(pieceName(rec)), 'success')
        end
    end
    notify(src, 'Your jewelry pouch is full. Open it from the radial menu (General) to swap a piece.', 'error')
end

-- jewelry worn with the old radial menu (metadata `jewelry`, serial list) moves into the pouch once
local function migrateOld(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local old = (Player.PlayerData.metadata or {}).jewelry
    if type(old) ~= 'table' or #old == 0 then return end
    for _, serial in ipairs(old) do
        local p = KV.Functions.GetPlayer(src)
        local item = p and findItem(p, serial)
        local kind = item and kindByItem[item.name]
        if kind then
            local list = pouchOf(p)
            for slot = 1, POUCH_SLOTS do
                if not pouchAt(list, slot) then
                    moveIn(src, item.slot, slot)
                    break
                end
            end
        end
    end
    KV.Functions.GetPlayer(src).Functions.SetMetaData('jewelry', {})
end

RegisterNetEvent('kv-jewelry:server:ready', function()
    local src = source
    CreateThread(function()
        adoptAll(src)
        migrateOld(src)
        if returnStash then returnStash(src) end   -- pieces left in a stash (crash / relog) come back
        refresh(src)
    end)
end)

AddEventHandler('playerDropped', function()
    local src = source
    wearing[src], fxCache[src], busy[src], stashing[src], desking[src], uiMode[src] = nil, nil, nil, nil, nil, nil
    if dropOrders then dropOrders(src) end
    for serial in pairs(dirty) do
        if records[serial] then saveRecord(records[serial]) end
    end
end)

-- civility: stress slowly drains away, all the way, as fast as the worn % allows
CreateThread(function()
    local R = Config.Rates
    while true do
        Wait(R.Interval)
        for src in pairs(wearing) do
            local fx = fxCache[src]
            local Player = fx and fx.civility and KV.Functions.GetPlayer(src)
            if Player then
                local md = Player.PlayerData.metadata or {}
                if (md.stress or 0) > 0 then
                    Player.Functions.SetMetaData('stress', math.max(0, (md.stress or 0) - fx.civility * R.CivilityPerPercent))
                end
            end
        end
    end
end)

-- focus + charisma: shorter jail sentences. A jail script asks these exports (server side) when it jails someone.
--   GetJailReduction(src)        -> % off the sentence (0 when nothing is worn), capped by Config.Jail.MaxReduction
--   ReduceJailTime(src, time)    -> the shortened sentence (same unit you pass in, at least 1 for a sentence above 0)
local function jailReduction(src)
    local fx = fxCache[src]
    if not fx then return 0 end
    local pct = (fx.focus or 0) + (fx.charisma or 0)
    return math.max(0, math.min(pct, (Config.Jail and Config.Jail.MaxReduction) or 50))
end
exports('GetJailReduction', function(src) return jailReduction(tonumber(src) or 0) end)
exports('ReduceJailTime', function(src, time)
    time = tonumber(time) or 0
    if time <= 0 then return time end
    local cut = jailReduction(tonumber(src) or 0)
    if cut <= 0 then return time end
    return math.max(1, math.floor(time * (1 - cut / 100) + 0.5))
end)

-- every minute: wear on worn pieces
CreateThread(function()
    while true do
        Wait(60000)
        for src in pairs(wearing) do
            local Player = KV.Functions.GetPlayer(src)
            if not Player then
                wearing[src] = nil
            else
                local pouch, pouchChanged, needRefresh = pouchOf(Player), false, false
                if Config.Wear.PerHour > 0 then
                    for _, e in ipairs(pouch) do
                        local rec = e.info.serial and records[e.info.serial]
                        if rec and rec.cond > 0 then
                            local before = math.floor(rec.cond + 0.5)
                            rec.cond = math.max(0, rec.cond - Config.Wear.PerHour / 60)
                            dirty[rec.serial] = true
                            if math.floor(rec.cond + 0.5) ~= before then
                                pouchChanged = true
                            end
                            if rec.cond <= 0 then
                                needRefresh = true
                                notify(src, ('Your %s has broken. Take it out of the pouch and to the jeweller to be repaired.'):format(pieceName(rec)), 'error')
                            end
                        end
                    end
                end
                if pouchChanged then Player.Functions.SetMetaData(POUCH, pouch) end
                if needRefresh then refresh(src) end

            end
        end
        for serial in pairs(dirty) do
            if records[serial] then saveRecord(records[serial]) end
        end
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Bench: snapshot + actions
-- ---------------------------------------------------------------------------------------------
local function minutesFor(kind, metalId, gemId, job)
    local base = job and getTime(job, 'ctime', kind) or (Config.Kinds[kind].minutes or Config.CraftMinutes)   -- the boss's crafting time for this kind
    local m = base + (Config.Metals[metalId].extra or 0)
    if gemId then m = m + (Config.Gems[gemId].extra or 0) end
    return math.max(1, m)
end

-- Hiring: the ranks (grades) of the boss's OWN job that the boss may hand out, lowest first
local function hireRanks(job)
    local def = Config.Jobs and Config.Jobs[job]
    local out = {}
    for key, g in pairs(def and def.grades or {}) do
        local level = tonumber(key)
        if level and (Config.Hire.AllowBossRank or not g.isboss) then
            out[#out + 1] = { key = tostring(key), level = level, name = g.name or ('Rank ' .. key), payment = g.payment or 0, boss = g.isboss and true or false }
        end
    end
    table.sort(out, function(a, b) return a.level < b.level end)
    return out
end

local function uiConfig()
    local kinds, metals, gems, grades = {}, {}, {}, {}
    for _, id in ipairs(Config.KindOrder) do
        local k = Config.Kinds[id]
        kinds[#kinds + 1] = { id = id, label = k.label, icon = k.icon, group = k.group }
    end
    for _, id in ipairs(Config.MetalOrder) do
        local m = Config.Metals[id]
        metals[#metals + 1] = { id = id, label = m.label, item = m.item, itemLabel = m.itemLabel, extra = m.extra, power = m.power or 0, color = m.color, amount = m.amount }
    end
    for _, id in ipairs(Config.GemOrder) do
        local g = Config.Gems[id]
        gems[#gems + 1] = { id = id, label = g.label, item = g.item, itemLabel = g.label, extra = g.extra, power = g.power or 0, color = g.color, amount = g.amount }
    end
    for _, g in ipairs(Config.Grades) do grades[g.name] = g.color end
    local repairMats = {}
    for item, amount in pairs(Config.Repair.Materials) do
        repairMats[#repairMats + 1] = { item = item, label = Config.Items[item] and Config.Items[item].label or item, amount = amount }
    end
    local kindMin = {}
    for id, k in pairs(Config.Kinds) do kindMin[id] = k.minutes or Config.CraftMinutes end
    return {
        currency = Config.Currency, kinds = kinds, metals = metals, gems = gems, grades = grades, kindMinutes = kindMin,
        requireCustomer = Config.RequireCustomer and true or false,
        appraiseSlots = math.floor(tonumber(Config.Appraisal.Slots) or 1), repairSlots = math.floor(tonumber(Config.Repair.Slots) or 1),
        appraiseMinutes = Config.Appraisal.Minutes, repairMinutes = Config.RepairMinutes,
        repairMaterials = repairMats, maxJobs = Config.MaxJobs,
        priceMax = Config.Prices.Max, saleMax = Config.Sale.Max or 1000000, chargeCustomer = Config.Prices.ChargeCustomer and true or false, chargeAtBench = Config.Prices.ChargeAtBench and true or false,
        maxQty = Config.Till.MaxQty, discountMax = Config.Discounts.MaxPercent, discountSlots = Config.Discounts.MaxPerJob,
        hire = Config.Hire.Enabled and true or false,
        timeMin = math.max(1, math.floor(tonumber(Config.Times and Config.Times.Min) or 1)), timeMax = math.floor(tonumber(Config.Times and Config.Times.Max) or 720),
    }
end


-- An appraisal order rolls its grade + traits ONCE (the first time the order is looked at) and keeps them inside the order itself,
-- so the Orders tab can say "Appraised: Silver Ring - Flawless" and collecting hands over exactly that. No rerolling is possible.
local function ensureAppraisalRolls(id, pl)
    local changed = false
    for _, pc in ipairs(type(pl.pieces) == 'table' and pl.pieces or {}) do
        local rec = pc.serial and getRecord(pc.serial)
        if pc.roll and type(pc.roll.traits) == 'table' then
            for k in pairs(pc.roll.traits) do if k ~= '_v' and not Config.Traits[k] then pc.roll = nil changed = true break end end   -- a removed trait: roll again
        end
        if rec and not rec.appraised and not pc.roll then
            local grade, traits = roll(rec.kind, rec.metal, rec.gem)
            pc.roll = { grade = grade, traits = traits }
            changed = true
        end
    end
    if changed then MySQL.update.await('UPDATE kv_jewelry_jobs SET payload = ? WHERE id = ?', { json.encode(pl), id }) end
end

local function snapshot(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return nil end
    adoptAll(src)
    Player = KV.Functions.GetPlayer(src)
    local t = os.time()

    local jobs = {}
    local rows = MySQL.query.await('SELECT id, kind, label, payload, finish, created FROM kv_jewelry_jobs WHERE citizenid = ? ORDER BY finish', { Player.PlayerData.citizenid }) or {}
    local myJob = jobName(Player)
    local okShop, hereShop = stationAccess(src)   -- the shop whose bench this player is standing at
    local myShop = okShop and hereShop and hereShop.id or nil
    for _, r in ipairs(rows) do
        local okp, payload = pcall(json.decode, r.payload or '{}')
        local pl = okp and type(payload) == 'table' and payload or {}
        -- strictly per job: an order with no job tag (made by an old version) shows for NOBODY until an admin assigns it with /jewelryorders
        -- and strictly per shop too: an order made at one shop's bench never shows at another shop's bench (old orders with no shop tag still follow the job)
        if pl.job ~= nil and pl.job == myJob and (pl.shop == nil or pl.shop == myShop) then
            local c = type(pl.customer) == 'table' and pl.customer or nil
            -- appraisal orders: what each piece came out as (the Orders tab only shows it once the order is ready)
            local results
            if r.kind == 'appraise' and type(pl.pieces) == 'table' and #pl.pieces > 0 then
                ensureAppraisalRolls(r.id, pl)
                local list = {}
                for _, pc in ipairs(pl.pieces) do
                    local rec = pc.serial and getRecord(pc.serial)
                    if rec and pc.roll then
                        local n = 0
                        for k, v in pairs(pc.roll.traits or {}) do if k ~= '_v' then n = n + 1 end end
                        list[#list + 1] = { name = pieceName(rec), grade = pc.roll.grade, traits = n }
                    end
                end
                if #list == #pl.pieces then results = list end
            end
            jobs[#jobs + 1] = {
                id = r.id, kind = r.kind, label = r.label, remaining = math.max(0, r.finish - t), total = math.max(1, r.finish - r.created),
                customer = c and c.name or nil, customerCid = c and c.cid or nil, results = results,
            }
        end
    end

    local worn = {}
    for _, s in ipairs(wornSerials(Player)) do worn[s] = true end

    local pieces = {}
    local all = {}
    for _, it in ipairs(Player.PlayerData.items or {}) do all[#all + 1] = it end
    for _, e in ipairs(pouchOf(Player)) do all[#all + 1] = e end   -- pieces in the pouch too (they are worn)
    for _, it in ipairs(all) do
        local kind = kindByItem[it.name]
        local serial = kind and type(it.info) == 'table' and it.info.serial
        local rec = serial and getRecord(serial)
        if rec then
            local g = rec.gem and Config.Gems[rec.gem]
            pieces[#pieces + 1] = {
                serial = serial, kind = kind, kindLabel = Config.Kinds[kind].label, icon = Config.Kinds[kind].icon,
                metal = Config.Metals[rec.metal].label, metalColor = Config.Metals[rec.metal].color,
                gem = g and g.label or nil, gemColor = g and g.color or nil,
                appraised = rec.appraised, grade = rec.appraised and rec.grade or nil,
                traits = rec.appraised and traitList(rec) or nil,
                cond = math.floor(rec.cond + 0.5), worn = worn[serial] or false, customer = rec.customer,
            }
        end
    end

    return {
        jobs = jobs, pieces = pieces, counts = tally(Player),
        prices = priceTable(jobName(Player)), times = timesTable(jobName(Player)), boss = bossHere(src, Player),
        discounts = isBoss(Player) and discountsFor(jobName(Player)) or {},
        ranks = (Config.Hire.Enabled and isBoss(Player)) and hireRanks(jobName(Player)) or nil,
        jobLabel = (Player.PlayerData.job or {}).label or jobName(Player),
        money = { cash = Player.PlayerData.money.cash or 0, bank = Player.PlayerData.money.bank or 0 },
    }
end

local function guard(src, cb, bossMenu)
    if busy[src] then cb({ ok = false, error = 'One moment...' }) return false end
    if uiMode[src] == 'boss' and not bossMenu then cb({ ok = false, error = 'This is the boss menu. Use a bench to craft.' }) return false end
    if not KV.Functions.GetPlayer(src) then cb({ ok = false, error = 'Your character is not ready yet.' }) return false end
    local ok, why = stationAccess(src)
    if not ok then cb({ ok = false, error = why }) return false end
    return true
end

KV.Functions.CreateCallback('kv-jewelry:open', function(src, cb, data)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb({ ok = false, error = 'Your character is not ready yet.' }) end
    local mode = type(data) == 'table' and data.boss and 'boss' or 'bench'
    local ok, why = stationAccess(src, mode)
    if not ok then return cb({ ok = false, error = why }) end
    if mode == 'boss' and not isBoss(Player) then return cb({ ok = false, error = 'Only the boss can use the boss menu.' }) end
    uiMode[src] = mode
    cb({ ok = true, cfg = uiConfig(), data = snapshot(src), bossOnly = mode == 'boss' })
end)

KV.Functions.CreateCallback('kv-jewelry:refresh', function(src, cb)
    if not guard(src, cb) then return end
    cb({ ok = true, data = snapshot(src) })
end)

-- boss menu: save the crafting / appraisal / repair times (minutes) of the boss's own job, per kind of piece
KV.Functions.CreateCallback('kv-jewelry:setTimes', function(src, cb, data)
    if not guard(src, cb, true) then return end
    local Player = KV.Functions.GetPlayer(src)
    if not bossHere(src, Player) then return cb({ ok = false, error = 'Only the boss can change the times, from the boss menu.' }) end
    local sent = type(data) == 'table' and type(data.times) == 'table' and data.times or {}
    local lo, hi = math.max(1, math.floor(tonumber(Config.Times and Config.Times.Min) or 1)), math.floor(tonumber(Config.Times and Config.Times.Max) or 720)
    local job, writes = jobName(Player), {}
    for _, pair in ipairs({ { 'craft', 'ctime' }, { 'appraise', 'atime' }, { 'repair', 'rtime' } }) do
        local row = type(sent[pair[1]]) == 'table' and sent[pair[1]] or {}
        for _, kind in ipairs(Config.KindOrder) do
            if row[kind] ~= nil then
                local v = tonumber(row[kind])
                if not v or v ~= v then return cb({ ok = false, error = 'Times have to be numbers of minutes.' }) end
                v = math.floor(v + 0.5)
                if v < lo or v > hi then return cb({ ok = false, error = ('Times have to be between %d and %d minutes.'):format(lo, hi) }) end
                writes[#writes + 1] = { pair[2], kind, v }
            end
        end
    end
    for _, w in ipairs(writes) do
        MySQL.query.await('INSERT INTO kv_jewelry_prices (job, service, kind, price) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE price = VALUES(price)',
            { job, w[1], w[2], w[3] })
        prices[job] = prices[job] or {}
        prices[job][w[1]] = prices[job][w[1]] or {}
        prices[job][w[1]][w[2]] = w[3]
    end
    cb({ ok = true, message = 'Times saved. They apply to new orders.', data = snapshot(src) })
end)

-- boss menu: save the prices of the boss's own job
KV.Functions.CreateCallback('kv-jewelry:setPrices', function(src, cb, data)
    if not guard(src, cb, true) then return end
    local Player = KV.Functions.GetPlayer(src)
    if not bossHere(src, Player) then return cb({ ok = false, error = 'Only the boss can change the prices, from the boss menu.' }) end
    local sent = type(data) == 'table' and type(data.prices) == 'table' and data.prices or {}
    local job, writes = jobName(Player), {}
    for _, service in ipairs(SERVICES) do
        local row = type(sent[service]) == 'table' and sent[service] or {}
        for _, kind in ipairs(Config.KindOrder) do
            if row[kind] ~= nil then
                local v = tonumber(row[kind])
                if not v or v ~= v then return cb({ ok = false, error = 'Prices have to be numbers.' }) end
                v = math.floor(v + 0.5)
                if v < 0 or v > Config.Prices.Max then
                    return cb({ ok = false, error = ('Prices have to be between %s and %s.'):format(money(0), money(Config.Prices.Max)) })
                end
                writes[#writes + 1] = { service, kind, v }
            end
        end
    end
    do
        local row = type(sent.gem) == 'table' and sent.gem or {}
        for _, gemId in ipairs(Config.GemOrder) do
            if row[gemId] ~= nil then
                local v = tonumber(row[gemId])
                if not v or v ~= v then return cb({ ok = false, error = 'Prices have to be numbers.' }) end
                v = math.floor(v + 0.5)
                if v < 0 or v > Config.Prices.Max then
                    return cb({ ok = false, error = ('Prices have to be between %s and %s.'):format(money(0), money(Config.Prices.Max)) })
                end
                writes[#writes + 1] = { 'gem', gemId, v }
            end
        end
    end
    for _, w in ipairs(writes) do
        MySQL.query.await('INSERT INTO kv_jewelry_prices (job, service, kind, price) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE price = VALUES(price)',
            { job, w[1], w[2], w[3] })
        prices[job] = prices[job] or {}
        prices[job][w[1]] = prices[job][w[1]] or {}
        prices[job][w[1]][w[2]] = w[3]
    end
    cb({ ok = true, message = 'Prices saved.', data = snapshot(src) })
end)

-- Orders belong to the job (shop) they were started under: payload.job. A Vankov order never shows for Moreo staff and vice versa.
-- Orders also carry the shop (payload.shop) whose bench made them: they only show / collect at that bench.
-- Orders from an old version with no job tag show for nobody until an admin assigns them with /jewelryorders.
local function countJobs(citizenid, job)
    local n = 0
    for _, r in ipairs(MySQL.query.await('SELECT payload FROM kv_jewelry_jobs WHERE citizenid = ?', { citizenid }) or {}) do
        local okp, payload = pcall(json.decode, r.payload or '{}')
        local oj = okp and type(payload) == 'table' and payload.job or nil
        if not job or oj == job then n = n + 1 end
    end
    return n
end

local function takeMaterials(Player, needs)
    local counts, missing = tally(Player), {}
    for item, amount in pairs(needs) do
        local have = counts[item] or 0
        if have < amount then
            missing[#missing + 1] = ('%dx %s'):format(amount - have, Config.Items[item] and Config.Items[item].label or item)
        end
    end
    if #missing > 0 then
        table.sort(missing)
        return false, 'You are missing ' .. table.concat(missing, ', ') .. '.'
    end
    for item, amount in pairs(needs) do
        if not Player.Functions.RemoveItem(item, amount) then return false, 'Could not take the materials.' end
    end
    return true
end

-- shows the staff member who the ID belongs to before they start anything
KV.Functions.CreateCallback('kv-jewelry:customer', function(src, cb, data)
    if not KV.Functions.GetPlayer(src) then return cb({ ok = false, error = 'Your character is not ready yet.' }) end
    if not (stationAccess(src) or (tillAccess and tillAccess(src))) then return cb({ ok = false, error = 'You are too far from the bench.' }) end
    local c, err = resolveCustomer(type(data) == 'table' and data.id)
    if not c then return cb({ ok = false, error = err or 'Type the ID of the person this is for.' }) end
    cb({ ok = true, name = c.name, cid = c.cid })
end)

KV.Functions.CreateCallback('kv-jewelry:craft', function(src, cb, data)
    if not guard(src, cb) then return end
    busy[src] = true
    local ok, err = pcall(function()
        data = type(data) == 'table' and data or {}
        local kind, metalId = tostring(data.kind), tostring(data.metal)
        local gemId = data.gem and data.gem ~= '' and tostring(data.gem) or nil
        if not Config.Kinds[kind] or not Config.Metals[metalId] or (gemId and not Config.Gems[gemId]) then
            return cb({ ok = false, error = 'Pick a kind, a metal and (optionally) a gem.' })
        end
        local Player = KV.Functions.GetPlayer(src)
        if countJobs(Player.PlayerData.citizenid, jobName(Player)) >= Config.MaxJobs then
            return cb({ ok = false, error = ('You already have %d jobs going. Collect one first.'):format(Config.MaxJobs) })
        end
        local customer, cerr = resolveCustomer(data.customer)
        if cerr then return cb({ ok = false, error = cerr }) end

        local needs = { [Config.Metals[metalId].item] = Config.Metals[metalId].amount[kind] or 1 }
        if gemId then needs[Config.Gems[gemId].item] = (needs[Config.Gems[gemId].item] or 0) + (Config.Gems[gemId].amount[kind] or 1) end
        local job = jobName(Player)
        local _, craftShop = stationAccess(src)
        local price = getPrice(job, 'craft', kind)
        -- the crafting itself can be prepaid at the till (the customer paid for this kind of piece): the voucher covers it
        local craftPrepaid = (customer and customer.cid) and (vouchersFor(job, customer.cid)['craft:' .. kind] or 0) > 0
        if craftPrepaid then price = 0 end
        -- the gem is an extra charge, unless the customer already paid for it at the till (prepaid gem)
        local gemPrepaid = false
        if gemId then
            local v = (customer and customer.cid) and vouchersFor(job, customer.cid)['gem:' .. gemId] or 0
            if v > 0 then gemPrepaid = true else price = price + getPrice(job, 'gem', gemId) end
        end
        if not Config.Prices.ChargeAtBench then price, gemPrepaid = 0, false end   -- charged at the till only
        local payer, perr = payerFor(src, Player, customer, price)
        if not payer then return cb({ ok = false, error = perr }) end
        local took, why = takeMaterials(Player, needs)
        if not took then return cb({ ok = false, error = why }) end
        if not takePayment(payer, Player, price, 'jewelry-craft') then
            local back = KV.Functions.GetPlayer(src)
            for item, amount in pairs(needs) do back.Functions.AddItem(item, amount) end   -- could not pay after all: materials back
            return cb({ ok = false, error = 'The payment did not go through.' })
        end
        if gemPrepaid then useVoucher(job, customer.cid, 'gem', gemId, 1) end
        if craftPrepaid then useVoucher(job, customer.cid, 'craft', kind, 1) end

        local minutes = minutesFor(kind, metalId, gemId, job)
        local label = ('%s %s%s'):format(Config.Metals[metalId].label, Config.Kinds[kind].label, gemId and (' · ' .. Config.Gems[gemId].label) or '')
        local t = os.time()
        MySQL.insert.await('INSERT INTO kv_jewelry_jobs (citizenid, kind, label, payload, finish, created) VALUES (?, ?, ?, ?, ?, ?)',
            { Player.PlayerData.citizenid, 'craft', label, json.encode({ kind = kind, metal = metalId, gem = gemId, customer = customer or nil, job = job, shop = craftShop and craftShop.id or nil }), t + minutes * 60, t })
        notify(src, ('Started crafting: %s (%d min)%s.%s'):format(label, minutes, customer and (' for ' .. customer.name) or '', price > 0 and (' Charged ' .. money(price) .. '.') or ''), 'success')
        cb({ ok = true, message = ('Started crafting %s. Ready in %d minutes.'):format(label, minutes), data = snapshot(src) })
    end)
    busy[src] = nil
    if not ok then print('^1[kv-jewelry] craft error: ' .. tostring(err)) cb({ ok = false, error = 'Something went wrong.' }) end
end)

-- ---------------------------------------------------------------------------------------------
-- Appraisal + repair stashes. "Appraise" / "Repair" at the bench opens a stash beside the inventory with Config.*.Slots boxes (5).
-- Pieces are dragged in; closing the inventory starts ONE order for everything in it (one timer, the fee / materials per piece).
-- Collecting the order from the Orders tab gives all of them back at once.
-- While a stash is open its pieces wait in the player's metadata (`jewelry_appraisal` / `jewelry_repair`), so a crash cannot lose them.
-- ---------------------------------------------------------------------------------------------
local STASH = {
    appraise = { meta = 'jewelry_appraisal' },
    repair   = { meta = 'jewelry_repair' },
}

local function stashSlots(mode)
    return math.max(1, math.floor(tonumber(mode == 'repair' and Config.Repair.Slots or Config.Appraisal.Slots) or 1))
end


local function stashList(Player, mode)
    local md = Player.PlayerData.metadata or {}
    local raw = type(md[STASH[mode].meta]) == 'table' and md[STASH[mode].meta] or {}
    local out = {}
    for _, e in ipairs(raw) do
        if type(e) == 'table' and tonumber(e.slot) and kindByItem[e.name] then
            out[#out + 1] = { slot = tonumber(e.slot), name = e.name, info = type(e.info) == 'table' and e.info or {} }
        end
    end
    return out
end

local function setStashList(src, mode, list)
    local Player = KV.Functions.GetPlayer(src)
    if Player then Player.Functions.SetMetaData(STASH[mode].meta, list) end
end

local function stashAt(list, slot)
    for i, e in ipairs(list) do
        if e.slot == slot then return e, i end
    end
end

-- can this piece go into that kind of stash?
local function canStash(mode, rec)
    if not rec then return false, 'That piece has no record.' end
    if mode == 'appraise' then
        if rec.appraised then return false, 'That piece has already been appraised.' end
    elseif rec.cond >= 99.5 then
        return false, 'That piece is already in perfect condition.'
    end
    return true
end

-- everything left in a stash goes back into the inventory (onlyMode = just that stash)
returnStash = function(src, onlyMode)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return true end
    local allOk = true
    for mode in pairs(STASH) do
        if not onlyMode or onlyMode == mode then
            local list = stashList(Player, mode)
            if #list > 0 then
                local keep = {}
                for _, e in ipairs(list) do
                    local P = KV.Functions.GetPlayer(src)
                    if not (P and P.Functions.AddItem(e.name, 1, nil, e.info)) then keep[#keep + 1] = e end
                end
                setStashList(src, mode, keep)
                if #keep > 0 then allOk = false end
            end
        end
    end
    if not allOk then notify(src, 'You have no room for the pieces in the stash. Make some room.', 'error') end
    return allOk
end

-- inventory slot -> stash slot (swaps with what is in there)
local function stashIn(src, mode, invSlot, toSlot)
    adoptAll(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local item = inventoryItemAt(Player, invSlot)
    if not item then return end
    if not kindByItem[item.name] then return notify(src, 'Only jewelry can go in the stash.', 'error') end
    local rec = type(item.info) == 'table' and getRecord(item.info.serial)
    local ok, why = canStash(mode, rec)
    if not ok then return notify(src, why, 'error') end

    local list = stashList(Player, mode)
    local existing = stashAt(list, toSlot)
    local name, info = item.name, copyInfo(item.info)
    if not Player.Functions.RemoveItem(name, 1, invSlot) then return end
    if existing then
        local back = KV.Functions.GetPlayer(src)
        if not back.Functions.AddItem(existing.name, 1, nil, existing.info) then
            back.Functions.AddItem(name, 1, nil, info)
            return notify(src, 'You have no room to swap those.', 'error')
        end
        existing.name, existing.info = name, info
    else
        list[#list + 1] = { slot = toSlot, name = name, info = info }
    end
    setStashList(src, mode, list)
end

-- stash slot -> back into the inventory
local function stashOut(src, mode, slot)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local list = stashList(Player, mode)
    local e, idx = stashAt(list, slot)
    if not e then return end
    if not Player.Functions.AddItem(e.name, 1, nil, e.info) then
        return notify(src, 'You cannot carry it. Make some room first.', 'error')
    end
    table.remove(list, idx)
    setStashList(src, mode, list)
end

-- stash slot -> another stash slot
local function stashWithin(src, mode, from, to)
    local Player = KV.Functions.GetPlayer(src)
    if not Player or from == to then return end
    local list = stashList(Player, mode)
    local a = stashAt(list, from)
    if not a then return end
    local b = stashAt(list, to)
    if b then a.slot, b.slot = to, from else a.slot = to end
    setStashList(src, mode, list)
end

RegisterNetEvent('kv-jewelry:server:stashMove', function(d)
    local src = source
    local session = stashing[src]
    if type(d) ~= 'table' or not session or not KV.Functions.GetPlayer(src) then return end
    if not stationAccess(src) then return notify(src, 'You are too far from the bench.', 'error') end
    local n = stashSlots(session.mode)
    local slot, toSlot = math.floor(tonumber(d.slot) or 0), math.floor(tonumber(d.toSlot) or 0)
    if d.from == 'inv' and d.to == 'panel' then
        if toSlot >= 1 and toSlot <= n then stashIn(src, session.mode, slot, toSlot) end
    elseif d.from == 'panel' and d.to == 'inv' then
        if slot >= 1 and slot <= n then stashOut(src, session.mode, slot) end
    elseif d.from == 'panel' and d.to == 'panel' then
        if slot >= 1 and slot <= n and toSlot >= 1 and toSlot <= n then stashWithin(src, session.mode, slot, toSlot) end
    end
    TriggerClientEvent('kv-inventory:client:sync', src)   -- puts the inventory grid back right if a move was refused
end)

-- the inventory was closed: everything in the stash goes to the workshop as ONE order and the timer starts
local function startBatch(src, session)
    local mode, customer = session.mode, session.customer
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local list = stashList(Player, mode)
    if #list == 0 then return end
    local verb = mode == 'repair' and 'Repair' or 'Appraise'

    local function refuse(msg)
        returnStash(src, mode)
        notify(src, msg, 'error')
    end

    -- pieces that can no longer be processed are handed back, the rest go in
    local pieces, rejected = {}, {}
    for _, e in ipairs(list) do
        local rec = e.info.serial and getRecord(e.info.serial)
        if rec and canStash(mode, rec) then
            pieces[#pieces + 1] = { serial = rec.serial, item = e.name, rec = rec }
        else
            rejected[#rejected + 1] = e
        end
    end
    local n = #pieces
    if n == 0 then return refuse('Nothing in the stash can be processed. The pieces were returned to you.') end

    local atBench, batchShop = stationAccess(src)
    if not atBench then return refuse('You moved away from the bench. The pieces were returned to you.') end
    if countJobs(Player.PlayerData.citizenid, jobName(Player)) >= Config.MaxJobs then
        return refuse(('You already have %d jobs going. Collect one first. The pieces were returned to you.'):format(Config.MaxJobs))
    end

    -- both services use the price the boss set for each kind of piece (see Config.Prices); the customer pays when staff typed an ID.
    -- repair also uses up the materials (a Polishing Cloth per piece) from the staff member.
    local fee, payer = 0, nil
    local job = jobName(Player)
    local service = mode == 'repair' and 'repair' or 'appraise'
    local vouch = (customer and customer.cid) and vouchersFor(job, customer.cid) or {}
    local usedV, prepaid = {}, 0
    for _, pc in ipairs(pieces) do
        local key = service .. ':' .. pc.rec.kind
        if (vouch[key] or 0) > 0 then   -- already paid at the till
            vouch[key] = vouch[key] - 1
            usedV[key] = (usedV[key] or 0) + 1
            prepaid = prepaid + 1
        else
            fee = fee + getPrice(job, service, pc.rec.kind)
        end
    end
    if not Config.Prices.ChargeAtBench then fee, usedV, prepaid = 0, {}, 0 end   -- charged at the till only
    local perr
    payer, perr = payerFor(src, Player, customer, fee)
    if not payer then return refuse(perr .. ' The pieces were returned to you.') end
    local needs
    if mode == 'repair' then
        needs = {}
        for mat, amount in pairs(Config.Repair.Materials) do needs[mat] = amount * n end
        local took, why = takeMaterials(Player, needs)
        if not took then return refuse(why .. ' It is needed for each piece. The pieces were returned to you.') end
    end
    if not takePayment(payer, Player, fee, 'jewelry-' .. service) then
        if needs then
            local back = KV.Functions.GetPlayer(src)
            for mat, amount in pairs(needs) do if back then back.Functions.AddItem(mat, amount) end end
        end
        return refuse('The payment did not go through. The pieces were returned to you.')
    end
    for key, q in pairs(usedV) do
        local svc, kind = key:match('^(%w+):(%w+)$')
        if svc then useVoucher(job, customer.cid, svc, kind, q) end
    end

    local payloadPieces = {}
    for _, pc in ipairs(pieces) do payloadPieces[#payloadPieces + 1] = { serial = pc.serial, item = pc.item } end
    local t = os.time()
    -- the boss sets an appraisal / repair time per kind of piece: the batch is ready when the slowest piece is
    local minutes = 1
    for _, pc in ipairs(pieces) do minutes = math.max(minutes, getTime(job, mode == 'repair' and 'rtime' or 'atime', pc.rec.kind)) end
    local label = n == 1 and ('%s: %s'):format(verb, pieceName(pieces[1].rec)) or ('%s x%d'):format(verb, n)
    MySQL.insert.await('INSERT INTO kv_jewelry_jobs (citizenid, kind, label, payload, finish, created) VALUES (?, ?, ?, ?, ?, ?)',
        { Player.PlayerData.citizenid, mode, label, json.encode({ pieces = payloadPieces, customer = customer or nil, job = job, shop = batchShop and batchShop.id or nil }), t + minutes * 60, t })

    setStashList(src, mode, rejected)
    if #rejected > 0 then returnStash(src, mode) end
    notify(src, ('%s started: %d piece%s (%d min)%s.%s Collect them all from the Orders tab.'):format(
        mode == 'repair' and 'Repair' or 'Appraisal', n, n == 1 and '' or 's', minutes, customer and (' for ' .. customer.name) or '',
        (fee > 0 and (' Charged ' .. money(fee) .. '.') or '') .. (prepaid > 0 and (' ' .. prepaid .. ' prepaid at the till.') or '')), 'success')
end

RegisterNetEvent('kv-jewelry:server:stashClosed', function()
    local src = source
    local session = stashing[src]
    if not session then return end
    stashing[src] = nil
    if busy[src] then return end
    busy[src] = true
    local ok, err = pcall(startBatch, src, session)
    busy[src] = nil
    if not ok then print('^1[kv-jewelry] stash error: ' .. tostring(err)) returnStash(src, session.mode) end
end)

-- "Appraise" / "Repair" clicked at the bench: checks everything up front, then the client closes the bench and opens the stash
local function registerOpen(name, mode)
    KV.Functions.CreateCallback(name, function(src, cb, data)
        if not guard(src, cb) then return end
        local Player = KV.Functions.GetPlayer(src)
        if countJobs(Player.PlayerData.citizenid, jobName(Player)) >= Config.MaxJobs then
            return cb({ ok = false, error = ('You already have %d jobs going. Collect one first.'):format(Config.MaxJobs) })
        end
        if mode == 'repair' then
            local counts = tally(Player)
            for mat, amount in pairs(Config.Repair.Materials) do
                if (counts[mat] or 0) < amount then
                    return cb({ ok = false, error = ('You need %dx %s per piece.'):format(amount, Config.Items[mat] and Config.Items[mat].label or mat) })
                end
            end
        end
        local customer, cerr = resolveCustomer(type(data) == 'table' and data.customer)
        if cerr then return cb({ ok = false, error = cerr }) end
        returnStash(src)    -- anything left over from an earlier stash goes back first
        adoptAll(src)
        stashing[src] = { mode = mode, customer = customer or nil }
        cb({ ok = true })
    end)
end
registerOpen('kv-jewelry:appraise', 'appraise')
registerOpen('kv-jewelry:repair', 'repair')

KV.Functions.CreateCallback('kv-jewelry:collect', function(src, cb, data)
    if not guard(src, cb) then return end
    busy[src] = true
    local ok, err = pcall(function()
        local id = tonumber(type(data) == 'table' and data.id)
        local Player = KV.Functions.GetPlayer(src)
        local job = id and MySQL.single.await('SELECT * FROM kv_jewelry_jobs WHERE id = ? AND citizenid = ?', { id, Player.PlayerData.citizenid })
        if not job then return cb({ ok = false, error = 'That order no longer exists.' }) end
        if job.finish > os.time() then return cb({ ok = false, error = 'It is not finished yet.' }) end
        local payload = json.decode(job.payload) or {}
        if payload.job ~= jobName(Player) then
            return cb({ ok = false, error = 'That order belongs to another shop.' })
        end
        local _, collectShop = stationAccess(src)
        if payload.shop and (not collectShop or collectShop.id ~= payload.shop) then
            return cb({ ok = false, error = 'That order belongs to another shop.' })
        end

        if job.kind == 'craft' then
            local kind, metalId, gemId = payload.kind, payload.metal, payload.gem
            if not (Config.Kinds[kind] and Config.Metals[metalId]) then return cb({ ok = false, error = 'This order can no longer be made.' }) end
            local rec = createRecord(kind, metalId, gemId, Player.PlayerData.citizenid, nil, payload.customer)
            if not Player.Functions.AddItem(Config.PieceItem(kind, metalId, gemId), 1, nil, buildInfo(rec)) then
                MySQL.update.await('DELETE FROM kv_jewelry WHERE serial = ?', { rec.serial })
                records[rec.serial] = nil
                return cb({ ok = false, error = 'You cannot carry it. Make some room first.' })
            end
            MySQL.update.await('DELETE FROM kv_jewelry_jobs WHERE id = ?', { id })
            notify(src, (Config.AlwaysAppraised and 'You collected: %s. It is already appraised.' or 'You collected: %s. Appraise it to find out what it can do.'):format(job.label), 'success')
            cb({ ok = true, message = ('Collected: %s'):format(job.label), data = snapshot(src) })
        elseif job.kind == 'appraise' or job.kind == 'repair' then
            -- a batch: every piece is given back (appraised / repaired) in one go. Pieces that do not fit stay in the order.
            local pieces = payload.pieces
            if type(pieces) ~= 'table' then pieces = payload.serial and { { serial = payload.serial, item = payload.item } } or {} end
            local remaining, summary = {}, {}
            for _, pc in ipairs(pieces) do
                local rec = getRecord(pc.serial)
                local name = pc.item
                if rec and kindByItem[name] then
                    local fresh = {}
                    for k, v in pairs(rec) do fresh[k] = v end
                    applyCustomer(fresh, payload.customer)
                    if job.kind == 'appraise' then
                        if not rec.appraised then
                            local okRoll = type(pc.roll) == 'table' and pc.roll.grade and type(pc.roll.traits) == 'table'
                            if okRoll then for k in pairs(pc.roll.traits) do if k ~= '_v' and not Config.Traits[k] then okRoll = false break end end end
                            if okRoll then
                                fresh.grade, fresh.traits = pc.roll.grade, pc.roll.traits   -- the result already shown in the Orders tab
                            else
                                fresh.grade, fresh.traits = roll(rec.kind, rec.metal, rec.gem)
                            end
                            fresh.appraised = true
                        end
                    else
                        fresh.cond = 100
                    end
                    local P = KV.Functions.GetPlayer(src)
                    -- the roll is only saved once the piece is in the inventory, so a full bag cannot be used to reroll
                    if P.Functions.AddItem(name, 1, nil, buildInfo(fresh)) then
                        if job.kind == 'appraise' then rec.grade, rec.traits, rec.appraised = fresh.grade, fresh.traits, true else rec.cond = 100 end
                        applyCustomer(rec, payload.customer)
                        saveRecord(rec)
                        summary[#summary + 1] = job.kind == 'appraise' and ('%s (%s)'):format(pieceName(rec), rec.grade) or pieceName(rec)
                    else
                        remaining[#remaining + 1] = pc
                    end
                end
            end
            if #summary == 0 and #remaining > 0 then return cb({ ok = false, error = 'You cannot carry it. Make some room first.' }) end
            if #remaining == 0 then
                MySQL.update.await('DELETE FROM kv_jewelry_jobs WHERE id = ?', { id })
            else
                payload.pieces, payload.serial, payload.item = remaining, nil, nil
                MySQL.update.await('UPDATE kv_jewelry_jobs SET payload = ?, notified = 1 WHERE id = ?', { json.encode(payload), id })
            end
            local msg = ('%s %d: %s.'):format(job.kind == 'appraise' and 'Appraised' or 'Repaired', #summary, table.concat(summary, ', '))
            if #remaining > 0 then msg = msg .. (' %d more waiting. Make some room and collect again.'):format(#remaining) end
            notify(src, msg, #remaining > 0 and 'info' or 'success')
            cb({ ok = true, message = msg, data = snapshot(src) })
        else
            cb({ ok = false, error = 'That order can no longer be collected.' })
        end
    end)
    busy[src] = nil
    if not ok then print('^1[kv-jewelry] collect error: ' .. tostring(err)) cb({ ok = false, error = 'Something went wrong.' }) end
end)

-- ---------------------------------------------------------------------------------------------
-- Front desk stash (Config.Desk). Customers drop rings in, the shop's staff take them out. Kept in `kv_jewelry_desk`, so it survives
-- restarts. It opens beside the inventory like the pouch; while it is open every viewer is sent the new contents when anything moves.
-- ---------------------------------------------------------------------------------------------
local function shopById(id)
    for _, shop in ipairs(Config.Shops) do
        if shop.id == id then return shop end
    end
end

local function deskSlotCount(shop) return math.max(1, math.floor(tonumber(shop.deskSlots or Config.Desk.Slots) or 1)) end

-- the shop whose front desk the player is standing at
local function deskNear(src)
    local c = GetEntityCoords(GetPlayerPed(src))
    for _, shop in ipairs(Config.Shops) do
        for _, d in ipairs(shop.desks or {}) do
            if #(c - Config.Coords(d)) <= Config.Desk.Radius + 4.0 then return shop end
        end
    end
end

local function deskEntries(shopId)
    local out = {}
    for _, r in ipairs(MySQL.query.await('SELECT id, slot, name, info, owner_cid, owner_name FROM kv_jewelry_desk WHERE shop = ? ORDER BY slot', { shopId }) or {}) do
        local ok, info = pcall(json.decode, r.info or '{}')
        out[#out + 1] = { id = r.id, slot = r.slot, name = r.name, info = ok and type(info) == 'table' and info or {}, ownerCid = r.owner_cid, owner = r.owner_name }
    end
    return out
end

local function clientEntries(list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = { slot = e.slot, name = e.name, info = e.info, owner = e.owner } end
    return out
end

local function broadcastDesk(shopId)
    local list = clientEntries(deskEntries(shopId))
    for src, id in pairs(desking) do
        if id == shopId then TriggerClientEvent('kv-jewelry:client:deskUpdate', src, list) end
    end
end

-- staff of THIS shop (a shop with no `jobs` has no staff, so there everybody is a customer)
local function isStaff(Player, shop)
    if type(shop.jobs) ~= 'table' or #shop.jobs == 0 then return false end
    return (jobAllowed(Player, shop)) == true
end

-- customers may take back what they dropped off, and pieces the staff tagged for them
local function isOwner(Player, e)
    local cid = Player.PlayerData.citizenid
    if e.ownerCid == cid then return true end
    local rec = e.info.serial and getRecord(e.info.serial)
    return rec ~= nil and rec.customerCid == cid
end

KV.Functions.CreateCallback('kv-jewelry:desk:open', function(src, cb)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb({ ok = false, error = 'Your character is not ready yet.' }) end
    local shop = deskNear(src)
    if not shop then return cb({ ok = false, error = 'You are too far from the front desk.' }) end
    adoptAll(src)
    desking[src] = shop.id
    cb({ ok = true, title = Config.Desk.Title, slots = deskSlotCount(shop), staff = isStaff(Player, shop), entries = clientEntries(deskEntries(shop.id)) })
end)

local function deskMove(src, shop, d)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local n = deskSlotCount(shop)
    local slot, toSlot = math.floor(tonumber(d.slot) or 0), math.floor(tonumber(d.toSlot) or 0)
    local rows, bySlot = deskEntries(shop.id), {}
    for _, e in ipairs(rows) do bySlot[e.slot] = e end
    local staff = isStaff(Player, shop)

    if d.from == 'inv' and d.to == 'panel' then
        adoptAll(src)
        Player = KV.Functions.GetPlayer(src)
        local item = inventoryItemAt(Player, slot)
        if not item then return end
        if not kindByItem[item.name] then return notify(src, 'Only jewelry can go in the front desk stash.', 'error') end
        local cid = Player.PlayerData.citizenid
        if (Config.Desk.MaxPerPlayer or 0) > 0 then
            local mine = 0
            for _, e in ipairs(rows) do if e.ownerCid == cid then mine = mine + 1 end end
            if mine >= Config.Desk.MaxPerPlayer then
                return notify(src, ('You already have %d pieces at the desk. Take one back first.'):format(mine), 'error')
            end
        end
        local target = (toSlot >= 1 and toSlot <= n and not bySlot[toSlot]) and toSlot or nil   -- the slot you dropped on, else the first free one
        if not target then
            for i = 1, n do
                if not bySlot[i] then target = i break end
            end
        end
        if not target then return notify(src, 'The front desk stash is full.', 'error') end
        local name, info = item.name, copyInfo(item.info)
        if not Player.Functions.RemoveItem(name, 1, slot) then return end
        local okq, id = pcall(function()
            return MySQL.insert.await('INSERT INTO kv_jewelry_desk (shop, slot, name, info, owner_cid, owner_name, created) VALUES (?, ?, ?, ?, ?, ?, ?)',
                { shop.id, target, name, json.encode(info), cid, personName(Player, src), os.time() })
        end)
        if not okq or not id then
            local back = KV.Functions.GetPlayer(src)
            if back then back.Functions.AddItem(name, 1, nil, info) end
            return notify(src, 'Could not put that in the desk stash. Try again.', 'error')
        end

    elseif d.from == 'panel' and d.to == 'inv' then
        local e = bySlot[slot]
        if not e then return end
        if not (staff or isOwner(Player, e)) then return notify(src, 'That piece is not yours. Ask the staff.', 'error') end
        local rec = e.info.serial and getRecord(e.info.serial)
        if not Player.Functions.AddItem(e.name, 1, nil, rec and buildInfo(rec) or e.info) then
            return notify(src, 'You cannot carry it. Make some room first.', 'error')
        end
        MySQL.update.await('DELETE FROM kv_jewelry_desk WHERE id = ?', { e.id })

    elseif d.from == 'panel' and d.to == 'panel' then
        local e = bySlot[slot]
        if not e or toSlot < 1 or toSlot > n or bySlot[toSlot] or slot == toSlot then return end
        if not (staff or isOwner(Player, e)) then return notify(src, 'That piece is not yours.', 'error') end
        MySQL.update.await('UPDATE kv_jewelry_desk SET slot = ? WHERE id = ?', { toSlot, e.id })
    end
end

RegisterNetEvent('kv-jewelry:server:deskMove', function(d)
    local src = source
    local shop = desking[src] and shopById(desking[src])
    if type(d) ~= 'table' or not shop or not KV.Functions.GetPlayer(src) then return end
    if deskNear(src) ~= shop then return notify(src, 'You are too far from the front desk.', 'error') end
    if deskBusy[shop.id] then
        TriggerClientEvent('kv-inventory:client:sync', src)
        return notify(src, 'One moment...', 'info')
    end
    deskBusy[shop.id] = true
    local ok, err = pcall(deskMove, src, shop, d)
    deskBusy[shop.id] = nil
    if not ok then print('^1[kv-jewelry] desk error: ' .. tostring(err)) end
    broadcastDesk(shop.id)
    TriggerClientEvent('kv-inventory:client:sync', src)   -- puts the inventory grid back right if a move was refused
end)

RegisterNetEvent('kv-jewelry:server:deskClosed', function()
    desking[source] = nil
end)

-- "your order is ready" notifications
if Config.NotifyWhenReady then
    CreateThread(function()
        while true do
            Wait(30000)
            local rows = MySQL.query.await('SELECT id, citizenid, label, payload FROM kv_jewelry_jobs WHERE notified = 0 AND finish <= ?', { os.time() }) or {}
            for _, r in ipairs(rows) do
                local Player = KV.Functions.GetPlayerByCitizenId(r.citizenid)
                local okp, pl = pcall(json.decode, r.payload or '{}')
                local oj = okp and type(pl) == 'table' and pl.job or nil
                -- an order of another shop only pings when the player is back in that job
                if Player and oj and oj == ((Player.PlayerData.job or {}).name or '') then
                    notify(Player.PlayerData.source, ('Your jewelry order is ready to collect: %s'):format(r.label), 'success')
                    MySQL.update('UPDATE kv_jewelry_jobs SET notified = 1 WHERE id = ?', { r.id })
                end
            end
        end
    end)
end

-- ---------------------------------------------------------------------------------------------
-- Tills (staff) and pay orders (customer, at the front desk)
-- Staff open a till (kv-notify prompt, tablet animation), build an order (appraisals, repairs, a piece from their own inventory),
-- type the customer's player ID, optionally pick one of the boss's discounts, and send it. The customer gets a "Pay order" option
-- under "Open front desk" and pays it there. Appraisals / repairs become prepaid vouchers (see vouchersFor), a sold piece moves
-- from the staff member's inventory to the customer's, and the money goes to the staff member's bank (Config.Prices.PayStaff).
-- ---------------------------------------------------------------------------------------------
local orders = {}       -- [customer src] = order
local nextOrderId = 0

tillAccess = function(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return false, 'Your character is not ready yet.' end
    local c = GetEntityCoords(GetPlayerPed(src))
    local why
    for _, shop in ipairs(Config.Shops) do
        for _, t in ipairs(type(shop.jobs) == 'table' and #shop.jobs > 0 and shop.tills or {}) do   -- tills are staff only, so the shop needs jobs
            if #(c - Config.Coords(t)) <= Config.Till.Radius + 6.0 then
                local ok, reason = jobAllowed(Player, shop)
                if ok then return true, shop end
                why = why or (reason and reason:gsub('bench', 'till')) or nil
            end
        end
    end
    return false, why or 'You are too far from the till.'
end

local function pieceReserved(serial)
    for _, o in pairs(orders) do
        for _, ln in ipairs(o.lines) do
            if ln.serial == serial then return true end
        end
    end
    return false
end

local function orderView(o)
    return {
        id = o.id, from = o.staffName, job = o.jobLabel, customer = o.customerName, lines = o.lines,
        subtotal = o.subtotal, discount = o.discount, total = o.total, remaining = math.max(0, o.expires - os.time()),
    }
end

-- ends an order. why = 'paid' | 'declined' | 'cancelled' | 'expired'
local function clearOrder(customerSrc, why)
    local o = orders[customerSrc]
    if not o then return end
    orders[customerSrc] = nil
    TriggerClientEvent('kv-jewelry:client:order', customerSrc, nil)
    if why == 'paid' then return end
    local texts = {
        declined  = { staff = '%s declined the payment request.', cust = nil },
        cancelled = { staff = nil, cust = 'The payment request was cancelled.' },
        expired   = { staff = 'The payment request for %s ran out.', cust = 'The payment request ran out.' },
    }
    local t = texts[why] or {}
    if t.staff and KV.Functions.GetPlayer(o.staffSrc) then notify(o.staffSrc, t.staff:format(o.customerName), 'info') end
    if t.cust and KV.Functions.GetPlayer(customerSrc) then notify(customerSrc, t.cust, 'info') end
end

dropOrders = function(src)
    orders[src] = nil
    for cs, o in pairs(orders) do
        if o.staffSrc == src then clearOrder(cs, 'cancelled') end
    end
end

CreateThread(function()
    while true do
        Wait(5000)
        local t = os.time()
        for cs, o in pairs(orders) do
            if o.expires <= t then clearOrder(cs, 'expired') end
        end
    end
end)

local function tillSnapshot(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return nil end
    adoptAll(src)
    Player = KV.Functions.GetPlayer(src)
    local job = jobName(Player)

    local pieces = {}
    for _, it in ipairs(Player.PlayerData.items or {}) do
        local serial = kindByItem[it.name] and type(it.info) == 'table' and it.info.serial
        local rec = serial and getRecord(serial)
        if rec and not pieceReserved(serial) then
            local g = rec.gem and Config.Gems[rec.gem]
            pieces[#pieces + 1] = {
                serial = serial, kind = rec.kind, icon = Config.Kinds[rec.kind].icon,
                label = pieceName(rec) .. (g and (' · ' .. g.label) or ''),
                metalColor = Config.Metals[rec.metal].color, gemColor = g and g.color or nil,
                price = salePrice(rec), grade = rec.appraised and rec.grade or nil,
            }
        end
    end

    local pending, t = {}, os.time()
    for _, o in pairs(orders) do
        if o.staffSrc == src then
            pending[#pending + 1] = { id = o.id, customer = o.customerName, total = o.total, remaining = math.max(0, o.expires - t) }
        end
    end
    table.sort(pending, function(a, b) return a.id < b.id end)

    return {
        jobs = {}, jobLabel = (Player.PlayerData.job or {}).label or job,
        money = { cash = Player.PlayerData.money.cash or 0, bank = Player.PlayerData.money.bank or 0 },
        prices = priceTable(job), discounts = discountsFor(job), pieces = pieces, pending = pending,
    }
end

local function tillGuard(src, cb)
    if busy[src] then cb({ ok = false, error = 'One moment...' }) return false end
    local ok, why = tillAccess(src)
    if not ok then cb({ ok = false, error = why }) return false end
    return true, why
end

KV.Functions.CreateCallback('kv-jewelry:till:open', function(src, cb)
    local ok, why = tillAccess(src)
    if not ok then return cb({ ok = false, error = why }) end
    cb({ ok = true, cfg = uiConfig(), data = tillSnapshot(src) })
end)

KV.Functions.CreateCallback('kv-jewelry:till:refresh', function(src, cb)
    if not tillGuard(src, cb) then return end
    cb({ ok = true, data = tillSnapshot(src) })
end)

KV.Functions.CreateCallback('kv-jewelry:till:send', function(src, cb, data)
    local okAccess, shop = tillGuard(src, cb)
    if not okAccess then return end
    busy[src] = true
    local ok, err = pcall(function()
        data = type(data) == 'table' and data or {}
        local function fail(msg) cb({ ok = false, error = msg }) end
        local Player = KV.Functions.GetPlayer(src)

        local customer = resolveCustomer(data.customer ~= nil and data.customer ~= '' and data.customer or nil)
        if not customer then return fail("Type the customer's ID first.") end
        if orders[customer.id] then return fail(customer.name .. ' already has an unpaid order.') end
        if #(shop.desks or {}) == 0 then return fail('This shop has no front desk set up, so customers cannot pay.') end
        local mine = 0
        for _, o in pairs(orders) do if o.staffSrc == src then mine = mine + 1 end end
        if mine >= Config.Till.MaxPending then return fail('You already have ' .. mine .. ' unpaid orders. Cancel one first.') end

        local job = jobName(Player)
        local lines, subtotal = {}, 0
        local svcSent = type(data.svc) == 'table' and data.svc or {}
        for _, svc in ipairs({ 'craft', 'appraise', 'repair' }) do
            local row = type(svcSent[svc]) == 'table' and svcSent[svc] or {}
            for _, kind in ipairs(Config.KindOrder) do
                local q = math.floor(tonumber(row[kind]) or 0)
                if q > 0 then
                    q = math.min(q, Config.Till.MaxQty)
                    local each = getPrice(job, svc, kind)
                    lines[#lines + 1] = {
                        svc = svc, kind = kind, qty = q, each = each, amount = each * q,
                        text = ('%s · %s'):format(svc == 'craft' and 'Crafting' or (svc == 'appraise' and 'Appraisal' or 'Repair'), Config.Kinds[kind].label),
                    }
                    subtotal = subtotal + each * q
                end
            end
        end

        local gemRow = type(svcSent.gem) == 'table' and svcSent.gem or {}
        for _, gemId in ipairs(Config.GemOrder) do
            local q = math.floor(tonumber(gemRow[gemId]) or 0)
            if q > 0 then
                q = math.min(q, Config.Till.MaxQty)
                local each = getPrice(job, 'gem', gemId)
                lines[#lines + 1] = {
                    svc = 'gem', kind = gemId, qty = q, each = each, amount = each * q,
                    text = ('Gem · %s'):format(Config.Gems[gemId].label),
                }
                subtotal = subtotal + each * q
            end
        end

        adoptAll(src)
        Player = KV.Functions.GetPlayer(src)
        local seen = {}
        for _, serial in ipairs(type(data.sales) == 'table' and data.sales or {}) do
            if type(serial) == 'string' and not seen[serial] then
                seen[serial] = true
                local item = findItem(Player, serial)
                local rec = item and getRecord(serial)
                if not rec then return fail('One of those pieces is not in your inventory any more.') end
                if pieceReserved(serial) then return fail('One of those pieces is already on an unpaid order.') end
                -- staff choose the selling price (whole number, 0 to Config.Sale.Max); no price sent = the suggested one
                local price = salePrice(rec)
                local sentPrice = type(data.salePrices) == 'table' and data.salePrices[serial]
                if sentPrice ~= nil then
                    local v = tonumber(sentPrice)
                    if not v or v ~= v or v < 0 or v > (Config.Sale.Max or 1000000) then
                        return fail(('Sell prices have to be between %s and %s.'):format(money(0), money(Config.Sale.Max or 1000000)))
                    end
                    price = math.floor(v + 0.5)
                end
                local g = rec.gem and Config.Gems[rec.gem]
                lines[#lines + 1] = { sale = true, serial = serial, kind = rec.kind, qty = 1, each = price, amount = price,
                    text = pieceName(rec) .. (g and (' · ' .. g.label) or '') }
                subtotal = subtotal + price
            end
        end
        if #lines == 0 then return fail('Add something to the order first.') end
        if #lines > Config.Till.MaxLines then return fail('That is too many lines for one order.') end

        local discount
        local did = tonumber(data.discount)
        if did then
            local d = findDiscount(job, did)
            if not d then return fail('That discount does not exist any more.') end
            discount = { id = d.id, label = d.label, percent = d.percent, amount = math.floor(subtotal * d.percent / 100 + 0.5) }
        end
        local total = math.max(0, subtotal - (discount and discount.amount or 0))

        nextOrderId = nextOrderId + 1
        local o = {
            id = nextOrderId, shopId = shop.id, job = job, jobLabel = (Player.PlayerData.job or {}).label or job,
            staffSrc = src, staffCid = Player.PlayerData.citizenid, staffName = personName(Player, src),
            customerCid = customer.cid, customerName = customer.name, lines = lines, subtotal = subtotal, discount = discount,
            total = total, expires = os.time() + Config.Till.OrderSeconds,
        }
        orders[customer.id] = o
        TriggerClientEvent('kv-jewelry:client:order', customer.id, { text = ('%s · from %s'):format(money(total), o.staffName), shop = shop.id })
        notify(customer.id, ('%s sent you a payment request for %s. Go to the front desk, press E and choose "%s".'):format(o.staffName, money(total), Config.Till.PayPrompt), 'info')
        cb({ ok = true, message = ('Order for %s sent to %s.'):format(money(total), customer.name), data = tillSnapshot(src) })
    end)
    busy[src] = nil
    if not ok then
        print('^1[kv-jewelry] till send error: ' .. tostring(err))
        cb({ ok = false, error = 'Something went wrong. Try again.' })
    end
end)

KV.Functions.CreateCallback('kv-jewelry:till:cancel', function(src, cb, data)
    if not tillGuard(src, cb) then return end
    local id = type(data) == 'table' and tonumber(data.id)
    for cs, o in pairs(orders) do
        if o.staffSrc == src and o.id == id then
            clearOrder(cs, 'cancelled')
            return cb({ ok = true, message = 'Order cancelled.', data = tillSnapshot(src) })
        end
    end
    cb({ ok = false, error = 'That order is already gone.', data = tillSnapshot(src) })
end)

-- customer, at the front desk
KV.Functions.CreateCallback('kv-jewelry:order:get', function(src, cb)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb({ ok = false, error = 'Your character is not ready yet.' }) end
    local o = orders[src]
    if o and o.expires <= os.time() then clearOrder(src, 'expired') o = nil end
    if not o then return cb({ ok = false, error = 'You have no payment request.' }) end
    local shop = deskNear(src)
    if not (shop and shop.id == o.shopId) then return cb({ ok = false, error = 'Go to the front desk to pay.' }) end
    cb({ ok = true, cfg = uiConfig(), data = {
        jobs = {}, order = orderView(o), money = { cash = Player.PlayerData.money.cash or 0, bank = Player.PlayerData.money.bank or 0 },
    } })
end)

KV.Functions.CreateCallback('kv-jewelry:order:decline', function(src, cb)
    if not orders[src] then return cb({ ok = true }) end
    clearOrder(src, 'declined')
    cb({ ok = true })
end)

KV.Functions.CreateCallback('kv-jewelry:order:pay', function(src, cb)
    if busy[src] then return cb({ ok = false, error = 'One moment...' }) end
    local o = orders[src]
    if o and o.expires <= os.time() then clearOrder(src, 'expired') o = nil end
    if not o then return cb({ ok = false, error = 'You have no payment request.' }) end
    local shop = deskNear(src)
    if not (shop and shop.id == o.shopId) then return cb({ ok = false, error = 'Go to the front desk to pay.' }) end
    local Customer = KV.Functions.GetPlayer(src)
    if not Customer or Customer.PlayerData.citizenid ~= o.customerCid then return cb({ ok = false, error = 'Your character is not ready yet.' }) end
    local Staff = KV.Functions.GetPlayer(o.staffSrc)
    if not Staff or Staff.PlayerData.citizenid ~= o.staffCid or jobName(Staff) ~= o.job then
        clearOrder(src, 'cancelled')
        return cb({ ok = false, error = 'The staff member is not available any more, so the order was cancelled.' })
    end
    if o.total > 0 and (Customer.PlayerData.money.cash or 0) < o.total and (Customer.PlayerData.money.bank or 0) < o.total then
        return cb({ ok = false, error = ('You cannot afford %s.'):format(money(o.total)) })
    end

    busy[src] = true
    local ok, err = pcall(function()
        -- 1. move the sold pieces (rolled back if anything fails)
        local moved = {}
        local function undo()
            for i = #moved, 1, -1 do
                local m = moved[i]
                local C, S = KV.Functions.GetPlayer(src), KV.Functions.GetPlayer(o.staffSrc)
                local it = C and findItem(C, m.serial)
                if it then C.Functions.RemoveItem(m.name, 1, it.slot) end
                if S then S.Functions.AddItem(m.name, 1, nil, m.info) end
            end
        end
        for _, ln in ipairs(o.lines) do
            if ln.sale then
                local S = KV.Functions.GetPlayer(o.staffSrc)
                local item = S and findItem(S, ln.serial)
                if not item then
                    undo() clearOrder(src, 'cancelled')
                    return cb({ ok = false, error = 'A piece on the order is not available any more, so the order was cancelled.' })
                end
                local name, info = item.name, copyInfo(item.info)
                if not S.Functions.RemoveItem(name, 1, item.slot) then
                    undo() clearOrder(src, 'cancelled')
                    return cb({ ok = false, error = 'A piece on the order is not available any more, so the order was cancelled.' })
                end
                if not KV.Functions.GetPlayer(src).Functions.AddItem(name, 1, nil, info) then
                    KV.Functions.GetPlayer(o.staffSrc).Functions.AddItem(name, 1, nil, info)
                    undo()
                    return cb({ ok = false, error = 'You have no room for everything on the order. Make some space and try again.' })
                end
                moved[#moved + 1] = { name = name, info = info, serial = ln.serial }
            end
        end

        -- 2. the money (customer pays, the staff member gets it in the bank)
        if not takePayment(KV.Functions.GetPlayer(src), KV.Functions.GetPlayer(o.staffSrc), o.total, 'jewelry-till') then
            undo()
            return cb({ ok = false, error = 'The payment did not go through.' })
        end

        -- 3. appraisals / repairs become prepaid vouchers for the customer
        for _, ln in ipairs(o.lines) do
            if ln.svc then addVoucher(o.job, o.customerCid, ln.svc, ln.kind, ln.qty) end
        end

        clearOrder(src, 'paid')
        notify(o.staffSrc, ('%s paid %s.'):format(o.customerName, money(o.total)), 'success')
        local hasService = false
        for _, ln in ipairs(o.lines) do if ln.svc then hasService = true end end
        cb({ ok = true, message = (hasService and Config.Prices.ChargeAtBench) and ('Paid %s. Give your ID at the bench: what you paid for is prepaid.'):format(money(o.total))
            or ('Paid %s. Thank you!'):format(money(o.total)) })
    end)
    busy[src] = nil
    if not ok then
        print('^1[kv-jewelry] pay order error: ' .. tostring(err))
        cb({ ok = false, error = 'Something went wrong. Nothing was lost, try again.' })
    end
end)

-- boss menu: discounts staff can apply at the till
local function cleanLabel(raw)
    local l = tostring(raw or '')
    l = (l:gsub('[%c<>]', ''))
    l = (l:gsub('^%s+', ''))
    l = (l:gsub('%s+$', ''))
    return l
end

KV.Functions.CreateCallback('kv-jewelry:addDiscount', function(src, cb, data)
    if not guard(src, cb, true) then return end
    local Player = KV.Functions.GetPlayer(src)
    if not bossHere(src, Player) then return cb({ ok = false, error = 'Only the boss can make discounts, from the boss menu.' }) end
    data = type(data) == 'table' and data or {}
    local label = cleanLabel(data.label)
    if #label < 2 or #label > 24 then return cb({ ok = false, error = 'Give the discount a name of 2 to 24 characters.' }) end
    local percent = math.floor((tonumber(data.percent) or 0) + 0.5)
    if percent < 1 or percent > Config.Discounts.MaxPercent then
        return cb({ ok = false, error = ('A discount has to be between 1%% and %d%%.'):format(Config.Discounts.MaxPercent) })
    end
    local job = jobName(Player)
    local list = discounts[job] or {}
    if #list >= Config.Discounts.MaxPerJob then
        return cb({ ok = false, error = ('You can have up to %d discounts. Remove one first.'):format(Config.Discounts.MaxPerJob) })
    end
    local id = MySQL.insert.await('INSERT INTO kv_jewelry_discounts (job, label, percent) VALUES (?, ?, ?)', { job, label, percent })
    list[#list + 1] = { id = id, label = label, percent = percent }
    discounts[job] = list
    cb({ ok = true, message = 'Discount added.', data = snapshot(src) })
end)

KV.Functions.CreateCallback('kv-jewelry:removeDiscount', function(src, cb, data)
    if not guard(src, cb, true) then return end
    local Player = KV.Functions.GetPlayer(src)
    if not bossHere(src, Player) then return cb({ ok = false, error = 'Only the boss can remove discounts, from the boss menu.' }) end
    local id = type(data) == 'table' and tonumber(data.id)
    local job = jobName(Player)
    local list = discounts[job] or {}
    for i, d in ipairs(list) do
        if d.id == id then
            MySQL.query.await('DELETE FROM kv_jewelry_discounts WHERE id = ? AND job = ?', { id, job })
            table.remove(list, i)
            break
        end
    end
    cb({ ok = true, message = 'Discount removed.', data = snapshot(src) })
end)

-- ---------------------------------------------------------------------------------------------
-- Boss menu: hire people by ID and pick their rank. A boss can only hire into their OWN job (the job comes from the boss's character,
-- never from the client), only at the ranks of that job, and only people who are close, online and either jobless or already in the job.
-- ---------------------------------------------------------------------------------------------
local function isFreeJob(name)
    if name == nil or name == '' then return true end
    for _, n in ipairs(Config.Hire.FreeJobs or {}) do
        if n == name then return true end
    end
    return false
end

-- returns the target Player + info about their current job, or nil + why not
local function hireTarget(src, Player, raw)
    local id = math.floor(tonumber(raw) or 0)
    if id <= 0 then return nil, 'Type the ID of the person to hire.' end
    if id == src then return nil, 'You cannot change your own rank.' end
    local P = KV.Functions.GetPlayer(id)
    if not P then return nil, 'No player with that ID is online.' end
    local name = personName(P, id)
    local d = #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(GetPlayerPed(id)))
    if d > (Config.Hire.Radius or 10.0) then return nil, ('%s needs to be next to you.'):format(name) end

    local tj = P.PlayerData.job or {}
    local g = type(tj.grade) == 'table' and tj.grade or {}
    local info = { id = id, name = name, cid = P.PlayerData.citizenid, member = false, rank = nil }
    if tj.name == jobName(Player) then
        if (tj.isboss or g.isboss) and not Config.Hire.AllowBossRank then
            return nil, ('%s is a boss. Their rank cannot be changed from here.'):format(name)
        end
        info.member, info.rank = true, g.name
    elseif not (Config.Hire.TakeFromOtherJobs or isFreeJob(tj.name)) then
        return nil, ('%s already works as %s.'):format(name, tj.label or tj.name)
    end
    return P, info
end

-- shows the boss who the ID belongs to before they hire
KV.Functions.CreateCallback('kv-jewelry:hire:check', function(src, cb, data)
    if not guard(src, cb, true) then return end
    local Player = KV.Functions.GetPlayer(src)
    if not (Config.Hire.Enabled and bossHere(src, Player)) then return cb({ ok = false, error = 'Only the boss can hire people, from the boss menu.' }) end
    local P, info = hireTarget(src, Player, type(data) == 'table' and data.id)
    if not P then return cb({ ok = false, error = info }) end
    cb({ ok = true, name = info.name, cid = info.cid, member = info.member, rank = info.rank })
end)

KV.Functions.CreateCallback('kv-jewelry:hire', function(src, cb, data)
    if not guard(src, cb, true) then return end
    local Player = KV.Functions.GetPlayer(src)
    if not Config.Hire.Enabled then return cb({ ok = false, error = 'Hiring is turned off.' }) end
    if not bossHere(src, Player) then return cb({ ok = false, error = 'Only the boss can hire people, from the boss menu.' }) end
    data = type(data) == 'table' and data or {}
    local job = jobName(Player)
    local rank
    for _, r in ipairs(hireRanks(job)) do
        if r.key == tostring(data.grade) then rank = r end
    end
    if not rank then return cb({ ok = false, error = 'Pick a rank to hire them at.' }) end

    local P, info = hireTarget(src, Player, data.id)
    if not P then return cb({ ok = false, error = info }) end

    local okSet = pcall(function() P.Functions.SetJob(job, rank.key) end)
    local after = KV.Functions.GetPlayer(info.id)
    if not okSet or not after or (after.PlayerData.job or {}).name ~= job then
        return cb({ ok = false, error = 'Could not change their job. Nothing was changed.' })
    end

    local jobLabel = (Player.PlayerData.job or {}).label or job
    notify(info.id, info.member and ('You are now %s at %s.'):format(rank.name, jobLabel) or ('You were hired by %s as %s.'):format(jobLabel, rank.name), 'success')
    print(('[kv-jewelry] %s (%s) set %s (%s) to %s grade %s'):format(personName(Player, src), Player.PlayerData.citizenid, info.name, info.cid, job, rank.key))
    cb({ ok = true, message = info.member and ('%s is now %s.'):format(info.name, rank.name) or ('%s hired as %s.'):format(info.name, rank.name), data = snapshot(src) })
end)

-- /jewelryorders (admin): orders belong to ONE job. This lists every order with its job and moves one to another job.
--   /jewelryorders                   list all orders (id, owner, job, what)
--   /jewelryorders <orderId> <job>   give that order to a job (vankov, moreo ...)
RegisterCommand('jewelryorders', function(source, args)
    local function say(t) if source == 0 then print('[kv-jewelry] ' .. t) else notify(source, t, 'info') end end
    if source ~= 0 and not KV.Functions.HasPermission(source, 'admin') then return notify(source, 'You do not have permission to use this command.', 'error') end
    if args[1] and args[2] then
        local id, job = tonumber(args[1]), args[2]
        if not (id and Config.Jobs[job]) then return say('Usage: /jewelryorders <orderId> <job>  (job must be in Config.Jobs)') end
        local row = MySQL.single.await('SELECT payload FROM kv_jewelry_jobs WHERE id = ?', { id })
        if not row then return say('No such order.') end
        local ok, pl = pcall(json.decode, row.payload or '{}')
        pl = ok and type(pl) == 'table' and pl or {}
        pl.job = job
        MySQL.update.await('UPDATE kv_jewelry_jobs SET payload = ? WHERE id = ?', { json.encode(pl), id })
        return say(('Order %d now belongs to %s.'):format(id, job))
    end
    local rows = MySQL.query.await('SELECT id, citizenid, label, payload FROM kv_jewelry_jobs ORDER BY id') or {}
    if #rows == 0 then return say('No orders.') end
    for _, r in ipairs(rows) do
        local ok, pl = pcall(json.decode, r.payload or '{}')
        print(('[kv-jewelry] order %d | %s | job: %s | %s'):format(r.id, r.citizenid, ok and type(pl) == 'table' and pl.job or 'NONE', r.label))
    end
    say(('%d orders printed to the server console.'):format(#rows))
end, false)

-- /jewelrygive <id> <kind> [metal] [gem]  (admin) gives a ready made piece to test with; it comes appraised unless Config.AlwaysAppraised is false
RegisterCommand('jewelrygive', function(source, args)
    if source ~= 0 and not KV.Functions.HasPermission(source, 'admin') then
        return notify(source, 'You do not have permission to use this command.', 'error')
    end
    local target = tonumber(args[1]) or source
    local kind, metalId, gemId = args[2], args[3] or 'silver', args[4]
    if gemId == 'none' then gemId = nil end
    local Player = KV.Functions.GetPlayer(target)
    if not Player then return print('[kv-jewelry] player not found') end
    if not (Config.Kinds[kind or ''] and Config.Metals[metalId] and (not gemId or Config.Gems[gemId])) then
        local msg = 'Usage: /jewelrygive <id> <ring|engagement|wedding|necklace|bracelet|earrings> [rusty|silver|gold|platinum] [ruby|sapphire|emerald|diamond|none]'
        if source == 0 then print(msg) else notify(source, msg, 'error') end
        return
    end
    local rec = createRecord(kind, metalId, gemId, 'admin')
    if not Player.Functions.AddItem(Config.PieceItem(kind, metalId, gemId), 1, nil, buildInfo(rec)) then
        MySQL.update('DELETE FROM kv_jewelry WHERE serial = ?', { rec.serial })
        records[rec.serial] = nil
        return notify(source, 'Their inventory is full.', 'error')
    end
end, false)

-- ---------------------------------------------------------------------------------------------
-- /jewelrytest (admin): checks that the script works, hands out test materials, skips the timers
--   /jewelrytest              runs the self-test (config, database, items, jobs, rolls, wear maths). Cleans up after itself.
--   /jewelrytest kit [id]     gives materials + cash for crafting, appraising and repairing (default: yourself)
--   /jewelrytest finish [id]  makes that player's pending crafts / repairs ready to collect right now
--   /jewelrytest clear [id]   removes that player's pending crafts / repairs
-- ---------------------------------------------------------------------------------------------
local function isAdmin(source)
    return source == 0 or KV.Functions.HasPermission(source, 'admin')
end

local function reply(source, text, kind)
    if source == 0 then print(('[kv-jewelry] %s'):format(text)) else notify(source, text, kind) end
end

local function runSelfTest()
    local results = {}
    local function check(name, fn)
        local ok, res, detail = pcall(fn)
        local pass = ok and res == true
        results[#results + 1] = { name = name, pass = pass, detail = ok and detail or tostring(res) }
    end

    check('Database tables', function()
        local a = MySQL.scalar.await('SELECT COUNT(*) FROM kv_jewelry')
        local b = MySQL.scalar.await('SELECT COUNT(*) FROM kv_jewelry_jobs')
        return a ~= nil and b ~= nil, ('%s pieces, %s orders'):format(a, b)
    end)

    check('Config: kinds / metals / gems', function()
        for _, id in ipairs(Config.KindOrder) do
            local k = Config.Kinds[id]
            if not k or not k.item or not Config.Items[k.item] then return false, 'kind ' .. id .. ' has no item' end
            for _, t in ipairs(k.traits) do
                if not Config.Traits[t] then return false, ('kind %s uses unknown trait %s'):format(id, t) end
            end
            for _, m in ipairs(Config.MetalOrder) do
                if not (Config.Metals[m] and Config.Metals[m].amount[id]) then return false, ('metal %s has no amount for %s'):format(m, id) end
            end
            for _, g in ipairs(Config.GemOrder) do
                if not (Config.Gems[g] and Config.Gems[g].amount[id]) then return false, ('gem %s has no amount for %s'):format(g, id) end
            end
        end
        return true, ('%d kinds, %d metals, %d gems'):format(#Config.KindOrder, #Config.MetalOrder, #Config.GemOrder)
    end)

    check('Config: pouch slots', function()
        if POUCH_SLOTS < 1 then return false, 'the pouch has no slots' end
        return true, ('%d slots, any piece in any slot'):format(POUCH_SLOTS)
    end)

    check('Config: piece items', function()
        local n = 0
        for name, v in pairs(Config.PieceItems) do
            n = n + 1
            if not Config.Items[name] or kindByItem[name] ~= v.kind then return false, name .. ' is not set up' end
        end
        if Config.PieceItem('ring', 'gold') ~= 'jewelry_gold_ring' or Config.PieceItem('ring', 'gold', 'ruby') ~= 'jewelry_gold_ruby_ring' then
            return false, 'item name lookup is wrong'
        end
        return true, n .. ' piece items'
    end)

    check('Items registered with kv-core', function()
        local missing = {}
        for name in pairs(Config.Items) do
            local def = KV.Shared and KV.Shared.Items and KV.Shared.Items[name]
            if not def then missing[#missing + 1] = name end
        end
        table.sort(missing)
        return #missing == 0, #missing == 0 and 'all present' or ('missing: ' .. table.concat(missing, ', '))
    end)

    check('Jobs registered with kv-core', function()
        local missing = {}
        for name in pairs(Config.Jobs or {}) do
            local def = KV.Shared and KV.Shared.Jobs and KV.Shared.Jobs[name]
            if not def then missing[#missing + 1] = name end
        end
        table.sort(missing)
        return #missing == 0, #missing == 0 and 'all present' or ('missing: ' .. table.concat(missing, ', '))
    end)

    check('Shops config', function()
        if #Config.Shops == 0 then return false, 'Config.Shops is empty' end
        local seen, blips, benches, desks, jobShop = {}, 0, 0, 0, {}
        for _, shop in ipairs(Config.Shops) do
            if not shop.id or seen[shop.id] then return false, 'every shop needs its own unique id' end
            seen[shop.id] = true
            for _, j in ipairs(shop.jobs or {}) do
                if not (Config.Jobs and Config.Jobs[j]) then return false, ('shop %s needs job %s, which is not in Config.Jobs'):format(shop.id, j) end
                if jobShop[j] then return false, ('job %s is on two shops (%s and %s): every job must belong to ONE shop so shops stay separate'):format(j, jobShop[j], shop.id) end
                jobShop[j] = shop.id
            end
            for _, list in ipairs({ shop.blips or {}, shop.benches or {}, shop.desks or {}, shop.bosses or {} }) do
                for _, e in ipairs(list) do
                    local c = Config.Coords(e)
                    if type(c) ~= 'vector3' then return false, ('shop %s has an entry without coords'):format(shop.id) end
                    if c.x == 0.0 and c.y == 0.0 then return false, ('shop %s still has 0,0,0 coords'):format(shop.id) end
                end
            end
            if #(shop.benches or {}) == 0 then return false, ('shop %s has no bench'):format(shop.id) end
            blips, benches, desks = blips + #(shop.blips or {}), benches + #shop.benches, desks + #(shop.desks or {})
        end
        return true, ('%d shops, %d blips, %d benches, %d desks'):format(#Config.Shops, blips, benches, desks)
    end)

    check('Till config', function()
        local T, D, S = Config.Till, Config.Discounts, Config.Sale
        if not (T and D and S) then return false, 'Config.Till / Config.Discounts / Config.Sale is missing' end
        if (tonumber(T.OrderSeconds) or 0) < 10 or (tonumber(T.MaxQty) or 0) < 1 then return false, 'Config.Till.OrderSeconds / MaxQty look wrong' end
        for _, kind in ipairs(Config.KindOrder) do
            if type(S.Base[kind]) ~= 'number' then return false, 'Config.Sale.Base has no price for ' .. kind end
        end
        for _, m in ipairs(Config.MetalOrder) do if type(S.Metal[m]) ~= 'number' then return false, 'Config.Sale.Metal has no value for ' .. m end end
        for _, g in ipairs(Config.GemOrder) do if type(S.Gem[g]) ~= 'number' then return false, 'Config.Sale.Gem has no value for ' .. g end end
        local tills = 0
        for _, shop in ipairs(Config.Shops) do tills = tills + #(shop.tills or {}) end
        return true, ('%d till(s), up to %d discounts per job'):format(tills, D.MaxPerJob)
    end)

    check('Prices + front desk', function()
        for _, service in ipairs(SERVICES) do
            for _, kind in ipairs(Config.KindOrder) do
                local v = Config.Prices.Default[service] and Config.Prices.Default[service][kind]
                if type(v) ~= 'number' or v < 0 or v > Config.Prices.Max then return false, ('default %s price for %s is missing or out of range'):format(service, kind) end
            end
        end
        local d = MySQL.scalar.await('SELECT COUNT(*) FROM kv_jewelry_desk')
        local p = MySQL.scalar.await('SELECT COUNT(*) FROM kv_jewelry_prices')
        return d ~= nil and p ~= nil, ('%s desk pieces, %s saved prices'):format(d, p)
    end)

    check('Grades / traits config', function()
        for _, g in ipairs(Config.Grades) do
            if g.traits[1] > g.traits[2] or g.power[1] > g.power[2] then return false, g.name .. ' has min > max' end
        end
        for _, id in ipairs(Config.TraitOrder) do
            local t = Config.Traits[id]
            if not t or t.min > t.max or t.cap < t.min then return false, 'trait ' .. id .. ' is misconfigured' end
        end
        return true
    end)

    check('Appraisal rolls (500 per kind)', function()
        for _, kind in ipairs(Config.KindOrder) do
            for _ = 1, 500 do
                local grade, traits = roll(kind, 'platinum', 'diamond')
                if type(grade) ~= 'string' then return false, 'no grade for ' .. kind end
                for id, v in pairs(traits) do
                    if id ~= '_v' then
                        local def = Config.Traits[id]
                        local allowed = false
                        for _, t in ipairs(Config.Kinds[kind].traits) do if t == id then allowed = true end end
                        if not allowed then return false, ('%s rolled trait %s it should not have'):format(kind, id) end
                        if v < def.min - 0.05 or v > def.max + 0.05 then return false, ('%s %s rolled %.1f outside %s..%s'):format(kind, id, v, def.min, def.max) end
                    end
                end
            end
        end
        return true
    end)

    check('Better rings roll higher % (rusty < silver < gold < platinum)', function()
        local order, avgs = { 'rusty', 'silver', 'gold', 'platinum' }, {}
        for _, metal in ipairs(order) do
            if not Config.Metals[metal] then return false, 'metal ' .. metal .. ' is missing from Config.Metals' end
            local sum, n = 0, 0
            for _ = 1, 4000 do
                local _, traits = roll('ring', metal, nil)
                for id, v in pairs(traits) do
                    if id ~= '_v' then sum = sum + (v - Config.Traits[id].min) / (Config.Traits[id].max - Config.Traits[id].min) n = n + 1 end
                end
            end
            avgs[#avgs + 1] = n > 0 and sum / n or 0
        end
        for i = 2, #avgs do
            if avgs[i] <= avgs[i - 1] then return false, ('%s does not roll higher than %s'):format(order[i], order[i - 1]) end
        end
        return true, ('avg position in range: %.0f%% / %.0f%% / %.0f%% / %.0f%%'):format(avgs[1] * 100, avgs[2] * 100, avgs[3] * 100, avgs[4] * 100)
    end)

    check('Record create / appraise / save / delete', function()
        local rec = createRecord('ring', 'gold', 'ruby', 'selftest', nil, { id = 1, cid = 'SELFTEST', name = 'Test Customer' })
        local serial = rec.serial
        local fresh = getRecord(serial)
        if not fresh or (fresh.appraised ~= (Config.AlwaysAppraised and true or false)) then return false, 'new piece has the wrong appraisal state' end
        rec.grade, rec.traits = roll(rec.kind, rec.metal, rec.gem)
        rec.appraised, rec.cond = true, 42.5
        saveRecord(rec)
        records[serial] = nil                                  -- force a reload from the database
        local back = getRecord(serial)
        local good = back and back.appraised and back.grade == rec.grade and math.abs(back.cond - 42.5) < 0.01
            and back.customer == 'Test Customer' and back.customerCid == 'SELFTEST'
        MySQL.update.await('DELETE FROM kv_jewelry WHERE serial = ?', { serial })
        records[serial] = nil
        return good == true, good and ('saved and reloaded ' .. serial) or 'database round trip failed'
    end)

    check('Appraisal / repair stash config', function()
        if (tonumber(Config.Appraisal.Minutes) or 0) <= 0 then return false, 'Config.Appraisal.Minutes must be above 0' end
        if stashSlots('appraise') < 1 or stashSlots('repair') < 1 then return false, 'a stash needs at least 1 slot' end
        return true, ('appraise: %d slots, %s min / repair: %d slots, %s min, %s each'):format(
            stashSlots('appraise'), tostring(Config.Appraisal.Minutes),
            stashSlots('repair'), tostring(Config.RepairMinutes), money(getPrice('', 'repair', 'ring')))
    end)

    check('Order timers (insert / read / delete)', function()
        local t = os.time()
        local id = MySQL.insert.await('INSERT INTO kv_jewelry_jobs (citizenid, kind, label, payload, finish, created) VALUES (?, ?, ?, ?, ?, ?)',
            { 'SELFTEST', 'craft', 'Self-test', '{}', t + 60, t })
        local row = id and MySQL.single.await('SELECT * FROM kv_jewelry_jobs WHERE id = ?', { id })
        MySQL.update.await('DELETE FROM kv_jewelry_jobs WHERE citizenid = ?', { 'SELFTEST' })
        return row ~= nil and row.finish == t + 60
    end)

    check('Crafting time maths', function()
        local m = minutesFor('ring', 'platinum', 'diamond')
        local want = (Config.Kinds.ring.minutes or Config.CraftMinutes) + Config.Metals.platinum.extra + Config.Gems.diamond.extra
        return m == math.max(1, want), ('platinum + diamond ring = %d min'):format(m)
    end)

    check('Wear maths', function()
        if Config.Wear.PerHour <= 0 then return true, 'wear disabled' end
        local hoursToBreak = 100 / Config.Wear.PerHour
        return hoursToBreak > 0, ('a piece breaks after %.1f hours worn'):format(hoursToBreak)
    end)

    return results
end

local function printResults(results)
    local passed = 0
    for _, r in ipairs(results) do if r.pass then passed = passed + 1 end end
    print(('^5[kv-jewelry] self-test: %d/%d passed^7'):format(passed, #results))
    for _, r in ipairs(results) do
        print(('  %s %s%s'):format(r.pass and '^2[PASS]^7' or '^1[FAIL]^7', r.name, r.detail and (' - ' .. tostring(r.detail)) or ''))
    end
    return passed
end

RegisterCommand('jewelrytest', function(source, args)
    if not isAdmin(source) then return reply(source, 'You do not have permission to use this command.', 'error') end
    local sub = args[1] and args[1]:lower() or 'test'

    if sub == 'kit' or sub == 'finish' or sub == 'clear' then
        local target = tonumber(args[2]) or source
        local Player = target and KV.Functions.GetPlayer(target)
        if not Player then return reply(source, 'Player not found. Usage: /jewelrytest ' .. sub .. ' [id]', 'error') end

        if sub == 'kit' then
            local give = { polishing_cloth = 10 }
            for _, m in ipairs(Config.MetalOrder) do give[Config.Metals[m].item] = 6 end
            for _, g in ipairs(Config.GemOrder) do give[Config.Gems[g].item] = 4 end
            local failed = {}
            for item, amount in pairs(give) do
                if not Player.Functions.AddItem(item, amount) then failed[#failed + 1] = item end
            end
            local top = 0
            for _, kind in ipairs(Config.KindOrder) do top = math.max(top, getPrice('', 'craft', kind), getPrice('', 'appraise', kind), getPrice('', 'repair', kind)) end
            local fees = (top * 2) * 5
            Player.Functions.AddMoney('cash', fees, 'jewelry-test-kit')
            if #failed > 0 then
                table.sort(failed)
                return reply(source, 'Kit given, but no room for: ' .. table.concat(failed, ', '), 'error')
            end
            return reply(source, ('Test kit given: materials, gems, cloths and %s cash for fees.'):format(money(fees)), 'success')
        end

        local cid = Player.PlayerData.citizenid
        if sub == 'finish' then
            local n = MySQL.update.await('UPDATE kv_jewelry_jobs SET finish = ?, notified = 0 WHERE citizenid = ? AND finish > ?', { os.time() - 1, cid, os.time() }) or 0
            return reply(source, ('%d order(s) are ready to collect now. Open the bench > Orders.'):format(n), 'success')
        end
        local n = MySQL.update.await('DELETE FROM kv_jewelry_jobs WHERE citizenid = ?', { cid }) or 0
        return reply(source, ('Removed %d pending order(s).'):format(n), 'success')
    end

    if sub ~= 'test' then
        return reply(source, 'Usage: /jewelrytest [kit|finish|clear] [id]  (no argument = run the self-test)', 'error')
    end

    CreateThread(function()
        local results = runSelfTest()
        local passed = printResults(results)
        if source ~= 0 then
            local failed = {}
            for _, r in ipairs(results) do
                if not r.pass then failed[#failed + 1] = ('%s (%s)'):format(r.name, r.detail or 'failed') end
            end
            if #failed == 0 then
                notify(source, ('Self-test passed: %d/%d checks OK.'):format(passed, #results), 'success')
            else
                notify(source, ('Self-test: %d/%d passed. Failed: %s. Details in the server console.'):format(passed, #results, table.concat(failed, '; ')), 'error')
            end
        end
    end)
end, false)
