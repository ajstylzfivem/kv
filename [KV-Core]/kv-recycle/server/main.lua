-- The server owns the job: which spot you got, whether the minigame / 30s timer really happened, the rewards and the rep.
local KV = Bridge.Core()   -- kv-core or QBCore, see bridge/shared.lua

-- admin switch for the whole rep system (saved in settings.json, changed in the /recycleadmin panel, see crates.lua)
-- limit = nil means "use Config.CrateLimit.enabled"; true / false is the admin's choice from the panel
RecycleSettings = { rep = true, limit = nil }
do
    local raw = LoadResourceFile(GetCurrentResourceName(), 'settings.json')
    if raw and raw ~= '' then
        local ok, d = pcall(json.decode, raw)
        if ok and type(d) == 'table' then
            if d.rep ~= nil then RecycleSettings.rep = d.rep and true or false end
            if d.limit ~= nil then RecycleSettings.limit = d.limit and true or false end
        end
    end
end
-- is the crate limit on right now? (admin switch first, config default otherwise)
function RecycleLimitOn()
    local cfg = Config.CrateLimit or {}
    if RecycleSettings.limit ~= nil then return RecycleSettings.limit end
    return cfg.enabled and true or false
end
function RecycleSettingsSave()
    SaveResourceFile(GetCurrentResourceName(), 'settings.json', json.encode(RecycleSettings), -1)
end

RecycleAreas = RecycleAreas or {}   -- the collection points: filled + edited by crates.lua ({ id, x, y, z })
local sessions = {}      -- [src] = { center, stage = 'idle'|'assigned'|'collecting'|'carrying', area, lastArea, mgStart, collectStart }
local REACH = 6.0

local function near(src, pos, r)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    return #(GetEntityCoords(ped) - vec3(pos.x, pos.y, pos.z)) <= r
end

local function near2d(src, pos, r)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local c = GetEntityCoords(ped)
    return #(vec2(c.x, c.y) - vec2(pos.x, pos.y)) <= r
end

-- ---------------------------------------------------------------------------
-- Rep (character metadata 'recycle_xp' = number, ONE rep shared by all 4 centers)
-- ---------------------------------------------------------------------------
local function getXP(Player)
    local md = Player.PlayerData.metadata or {}
    if md.recycle_xp ~= nil then return tonumber(md.recycle_xp) or 0 end
    -- old versions kept one rep per center: carry over the best one
    local best = 0
    for _, v in pairs(md.recycle_rep or {}) do best = math.max(best, tonumber(v) or 0) end
    return best
end

local function setXP(Player, xp)
    Player.Functions.SetMetaData('recycle_xp', xp)
end

local function infoFor(xp)
    local idx = 1
    for i, lv in ipairs(Config.Levels) do
        if xp >= lv.xp then idx = i end
    end
    local lv, nxt = Config.Levels[idx], Config.Levels[idx + 1]
    return {
        level = idx, title = lv.title, xp = xp, from = lv.xp, to = nxt and nxt.xp or nil,
        zone = lv.zone, speed = lv.speed, rewardMult = lv.rewardMult,
    }
end

local function areaById(id)
    for _, a in ipairs(RecycleAreas) do
        if a.id == id then return a end
    end
end

-- a random collection point (never the same twice in a row)
local function pickArea(s)
    local n = #RecycleAreas
    if n == 0 then return nil end
    if n == 1 then s.lastArea = RecycleAreas[1].id return s.lastArea end
    local id
    repeat id = RecycleAreas[math.random(n)].id until id ~= s.lastArea
    s.lastArea = id
    return id
end

-- an admin removed / moved points: anyone heading for a point that is gone gets a new one
function RecycleOnAreasChanged()
    for src, s in pairs(sessions) do
        if s.stage == 'assigned' and not areaById(s.area) then
            s.area = pickArea(s)
            TriggerClientEvent('kv-recycle:client:newArea', src, s.area)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Remember which center a character is inside (character metadata 'recycle_inside', saved with the character).
