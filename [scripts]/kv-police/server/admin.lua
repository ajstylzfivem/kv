local types = { duty='Duty point', armoury='Armoury', scanner='Fingerprint scanner', garage='Garage', evidence='Evidence lockers', cell='Cell', release='Release point' }

local function publish()
    save('points', Points)
    GlobalState.pdPoints = Points
end

-- global: main.lua reads it
Points = getData('points')
if not Points then
    Points = {}
    for kind, list in pairs(Config.Points) do
        Points[kind] = {}
        for i, p in ipairs(list) do
            local c = p.coords
            Points[kind][i] = { id = p.id or (kind .. i), label = p.label, x = c.x, y = c.y, z = c.z, h = c.w }
        end
    end
end
for kind in pairs(types) do Points[kind] = Points[kind] or {} end
publish()

local function find(kind, id)
    for i, p in ipairs(Points[kind] or {}) do
        if p.id == id then return p, i end
    end
end

local function here(src)
    local ped = GetPlayerPed(src)
    local c = GetEntityCoords(ped)
    return c.x, c.y, c.z, GetEntityHeading(ped)
end

local Blips = getData('blips', {})
GlobalState.pdBlips = Blips

local function clamp(v, lo, hi, default)
    v = tonumber(v) or default
    return math.max(lo, math.min(hi, v))
end

