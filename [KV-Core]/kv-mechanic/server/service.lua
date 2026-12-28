-- kv-mechanic service system (server): condition per plate, wear from crashes, servicing with materials
local KV = exports['kv-core']:GetCoreObject()
local S = Config.Service

local condition = {}   -- [plate] = { [partId] = 0..100 }
local drivenBy = {}    -- [netId] = src who last drove it
local lastWear = {}    -- [src] = game timer
local pending = {}     -- [src] = service in progress
local busy = {}        -- [plate] = src servicing it

CreateThread(function()
    MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_mechanic_condition (plate VARCHAR(12) PRIMARY KEY, health FLOAT NOT NULL, updated INT NOT NULL)')
    MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_mechanic_parts (plate VARCHAR(12) PRIMARY KEY, data LONGTEXT NOT NULL, updated INT NOT NULL)')
    if S.ForgetDays > 0 then
        MySQL.query.await('DELETE FROM kv_mechanic_parts WHERE updated < ?', { os.time() - S.ForgetDays * 86400 })
        MySQL.query.await('DELETE FROM kv_mechanic_condition WHERE updated < ?', { os.time() - S.ForgetDays * 86400 })
    end
    -- keep every saved service condition in memory, so a restart (server or script) puts it back
    -- on a car the moment it spawns, without waiting for someone to drive it
    for _, row in ipairs(MySQL.query.await('SELECT plate, data FROM kv_mechanic_parts') or {}) do
        if condition[row.plate] == nil then
            local saved = json.decode(row.data) or {}
            local parts = {}
            for _, p in ipairs(S.Parts) do parts[p.id] = tonumber(saved[p.id]) or 100.0 end
            condition[row.plate] = parts
        end
    end
end)

local function normPlate(p) return (tostring(p or ''):upper():gsub('^%s+', ''):gsub('%s+$', '')):sub(1, 12) end
local function notify(src, text, kind) KV.Functions.Notify(src, text, kind or 'info', 6000) end

local function vehicleOf(netId)
    local veh = NetworkGetEntityFromNetworkId(tonumber(netId) or 0)
    if not veh or veh == 0 or not DoesEntityExist(veh) or GetEntityType(veh) ~= 2 then return nil end
    local plate = normPlate(GetVehicleNumberPlateText(veh))
    if plate == '' then return nil end
    return veh, plate
end

local function load(plate)
    if condition[plate] == nil then
        local raw = MySQL.scalar.await('SELECT data FROM kv_mechanic_parts WHERE plate = ?', { plate })
        local saved = raw and json.decode(raw) or {}
        -- cars worn before parts existed start every part at their old condition
        local old = not raw and tonumber(MySQL.scalar.await('SELECT health FROM kv_mechanic_condition WHERE plate = ?', { plate })) or nil
        if condition[plate] == nil then
            local parts = {}
            for _, p in ipairs(S.Parts) do parts[p.id] = tonumber(saved[p.id]) or old or 100.0 end
            condition[plate] = parts
        end
    end
    return condition[plate]
end

-- the worst part decides the HUD light and the engine cut outs
local function lowest(parts)
    local low = 100.0
    for _, p in ipairs(S.Parts) do low = math.min(low, parts[p.id] or 100.0) end
    return low
end

-- the HUD light and the engine cut outs read these state bags
local function publish(veh, parts)
    local health = lowest(parts)
    local state = Entity(veh).state
    state:set('kvServiceHealth', math.floor(health + 0.5), true)
    state:set('kvServiceLevel', Mechanic.ServiceLevel(health), true)
end

local function store(veh, plate, parts)
    condition[plate] = parts
    MySQL.query('REPLACE INTO kv_mechanic_parts (plate, data, updated) VALUES (?,?,?)', { plate, json.encode(parts), os.time() })
    if veh and DoesEntityExist(veh) then publish(veh, parts) end
end

