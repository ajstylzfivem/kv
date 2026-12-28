-- kv-mechanic service system (client): reports crash damage, cuts the engine out, runs the service bay
local KV = exports['kv-core']:GetCoreObject()
local S = Config.Service

MechanicService = {}
local working = false
local panel = false
local stash = nil        -- the job whose parts stash is open: { veh, label, needs }
local asked = {}        -- [veh] = game timer of the last condition request
local settling = {}     -- [veh] = game timer until which damage is being put back (not a crash)
local flushDamage = function() end   -- set further down: saves the damage of every car this client owns, right now

local function notify(text, kind) KV.Functions.Notify(text, kind or 'info', 6000) end

local function playerJob()
    local pd = KV.Functions.GetPlayerData()
    return pd and pd.job and pd.job.name or ''
end

local function serviceable(veh)
    local class = GetVehicleClass(veh)
    for _, c in ipairs(S.SkipClasses) do if c == class then return false end end
    return true
end

local function drivenVehicle()
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 or GetPedInVehicleSeat(veh, -1) ~= ped or not serviceable(veh) then return nil end
    return veh
end

-- ask the server to put the saved condition on a car that does not have it yet
local function ensureCondition(veh)
    if not NetworkGetEntityIsNetworked(veh) or Entity(veh).state.kvServiceHealth ~= nil then return end
    if asked[veh] and GetGameTimer() - asked[veh] < 3000 then return end
    asked[veh] = GetGameTimer()
    KV.Functions.TriggerCallback('kv-mechanic:service:get', function() end, NetworkGetNetworkIdFromEntity(veh))
end

-- ---------------------------------------------------------------------------------------------
-- Wear: only drops in body / engine health count, so repairs never add wear
-- ---------------------------------------------------------------------------------------------
local function healthOf(veh)
    return math.max(0.0, GetVehicleBodyHealth(veh)), math.max(0.0, GetVehicleEngineHealth(veh))
end

