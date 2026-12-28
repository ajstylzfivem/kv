local KV = exports['kv-core']:GetCoreObject()
local calls, nextId, last = {}, 0, {}

local function jobOf(src)
    local P = KV.Functions.GetPlayer(src)
    local job = P and P.PlayerData.job
    if job and Config.Jobs[job.name] and (not Config.RequireDuty or job.onduty) then return job.name, P end
end
local function nameOf(P)
    local ci = P.PlayerData.charinfo or {}
    return ((ci.firstname or '') .. ' ' .. (ci.lastname or ''))
end
-- 'Male' / 'Female' for the player who caused the call (charinfo.gender: 0 or 'male' = male, 1 or 'female' = female)
local function genderOf(src)
    local P = src and KV.Functions.GetPlayer(src)
    local g = P and P.PlayerData.charinfo and P.PlayerData.charinfo.gender
    g = tostring(g):lower()
    if g == '0' or g == 'm' or g == 'male' then return 'Male' end
    if g == '1' or g == 'f' or g == 'female' then return 'Female' end
end
local function each(jobs, fn)
    for _, id in ipairs(KV.Functions.GetPlayers()) do
        local job = jobOf(id)
        if job and jobs[job] then fn(id) end
    end
end

-- exports['kv-dispatch']:Alert({ jobs = { 'police' }, title = 'Shots fired', message = '', coords = vector3, urgent = true })
local function alert(data, skip, only)
    if type(data) ~= 'table' or not data.coords then return end
    local first
    -- one call per service, so police and ambulance each have their own responders
    for _, job in ipairs(data.jobs or { 'police', 'ambulance' }) do
        nextId = nextId + 1
        local call = {
            id = nextId, job = job, jobs = { [job] = true },
            title = tostring((data.titles or {})[job] or data.title or 'Alert'):sub(1, 60),
            message = tostring(data.message or ''):sub(1, 180), urgent = data.urgent == true,
            gender = genderOf(data.src), x = data.coords.x, y = data.coords.y, z = data.coords.z, units = {}, at = os.time(), test = only,
        }
        calls[nextId] = call
        first = first or nextId
        if only then TriggerClientEvent('kv-dispatch:alert', only, call)
        else each(call.jobs, function(id) if id ~= skip then TriggerClientEvent('kv-dispatch:alert', id, call) end end) end
    end
    return first
end
exports('Alert', alert)

local function send(src, cfg, message, urgent)
    local ped = GetPlayerPed(src)
    if ped == 0 then return end
    local now = os.time()
    if now - (last[src] or 0) < Config.Cooldown then
        return TriggerClientEvent('kv-dispatch:note', src, 'Wait a moment before calling again', 'error')
    end
    last[src] = now
    alert({ jobs = cfg.jobs, title = cfg.title, message = message, coords = GetEntityCoords(ped), urgent = urgent, src = src }, src)
    TriggerClientEvent('kv-dispatch:note', src, 'Your call has been sent', 'success')
end

for command, cfg in pairs(Config.Commands) do
    RegisterCommand(command, function(src, args)
        if src == 0 then return end
        local message = table.concat(args, ' ')
        if message == '' then return TriggerClientEvent('kv-dispatch:note', src, ('Say what happened: /%s <message>'):format(command), 'error') end
        send(src, cfg, message, false)
    end, false)
end

RegisterCommand(Config.PanicCommand, function(src)
    if src == 0 then return end
    local job, P = jobOf(src)
    if not job then return end
    send(src, { jobs = { 'police', 'ambulance' }, title = 'Panic button' }, nameOf(P) .. ' needs urgent assistance', true)
end, false)