KV.Functions.CreateCallback('kv-mechanic:service:get', function(src, cb, netId)
    local veh, plate = vehicleOf(netId)
    if not veh then return cb(nil) end
    local ped = GetPlayerPed(src)
    if #(GetEntityCoords(ped) - GetEntityCoords(veh)) > 40.0 then return cb(nil) end
    if GetPedInVehicleSeat(veh, -1) == ped then drivenBy[tonumber(netId)] = src end
    local parts = load(plate)
    publish(veh, parts)
    cb(math.floor(lowest(parts) + 0.5))
end)

-- the driver reports crash damage. It can only ever lower the condition.
RegisterNetEvent('kv-mechanic:service:wear', function(netId, damage)
    local src = source
    if not S.Enabled then return end
    netId, damage = tonumber(netId), tonumber(damage)
    if not netId or not damage or damage ~= damage or damage <= 0 then return end
    local veh, plate = vehicleOf(netId)
    if not veh then return end
    if GetPedInVehicleSeat(veh, -1) ~= GetPlayerPed(src) and drivenBy[netId] ~= src then return end
    local now = GetGameTimer()
    if lastWear[src] and now - lastWear[src] < 800 then return end
    lastWear[src] = now

    local parts = load(plate)
    local before = Mechanic.ServiceLevel(lowest(parts))
    local hit = math.min(damage, 2000.0) * S.WearPerDamage
    for _, p in ipairs(S.Parts) do
        -- a bit of luck per part, so they do not all wear the same
        parts[p.id] = math.max(0.0, parts[p.id] - hit * (p.wear or 1.0) * (0.6 + math.random() * 0.8))
    end
    store(veh, plate, parts)

    local level = Mechanic.ServiceLevel(lowest(parts))
    if level > before then
        if level == 2 then notify(src, 'This car badly needs a service. The engine will keep cutting out.', 'error')
        else notify(src, 'Service light on. Take the car to a service bay.', 'warning') end
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Materials
-- ---------------------------------------------------------------------------------------------
local function countItem(P, name)
    local n = 0
    for _, it in pairs(P.PlayerData.items or {}) do
        if it and it.name == name then n = n + (tonumber(it.amount) or 1) end
    end
    return n
end

local function needsFor(P, shop, partId)
    local list, missing = {}, {}
    for _, m in ipairs(Mechanic.ServiceAmounts(shop, partId)) do
        if m.amount > 0 then
            local have = countItem(P, m.name)
            local def = KV.Shared.Items[m.name]
            local label = def and def.label or m.label
            list[#list + 1] = { name = m.name, label = label, amount = m.amount, have = have }
            if have < m.amount then missing[#missing + 1] = ('%dx %s'):format(m.amount - have, label) end
        end
    end
    return list, missing
end

-- ---------------------------------------------------------------------------------------------
-- Parts stash: what the mechanic has put in is kept on their character, so a crash never loses it
-- ---------------------------------------------------------------------------------------------
local STASH = 'mechanic_parts'

local function loaded(P)
    local md = P.PlayerData.metadata or {}
    return type(md[STASH]) == 'table' and md[STASH] or {}
end

local function saveLoaded(src, list)
    local P = KV.Functions.GetPlayer(src)
    if P then P.Functions.SetMetaData(STASH, list) end
end

local function returnParts(src)
    local P = KV.Functions.GetPlayer(src)
    if not P then return end
    local list, keep = loaded(P), {}
    if #list == 0 then return end
    for _, e in ipairs(list) do
        if not P.Functions.AddItem(e.name, e.amount, nil, e.info) then keep[#keep + 1] = e end
    end
    saveLoaded(src, keep)
    if #keep > 0 then notify(src, 'Your pockets are full. The rest of your materials are being held for you.', 'error') end
end

local function inSlot(list, slot)
    for i, e in ipairs(list) do if e.slot == slot then return e, i end end
end

local function totalOf(list, name)
    local n = 0
    for _, e in ipairs(list) do if e.name == name then n = n + e.amount end end
    return n
end

-- what is still not in the stash (the slots do not matter, only the totals)
local function shortOf(P, needs)
    local out, list = {}, loaded(P)
    for _, n in ipairs(needs) do
        local have = totalOf(list, n.name)
        if have < n.amount then out[#out + 1] = ('%dx %s'):format(n.amount - have, n.label) end
    end
    return out
end

-- staff, on a service bay, with a stopped car on it that needs work
local function check(src, netId)
    local P = KV.Functions.GetPlayer(src)
    if not P then return nil, 'Could not find your character.' end
    if not S.Enabled then return nil, 'Servicing is switched off.' end
    local job = P.PlayerData.job and P.PlayerData.job.name
    local loc = Mechanic.NearLoc(src, 'service', 6.0, job)
    if not loc then return nil, 'You need to be at a service bay of a shop you work for.' end
    if GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 then return nil, 'Get out of the car to work on it.' end
    local veh, plate = vehicleOf(netId)
    if not veh or #(GetEntityCoords(veh) - loc.coords) > loc.radius + 3.0 then return nil, 'Park the car on the service bay.' end
    if #(GetEntityVelocity(veh)) > Config.MaxSpeed then return nil, 'The car has to be stopped.' end
    return { P = P, loc = loc, veh = veh, plate = plate }
end

local function needsWork(veh, parts, id)
    if parts[id] < S.ServiceBelow then return true end
    return id == 'engine' and GetVehicleEngineHealth(veh) < Config.Repair.Threshold
end

KV.Functions.CreateCallback('kv-mechanic:service:parts', function(src, cb, netId)
    local c, err = check(src, netId)
    if not c then return cb({ ok = false, error = err }) end
    local parts, out = load(c.plate), {}
    for _, p in ipairs(S.Parts) do
        out[#out + 1] = {
            id = p.id, label = p.label, health = math.floor(parts[p.id]),
            needed = needsWork(c.veh, parts, p.id), materials = (needsFor(c.P, c.loc.shop, p.id)),
        }
    end
    cb({ ok = true, plate = c.plate, shop = c.loc.shop.name, parts = out, due = S.DueAt, urgent = S.UrgentAt })
end)

local function release(src)
    local p = pending[src]
    if p and busy[p.plate] == src then busy[p.plate] = nil end
    pending[src] = nil
end

local function abort(src)
    release(src)
    returnParts(src)
end

-- step 1: a part was picked, open the stash
KV.Functions.CreateCallback('kv-mechanic:service:begin', function(src, cb, netId, partId)
    local c, err = check(src, netId)
    if not c then return cb({ ok = false, error = err }) end
    local part = Mechanic.ServicePart(partId)
    if not part then return cb({ ok = false, error = 'Unknown part.' }) end
    local parts = load(c.plate)
    if busy[c.plate] and busy[c.plate] ~= src then return cb({ ok = false, error = 'Someone is already servicing this car.' }) end
    if not needsWork(c.veh, parts, part.id) then return cb({ ok = false, error = part.label .. ' does not need a service.' }) end
    abort(src)
    local needs = needsFor(c.P, c.loc.shop, part.id)
    for _, n in ipairs(needs) do
        local def = KV.Shared.Items[n.name]
        n.image = def and def.image or (n.name .. '.png')
        n.weight = def and def.weight or 0
    end
    busy[c.plate] = src
    local slots = math.max(6, #needs)
    pending[src] = { stage = 'stash', plate = c.plate, netId = tonumber(netId), part = part.id, needs = needs, slots = slots }
    cb({ ok = true, label = part.label, needs = needs, slots = slots })
end)

RegisterNetEvent('kv-mechanic:server:partMove', function(d)
    local src = source
    local p, P = pending[src], KV.Functions.GetPlayer(src)
    if not p or p.stage ~= 'stash' or not P or type(d) ~= 'table' then return end
    local slot, toSlot = math.floor(tonumber(d.slot) or 0), math.floor(tonumber(d.toSlot) or 0)
    local list = {}
    for _, e in ipairs(loaded(P)) do list[#list + 1] = e end

    if d.from == 'inv' and d.to == 'panel' then
        local item, need = nil, nil
        for _, it in pairs(P.PlayerData.items or {}) do if it and it.slot == slot then item = it break end end
        for _, n in ipairs(p.needs) do if item and n.name == item.name then need = n end end
        if item and not need then
            notify(src, 'This part does not use that.', 'error')
        elseif item and toSlot >= 1 and toSlot <= p.slots then
            local e = inSlot(list, toSlot)
            local stack = tonumber(item.amount) or 1
            -- never takes more than the part needs
            local n = math.min(stack, math.floor(tonumber(d.amount) or stack), need.amount - totalOf(list, need.name))
            local info = item.info
            if (not e or e.name == need.name) and n > 0 and P.Functions.RemoveItem(need.name, n, slot) then
                if e then e.amount = e.amount + n
                else list[#list + 1] = { slot = toSlot, name = need.name, amount = n, info = info } end
                saveLoaded(src, list)
            end
        end
    elseif d.from == 'panel' and d.to == 'inv' then
        local e, i = inSlot(list, slot)
        if e and P.Functions.AddItem(e.name, e.amount, nil, e.info) then
            table.remove(list, i)
            saveLoaded(src, list)
        end
    end
    TriggerClientEvent('kv-inventory:client:sync', src)
end)

-- step 2: the stash was closed. Everything has to be in it before work starts.
KV.Functions.CreateCallback('kv-mechanic:service:load', function(src, cb)
    local p = pending[src]
    if not p or p.stage ~= 'stash' then return cb({ ok = false, error = 'No service in progress.' }) end
    local c, err = check(src, p.netId)
    if not c or c.plate ~= p.plate then
        abort(src)
        return cb({ ok = false, error = err or 'That is a different car.' })
    end
    local short = shortOf(c.P, p.needs)
    if #short > 0 then
        abort(src)
        return cb({ ok = false, error = 'Still missing ' .. table.concat(short, ', ') .. '. Your materials were given back.' })
    end
    p.stage, p.at = 'work', GetGameTimer()
    cb({ ok = true, duration = S.Duration })
end)

RegisterNetEvent('kv-mechanic:service:cancel', function() abort(source) end)

-- step 3: the progress bar finished, use up the materials
KV.Functions.CreateCallback('kv-mechanic:service:finish', function(src, cb)
    local p = pending[src]
    if not p or p.stage ~= 'work' then return cb({ ok = false, error = 'No service in progress.' }) end
    local function fail(msg) abort(src) cb({ ok = false, error = msg }) end
    if GetGameTimer() - p.at < S.Duration - 1500 then return fail('That was too quick.') end
    local c, err = check(src, p.netId)
    if not c then return fail(err) end
    if c.plate ~= p.plate then return fail('That is a different car.') end
    if #shortOf(c.P, p.needs) > 0 then return fail('The materials are no longer there.') end
    release(src)
    saveLoaded(src, {})      -- used up
    local parts = load(c.plate)
    parts[p.part] = 100.0
    store(c.veh, c.plate, parts)
    -- whoever owns the car has to do the visual repair
    TriggerClientEvent('kv-mechanic:client:serviceFix', NetworkGetEntityOwner(c.veh), p.netId, p.part)
    print(('^2[kv-mechanic]^7 %s serviced the %s on %s at %s'):format(GetPlayerName(src) or src, p.part, c.plate, c.loc.shop.name))
    cb({ ok = true })
end)

-- anything left in the stash after a relog / crash / restart comes back
RegisterNetEvent('kv-mechanic:server:ready', function() abort(source) end)

-- admin testing: sit in a car and type /setservice 20 (all parts) or /setservice 20 radiator
RegisterCommand('setservice', function(src, args)
    if src == 0 then return print('[kv-mechanic] use /setservice in game, from inside a car') end
    if not Mechanic.IsAdmin(src) then return notify(src, 'You do not have permission.', 'error') end
    local value, id = tonumber(args[1]), args[2]
    local veh = GetVehiclePedIsIn(GetPlayerPed(src), false)
    if not value or veh == 0 or (id and not Mechanic.ServicePart(id)) then
        return notify(src, 'Sit in a car and type /setservice 0-100 [part].', 'error')
    end
    local plate = normPlate(GetVehicleNumberPlateText(veh))
    if plate == '' then return end
    value = math.max(0.0, math.min(100.0, value + 0.0))
    local parts = load(plate)
    for _, p in ipairs(S.Parts) do if not id or p.id == id then parts[p.id] = value end end
    store(veh, plate, parts)
    notify(src, ('%s set to %d%%.'):format(id or 'All parts', math.floor(value)), 'success')
end, false)

AddEventHandler('playerDropped', function()
    local src = source
    release(src)
    lastWear[src] = nil
    for netId, who in pairs(drivenBy) do if who == src then drivenBy[netId] = nil end end
end)

exports('GetServiceCondition', function(plate) return lowest(load(normPlate(plate))) end)

-- ---------------------------------------------------------------------------------------------
-- Job stash: one shared stash per shop, for the staff of that shop
-- ---------------------------------------------------------------------------------------------
local stores = {}     -- [shopId] = { { slot, name, amount, info } }
local viewing = {}    -- [src] = shopId while the stash is open

CreateThread(function()
    MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_mechanic_stash (shop_id INT PRIMARY KEY, data LONGTEXT NOT NULL)')
end)

local function storeOf(shopId)
    if not stores[shopId] then
        local raw = MySQL.scalar.await('SELECT data FROM kv_mechanic_stash WHERE shop_id = ?', { shopId })
        if not stores[shopId] then stores[shopId] = raw and json.decode(raw) or {} end
    end
    return stores[shopId]
end

local function stashSpot(src)
    local P = KV.Functions.GetPlayer(src)
    if not P then return end
    local job = P.PlayerData.job and P.PlayerData.job.name
    return Mechanic.NearLoc(src, 'stash', 2.0, job), P
end

local function stashView(shopId)
    local out = {}
    for _, e in ipairs(storeOf(shopId)) do
        local def = KV.Shared.Items[e.name] or {}
        out[#out + 1] = { slot = e.slot, name = e.name, amount = e.amount, label = def.label or e.name,
            image = def.image or (e.name .. '.png'), weight = def.weight or 0, description = def.description or '',
            useable = false, info = e.info or {} }
    end
    return out
end

KV.Functions.CreateCallback('kv-mechanic:jobstash:open', function(src, cb)
    local loc = stashSpot(src)
    if not loc then return cb({ ok = false, error = 'You need to be at the stash of a shop you work for.' }) end
    viewing[src] = loc.shop.id
    cb({ ok = true, shop = loc.shop.name, slots = Config.Stash.Slots, items = stashView(loc.shop.id) })
end)

RegisterNetEvent('kv-mechanic:server:jobStashMove', function(d)
    local src = source
    local shopId = viewing[src]
    if not shopId or type(d) ~= 'table' then return end
    local list = storeOf(shopId)
    local loc, P = stashSpot(src)
    if not loc or loc.shop.id ~= shopId then return notify(src, 'You are too far away.', 'error') end
    local slot, toSlot = math.floor(tonumber(d.slot) or 0), math.floor(tonumber(d.toSlot) or 0)
    local amount = math.floor(tonumber(d.amount) or 0)

    local function stackable(name, info)
        local def = KV.Shared.Items[name]
        return not (def and def.unique) and (not info or next(info) == nil)
    end
    local function fits(e, name, info)
        return not e or (e.name == name and stackable(name, info) and stackable(e.name, e.info))
    end

    if d.from == 'inv' and d.to == 'panel' and toSlot >= 1 and toSlot <= Config.Stash.Slots then
        local item
        for _, it in pairs(P.PlayerData.items or {}) do if it and it.slot == slot then item = it break end end
        if item then
            local name, info, stack = item.name, item.info, tonumber(item.amount) or 1
            local n = amount > 0 and math.min(amount, stack) or stack
            local e = inSlot(list, toSlot)
            if fits(e, name, info) and P.Functions.RemoveItem(name, n, slot) then
                if e then e.amount = e.amount + n
                else list[#list + 1] = { slot = toSlot, name = name, amount = n, info = info } end
            end
        end
    elseif d.from == 'panel' and d.to == 'inv' then
        local e, i = inSlot(list, slot)
        if e then
            local n = amount > 0 and math.min(amount, e.amount) or e.amount
            if P.Functions.AddItem(e.name, n, nil, e.info) then
                e.amount = e.amount - n
                if e.amount <= 0 then table.remove(list, i) end
            else
                notify(src, 'You cannot carry that.', 'error')
            end
        end
    elseif d.from == 'panel' and d.to == 'panel' and toSlot >= 1 and toSlot <= Config.Stash.Slots then
        local a, b = inSlot(list, slot), inSlot(list, toSlot)
        if a then
            a.slot = toSlot
            if b and b ~= a then b.slot = slot end
        end
    end

    MySQL.query('REPLACE INTO kv_mechanic_stash (shop_id, data) VALUES (?,?)', { shopId, json.encode(list) })
    local view = stashView(shopId)
    for who, id in pairs(viewing) do
        if id == shopId then TriggerClientEvent('kv-mechanic:client:jobStash', who, view) end
    end
    TriggerClientEvent('kv-inventory:client:sync', src)
end)

RegisterNetEvent('kv-mechanic:server:jobStashClosed', function() viewing[source] = nil end)
AddEventHandler('playerDropped', function() viewing[source] = nil end)

-- ---------------------------------------------------------------------------------------------
-- Damage is saved per plate, and put back when that car is spawned again
-- ---------------------------------------------------------------------------------------------
local damage, damageLoaded = {}, false     -- damage[plate] = snapshot

CreateThread(function()
    MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_mechanic_damage (plate VARCHAR(12) PRIMARY KEY, data LONGTEXT NOT NULL, updated INT NOT NULL)')
    if S.ForgetDays > 0 then
        MySQL.query.await('DELETE FROM kv_mechanic_damage WHERE updated < ?', { os.time() - S.ForgetDays * 86400 })
    end
    for _, row in ipairs(MySQL.query.await('SELECT plate, data FROM kv_mechanic_damage') or {}) do
        damage[row.plate] = json.decode(row.data)
    end
    damageLoaded = true
end)

local function ownedBy(src, netId)
    local veh, plate = vehicleOf(netId)
    if veh and NetworkGetEntityOwner(veh) == src then return veh, plate end
end

KV.Functions.CreateCallback('kv-mechanic:damage:get', function(src, cb, netId)
    local veh, plate = ownedBy(src, netId)
    if not veh or not damageLoaded or not S.SaveDamage then return cb(nil) end
    cb({ saved = damage[plate] })
end)

-- the saved damage is on the car now, so what it looks like from here on can be recorded
RegisterNetEvent('kv-mechanic:damage:ready', function(netId)
    local veh, plate = ownedBy(source, netId)
    if not veh then return end
    Entity(veh).state:set('kvDamageReady', true, true)
    if damage[plate] then Entity(veh).state:set('kvDamageSaved', true, true) end
    -- put the saved service % back on the car too (only cars that have a record, so traffic is left alone)
    if condition[plate] then publish(veh, condition[plate]) end
end)

-- before a restart, ask every client to save the damage of the cars they own right now
local function flushAll() TriggerClientEvent('kv-mechanic:client:flushDamage', -1) end
AddEventHandler('txAdmin:events:serverShuttingDown', flushAll)
AddEventHandler('txAdmin:events:scheduledRestart', function(data)
    if data and tonumber(data.secondsRemaining) and data.secondsRemaining <= 30 then flushAll() end
end)

RegisterNetEvent('kv-mechanic:damage:save', function(netId, snap)
    local veh, plate = ownedBy(source, netId)
    if not veh or not S.SaveDamage or type(snap) ~= 'table' or not Entity(veh).state.kvDamageReady then return end
    -- only cars a player has driven, or ones that already have a record (not every bit of traffic)
    if not damage[plate] and not drivenBy[tonumber(netId)] then return end
    if snap.clean then
        damage[plate] = nil
        MySQL.query('DELETE FROM kv_mechanic_damage WHERE plate = ?', { plate })
        Entity(veh).state:set('kvDamageSaved', false, true)
    else
        local data = json.encode(snap)
        if #data > 4000 then return end
        damage[plate] = snap
        MySQL.query('REPLACE INTO kv_mechanic_damage (plate, data, updated) VALUES (?,?,?)', { plate, data, os.time() })
        Entity(veh).state:set('kvDamageSaved', true, true)
    end
end)