-- If they log out / crash / the server restarts while inside, the next login puts them OUTSIDE that center
-- (instead of the apartment or an empty interior). 0 = not inside.
-- ---------------------------------------------------------------------------
local aliveAtStart = {}   -- players that were already online when this script (re)started: they are still standing inside, not rejoining

local function markInside(Player, idx)
    if Player and ((Player.PlayerData.metadata or {}).recycle_inside or 0) ~= idx then
        Player.Functions.SetMetaData('recycle_inside', idx)
    end
end

-- returns the center the character was inside (and forgets it), plus puts them back in the normal world
local function takePendingExit(src, Player)
    local idx = tonumber((Player.PlayerData.metadata or {}).recycle_inside) or 0
    if idx <= 0 or not Config.Centers[idx] then return nil end
    Player.Functions.SetMetaData('recycle_inside', 0)
    sessions[src] = nil
    SetPlayerRoutingBucket(src, 0)   -- leftover warehouse / apartment bucket
    if Bridge.Framework() == 'qbcore' then   -- qb-apartments thinks we are in an apartment: clear it
        pcall(function() Player.Functions.SetMetaData('inside', { house = nil, apartment = { apartmentType = nil, apartmentId = nil } }) end)
    end
    return idx
end

KV.Functions.CreateCallback('kv-recycle:takeRejoin', function(src, cb)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb(false) end
    aliveAtStart[src] = nil
    local idx = tonumber((Player.PlayerData.metadata or {}).recycle_inside) or 0
    cb(true, (idx > 0 and Config.Centers[idx]) and idx or nil)
end)

-- QBCore: the moment the character is loaded (BEFORE qb-spawn / qb-apartments decide where to put it), rewrite its saved
-- position to the spot outside the center it was in and wipe the apartment "inside" data. "Last location" is then outside the door,
-- so the apartment systems have nothing to send the player into.
local function outsideOf(idx)
    local c = Config.Centers[idx]
    local rad = math.rad(c.entry.w)
    return vec3(c.entry.x - math.sin(rad) * 1.7, c.entry.y + math.cos(rad) * 1.7, c.entry.z)
end

local function prepareRejoin(Player)
    if Bridge.Framework() ~= 'qbcore' or not Player or not Player.PlayerData then return end
    local idx = tonumber((Player.PlayerData.metadata or {}).recycle_inside) or 0
    if idx <= 0 or not Config.Centers[idx] then return end
    pcall(function()
        local sp = Config.Interior.spawn
        Player.Functions.SetPlayerData('position', vec3(sp.x, sp.y, sp.z))   -- "last location" = inside the warehouse, not the apartment
        Player.Functions.SetMetaData('inside', { house = nil, apartment = { apartmentType = nil, apartmentId = nil } })
    end)
end
AddEventHandler('QBCore:Server:PlayerLoaded', prepareRejoin)

-- rebuild the session of a character that logged out / crashed / server-restarted while inside a center (from the saved metadata)
local function restoreFromMeta(src, Player)
    local idx = tonumber((Player.PlayerData.metadata or {}).recycle_inside) or 0
    if idx <= 0 or not Config.Centers[idx] then return nil end
    local c = Config.Centers[idx]
    sessions[src] = { center = idx, stage = 'idle', prevBucket = 0 }
    if c.bucket then SetPlayerRoutingBucket(src, c.bucket) end
    return idx
end

-- the client asks for the right routing bucket again after an apartment script moved it somewhere else
RegisterNetEvent('kv-recycle:fixBucket', function()
    local src = source
    local s = sessions[src]
    if s then
        local c = Config.Centers[s.center]
        if c and c.bucket then SetPlayerRoutingBucket(src, c.bucket) end
    else
        SetPlayerRoutingBucket(src, 0)
    end
end)

