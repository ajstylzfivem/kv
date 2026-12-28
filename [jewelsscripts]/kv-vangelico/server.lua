local KV = exports['kv-core']:GetCoreObject()

local state = {}     -- [loc] = { front, back, glass = {[i]=true}, pending = {[i]=true}, safe, startedAt, endedAt, alarmUntil }
local saved = {}     -- points set up in game (data.json): [loc] = { hackFront, hackBack, safe, glass, frontDoors, backDoors }
local tickets = {}   -- [src] = { id, loc, action, index, at, minSeconds }
local busy = {}      -- [loc .. ':' .. action .. ':' .. index] = src

local function notify(src, text, kind) KV.Functions.Notify(src, text, kind or 'info', 5000) end
local function plain(v) return { x = v.x, y = v.y, z = v.z } end

-- ---------------------------------------------------------------------------------------------
-- Items
-- ---------------------------------------------------------------------------------------------
local function registerItems()
    for name, def in pairs(Config.Items) do
        pcall(function()
            KV.Functions.AddItem(name, {
                name = name, label = def.label, weight = def.weight, type = 'item', image = def.image or (name .. '.png'),
                unique = false, useable = false, shouldClose = true, description = def.description or '',
            })
        end)
    end
end
CreateThread(function() Wait(500); registerItems() end)
AddEventHandler('onResourceStart', function(res)
    if res == 'kv-core' then Wait(1500); registerItems() end
end)

-- ---------------------------------------------------------------------------------------------
-- Saved points (setup in game)
-- ---------------------------------------------------------------------------------------------
local function loadSaved()
    local raw = LoadResourceFile(GetCurrentResourceName(), 'data.json')
    local ok, t = pcall(json.decode, raw or '{}')
    saved = ok and type(t) == 'table' and t or {}
end
local function writeSaved()
    SaveResourceFile(GetCurrentResourceName(), 'data.json', json.encode(saved), -1)
end
loadSaved()

-- a store can be moved in game (saved center); the config position is the fallback
local defaultCenters = {}
for loc, L in pairs(Config.Locations) do defaultCenters[loc] = L.center end
local function applyCenters()
    for loc, L in pairs(Config.Locations) do
        local c = saved[loc] and saved[loc].center
        L.center = (c and tonumber(c.x) and tonumber(c.y) and tonumber(c.z)) and vec3(c.x + 0.0, c.y + 0.0, c.z + 0.0) or defaultCenters[loc]
    end
end
applyCenters()

