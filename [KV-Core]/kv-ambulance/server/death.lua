-- ---------------------------------------------------------------------------
-- /111 from a dead player -> every on-duty ambulance crew member gets a notification and a GPS blip.
-- ---------------------------------------------------------------------------
local D = Config.Death
if not (D and D.Enabled) then return end

local KV = exports['kv-core']:GetCoreObject()

local lastCall = {}     -- [src] = os.time()
local active = {}       -- [src] = true while their call is open

local function nameOf(src)
    local Player = KV.Functions.GetPlayer(src)
    local ci = Player and Player.PlayerData and Player.PlayerData.charinfo or {}
    local n = ((ci.firstname or '') .. ' ' .. (ci.lastname or '')):gsub('^%s+', ''):gsub('%s+$', '')
    return n ~= '' and n or 'Someone'
end

local function crew(except)
    local out = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if id ~= except and KVA_IsOnDutyEMS and KVA_IsOnDutyEMS(id) then out[#out + 1] = id end
    end
    return out
end

RegisterNetEvent('kv-ambulance:server:call111', function()
    local src = source
    local now = os.time()
    if lastCall[src] and now - lastCall[src] < (tonumber(D.AlertCooldown) or 60) then return end

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end
    -- the server checks the health itself: unless CallWhenAlive is on, only someone who is really downed can call
    local isDown = GetEntityHealth(ped) <= (Config.Treat.DeadHealth or 0)
    if not isDown and not D.CallWhenAlive then
        return KV.Functions.Notify(src, 'You can only call 111 when you are dead.', 'error')
    end
    lastCall[src] = now

    local coords = GetEntityCoords(ped)          -- from the server, never from the client
    local name = nameOf(src)
    local list = crew(src)
    active[src] = true

    for _, id in ipairs(list) do
        KV.Functions.Notify(id, ('111 call: %s %s. Their location is marked on your map.'):format(name, isDown and 'is down' or 'needs an ambulance'), 'error')
        TriggerClientEvent('kv-ambulance:client:call111Blip', id, src, { x = coords.x, y = coords.y, z = coords.z }, name)
    end

    TriggerEvent('kv-ambulance:call111', src, coords, #list)    -- for other server scripts (dispatch etc.)
    if #list > 0 then
        KV.Functions.Notify(src, 'The ambulance crew has been alerted.', 'success')
    else
        KV.Functions.Notify(src, 'Nobody from the ambulance crew is on duty right now.', 'info')
    end
    TriggerClientEvent('kv-ambulance:client:call111Result', src, true)
end)

-- the patient is up again (revived, healed or respawned): take their blip off the crew's maps
RegisterNetEvent('kv-ambulance:server:downedEnded', function()
    local src = source
    lastCall[src] = nil
    if not active[src] then return end
    active[src] = nil
    for _, id in ipairs(crew(nil)) do
        TriggerClientEvent('kv-ambulance:client:call111Clear', id, src)
    end
end)

-- respawning at the hospital also fills up food and water
RegisterNetEvent('kv-ambulance:server:respawnNeeds', function()
    local src = source
    if not D.AllowRespawn then return end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or GetEntityHealth(ped) > (Config.Treat.DeadHealth or 0) then return end   -- only a really downed player

    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    if D.RespawnFood ~= nil then Player.Functions.SetMetaData('hunger', math.max(0, math.min(100, tonumber(D.RespawnFood) or 100))) end
    if D.RespawnWater ~= nil then Player.Functions.SetMetaData('thirst', math.max(0, math.min(100, tonumber(D.RespawnWater) or 100))) end
end)

AddEventHandler('playerDropped', function()
    local src = source
    lastCall[src] = nil
    if active[src] then
        active[src] = nil
        for _, id in ipairs(crew(nil)) do
            TriggerClientEvent('kv-ambulance:client:call111Clear', id, src)
        end
    end
end)