-- ---------------------------------------------------------------------------
-- Flow
-- ---------------------------------------------------------------------------
KV.Functions.CreateCallback('kv-recycle:enter', function(src, cb, idx, clientHour)
    idx = tonumber(idx)
    local hours = Config.Hours
    if hours and hours.enabled then
        local hour = hours.source == 'server' and tonumber(os.date('%H')) or clientHour
        if not Config.IsOpenAt(hour) then
            return cb(false, ('The recycling center is closed. Open %s to %s.'):format(Config.HourLabel(hours.open), Config.HourLabel(hours.close)))
        end
    end
    local center = idx and Config.Centers[idx]
    if not center then return cb(false, 'Unknown recycling center.') end
    if not near2d(src, center.entry, 8.0) then return cb(false, 'You are too far away.') end
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb(false, 'Player not found.') end
    local info = infoFor(getXP(Player))
    local need = center.minRep or 0
    if RecycleSettings.rep and info.xp < need then
        return cb(false, ('You need a required rep of %d to enter %s.'):format(need, center.label))
    end
    local prevBucket = sessions[src] and sessions[src].prevBucket or GetPlayerRoutingBucket(src)
    sessions[src] = { center = idx, stage = 'idle' }
    markInside(Player, idx)
    if center.bucket then   -- who you can see inside depends on the center you came through
        sessions[src].prevBucket = prevBucket
        SetPlayerRoutingBucket(src, center.bucket)
    end
    cb(true, info)
end)

-- The script was restarted while a player was still inside the warehouse: their session is gone, so rebuild it from where they stand.
-- Players outside the warehouse get { inside = false }. The center is guessed from the routing bucket (falls back to center 1).
KV.Functions.CreateCallback('kv-recycle:resume', function(src, cb)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb(false, 'Player not found.') end
    local s = sessions[src]
    if not s and not aliveAtStart[src] then   -- just logged in (not a script restart): put them back INSIDE the center they were in
        if restoreFromMeta(src, Player) then s = sessions[src] end
    end
    if not s then
        local ped = GetPlayerPed(src)
        if not ped or ped == 0 then return cb(true, { inside = false }) end
        local x = Config.Interior.exit
        if #(GetEntityCoords(ped) - vec3(x.x, x.y, x.z)) > 150.0 then return cb(true, { inside = false }) end
    end
    if not s then
        local bucket, idx = GetPlayerRoutingBucket(src), nil
        for i, c in ipairs(Config.Centers) do
            if c.bucket and c.bucket == bucket then idx = i break end
        end
        local fresh = idx == nil
        idx = idx or 1
        s = { center = idx, stage = 'idle' }
        local c = Config.Centers[idx]
        if c.bucket then
            s.prevBucket = fresh and bucket or 0   -- already in a center bucket (left over from before the restart): go back to 0 on leave
            if fresh then SetPlayerRoutingBucket(src, c.bucket) end
        end
        sessions[src] = s
    end
    markInside(Player, s.center)
    cb(true, { inside = true, center = s.center, info = infoFor(getXP(Player)) })
end)

KV.Functions.CreateCallback('kv-recycle:startJob', function(src, cb)
    local s = sessions[src]
    if not s then return cb(false, 'You are not inside a recycling center.') end
    if s.stage ~= 'idle' then return cb(false, 'You already have a job.') end
    if not near(src, Config.Interior.clipboard, REACH) then return cb(false, 'Talk to the clipboard guy.') end
    if RecycleLimitOn() then   -- still on the forced break after hitting the crate limit?
        local Player = KV.Functions.GetPlayer(src)
        local untilT = Player and tonumber((Player.PlayerData.metadata or {}).recycle_cooldown) or 0
        local left = untilT - os.time()
        if left > 0 then
            local mins = math.ceil(left / 60)
            return cb(false, ('You hit the limit of %d crates. Take a break: you can start again in %d minute%s.'):format(
                tonumber((Config.CrateLimit or {}).max) or 200, mins, mins == 1 and '' or 's'))
        end
    end
    s.stage = 'assigned'
    s.area = pickArea(s)
    if not s.area then s.stage = 'idle' return cb(false, 'There are no collection points set up.') end
    cb(true, s.area)
end)

