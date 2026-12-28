local KV = exports['kv-core']:GetCoreObject()

local occupied = {}   -- ['bedId'] = source
local treating = {}   -- [source] = { finishAt = ms }

-- ---------------------------------------------------------------------------
-- EMS on duty
-- ---------------------------------------------------------------------------
local emsNames = {}
for _, name in ipairs(Config.EMSJobs) do emsNames[name] = true end

local function CountEMSOnDuty()
    local count = 0
    for _, src in ipairs(KV.Functions.GetPlayers()) do
        local Player = KV.Functions.GetPlayer(src)
        local job = Player and Player.PlayerData and Player.PlayerData.job
        if job and job.onduty and (emsNames[job.name] or job.type == 'ems') then
            count = count + 1
        end
    end
    return count
end

-- single source of truth for "may this player use the local doctor right now?"
local function CanUseLocalDoctor(src)
    local ems = CountEMSOnDuty()
    if ems >= Config.BlockLocalDoctorAt then
        return false, 'Paramedics are on duty. Call EMS instead of the local doctor.'
    end

    local Player = KV.Functions.GetPlayer(src)
    if not Player then return false, 'Player not loaded.' end

    local price = Config.LocalDoctor.Price
    local cash = Player.Functions.GetMoney('cash') or 0
    local bank = Player.Functions.GetMoney('bank') or 0
    if cash < price and bank < price then
        return false, ('You cannot afford the local doctor ($%s).'):format(KV.Shared.CommaValue(price))
    end
    return true
end

-- ---------------------------------------------------------------------------
-- Beds
-- ---------------------------------------------------------------------------
local function broadcastBeds(target)
    TriggerClientEvent('kv-ambulance:client:beds', target or -1, occupied)
end

local function releaseBed(src)
    local changed = false
    for id, owner in pairs(occupied) do
        if owner == src then
            occupied[id] = nil
            changed = true
        end
    end
    treating[src] = nil
    if changed then broadcastBeds() end
end

RegisterNetEvent('kv-ambulance:server:requestBeds', function()
    broadcastBeds(source)
end)

KV.Functions.CreateCallback('kv-ambulance:claimBed', function(src, cb, bedId)
    bedId = tonumber(bedId)
    local bed = bedId and Config.Beds[bedId]
    if not bed then return cb(false, 'Invalid bed.') end

    local key = tostring(bedId)
    if occupied[key] and occupied[key] ~= src then
        return cb(false, 'This bed is already taken.')
    end

    -- must actually be standing near the bed
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then
        local c = GetEntityCoords(ped)
        if #(c - vec3(bed.x, bed.y, bed.z)) > (Config.BedRadius + 3.0) then
            return cb(false, 'You are too far from the bed.')
        end
    end

    releaseBed(src)
    occupied[key] = src
    broadcastBeds()
    cb(true)
end)

RegisterNetEvent('kv-ambulance:server:leaveBed', function()
    releaseBed(source)
end)

AddEventHandler('playerDropped', function()
    releaseBed(source)
end)

-- ---------------------------------------------------------------------------
-- Local doctor
-- ---------------------------------------------------------------------------
local function holdsBed(src)
    for _, owner in pairs(occupied) do
        if owner == src then return true end
    end
    return false
end

-- used when the menu opens so the option can be shown as unavailable
KV.Functions.CreateCallback('kv-ambulance:canLocalDoctor', function(src, cb)
    if not holdsBed(src) then return cb(false, 'You are not in a bed.') end
    local ok, reason = CanUseLocalDoctor(src)
    cb(ok, reason)
end)

-- authoritative check + charge. The client cannot skip this.
KV.Functions.CreateCallback('kv-ambulance:startTreatment', function(src, cb)
    if not holdsBed(src) then return cb(false, 'You are not in a bed.') end
    if treating[src] then return cb(false, 'You are already being treated.') end

    local ok, reason = CanUseLocalDoctor(src)
    if not ok then return cb(false, reason) end

    -- nothing is charged yet: you only pay if the treatment finishes (cancelling is free)
    treating[src] = { finishAt = GetGameTimer() + Config.LocalDoctor.Duration - 1500 }
    cb(true, Config.LocalDoctor.Duration)
end)

RegisterNetEvent('kv-ambulance:server:cancelTreatment', function()
    treating[source] = nil
end)

RegisterNetEvent('kv-ambulance:server:finishTreatment', function()
    local src = source
    local t = treating[src]
    if not t then return end
    -- ignore a client that skips the wait
    if GetGameTimer() < t.finishAt then return end
    treating[src] = nil

    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local price = Config.LocalDoctor.Price
    local paid = Player.Functions.RemoveMoney('cash', price, 'local-doctor')
        or Player.Functions.RemoveMoney('bank', price, 'local-doctor')
    if not paid then
        return KV.Functions.Notify(src, 'You could not pay the local doctor.', 'error')
    end

    TriggerClientEvent('KV:Client:Heal', src, 1000)
    if Config.LocalDoctor.HealsInjuries then KVA_ClearInjuries(src) end
    KV.Functions.Notify(src, 'The local doctor has patched you up.', 'success')
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then
        occupied = {}
        treating = {}
    end
end)