local function blipAction(src, d)
    local index
    for i, b in ipairs(Blips) do
        if b.id == d.id then index = i end
    end
    if d.action == 'blipSave' then
        local b = index and Blips[index]
        if not b then
            if #Blips >= 100 then return note(src, 'Blip limit reached', 'error') end
            local x, y, z = here(src)
            b = { id = ('blip%d_%d'):format(os.time(), math.random(9999)), x = x, y = y, z = z }
            Blips[#Blips + 1] = b
        end
        local label = tostring(d.label or ''):sub(1, 40)
        b.label = label ~= '' and label or 'Police'
        b.sprite = math.floor(clamp(d.sprite, 0, 1000, 60))
        b.colour = math.floor(clamp(d.colour, 0, 85, 38))
        b.scale = clamp(d.scale, 0.4, 2.0, 0.8)
        b.short = d.short and true or false
        b.who = d.who == 'police' and 'police' or 'all'
    elseif not index then
        return
    elseif d.action == 'blipMove' then
        Blips[index].x, Blips[index].y, Blips[index].z = here(src)
    elseif d.action == 'blipDelete' then
        table.remove(Blips, index)
    elseif d.action == 'blipGoto' then
        local b = Blips[index]
        return SetEntityCoords(GetPlayerPed(src), b.x, b.y, b.z, false, false, false, false)
    end
    save('blips', Blips)
    GlobalState.pdBlips = Blips
    return true
end

local function openAdmin(src, kind)
    local players, ranks = {}, {}
    for _, p in ipairs(GetPlayers()) do
        local id = tonumber(p)
        players[#players + 1] = { id = id, name = GetPlayerName(id), officer = Bridge.Officer(id), duty = Bridge.OnDuty(id) }
    end
    for g = 0, #Config.Ranks do ranks[#ranks + 1] = Config.Ranks[g] end
    TriggerClientEvent('kvp:ui', src, { view = 'admin', blips = Blips, points = Points, types = types, type = kind, players = players, ranks = ranks, units = Config.Units })
end

RegisterCommand('pdadmin', function(src)
    if src == 0 then return end
    if not isAdmin(src) then return note(src, 'You do not have permission', 'error') end
    openAdmin(src)
end)

RegisterCommand('pdblips', function(src)
    if src == 0 then return end
    if not isAdmin(src) then return note(src, 'You do not have permission', 'error') end
    openAdmin(src, 'blips')
end)

RegisterNetEvent('kvp:admin', function(d)
    local src = source
    if not isAdmin(src) or type(d) ~= 'table' then return end
    local kind = types[d.type] and d.type

    if type(d.action) == 'string' and d.action:sub(1, 4) == 'blip' then
        blipAction(src, d)
    elseif d.action == 'add' and kind then
        local x, y, z, h = here(src)
        local label = tostring(d.label or ''):sub(1, 40)
        if label == '' then label = types[kind] end
        table.insert(Points[kind], { id = ('%s%d_%d'):format(kind, os.time(), math.random(9999)), label = label, x = x, y = y, z = z, h = h })
        publish()
    elseif (d.action == 'move' or d.action == 'delete' or d.action == 'goto') and kind then
        local p, i = find(kind, d.id)
        if not p then return end
        if d.action == 'move' then
            p.x, p.y, p.z, p.h = here(src)
            publish()
        elseif d.action == 'delete' then
            table.remove(Points[kind], i)
            publish()
        else
            return SetEntityCoords(GetPlayerPed(src), p.x, p.y, p.z, false, false, false, false)
        end
    elseif d.action == 'hire' then
        local id, g = tonumber(d.id), tonumber(d.grade)
        if id and GetPlayerName(id) and g and Config.Ranks[g] and Config.Units[d.unit] then
            if Bridge.Hire(id, g, d.unit) then
                sync(id)
                note(id, 'You are now ' .. Config.Ranks[g] .. ' (' .. Config.Units[d.unit] .. ')', 'success')
            else
                note(src, 'Could not set their police job', 'error')
            end
        end
    elseif d.action == 'fire' then
        local id = tonumber(d.id)
        if id and GetPlayerName(id) then
            Bridge.ReturnWeapons(id, Config.Items)
            stopEscort(id)
            Bridge.Fire(id)
            sync(id)
        end
    end
    openAdmin(src, kind)
end)

local function atKind(src, kind, id, dist)
    local p = find(kind, id)
    if p and #(GetEntityCoords(GetPlayerPed(src)) - vec3(p.x, p.y, p.z)) <= (dist or 3.0) then return p end
end

RegisterNetEvent('kvp:duty', function(id)
    local src = source
    if not Bridge.Officer(src) or Player(src).state.cuffed or not atKind(src, 'duty', id) then return end
    local on = not Bridge.OnDuty(src)
    Bridge.SetDuty(src, on)
    if not on then
        stopEscort(src)
        Bridge.ReturnWeapons(src, Config.Items)
    end
    sync(src)
    note(src, on and 'You are on duty' or 'You are off duty. Kit returned', 'success')
end)

-- garage
local function mayDrive(o, v)
    local need = v.cert or v.unit
    return o.grade >= v.minGrade and (not need or o.certs[need] == true)
end

RegisterNetEvent('kvp:openGarage', function(id)
    local src = source
    local o, p = officerOf(src), atKind(src, 'garage', id)
    if not o or not p then return end
    local list = {}
    for _, v in ipairs(Config.Vehicles) do
        if mayDrive(o, v) then list[#list + 1] = { model = v.model, label = v.label } end
    end
    TriggerClientEvent('kvp:ui', src, { view = 'garage', id = id, title = p.label, vehicles = list })
end)

RegisterNetEvent('kvp:garage', function(id, model)
    local src = source
    local o, p = officerOf(src), atKind(src, 'garage', id, 6.0)
    if not o or not p then return end
    for _, v in ipairs(Config.Vehicles) do
        if v.model == model and mayDrive(o, v) then return TriggerClientEvent('kvp:spawn', src, v.model, p) end
    end
end)

-- panic button
local lastPanic = {}
RegisterNetEvent('kvp:panic', function()
    local src = source
    if not officerOf(src) or os.time() - (lastPanic[src] or 0) < 30 then return end
    lastPanic[src] = os.time()
    local c = GetEntityCoords(GetPlayerPed(src))
    for _, p in ipairs(GetPlayers()) do
        local id = tonumber(p)
        if officerOf(id) then TriggerClientEvent('kvp:panicAlert', id, c, GetPlayerName(src)) end
    end
end)
AddEventHandler('playerDropped', function() lastPanic[source] = nil end)

-- evidence lockers: press E at the point, enter a locker number, that numbered stash opens
RegisterNetEvent('kvp:openEvidence', function(id)
    local src = source
    local o, p = officerOf(src), atKind(src, 'evidence', id)
    if not o or not p or Player(src).state.cuffed then return end
    if o.grade < (Config.Evidence.minGrade or 0) then return note(src, 'Your rank cannot use the evidence lockers', 'error') end
    TriggerClientEvent('kvp:ui', src, { view = 'evidence', id = id, title = p.label, max = Config.Evidence.maxNumber })
end)

RegisterNetEvent('kvp:evidence', function(id, number)
    local src = source
    local o, p = officerOf(src), atKind(src, 'evidence', id, 4.0)
    if not o or not p or Player(src).state.cuffed then return end
    if o.grade < (Config.Evidence.minGrade or 0) then return end
    local n = tonumber(number)
    if not n or n ~= n or n % 1 ~= 0 or n < 1 or n > Config.Evidence.maxNumber then
        return note(src, ('Locker numbers run from 1 to %d'):format(Config.Evidence.maxNumber), 'error')
    end
    n = math.floor(n)
    local stash = 'kvp_evidence_' .. n
    if Bridge.OpenStash(src, stash, 'Evidence locker ' .. n, Config.Evidence.slots, Config.Evidence.weight, n) then
        print(('[kv-police] %s opened evidence locker %d'):format(GetPlayerName(src), n))
    else
        note(src, 'No supported inventory found. See Config.Evidence in config.lua', 'error')
    end
end)