KV.Functions.CreateCallback('kv-recycle:mgStart', function(src, cb)
    local s = sessions[src]
    if not s or s.stage ~= 'assigned' then return cb(false, 'Nothing to collect right now.') end
    if s.limitHit then return cb(false, 'You hit the crate limit. Go to the clipboard guy to end your job.') end
    local pile = areaById(s.area)
    if not pile then return cb(false, 'That pile was moved. Check the new marker.') end
    if not near(src, pile, REACH) then return cb(false, 'Get closer to the pile.') end
    s.mgStart = GetGameTimer()
    cb(true)
end)

KV.Functions.CreateCallback('kv-recycle:mgResult', function(src, cb, success)
    local s = sessions[src]
    if not s or s.stage ~= 'assigned' or not s.mgStart then return cb(false) end
    local elapsed = GetGameTimer() - s.mgStart
    s.mgStart = nil
    -- a real attempt takes some time and never longer than the timeout; anything else is a modified client
    if success and elapsed >= 500 and elapsed <= (Config.Minigame.TimeoutMs + 3000) then
        s.stage = 'collecting'
        s.collectStart = nil
        return cb(true)
    end
    cb(false)
end)

KV.Functions.CreateCallback('kv-recycle:collectStart', function(src, cb)
    local s = sessions[src]
    if not s or s.stage ~= 'collecting' then return cb(false, 'Do the sorting check first.') end
    s.collectStart = GetGameTimer()
    cb(true)
end)

KV.Functions.CreateCallback('kv-recycle:collected', function(src, cb)
    local s = sessions[src]
    if not s or s.stage ~= 'collecting' or not s.collectStart then return cb(false, 'Nothing was collected.') end
    if GetGameTimer() - s.collectStart < (Config.CollectSeconds * 1000) - 1500 then
        return cb(false, 'That was too fast.')
    end
    s.stage = 'carrying'
    s.collectStart = nil
    cb(true)
end)

-- cancelled the progress bar: back to "walk up to the spot and press E" (a cancelled bar needs the check again)
RegisterNetEvent('kv-recycle:cancel', function()
    local s = sessions[source]
    if s and (s.stage == 'collecting' or s.stage == 'assigned') then
        s.stage = 'assigned'
        s.collectStart, s.mgStart = nil, nil
    end
end)

-- end shift: talk to the clipboard guy while you have a job but no box in your hands (a box in your hands gets handed in instead)
RegisterNetEvent('kv-recycle:endShift', function()
    local src = source
    local s = sessions[src]
    if not s or s.stage ~= 'assigned' then return end
    if not near(src, Config.Interior.clipboard, REACH) then return end
    s.stage, s.area, s.limitHit = 'idle', nil, nil
    s.mgStart, s.collectStart = nil, nil
end)