RegisterNetEvent('kv-dispatch:respond', function(id)
    local src = source
    local job, P = jobOf(src)
    local call = calls[tonumber(id) or 0]
    if not call or (call.test ~= src and (not job or not call.jobs[job])) then
        return TriggerClientEvent('kv-dispatch:note', src, 'That call is no longer available', 'error')
    end
    TriggerClientEvent('kv-dispatch:route', src, call)
    if call.units[src] then return end
    P = P or KV.Functions.GetPlayer(src)
    call.units[src] = nameOf(P)
    local names = {}
    for _, n in pairs(call.units) do names[#names + 1] = n end
    if call.test then return TriggerClientEvent('kv-dispatch:units', call.test, call.id, names) end
    each(call.jobs, function(to) TriggerClientEvent('kv-dispatch:units', to, call.id, names) end)
end)

-- active calls for one service, newest first (used by the MDT)
exports('GetCalls', function(job)
    local out = {}
    for _, c in pairs(calls) do
        if c.job == job and os.time() - c.at <= Config.Expire then
            local units = {}
            for _, n in pairs(c.units) do units[#units + 1] = n end
            out[#out + 1] = { id = c.id, job = c.job, gender = c.gender, title = c.title, message = c.message, urgent = c.urgent, x = c.x, y = c.y, units = units, age = os.time() - c.at }
        end
    end
    table.sort(out, function(a, b) return a.id > b.id end)
    return out
end)

-- clears a service's calls (one call if id is given), also from the screens and maps of everyone it was sent to
exports('ClearCalls', function(job, id)
    local gone = {}
    for cid, c in pairs(calls) do
        if c.job == job and (not id or cid == id) then
            gone[#gone + 1] = cid
            calls[cid] = nil
            if c.test then TriggerClientEvent('kv-dispatch:clear', c.test, { cid }) end
        end
    end
    if #gone > 0 then each({ [job] = true }, function(to) TriggerClientEvent('kv-dispatch:clear', to, gone) end) end
    return #gone
end)

-- automatic alerts from auto.lua
local autoLast, recent = {}, {}
local function auto(src, kind)
    if kind == 'officerdown' or kind == 'medicdown' then return end -- only the server picks these
    local job, P = jobOf(src)
    if kind == 'down' and job then kind = job == 'police' and 'officerdown' or 'medicdown' end
    local cfg = type(kind) == 'string' and Config.Auto[kind]
    local ped = GetPlayerPed(src)
    if not cfg or ped == 0 or (cfg.crime and job == 'police') then return end
    local now, key = os.time(), src .. kind
    if now - (autoLast[key] or 0) < cfg.wait then return end
    autoLast[key] = now
    local pos = GetEntityCoords(ped)
    for i = #recent, 1, -1 do
        local r = recent[i]
        if now - r.at > 60 then table.remove(recent, i)
        elseif not cfg.responder and r.kind == kind and #(r.pos - pos) < Config.MergeDistance then return end
    end
    recent[#recent + 1] = { kind = kind, pos = pos, at = now }
    local jobs = {}
    for service in pairs(Config.Jobs) do if cfg[service] then jobs[#jobs + 1] = service end end
    local id = alert({ jobs = jobs, titles = cfg, coords = pos, urgent = cfg.urgent, message = cfg.responder and nameOf(P) or '', src = src })
    if Config.Debug then print(('[kv-dispatch] %s from player %s, call %s'):format(kind, src, tostring(id))) end
end
RegisterNetEvent('kv-dispatch:auto', function(kind)
    if kind ~= 'down' then auto(source, kind) end
end)

-- watch kv-ambulance's downed flag here on the server, so nothing depends on the downed player's game
CreateThread(function()
    local wasDown = {}
    while true do
        Wait(1000)
        for _, id in ipairs(KV.Functions.GetPlayers()) do
            local down = Player(id).state.kvaDowned == true
            if down and not wasDown[id] then auto(id, 'down') end
            wasDown[id] = down
        end
    end
end)

-- /111 from kv-ambulance (a server only event, players cannot fake it)
AddEventHandler('kv-ambulance:call111', function(src, coords)
    local P = KV.Functions.GetPlayer(src)
    alert({ jobs = { 'ambulance' }, title = '111 call', message = P and nameOf(P) or '', coords = coords, src = src }, src)
end)

-- kv-police panic button
local panicLast = {}
RegisterNetEvent('kvp:panic', function()
    local src = source
    local job, P = jobOf(src)
    if job ~= 'police' or os.time() - (panicLast[src] or 0) < Config.Cooldown then return end
    panicLast[src] = os.time()
    alert({ jobs = { 'police' }, title = 'Officer panic button', message = nameOf(P) .. ' needs urgent assistance', coords = GetEntityCoords(GetPlayerPed(src)), urgent = true, src = src }, src)
end)

AddEventHandler('playerDropped', function() last[source] = nil end)
CreateThread(function()
    while true do
        Wait(30000)
        for id, call in pairs(calls) do
            if os.time() - call.at > Config.Expire then calls[id] = nil end
        end
    end
end)

-- admin test panel
local function isAdmin(src) return src > 0 and IsPlayerAceAllowed(src, 'kvdispatch.admin') end

local function tests()
    local out = {}
    local function add(key, group, titles, urgent)
        local jobs = {}
        for _, job in ipairs({ 'police', 'ambulance' }) do if titles[job] then jobs[#jobs + 1] = job end end
        out[#out + 1] = { key = key, group = group, titles = titles, jobs = jobs, urgent = urgent == true }
    end
    local kinds = {}
    for kind in pairs(Config.Auto) do kinds[#kinds + 1] = kind end
    table.sort(kinds)
    for _, kind in ipairs(kinds) do add(kind, 'Automatic', Config.Auto[kind], Config.Auto[kind].urgent) end
    for _, command in ipairs({ '999', '999p', '999a' }) do
        local cfg = Config.Commands[command]
        if cfg then
            local titles = {}
            for _, job in ipairs(cfg.jobs) do titles[job] = cfg.title end
            add(command, 'Calls', titles)
        end
    end
    add('111', 'Calls', { ambulance = '111 call' })
    add('panic', 'Calls', { police = 'Panic button', ambulance = 'Panic button' }, true)
    add('pdpanic', 'Calls', { police = 'Officer panic button' }, true)
    return out
end

RegisterCommand(Config.TestCommand, function(src)
    if not isAdmin(src) then
        if src > 0 then TriggerClientEvent('kv-dispatch:note', src, 'Admins only', 'error') end
        return
    end
    TriggerClientEvent('kv-dispatch:test', src, tests())
end, false)

RegisterNetEvent('kv-dispatch:testSend', function(key, onlyMe)
    local src = source
    if not isAdmin(src) then return end
    local coords = GetEntityCoords(GetPlayerPed(src))
    for _, t in ipairs(tests()) do
        if key == 'all' or key == t.key then
            local titles = {}
            for job, title in pairs(t.titles) do if job == 'police' or job == 'ambulance' then titles[job] = 'TEST: ' .. title end end
            alert({ jobs = t.jobs, titles = titles, coords = coords, urgent = t.urgent, message = 'Admin test: ' .. t.key, src = src }, nil, onlyMe and src or nil)
        end
    end
end)