CreateThread(function()
    local car, netId, body, engine, total, sentAt = nil, nil, 0, 0, 0, 0
    local function flush()
        if total > 0 and netId then TriggerServerEvent('kv-mechanic:service:wear', netId, total) end
        total, sentAt = 0, GetGameTimer()
    end
    while true do
        Wait(250)
        local veh = S.Enabled and drivenVehicle() or nil
        if veh and not NetworkGetEntityIsNetworked(veh) then veh = nil end
        if veh ~= car then
            flush()
            if car then flushDamage() end      -- stepped out / swapped car: save its damage now
            car, netId = veh, nil
            if car then
                netId = NetworkGetNetworkIdFromEntity(car)
                body, engine = healthOf(car)
                asked[car] = nil
                -- always register as driver, even if the state bag is already there
                KV.Functions.TriggerCallback('kv-mechanic:service:get', function() end, netId)
            end
        elseif car and S.SaveDamage and (not Entity(car).state.kvDamageReady or (settling[car] or 0) > GetGameTimer()) then
            body, engine = healthOf(car)      -- saved damage being put back must not count as a new crash
        elseif car then
            local b, e = healthOf(car)
            local hit = math.max(0.0, body - b) + math.max(0.0, engine - e)
            if hit >= S.MinHit then total = total + hit end
            body, engine = b, e
            if total > 0 and GetGameTimer() - sentAt >= 1500 then flush() end
        end
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Service light: amber when a part is due, red when urgent. Only the driver sees it.
-- ---------------------------------------------------------------------------------------------
CreateThread(function()
    local shown = ''
    while true do
        Wait(500)
        local veh = S.Enabled and S.ShowLight and not IsPauseMenuActive() and drivenVehicle() or nil
        local level = veh and Entity(veh).state.kvServiceLevel or 0
        local health = veh and Entity(veh).state.kvServiceHealth or 100
        local now = level .. ':' .. (level > 0 and health or '')
        if now ~= shown then
            shown = now
            SendNUIMessage({ action = 'service:light', level = level, health = health })
        end
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Urgent: the engine keeps cutting out. The worse the car, the more often.
-- ---------------------------------------------------------------------------------------------
CreateThread(function()
    local nextStall, car = nil, nil
    while true do
        Wait(500)
        local veh = S.Enabled and drivenVehicle() or nil
        if veh and Entity(veh).state.kvServiceLevel == 2 then
            local health = tonumber(Entity(veh).state.kvServiceHealth) or 0
            local share = math.max(0.0, math.min(1.0, health / math.max(1, S.UrgentAt)))
            local gap = (S.Stall.MinGap + (S.Stall.MaxGap - S.Stall.MinGap) * share) * 1000
            if veh ~= car or not nextStall then
                car, nextStall = veh, GetGameTimer() + math.floor(gap / 2)
            elseif GetGameTimer() >= nextStall and GetIsVehicleEngineRunning(veh) then
                notify('The engine cut out. This car badly needs a service.', 'error')
                local untilTime = GetGameTimer() + S.Stall.Off * 1000
                while GetGameTimer() < untilTime and drivenVehicle() == veh and Entity(veh).state.kvServiceLevel == 2 do
                    SetVehicleEngineOn(veh, false, true, true)
                    Wait(0)
                end
                if DoesEntityExist(veh) and GetVehicleEngineHealth(veh) > 0 then SetVehicleEngineOn(veh, true, false, false) end
                nextStall = GetGameTimer() + math.floor(gap * (0.8 + math.random() * 0.4))
            end
        else
            car, nextStall = nil, nil
        end
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Service bay
-- ---------------------------------------------------------------------------------------------
local bay = nil     -- the service bay the alert box belongs to

-- the nearest car on the bay (mechanics work on foot)
local function bayVehicle(loc)
    if IsPedInAnyVehicle(PlayerPedId(), false) then return nil end
    local best, bestD = nil, loc.radius + 1.5
    for _, v in ipairs(GetGamePool('CVehicle')) do
        local d = #(GetEntityCoords(v) - loc.coords)
        if d < bestD and serviceable(v) then best, bestD = v, d end
    end
    return best
end

function MechanicService.CanUse(loc)
    if not S.Enabled or working or panel or IsEntityDead(PlayerPedId()) then return false end
    if not Mechanic.ShopHasJob(loc.shop, playerJob()) then return false end
    local veh = bayVehicle(loc)
    if not veh or GetEntitySpeed(veh) > Config.MaxSpeed then return false end
    ensureCondition(veh)
    return true
end

function MechanicService.Options(loc)
    bay = loc
    return { { label = 'Inspect vehicle', sub = 'Check each part and service it', onSelect = 'kv-mechanic:service:menu' } }
end

local function target()
    local veh = bay and bayVehicle(bay)
    if not veh or not NetworkGetEntityIsNetworked(veh) then return nil end
    return veh, NetworkGetNetworkIdFromEntity(veh)
end

local function closePanel()
    if not panel then return end
    panel = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'service:close' })
end

AddEventHandler('kv-mechanic:service:menu', function()
    if working or panel then return end
    local veh, netId = target()
    if not veh then return notify('There is no car on the service bay.', 'error') end
    KV.Functions.TriggerCallback('kv-mechanic:service:parts', function(res)
        if not res or not res.ok then return notify(res and res.error or 'The garage did not answer.', 'error') end
        panel = true
        SetNuiFocus(true, true)
        res.action = 'service:open'
        SendNUIMessage(res)
    end, netId)
end)

RegisterNUICallback('serviceClose', function(_, cb) cb({}) closePanel() end)

local PANEL = 'kv_mechanic_parts'

local function stashPanel(data)
    local pd = data or KV.Functions.GetPlayerData() or {}
    local list = type((pd.metadata or {}).mechanic_parts) == 'table' and pd.metadata.mechanic_parts or {}
    local slots, items, wanted, names, byName = {}, {}, {}, {}, {}
    for _, n in ipairs(stash.needs) do
        names[#names + 1], byName[n.name] = n.name, n
        wanted[#wanted + 1] = ('%dx %s'):format(n.amount, n.label)
    end
    for i = 1, stash.slots do slots[i] = { label = 'Material', accepts = names } end
    for _, e in ipairs(list) do
        local n = byName[e.name]
        if n then
            items[#items + 1] = { slot = e.slot, name = e.name, label = n.label, amount = e.amount, weight = n.weight,
                description = '', image = n.image, useable = false, info = {} }
        end
    end
    return { id = PANEL, title = stash.label .. ' parts', event = 'kv-mechanic:server:partMove', slots = slots, items = items,
        hint = 'Put in ' .. table.concat(wanted, ', ') .. ', then close the inventory.' }
end

local function doWork(veh, label, duration)
    local ped = PlayerPedId()
    TaskTurnPedToFaceEntity(ped, veh, 800)
    Wait(800)
    local hood = label == 'Engine' or label == 'Radiator'
    if hood then
        NetworkRequestControlOfEntity(veh)
        Wait(200)
        SetVehicleDoorOpen(veh, 4, false, false)
    end
    RequestAnimDict('mini@repair')
    local t = 0
    while not HasAnimDictLoaded('mini@repair') and t < 50 do Wait(50) t = t + 1 end

    SendNUIMessage({ action = 'progress', label = 'Servicing ' .. label:lower(), duration = duration, hint = 'Backspace to cancel' })

    local start, cancelled = GetGameTimer(), false
    while GetGameTimer() - start < duration do
        Wait(0)
        for _, c in ipairs({ 21, 22, 23, 24, 25, 30, 31, 47, 58, 140, 141, 142, 143 }) do DisableControlAction(0, c, true) end
        local p = PlayerPedId()
        if IsEntityDead(p) or not DoesEntityExist(veh) or IsControlJustPressed(0, S.Cancel)
            or IsPedInAnyVehicle(p, false) or GetEntitySpeed(veh) > Config.MaxSpeed
            or #(GetEntityCoords(p) - GetEntityCoords(veh)) > 6.0 then
            cancelled = true
            break
        end
        if not IsEntityPlayingAnim(p, 'mini@repair', 'fixing_a_ped', 3) then
            TaskPlayAnim(p, 'mini@repair', 'fixing_a_ped', 8.0, -8.0, -1, 1, 0.0, false, false, false)
        end
    end

    ClearPedTasks(PlayerPedId())
    RemoveAnimDict('mini@repair')
    if hood and DoesEntityExist(veh) then SetVehicleDoorShut(veh, 4, false) end

    if cancelled then
        TriggerServerEvent('kv-mechanic:service:cancel')
        SendNUIMessage({ action = 'progressStop', result = 'fail' })
        working = false
        return notify('Service cancelled. Your materials were given back.')
    end

    KV.Functions.TriggerCallback('kv-mechanic:service:finish', function(done)
        working = false
        local ok = done and done.ok
        SendNUIMessage({ action = 'progressStop', result = ok and 'done' or 'fail' })
        notify(ok and (label .. ' serviced.') or (done and done.error or 'Could not service the vehicle.'), ok and 'success' or 'error')
    end)
end

local function stashDone()
    local job = stash
    if not job then return end
    stash = nil
    KV.Functions.TriggerCallback('kv-mechanic:service:load', function(res)
        if not res or not res.ok then
            working = false
            return notify(res and res.error or 'The garage did not answer. Try again.', 'error')
        end
        doWork(job.veh, job.label, res.duration or S.Duration)
    end)
end

local function servicePart(partId)
    if working then return end
    local veh, netId = target()
    if not veh then return notify('There is no car on the service bay.', 'error') end
    if GetResourceState('kv-inventory') ~= 'started' then return notify('The inventory is not running.', 'error') end
    working = true

    KV.Functions.TriggerCallback('kv-mechanic:service:begin', function(res)
        if not res or not res.ok then
            working = false
            return notify(res and res.error or 'The garage did not answer. Try again.', 'error')
        end
        stash = { veh = veh, label = res.label, needs = res.needs, slots = res.slots }
        exports['kv-inventory']:OpenWithPanel(stashPanel())
        -- the inventory refuses to open when you are dead / down
        SetTimeout(600, function()
            if stash and not exports['kv-inventory']:IsInventoryOpen() then stashDone() end
        end)
    end, netId, partId)
end

AddEventHandler('kv-inventory:client:panelClosed', function(id)
    if id == PANEL then stashDone() end
end)

RegisterNetEvent('KV:Player:SetPlayerData', function(data)
    if not stash or not exports['kv-inventory']:IsInventoryOpen() then return end
    local pd = type(data) == 'table' and data.metadata and data or nil
    exports['kv-inventory']:UpdatePanel(stashPanel(pd))
end)

RegisterNUICallback('serviceStart', function(data, cb)
    cb({})
    if not panel then return end
    closePanel()
    servicePart(data and data.part)
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then closePanel() end
end)

-- sent to the player who owns the car once a service is paid for in materials
RegisterNetEvent('kv-mechanic:client:serviceFix', function(netId, part)
    if not NetworkDoesNetworkIdExist(netId) then return end
    local veh = NetworkGetEntityFromNetworkId(netId)
    if not DoesEntityExist(veh) then return end
    if part == 'tyres' then for i = 0, 7 do SetVehicleTyreFixed(veh, i) end return end
    if part ~= 'engine' then return end
    SetVehicleEngineHealth(veh, 1000.0)
    SetVehicleUndriveable(veh, false)
end)

-- ---------------------------------------------------------------------------------------------
-- Job stash
-- ---------------------------------------------------------------------------------------------
local JOBSTASH = 'kv_mechanic_jobstash'
local jobStash = nil     -- { shop, slots, items } while open

local function jobPanel()
    local slots = {}
    for i = 1, jobStash.slots do slots[i] = { label = '' } end
    return { id = JOBSTASH, title = jobStash.shop .. ' stash', event = 'kv-mechanic:server:jobStashMove',
        slots = slots, items = jobStash.items, hint = 'Shared with everyone who works here.' }
end

local function closeJobStash()
    if not jobStash then return end
    jobStash = nil
    TriggerServerEvent('kv-mechanic:server:jobStashClosed')
end

function MechanicService.CanStash(loc)
    local ped = PlayerPedId()
    return not working and not panel and not jobStash and not IsEntityDead(ped)
        and not IsPedInAnyVehicle(ped, false) and Mechanic.ShopHasJob(loc.shop, playerJob())
end

AddEventHandler('kv-mechanic:jobstash:open', function()
    if working or panel or jobStash then return end
    if GetResourceState('kv-inventory') ~= 'started' then return notify('The inventory is not running.', 'error') end
    KV.Functions.TriggerCallback('kv-mechanic:jobstash:open', function(res)
        if not res or not res.ok then return notify(res and res.error or 'The stash did not answer.', 'error') end
        jobStash = res
        exports['kv-inventory']:OpenWithPanel(jobPanel())
        SetTimeout(600, function()
            if jobStash and not exports['kv-inventory']:IsInventoryOpen() then closeJobStash() end
        end)
    end)
end)

RegisterNetEvent('kv-mechanic:client:jobStash', function(items)
    if not jobStash then return end
    jobStash.items = items
    exports['kv-inventory']:UpdatePanel(jobPanel())
end)

RegisterNetEvent('KV:Player:SetPlayerData', function()
    if jobStash and exports['kv-inventory']:IsInventoryOpen() then exports['kv-inventory']:UpdatePanel(jobPanel()) end
end)

AddEventHandler('kv-inventory:client:panelClosed', function(id)
    if id == JOBSTASH then closeJobStash() end
end)

-- ---------------------------------------------------------------------------------------------
-- Saved damage: whoever owns a car restores it once, then records any change
-- ---------------------------------------------------------------------------------------------
local function round(n, step) return math.floor(n / step + 0.5) * step end

-- spots around the car where dents are measured
local function dentPoints(veh)
    local min, max = GetModelDimensions(GetEntityModel(veh))
    local out = {}
    for _, x in ipairs({ min.x, 0.0, max.x }) do
        for _, y in ipairs({ min.y, 0.0, max.y }) do
            if x ~= 0.0 or y ~= 0.0 then out[#out + 1] = vector3(x, y, 0.0) end
        end
    end
    return out
end

local function snapshot(veh)
    local snap = {
        body = round(GetVehicleBodyHealth(veh), 1), engine = round(GetVehicleEngineHealth(veh), 1),
        tank = round(GetVehiclePetrolTankHealth(veh), 1), tyres = {}, doors = {}, windows = {}, dents = {},
    }
    for i = 0, 7 do
        if IsVehicleTyreBurst(veh, i, false) then snap.tyres[#snap.tyres + 1] = i end
        if i <= 5 and IsVehicleDoorDamaged(veh, i) then snap.doors[#snap.doors + 1] = i end
    end
    local hurt = snap.body < 990 or snap.engine < 990 or snap.tank < 990 or #snap.tyres > 0 or #snap.doors > 0
    if hurt then
        -- cars without some windows report them as broken, so only look on damaged cars
        for i = 0, 7 do if not IsVehicleWindowIntact(veh, i) then snap.windows[#snap.windows + 1] = i end end
        for i, p in ipairs(dentPoints(veh)) do
            local d = #(GetVehicleDeformationAtPos(veh, p.x, p.y, p.z))
            if d > 0.05 then snap.dents[#snap.dents + 1] = { i, round(d, 0.1) } end
        end
    else
        snap.clean = true
    end
    return snap
end

local function restore(veh, snap)
    local points = dentPoints(veh)
    for _, d in ipairs(snap.dents or {}) do
        local p = points[d[1]]
        if p then SetVehicleDamage(veh, p.x, p.y, p.z, math.min(1000.0, d[2] * 600.0), 0.6, true) end
    end
    for _, i in ipairs(snap.doors or {}) do SetVehicleDoorBroken(veh, i, true) end
    for _, i in ipairs(snap.windows or {}) do SmashVehicleWindow(veh, i) end
    for _, i in ipairs(snap.tyres or {}) do SetVehicleTyreBurst(veh, i, true, 1000.0) end
    Wait(300)
    -- health last, because denting the car changes it
    SetVehicleBodyHealth(veh, snap.body + 0.0)
    SetVehicleEngineHealth(veh, snap.engine + 0.0)
    SetVehiclePetrolTankHealth(veh, snap.tank + 0.0)
end

local sent = {}

local function saveOwned(force)
    for _, veh in ipairs(GetGamePool('CVehicle')) do
        if DoesEntityExist(veh) and NetworkGetEntityIsNetworked(veh) and serviceable(veh)
            and NetworkGetEntityOwner(veh) == PlayerId() then
            local netId = NetworkGetNetworkIdFromEntity(veh)
            if not Entity(veh).state.kvDamageReady then
                if not force and (settling[veh] or 0) < GetGameTimer() then
                    settling[veh] = GetGameTimer() + 5000
                    KV.Functions.TriggerCallback('kv-mechanic:damage:get', function(res)
                        if not res or not DoesEntityExist(veh) then return end
                        if res.saved then restore(veh, res.saved) end
                        settling[veh] = GetGameTimer() + 1500
                        TriggerServerEvent('kv-mechanic:damage:ready', netId)
                        -- a garage / spawner script can reset the health a moment after the car spawns.
                        -- If the car looks healthier than what was saved, put the saved damage back once more,
                        -- so the reset is never mistaken for a repair that wipes the record.
                        if res.saved then
                            CreateThread(function()
                                Wait(4500)
                                if not DoesEntityExist(veh) then return end
                                local sv = res.saved
                                if GetVehicleBodyHealth(veh) > (sv.body or 1000) + 25.0
                                    or GetVehicleEngineHealth(veh) > (sv.engine or 1000) + 25.0 then
                                    settling[veh] = GetGameTimer() + 6000
                                    restore(veh, sv)
                                    settling[veh] = GetGameTimer() + 1500
                                end
                            end)
                        end
                    end, netId)
                end
            elseif (settling[veh] or 0) < GetGameTimer() then     -- never record a car that is mid-restore, even when forced
                local snap = snapshot(veh)
                local key = json.encode(snap)
                if (force or sent[veh] ~= key) and (sent[veh] or not snap.clean or Entity(veh).state.kvDamageSaved) then
                    sent[veh] = key
                    TriggerServerEvent('kv-mechanic:damage:save', netId, snap)
                end
            end
        end
    end
end

flushDamage = function()
    if S.Enabled and S.SaveDamage then saveOwned(true) end
end

-- the server tells everyone to save just before a restart
RegisterNetEvent('kv-mechanic:client:flushDamage', function() flushDamage() end)
AddEventHandler('onClientResourceStop', function(res)
    if res == GetCurrentResourceName() then flushDamage() end
end)

CreateThread(function()
    while true do
        Wait(2000)
        if S.Enabled and S.SaveDamage then
            saveOwned(false)
            for veh in pairs(sent) do if not DoesEntityExist(veh) then sent[veh] = nil settling[veh] = nil end end
        end
    end
end)
