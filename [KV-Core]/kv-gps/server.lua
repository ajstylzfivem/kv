local KV = exports['kv-core']:GetCoreObject()

-- ---------------------------------------------------------------------------
-- GPS tracker (passive)
--   No need to "use" it: while the item is in your inventory the tracker is ON, drop / lose it and it is OFF.
--     * you see every on-duty member of every service (blue police / green EMS / red fire, plus any you add) on your map
--     * you are one of those dots yourself while you carry a tracker (when you are on duty in a service)
--   The server does all of it: it reads the positions itself and only sends them to players who carry a tracker.
-- ---------------------------------------------------------------------------
local services = {}          -- [key] = definition (from Config.Services and exports['kv-gps']:RegisterService)
local order = {}             -- service keys in the order they are checked
local viewing = {}           -- [src] = true while that player carries a tracker (client was told it is on)

local function addService(key, def)
    if type(key) ~= 'string' or type(def) ~= 'table' then return false end
    if not services[key] then order[#order + 1] = key end
    services[key] = {
        label = def.label or key,
        color = def.color or 3,
        jobs = def.jobs or {},
        types = def.types or {},
        check = def.check,
        useKvAmbulance = def.useKvAmbulance,
    }
    return true
end

for _, key in ipairs({ 'police', 'ems', 'fire' }) do
    if Config.Services[key] then addService(key, Config.Services[key]) end
end
for key, def in pairs(Config.Services) do
    if not services[key] then addService(key, def) end
end

local function contains(list, value)
    for _, v in ipairs(list or {}) do
        if v == value then return true end
    end
    return false
end

-- which service is this player in right now (on duty), or nil
local function serviceOf(src, Player)
    Player = Player or KV.Functions.GetPlayer(src)
    if not Player or not Player.PlayerData then return nil end
    local job = Player.PlayerData.job
    if not job then return nil end
    if Config.RequireOnDuty and not job.onduty then return nil end

    for _, key in ipairs(order) do
        local s = services[key]
        local match = false

        if s.check then
            local ok, res = pcall(s.check, src, Player)
            match = ok and res and true or false
        elseif s.useKvAmbulance and GetResourceState('kv-ambulance') == 'started' then
            -- kv-ambulance decides who counts as on-duty EMS
            local ok, res = pcall(function() return exports['kv-ambulance']:IsOnDutyEMS(src) end)
            match = ok and res and true or false
        else
            match = contains(s.jobs, job.name) or contains(s.types, job.type)
        end

        if match then return key end
    end
    return nil
end

local function say(src, text, kind)
    KV.Functions.Notify(src, text, kind or 'info', 4000)
end

-- the label of a dot (see Config.BlipName / Config.NameFormat)
local function labelOf(Player, serviceLabel)
    local ci = Player and Player.PlayerData and Player.PlayerData.charinfo or {}
    local first, last = tostring(ci.firstname or ''), tostring(ci.lastname or '')
    local name
    if Config.NameFormat == 'first' then name = first
    elseif Config.NameFormat == 'last' then name = last
    else name = (first .. ' ' .. last) end
    name = name:gsub('^%s+', ''):gsub('%s+$', '')

    if Config.BlipName == 'service' or name == '' then return serviceLabel end
    if Config.BlipName == 'both' then return serviceLabel .. ' - ' .. name end
    return name
end

local function carries(Player)
    return Player and Player.Functions.GetItemByName(Config.Item) ~= nil
end

local function setViewing(src, on)
    if on and not viewing[src] then
        viewing[src] = true
        TriggerClientEvent('kv-gps:client:state', src, true)
    elseif not on and viewing[src] then
        viewing[src] = nil
        TriggerClientEvent('kv-gps:client:state', src, false)   -- clears every dot on that player's map
    end
end

-- ---------------------------------------------------------------------------
-- Position updates
-- ---------------------------------------------------------------------------
CreateThread(function()
    while true do
        Wait(Config.UpdateInterval)

        local viewers, units = {}, {}

        for _, src in ipairs(KV.Functions.GetPlayers()) do
            local Player = KV.Functions.GetPlayer(src)
            local has = carries(Player)
            local key = Player and serviceOf(src, Player)

            -- who looks: everybody carrying a tracker (or only service members when AnyoneCanUse = false)
            if has and (Config.AnyoneCanUse or key) then
                viewers[#viewers + 1] = src
                setViewing(src, true)
            else
                setViewing(src, false)
            end

            -- who is shown: on-duty service members (who must carry a tracker when UnitsNeedTracker is on)
            if key and (has or not Config.UnitsNeedTracker) then
                local ped = GetPlayerPed(src)
                if ped and ped ~= 0 then
                    local c = GetEntityCoords(ped)
                    local s = services[key]
                    units[#units + 1] = { id = src, c = s.color, l = labelOf(Player, s.label), x = c.x, y = c.y, z = c.z }
                end
            end
        end

        for _, src in ipairs(viewers) do
            local list = {}
            local me = GetPlayerPed(src)
            local mc = (me and me ~= 0) and GetEntityCoords(me) or nil
            for _, u in ipairs(units) do
                if u.id ~= src or Config.ShowSelf then
                    if Config.SeeDistance > 0 and mc then
                        if #(mc - vec3(u.x, u.y, u.z)) <= Config.SeeDistance then list[#list + 1] = u end
                    else
                        list[#list + 1] = u
                    end
                end
            end
            TriggerClientEvent('kv-gps:client:positions', src, list)
        end
    end
end)

AddEventHandler('playerDropped', function()
    viewing[source] = nil
end)

-- ---------------------------------------------------------------------------
-- Exports (for your other scripts)
-- ---------------------------------------------------------------------------
exports('RegisterService', addService)

exports('RemoveService', function(key)
    if not services[key] then return false end
    services[key] = nil
    for i, k in ipairs(order) do
        if k == key then table.remove(order, i) break end
    end
    return true
end)

-- true while the player carries a tracker
exports('IsTracking', function(src) return viewing[src] == true end)

-- which service a player is in right now (on duty), or nil
exports('GetService', function(src) return serviceOf(src) end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for src in pairs(viewing) do
        TriggerClientEvent('kv-gps:client:state', src, false)
    end
end)