-- the points the clients use: saved ones first, config defaults for the glass
local function pointsFor(loc)
    local L, S = Config.Locations[loc], saved[loc] or {}
    local glass = {}
    if S.glass ~= nil then
        glass = S.glass          -- saved list (can be empty on purpose)
    else
        for _, g in ipairs(L.glass or {}) do glass[#glass + 1] = plain(g) end
    end
    return {
        hackFront = S.hackFront, hackBack = S.hackBack, safe = S.safe, glass = glass,
        diamond = L.glasscutter and S.diamond or nil, center = S.center,
        shelf = L.shelves and (S.shelf or {}) or {}, till = L.tills and (S.till or {}) or {},
        frontDoors = S.frontDoors or {}, backDoors = S.backDoors or {},
    }
end

local function allPoints()
    local out = {}
    for _, loc in ipairs(Config.LocationOrder) do out[loc] = pointsFor(loc) end
    return out
end

-- ---------------------------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------------------------
local function fresh() return { front = false, back = false, glass = {}, pending = {}, shelf = {}, till = {}, safe = false, diamond = false, startedAt = nil, endedAt = nil } end
for _, loc in ipairs(Config.LocationOrder) do state[loc] = fresh() end

-- is this store in its between-robberies cooldown? (store has reset, the last robbery ended less than CooldownMinutes ago)
local function inCooldown(s)
    return not s.startedAt and s.endedAt ~= nil and os.time() - s.endedAt < Config.CooldownMinutes * 60
end

local function publicState()
    local out = {}
    for loc, s in pairs(state) do
        local cd = inCooldown(s)
        local open = cd and Config.CooldownDoorsOpen
        out[loc] = { front = s.front or open or false, back = s.back or open or false, glass = s.glass, safe = s.safe, diamond = s.diamond, shelf = s.shelf, till = s.till, cooldown = cd }
    end
    return out
end
local function broadcast() TriggerClientEvent('kv-vangelico:client:state', -1, publicState()) end

RegisterNetEvent('kv-vangelico:server:ready', function()
    local src = source
    TriggerClientEvent('kv-vangelico:client:points', src, allPoints(), publicState())
end)

-- stores reset on their own
CreateThread(function()
    while true do
        Wait(15000)
        local now = os.time()
        for loc, s in pairs(state) do
            if s.startedAt and now - s.startedAt >= Config.ResetMinutes * 60 then
                local ended = now
                state[loc] = fresh()
                state[loc].endedAt = ended
                state[loc].cdShown = inCooldown(state[loc])
                broadcast()
            elseif (s.cdShown or false) ~= inCooldown(s) then
                s.cdShown = inCooldown(s)   -- cooldown just ended: doors lock again, store is ready
                broadcast()
            end
        end
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------------------------
local function policeCount()
    local n = 0
    for _, id in ipairs(GetPlayers()) do
        local P = KV.Functions.GetPlayer(tonumber(id))
        local job = P and P.PlayerData.job
        if job and job.type == 'leo' and job.onduty ~= false then n = n + 1 end
    end
    return n
end

local function alertPolice(loc, text)
    if not Config.AlertPolice then return end
    local L = Config.Locations[loc]
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local P = KV.Functions.GetPlayer(src)
        local job = P and P.PlayerData.job
        if job and job.type == 'leo' and job.onduty ~= false then
            TriggerClientEvent('kv-vangelico:client:alert', src, L.center, ('%s: %s'):format(L.label, text))
        end
    end
end

local function randIn(r) return math.random(r[1], r[2]) end

local function pickLoot(list, rolls)
    local total = 0
    for _, e in ipairs(list) do total = total + (e.chance or 1) end
    local got = {}
    for _ = 1, randIn(rolls) do
        local r, acc = math.random() * total, 0
        for _, e in ipairs(list) do
            acc = acc + (e.chance or 1)
            if r <= acc then got[e.item] = (got[e.item] or 0) + randIn(e.amount) break end
        end
    end
    return got
end

-- one weighted pick from { name = weight }
local function pickWeighted(t)
    local total = 0
    for _, w in pairs(t) do total = total + w end
    if total <= 0 then return nil end
    local r, acc = math.random() * total, 0
    for name, w in pairs(t) do
        acc = acc + w
        if r <= acc then return name end
    end
end

-- a random haul of necklaces / earrings for one case (see Config.Loot.case)
local function rollJewelry(cfg)
    local got = {}
    for _ = 1, randIn(cfg.pieces or { 1, 3 }) do
        for _ = 1, 5 do   -- a few tries in case a combination is not an item
            local kind, metal, gem = pickWeighted(cfg.kinds or {}), pickWeighted(cfg.metals or {}), pickWeighted(cfg.gems or {})
            if kind and metal then
                local name = (gem and gem ~= 'none') and ('jewelry_%s_%s_%s'):format(metal, gem, kind) or ('jewelry_%s_%s'):format(metal, kind)
                if KV.Shared.Items[name] then got[name] = (got[name] or 0) + 1 break end
            end
        end
    end
    return got
end

-- rarity of an item for the haul card (colour only)
local function rarityOf(item)
    if item:find('platinum') or item:find('diamond') or item:find('goldbar') or item:find('pink') then return 'legendary' end
    if item:find('gold') or item:find('ruby') or item:find('sapphire') or item:find('emerald') or item:find('rolex') then return 'rare' end
    if item:find('silver') then return 'uncommon' end
    return 'common'
end

-- gives items; whatever does not fit is dropped from the haul. The player sees a haul card (and is told when the inventory is full)
local function give(src, bag, title)
    local P = KV.Functions.GetPlayer(src)
    if not P then return end
    local lines, full, total = {}, false, 0
    for item, amount in pairs(bag) do
        if amount > 0 then
            local def = KV.Shared.Items[item]
            local added = 0
            if def and def.unique then          -- unique items (jewelry) never stack: one slot each
                for _ = 1, amount do
                    if P.Functions.AddItem(item, 1) then added = added + 1 else full = true break end
                end
            elseif P.Functions.AddItem(item, amount) then
                added = amount
            else
                full = true
            end
            if added > 0 then
                total = total + added
                lines[#lines + 1] = { label = def and def.label or item, amount = added, rarity = rarityOf(item) }
            end
        end
    end
    local order = { legendary = 1, rare = 2, uncommon = 3, common = 4 }
    table.sort(lines, function(a, b) if a.rarity ~= b.rarity then return order[a.rarity] < order[b.rarity] end return a.label < b.label end)
    if #lines > 0 then TriggerClientEvent('kv-vangelico:client:haul', src, title or 'YOUR HAUL', lines, total) end
    if full then notify(src, 'Your inventory is too full for some of it.', 'error') end
end

local function near(src, p, radius)
    if not p then return false end
    local c = GetEntityCoords(GetPlayerPed(src))
    return #(c - vec3(p.x, p.y, p.z)) <= radius
end

-- ---------------------------------------------------------------------------------------------
-- Doing something: begin (checks everything, hands out a ticket) -> the client plays the game -> finish
-- ---------------------------------------------------------------------------------------------
local MIN_SECONDS = { front = 4, back = 5, glass = ((Config.Grab and Config.Grab.Seconds) or 0) + 1, safe = 8,
    diamond = ((Config.GlassCutter and Config.GlassCutter.Seconds) or 0) - 1,
    shelf = ((Config.Shelf and Config.Shelf.Seconds) or 0) + 1, till = ((Config.Till and Config.Till.Seconds) or 0) - 1 }

KV.Functions.CreateCallback('kv-vangelico:begin', function(src, cb, data)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb({ ok = false, error = 'Your character is not ready yet.' }) end
    data = type(data) == 'table' and data or {}
    local loc, action, index = tostring(data.loc), tostring(data.action), math.floor(tonumber(data.index) or 1)
    local L, S = Config.Locations[loc], state[loc]
    if not L or not S then return cb({ ok = false, error = 'Unknown store.' }) end
    local pts = pointsFor(loc)

    local p
    if action == 'front' then p = pts.hackFront
    elseif action == 'back' then p = pts.hackBack
    elseif action == 'safe' then p = pts.safe
    elseif action == 'glass' then p = pts.glass[index]
    elseif action == 'diamond' then p = pts.diamond
    elseif action == 'shelf' then p = pts.shelf[index]
    elseif action == 'till' then p = pts.till[index]
    else return cb({ ok = false, error = 'Unknown action.' }) end
    if not p or not near(src, p, Config.InteractRadius + 3.0) then return cb({ ok = false, error = 'You are too far away.' }) end
    if tickets[src] then return cb({ ok = false, error = 'You are already busy.' }) end

    -- store must not be on cooldown / already running when it is a fresh start
    if not S.startedAt then
        if S.endedAt and os.time() - S.endedAt < Config.CooldownMinutes * 60 then
            local left = math.ceil((Config.CooldownMinutes * 60 - (os.time() - S.endedAt)) / 60)
            return cb({ ok = false, error = ('This store was just robbed. Come back in about %d min.'):format(left) })
        end
        if Config.MinPolice > 0 and policeCount() < Config.MinPolice then
            return cb({ ok = false, error = 'Not enough police in the city.' })
        end
    end

    if action == 'front' then
        if S.front then return cb({ ok = false, error = 'The front is already unlocked.' }) end
    elseif action == 'glass' then
        if not S.front then return cb({ ok = false, error = 'The doors are still locked.' }) end
        if S.glass[index] then return cb({ ok = false, error = 'That case is already smashed.' }) end
    elseif action == 'shelf' or action == 'till' then
        if not (action == 'shelf' and L.shelves or action == 'till' and L.tills) then return cb({ ok = false, error = 'There is nothing to rob here.' }) end
        if not S.front then return cb({ ok = false, error = 'The doors are still locked.' }) end
        if S[action] and S[action][index] then return cb({ ok = false, error = action == 'shelf' and 'That shelf is already empty.' or 'That register is already empty.' }) end
    elseif action == 'diamond' then
        if not L.glasscutter then return cb({ ok = false, error = 'There is nothing to cut here.' }) end
        if not S.front then return cb({ ok = false, error = 'The doors are still locked.' }) end
        if S.diamond then return cb({ ok = false, error = 'The diamond is already gone.' }) end
    elseif action == 'back' then
        if not S.front then return cb({ ok = false, error = 'Get through the front first.' }) end
        if S.back then return cb({ ok = false, error = 'The back doors are already unlocked.' }) end
    elseif action == 'safe' then
        if not S.back then return cb({ ok = false, error = 'The vault is still locked: hack the back doors first.' }) end
        if S.safe then return cb({ ok = false, error = 'The safe is already empty.' }) end
    end

    local need = (action == 'front' or action == 'back') and Config.Require.hack or (action == 'safe' and Config.Require.drill or (action == 'diamond' and Config.Require.cutter or nil))
    if need and not Player.Functions.HasItem(need.item, 1) then
        local def = KV.Shared.Items[need.item]
        return cb({ ok = false, error = ('You need a %s.'):format(def and def.label or need.item) })
    end

    local key = ('%s:%s:%d'):format(loc, action, (action == 'glass' or action == 'shelf' or action == 'till') and index or 1)
    if busy[key] and busy[key] ~= src and GetPlayerPing(busy[key]) > 0 then
        return cb({ ok = false, error = 'Somebody is already doing that.' })
    end
    busy[key] = src
    tickets[src] = { loc = loc, action = action, index = index, key = key, at = os.time(), min = MIN_SECONDS[action] or 3 }
    cb({
        ok = true,
        hack = action == 'front' and Config.Hack.front or (action == 'back' and Config.Hack.back or nil),
        drill = action == 'safe' and Config.Drill or nil,
        cut = action == 'diamond' and Config.GlassCutter or nil,
        smash = action == 'glass' and Config.Smash or nil,
    })
end)

KV.Functions.CreateCallback('kv-vangelico:finish', function(src, cb, data)
    local t = tickets[src]
    tickets[src] = nil
    if not t then return cb({ ok = false }) end
    busy[t.key] = nil
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb({ ok = false }) end
    data = type(data) == 'table' and data or {}
    local loc, S = t.loc, state[t.loc]
    local success = data.success == true

    if not success then
        if t.action == 'front' and Config.AlertOnFailedHack then
            alertPolice(loc, 'Someone is tampering with the security panel.')
        end
        if t.action == 'safe' and data.broke then
            local rc = Config.Require.drill
            if rc.breakChance and math.random(100) <= rc.breakChance then
                Player.Functions.RemoveItem(rc.item, 1)
                notify(src, 'The drill bit snapped. The drill is ruined.', 'error')
            end
        end
        return cb({ ok = true })
    end

    if os.time() - t.at < t.min then   -- finished faster than it can be done
        notify(src, 'That was too quick to be real.', 'error')
        return cb({ ok = false })
    end
    if not near(src, (t.action == 'front' and pointsFor(loc).hackFront) or (t.action == 'back' and pointsFor(loc).hackBack)
        or (t.action == 'safe' and pointsFor(loc).safe) or (t.action == 'diamond' and pointsFor(loc).diamond) or (t.action == 'shelf' and pointsFor(loc).shelf[t.index])
        or (t.action == 'till' and pointsFor(loc).till[t.index]) or pointsFor(loc).glass[t.index], Config.InteractRadius + 4.0) then
        return cb({ ok = false })
    end

    if not S.startedAt then S.startedAt = os.time() end

    if t.action == 'front' then
        S.front = true
        notify(src, 'Access granted. The front doors are unlocked.', 'success')
        if Config.Locations[loc].big and Config.Big and Config.Big.Banner then TriggerClientEvent('kv-vangelico:client:banner', src, Config.Locations[loc].label, 'ACCESS GRANTED') end
    elseif t.action == 'back' then
        S.back = true
        notify(src, 'Access granted. The back doors are unlocked.', 'success')
    elseif t.action == 'glass' then
        S.glass[t.index] = true
        local bag = rollJewelry(Config.Loot.case)
        for item, n in pairs(pickLoot(Config.Loot.case.items or {}, Config.Loot.case.rolls or { 0, 0 })) do bag[item] = (bag[item] or 0) + n end
        give(src, bag, 'GLASS CASE HAUL')
        if not S.alarm then
            S.alarm = true
            alertPolice(loc, 'The jewel store alarm is going off!')
            if Config.AlarmSeconds > 0 then TriggerClientEvent('kv-vangelico:client:alarm', -1, Config.Locations[loc].center, Config.AlarmSeconds) end
        end
    elseif t.action == 'shelf' then
        S.shelf[t.index] = true
        give(src, rollJewelry(Config.Loot.shelf), 'NECKLACE SHELF HAUL')
        if not S.alarm then
            S.alarm = true
            alertPolice(loc, 'The jewel store alarm is going off!')
            if Config.AlarmSeconds > 0 then TriggerClientEvent('kv-vangelico:client:alarm', -1, Config.Locations[loc].center, Config.AlarmSeconds) end
        end
    elseif t.action == 'till' then
        S.till[t.index] = true
        local d = Config.Loot.till.dirty
        give(src, { [d.item] = randIn(d.amount) }, 'REGISTER CASH')
    elseif t.action == 'diamond' then
        S.diamond = true
        local d = Config.Loot.diamond
        give(src, { [d.item] = randIn(d.amount) }, 'PINK DIAMOND')
        local rc = Config.Require.cutter
        if rc and rc.consume then Player.Functions.RemoveItem(rc.item, 1) end
        if Config.GlassCutter.Alarm and not S.alarm then
            S.alarm = true
            alertPolice(loc, 'The jewel store alarm is going off!')
        end
    elseif t.action == 'safe' then
        S.safe = true
        local bag = pickLoot(Config.Loot.safe.items, Config.Loot.safe.rolls)
        local d = Config.Loot.safe.dirty
        bag[d.item] = (bag[d.item] or 0) + randIn(d.amount)
        give(src, bag, 'VAULT SAFE HAUL')
        S.endedAt = os.time()
    end
    broadcast()
    cb({ ok = true })
end)

AddEventHandler('playerDropped', function()
    local src = source
    local t = tickets[src]
    if t then busy[t.key] = nil end
    tickets[src] = nil
end)

-- ---------------------------------------------------------------------------------------------
-- Setup commands (admin)
-- ---------------------------------------------------------------------------------------------
local KINDS = { shelf = true, till = true, center = true, hackFront = true, hackBack = true, safe = true, diamond = true, glass = true, frontDoor = true, backDoor = true }
local DOOR_KEYS = { frontDoor = 'frontDoors', backDoor = 'backDoors' }

local function allowed(src) return src == 0 or KV.Functions.HasPermission(src, Config.SetupPermission) end

local function r1(v) return math.floor((tonumber(v) or 0) * 10 + 0.5) / 10 end
local function pub(p, withModel)
    if not p then return nil end
    local o = { x = r1(p.x), y = r1(p.y), z = r1(p.z) }
    if withModel then o.model = p.model; o.double = p.pair ~= nil end
    return o
end

-- the first time the glass list is edited the config defaults are copied in, so removing one default case works
local function materializeGlass(loc, S)
    if S.glass == nil then
        S.glass = {}
        for _, g in ipairs(Config.Locations[loc].glass or {}) do S.glass[#S.glass + 1] = plain(g) end
    end
end

-- everything the admin menu shows, one entry per store
local function menuData()
    local out, now = {}, os.time()
    for _, loc in ipairs(Config.LocationOrder) do
        local L, P, S, st = Config.Locations[loc], pointsFor(loc), saved[loc] or {}, state[loc]
        local fd, bd, gl = {}, {}, {}
        for _, d in ipairs(P.frontDoors) do fd[#fd + 1] = pub(d, true) end
        for _, d in ipairs(P.backDoors) do bd[#bd + 1] = pub(d, true) end
        for _, g in ipairs(P.glass) do gl[#gl + 1] = pub(g) end

        local checks = {
            { 'Front door panel', P.hackFront ~= nil }, { 'Front doors', #fd > 0 }, { 'Glass cases', #gl > 0 },
            { 'Back door panel', P.hackBack ~= nil }, { 'Back doors', #bd > 0 }, { 'Safe', P.safe ~= nil },
        }
        if L.shelves then checks[#checks + 1] = { 'Necklace shelves', #(P.shelf or {}) > 0 } end
        if L.tills then checks[#checks + 1] = { 'Registers', #(P.till or {}) > 0 } end
        if L.glasscutter then checks[#checks + 1] = { 'Glass cutter spot', P.diamond ~= nil } end
        local missing, done = {}, 0
        for _, c in ipairs(checks) do
            if c[2] then done = done + 1 else missing[#missing + 1] = c[1] end
        end

        local warnings = {}
        if not P.hackFront then warnings[#warnings + 1] = 'The robbery starts at the front door panel. Without it nothing else in this store can be done.' end
        if (#bd > 0 or P.safe) and not P.hackBack then warnings[#warnings + 1] = 'There is no back door panel, so the back doors and the safe can never be opened.' end

        local status, minutes = 'idle', nil
        if st.startedAt then
            status = 'active'
            minutes = math.max(0, math.ceil((Config.ResetMinutes * 60 - (now - st.startedAt)) / 60))
        elseif st.endedAt and now - st.endedAt < Config.CooldownMinutes * 60 then
            status = 'cooldown'
            minutes = math.max(0, math.ceil((Config.CooldownMinutes * 60 - (now - st.endedAt)) / 60))
        end

        local hasDefaults = #(L.glass or {}) > 0
        out[#out + 1] = {
            loc = loc, label = L.label, mlo = L.mlo,
            done = done, total = #checks, ready = done == #checks, missing = missing, warnings = warnings,
            hackFront = pub(P.hackFront), hackBack = pub(P.hackBack), safe = pub(P.safe),
            hasShelf = L.shelves == true, hasTill = L.tills == true, shelf = (function() local o = {} for _, g in ipairs(P.shelf or {}) do o[#o + 1] = pub(g) end return o end)(), till = (function() local o = {} for _, g in ipairs(P.till or {}) do o[#o + 1] = pub(g) end return o end)(),
            hasCutter = L.glasscutter == true, diamond = pub(P.diamond), center = pub(S.center),
            frontDoors = fd, backDoors = bd, glass = gl,
            glassDefaults = hasDefaults and S.glass == nil,      -- the list shown is still the config default
            canRestoreGlass = hasDefaults and S.glass ~= nil,
            status = status, minutes = minutes,
        }
    end
    return out
end

local function pushMenu(src) TriggerClientEvent('kv-vangelico:client:menu', src, menuData(), false) end

RegisterNetEvent('kv-vangelico:server:menu', function()
    local src = source
    if not allowed(src) then return notify(src, 'You are not allowed to set this up.', 'error') end
    TriggerClientEvent('kv-vangelico:client:menu', src, menuData(), true)
end)

RegisterNetEvent('kv-vangelico:server:setup', function(act, loc, kind, data)
    local src = source
    if not allowed(src) then return notify(src, 'You are not allowed to set this up.', 'error') end
    if not Config.Locations[loc] then return notify(src, 'Unknown store. Use: ' .. table.concat(Config.LocationOrder, ', '), 'error') end
    if not KINDS[kind] then return notify(src, 'Unknown point. Use: shelf, till, center, hackFront, hackBack, safe, diamond, glass, frontDoor, backDoor', 'error') end
    saved[loc] = saved[loc] or {}
    local S = saved[loc]
    local glassChanged = false
    local LISTK = { shelf = true, till = true }   -- position lists (necklace shelves, registers)

    if act == 'add' then
        if type(data) ~= 'table' or not tonumber(data.x) or not tonumber(data.y) or not tonumber(data.z) then return end
        if kind == 'glass' then
            materializeGlass(loc, S)
            for _, g in ipairs(S.glass) do
                if math.abs(g.x - data.x) < 0.35 and math.abs(g.y - data.y) < 0.35 and math.abs(g.z - data.z) < 0.6 then
                    return notify(src, 'That case is already added.', 'info')
                end
            end
            S.glass[#S.glass + 1] = { x = data.x, y = data.y, z = data.z }
            glassChanged = true
            notify(src, ('Case #%d saved for %s.'):format(#S.glass, loc), 'success')
        elseif LISTK[kind] then
            S[kind] = S[kind] or {}
            for _, g in ipairs(S[kind]) do
                if math.abs(g.x - data.x) < 0.5 and math.abs(g.y - data.y) < 0.5 then return notify(src, 'That one is already added.', 'info') end
            end
            S[kind][#S[kind] + 1] = { x = data.x, y = data.y, z = data.z, h = data.h }
            glassChanged = true
            notify(src, ('%s #%d saved for %s.'):format(kind == 'shelf' and 'Necklace shelf' or 'Register', #S[kind], loc), 'success')
        elseif DOOR_KEYS[kind] then
            if not tonumber(data.model) then return notify(src, 'No door found: aim straight at the door and try again.', 'error') end
            local key = DOOR_KEYS[kind]
            S[key] = S[key] or {}
            for _, d in ipairs(S[key]) do
                if d.model == data.model and math.abs(d.x - data.x) < 0.1 and math.abs(d.y - data.y) < 0.1 then
                    return notify(src, 'That door is already added.', 'info')
                end
            end
            local entry = { model = data.model, x = data.x, y = data.y, z = data.z }
            local pr = data.pair
            if type(pr) == 'table' and tonumber(pr.model) and tonumber(pr.x) and tonumber(pr.y) and tonumber(pr.z) then
                entry.pair = { model = pr.model, x = pr.x, y = pr.y, z = pr.z }      -- second leaf of a double door
            end
            S[key][#S[key] + 1] = entry
            notify(src, ('%s #%d locked for %s (%s).'):format(entry.pair and 'Double door' or 'Door', #S[key], loc, kind == 'frontDoor' and 'front' or 'back'), 'success')
        else
            S[kind] = { x = data.x, y = data.y, z = data.z, h = data.h }
            notify(src, ('Saved %s for %s.'):format(kind, loc), 'success')
        end

    elseif act == 'remove' then
        local idx = math.floor(tonumber(data) or 0)
        if kind == 'glass' then
            materializeGlass(loc, S)
            if not S.glass[idx] then return end
            table.remove(S.glass, idx)
            glassChanged = true
            notify(src, ('Case #%d removed from %s.'):format(idx, loc), 'success')
        elseif LISTK[kind] then
            if not S[kind] or not S[kind][idx] then return end
            table.remove(S[kind], idx)
            glassChanged = true
            notify(src, ('#%d removed from %s.'):format(idx, loc), 'success')
        elseif DOOR_KEYS[kind] then
            local list = S[DOOR_KEYS[kind]]
            if not list or not list[idx] then return end
            table.remove(list, idx)
            notify(src, ('Door #%d removed from %s.'):format(idx, loc), 'success')
        else
            S[kind] = nil
            notify(src, ('Cleared %s for %s.'):format(kind, loc), 'success')
        end

    elseif act == 'clear' then
        if kind == 'glass' then
            S.glass = {}          -- empty on purpose: the config defaults do not come back until you restore them
            glassChanged = true
        elseif DOOR_KEYS[kind] then
            S[DOOR_KEYS[kind]] = nil
        else
            S[kind] = nil
            if LISTK[kind] then glassChanged = true end
        end
        notify(src, ('Cleared %s for %s.'):format(kind, loc), 'success')

    elseif act == 'restore' then
        if kind ~= 'glass' then return end
        S.glass = nil
        glassChanged = true
        notify(src, ('Glass cases of %s are back to the config defaults.'):format(loc), 'success')
    else
        return
    end

    -- case numbers shift when the list changes, so the smashed-state of that store starts over
    if glassChanged and state[loc] then
        state[loc].glass, state[loc].pending, state[loc].shelf, state[loc].till = {}, {}, {}, {}
    end

    applyCenters()
    writeSaved()
    TriggerClientEvent('kv-vangelico:client:points', -1, allPoints(), publicState())
    pushMenu(src)
end)

RegisterNetEvent('kv-vangelico:server:reset', function(loc)
    local src = source
    if not allowed(src) then return end
    if not state[loc] then return notify(src, 'Unknown store. Use: ' .. table.concat(Config.LocationOrder, ', '), 'error') end
    state[loc] = fresh()
    broadcast()
    notify(src, loc .. ' was reset.', 'success')
    pushMenu(src)
end)

-- admin teleport (the point is looked up here, so the client cannot send itself anywhere)
RegisterNetEvent('kv-vangelico:server:goto', function(loc, kind, index)
    local src = source
    if not allowed(src) then return end
    local L = Config.Locations[loc]
    if not L then return end
    local p
    if kind == 'center' then
        p = L.center
    else
        local P, idx = pointsFor(loc), math.floor(tonumber(index) or 1)
        if kind == 'glass' then p = P.glass[idx]
        elseif kind == 'shelf' then p = P.shelf[idx]
        elseif kind == 'till' then p = P.till[idx]
        elseif kind == 'frontDoor' then p = P.frontDoors[idx]
        elseif kind == 'backDoor' then p = P.backDoors[idx]
        else p = P[kind] end
    end
    if p then TriggerClientEvent('kv-vangelico:client:goto', src, p.x, p.y, p.z) end
end)

RegisterNetEvent('kv-vangelico:server:status', function()
    local src = source
    if not allowed(src) then return end
    for _, loc in ipairs(Config.LocationOrder) do
        local p = pointsFor(loc)
        notify(src, ('%s: panel %s/%s, safe %s, glass %d, doors %d/%d'):format(loc,
            p.hackFront and 'ok' or 'MISSING', p.hackBack and 'ok' or 'MISSING', p.safe and 'ok' or 'MISSING', #p.glass, #p.frontDoors, #p.backDoors), 'info')
    end
end)