-- everybody who is inside a warehouse right now (admin edits are only sent to them, not to the whole server)
function RecycleInsideList()
    local list = {}
    for src in pairs(sessions) do list[#list + 1] = src end
    return list
end

local function releaseBucket(src)
    local s = sessions[src]
    if s and s.prevBucket ~= nil then SetPlayerRoutingBucket(src, s.prevBucket) end
end

RegisterNetEvent('kv-recycle:leave', function(keep)
    local src = source
    local s = sessions[src]
    if not keep then   -- a real leave: forget it. keep = logging out while inside, remembered for the next login
        local Player = KV.Functions.GetPlayer(src)
        if Player then markInside(Player, 0) end
    end
    releaseBucket(src)
    if not s then   -- no session (restart / rejoin): if a leftover warehouse bucket is still on the player, send them back to the normal world
        local b = GetPlayerRoutingBucket(src)
        for _, c in ipairs(Config.Centers) do
            if c.bucket and c.bucket == b then SetPlayerRoutingBucket(src, 0) break end
        end
    end
    sessions[src] = nil
end)

AddEventHandler('playerDropped', function()
    sessions[source] = nil
    aliveAtStart[source] = nil
end)
-- QBCore: character unloaded (logout to the character screen): the next load counts as a fresh login
RegisterNetEvent('QBCore:Server:OnPlayerUnload', function(src) aliveAtStart[src or source] = nil end)

CreateThread(function()   -- players already online when the script starts are NOT rejoining
    for _, id in ipairs(GetPlayers()) do aliveAtStart[tonumber(id)] = true end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for src in pairs(sessions) do releaseBucket(src) end   -- nobody stays stuck in a warehouse bucket
end)

KV.Functions.CreateCallback('kv-recycle:handIn', function(src, cb)
    local s = sessions[src]
    if not s or s.stage ~= 'carrying' then return cb(false, 'You are not carrying a box.') end
    if not near(src, Config.Interior.clipboard, REACH) then return cb(false, 'Bring the box to the clipboard guy.') end
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb(false, 'Player not found.') end

    local center = Config.Centers[s.center]
    local before = infoFor(getXP(Player))
    local mult = before.rewardMult

    -- items (always at least one)
    local rolled = {}
    local pool = center.items or Config.Rewards.Items   -- each center can have its own loot
    for _, def in ipairs(pool) do
        if math.random(100) <= (def.chance or 100) then rolled[#rolled + 1] = def end
    end
    if #rolled == 0 then rolled[1] = pool[1] end

    local lines = {}
    for _, def in ipairs(rolled) do
        local amount = math.max(1, math.floor(math.random(def.min, def.max) * mult + 0.5))
        local ok, added = pcall(function() return Player.Functions.AddItem(def.item, amount) end)
        if ok and added then
            lines[#lines + 1] = ('%dx %s'):format(amount, def.label)
            Bridge.ItemBox(src, def.item, amount)
        else
            Bridge.Notify(src, ('No room for %dx %s.'):format(amount, def.label), 'error')
        end
    end

    local m = Config.Rewards.Money
    local money = math.floor(math.random(m.min, m.max) * mult * (center.payMult or 1.0) + 0.5)
    Player.Functions.AddMoney('cash', money, 'recycle-center')

    local newXP = before.xp + (RecycleSettings.rep and (Config.RepPerDelivery or 0) or 0)
    setXP(Player, newXP)
    local after = infoFor(newXP)

    -- crate limit: count this crate; at the max the job ends and the break starts
    local limitReached, cooldownMins = false, nil
    if RecycleLimitOn() then
        local cfg = Config.CrateLimit or {}
        local max = math.max(1, math.floor(tonumber(cfg.max) or 200))
        cooldownMins = math.max(0, tonumber(cfg.cooldownMinutes) or 30)
        local count = (tonumber((Player.PlayerData.metadata or {}).recycle_count) or 0) + 1
        if count >= max then
            limitReached = true
            Player.Functions.SetMetaData('recycle_count', 0)
            Player.Functions.SetMetaData('recycle_cooldown', os.time() + math.floor(cooldownMins * 60))
        else
            Player.Functions.SetMetaData('recycle_count', count)
        end
    end

    s.mgStart, s.collectStart = nil, nil
    if limitReached then
        -- no next pile: the player has to go to the clipboard guy and end the job (the break is already running)
        s.stage, s.area, s.limitHit = 'assigned', nil, true
    else
        -- straight on to the next collection
        s.stage = 'assigned'
        s.area = pickArea(s)
    end

    cb(true, { repEnabled = RecycleSettings.rep, items = lines, money = money, info = after, levelUp = after.level > before.level, area = s.area,
        limitReached = limitReached, cooldownMinutes = cooldownMins, limitMax = limitReached and (tonumber((Config.CrateLimit or {}).max) or 200) or nil })
end)
