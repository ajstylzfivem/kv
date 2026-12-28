-- ---------------------------------------------------------------------------
-- Paramedic status check: opens the examination screen (NUI) and bridges it to the server.
-- All the rules are on the server (server/treat.lua); this file only plays animations and relays.
-- ---------------------------------------------------------------------------
local KV = exports['kv-core']:GetCoreObject()

local isOpen = false
local currentTarget = nil     -- server id of the patient on the open screen

local function playAnim(kind)
    local a = Config.Anim[kind]
    if not a then return end
    if KV.Functions.LoadAnimDict(a.dict) then
        TaskPlayAnim(PlayerPedId(), a.dict, a.clip, 8.0, -8.0, -1, 1, 0, false, false, false)
    end
end

local function stopAnim()
    ClearPedTasks(PlayerPedId())
end

local function closeTreat(tellServer)
    if not isOpen then return end
    isOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'treatClose' })
    stopAnim()
    if tellServer ~= false then TriggerServerEvent('kv-ambulance:server:treatClose') end
end

-- keep the vitals fresh, and close the screen when the patient walks off / the session ends
local function startPolling()
    CreateThread(function()
        while isOpen do
            Wait(Config.Treat.RefreshMs)
            if not isOpen then break end
            if IsEntityDead(PlayerPedId()) then closeTreat() break end

            local done = false
            KV.Functions.TriggerCallback('kv-ambulance:treat:refresh', function(ok, data)
                done = true
                if not isOpen then return end
                if ok then
                    SendNUIMessage({ action = 'treatUpdate', data = data })
                else
                    KVA.notify(type(data) == 'string' and data or 'The treatment ended.', 'warning', 4000)
                    closeTreat(false)
                end
            end)
            local t = GetGameTimer()
            while not done and GetGameTimer() - t < 3000 do Wait(50) end
        end
    end)
end

local function closestPlayer(maxDist, from)
    local me = PlayerId()
    local c = from or GetEntityCoords(PlayerPedId())
    local best, bestDist = nil, maxDist
    for _, pid in ipairs(GetActivePlayers()) do
        if pid ~= me then
            local ped = GetPlayerPed(pid)
            if DoesEntityExist(ped) then
                local d = #(c - GetEntityCoords(ped))
                if d <= bestDist then best, bestDist = pid, d end
            end
        end
    end
    return best and GetPlayerServerId(best) or nil
end

-- opens the examination screen on `target` (a server id). The server decides if that is allowed.
-- autoEcg = also open the ECG screen straight away (used when the medic presses E at the ECG machine).
local function openStatusOn(target, autoEcg)
    local answered = false
    SetTimeout(5000, function()
        if not answered then KVA.notify('The server did not answer. Check the txAdmin console for errors.', 'error', 6000) end
    end)

    KV.Functions.TriggerCallback('kv-ambulance:treat:open', function(ok, data)
        answered = true
        if not ok then return KVA.notify(type(data) == 'string' and data or 'You cannot treat this patient.', 'error') end
        local needsEcg = data.cpr and data.cpr.ecgReady and true or false
        isOpen = true
        currentTarget = target
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'treatOpen', data = data, autoEcg = autoEcg and needsEcg or false })
        startPolling()
        if autoEcg and not needsEcg then
            KVA.notify('The ECG is for a patient in cardiac arrest (no pulse). Admins can fake one with /testcpr.', 'info', 5000)
        end
    end, target)
end

-- called from the radial menu (client/radial.lua)
function KVA_CheckStatus(forceSelf)
    if isOpen or KVA.isBusy() or IsEntityDead(PlayerPedId()) then return end

    local target
    if forceSelf then
        -- only the admin "EMS Test -> Examine me" option (and /testcpr) pass forceSelf; the server still checks admin
        target = GetPlayerServerId(PlayerId())
    else
        -- normal EMS duty: only ever another player. You cannot check yourself.
        target = closestPlayer(Config.Treat.Distance)
        if not target then
            KVA.notify('There is nobody close enough to examine.', 'error', 4000)
            return
        end
    end
    openStatusOn(target)
end

-- radial -> Ambulance -> Revive: bring the closest patient (no pulse) back straight away. The server decides if it is allowed.
function KVA_QuickRevive()
    if isOpen or KVA.isBusy() or IsEntityDead(PlayerPedId()) then return end
    local target = closestPlayer(Config.Treat.Distance)
    if not target then return KVA.notify('There is nobody close enough to revive.', 'error', 4000) end
    TriggerServerEvent('kv-ambulance:server:quickRevive', target)
end

-- pressing E at a placed ECG machine (client/ecgmachine.lua): the patient next to the machine, ECG screen opens
function KVA_EcgTarget(machineCoords)
    return closestPlayer(Config.ECG.Machine.MaxFromPatient + 0.5, machineCoords) or GetPlayerServerId(PlayerId())
end

function KVA_UseEcgMachine(machineCoords)
    if isOpen or KVA.isBusy() or IsEntityDead(PlayerPedId()) then return end
    openStatusOn(KVA_EcgTarget(machineCoords), true)
end

function KVA_TreatOpen() return isOpen end

exports('CheckStatus', function() KVA_CheckStatus() end)
RegisterCommand('checkstatus', function() KVA_CheckStatus() end, false)

-- ---------------------------------------------------------------------------
-- NUI callbacks. Each answers { ok, info } or { ok, res }: ok = false means "res/info is the error text".
-- ---------------------------------------------------------------------------
RegisterNUICallback('treatClose', function(_, cb)
    cb({})
    closeTreat()
end)

RegisterNUICallback('treatStep', function(data, cb)
    KV.Functions.TriggerCallback('kv-ambulance:treat:beginStep', function(ok, info)
        if ok then playAnim('treat') end
        cb({ ok = ok, info = info })
    end, data.injury, data.index)
end)

RegisterNUICallback('treatStepDone', function(data, cb)
    stopAnim()
    KV.Functions.TriggerCallback('kv-ambulance:treat:finishStep', function(ok, res)
        cb({ ok = ok, res = res })
    end, data.injury, data.index, data.success == true)
end)

RegisterNUICallback('treatStepCancel', function(_, cb)
    cb({})
    stopAnim()
end)

RegisterNUICallback('treatDrug', function(data, cb)
    KV.Functions.TriggerCallback('kv-ambulance:treat:drug', function(ok, res)
        cb({ ok = ok, res = res })
    end, data.id)
end)

RegisterNUICallback('treatCprStart', function(_, cb)
    KV.Functions.TriggerCallback('kv-ambulance:treat:cprStart', function(ok, info)
        if ok then playAnim('cpr') end
        cb({ ok = ok, info = info })
    end)
end)

RegisterNUICallback('treatCprDone', function(data, cb)
    stopAnim()
    KV.Functions.TriggerCallback('kv-ambulance:treat:cprFinish', function(ok, res)
        cb({ ok = ok, res = res })
    end, data.compressions, data.accuracy)
end)

RegisterNUICallback('treatCprCancel', function(_, cb)
    cb({})
    stopAnim()
end)

-- "Place ECG machine" on the status screen: close the screen and let the medic put the machine on the floor
RegisterNUICallback('ecgPlace', function(_, cb)
    cb({})
    local target = currentTarget
    closeTreat()
    KVA_StartEcgPlacement(target)
end)

-- ECG / defibrillator screen (the UI is in html/script.js)
RegisterNUICallback('ecgBegin', function(_, cb)
    KV.Functions.TriggerCallback('kv-ambulance:ecg:begin', function(ok, info)
        if ok then playAnim('treat') end
        cb({ ok = ok, info = info })
    end)
end)

local function ecgCall(nuiName, serverName)
    RegisterNUICallback(nuiName, function(data, cb)
        KV.Functions.TriggerCallback(serverName, function(ok, res)
            cb({ ok = ok, res = res })
        end, data and data.joules)
    end)
end
ecgCall('ecgLeads',  'kv-ambulance:ecg:leads')
ecgCall('ecgRhythm', 'kv-ambulance:ecg:rhythm')
ecgCall('ecgCharge', 'kv-ambulance:ecg:charge')
ecgCall('ecgShock',  'kv-ambulance:ecg:shock')

RegisterNUICallback('ecgClose', function(_, cb)
    cb({})
    stopAnim()
end)

-- the server ended the treatment (e.g. the patient was healed from txAdmin): close the screen, stop the animation
RegisterNetEvent('kv-ambulance:client:treatStop', function(msg)
    if isOpen then
        closeTreat(false)
        if msg then KVA.notify(msg, 'info', 4000) end
    else
        stopAnim()
    end
end)

-- the defibrillator fires: a jolt for everyone involved
RegisterNetEvent('kv-ambulance:client:shock', function()
    ShakeGameplayCam('SMALL_EXPLOSION_SHAKE', 0.12)
    SetTimeout(350, function() StopGameplayCamShaking(true) end)
end)

-- ---------------------------------------------------------------------------
-- Things that happen TO the patient (sent by the server, never by another client)
-- ---------------------------------------------------------------------------
RegisterNetEvent('kv-ambulance:client:patient', function(kind, amount)
    local ped = PlayerPedId()
    amount = tonumber(amount) or 0

    if kind == 'heal' then
        if IsEntityDead(ped) or KVA.isDowned() then return end        -- a downed patient only comes back through a revive
        SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped), GetEntityHealth(ped) + math.floor(amount)))

    elseif kind == 'damage' then
        if IsEntityDead(ped) or KVA.isDowned() then return end
        SetEntityHealth(ped, math.max(101, GetEntityHealth(ped) - math.floor(amount)))   -- hurts, never kills

    elseif kind == 'revive' then
        if IsEntityDead(ped) then
            local c, h = GetEntityCoords(ped), GetEntityHeading(ped)
            NetworkResurrectLocalPlayer(c.x, c.y, c.z, h, true, false)
            ped = PlayerPedId()
        end
        ClearPedTasksImmediately(ped)
        ClearPedBloodDamage(ped)
        SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped), math.floor(amount)))
        if Config.Revive.Event then TriggerEvent(Config.Revive.Event) end
    end
end)

-- After CPR works: the medic reaches out a hand and the patient gets to their feet.
RegisterNetEvent('kv-ambulance:client:helpUp', function(role, otherServerId)
    CreateThread(function()
        Wait(role == 'patient' and 900 or 300)      -- the patient's revive runs first
        local ped = PlayerPedId()
        if IsEntityDead(ped) then return end
        local a = role == 'medic' and Config.Anim.helpMedic or Config.Anim.helpPatient
        if not a or not KV.Functions.LoadAnimDict(a.dict) then return end

        local other = GetPlayerFromServerId(tonumber(otherServerId) or -1)
        local op = other ~= -1 and GetPlayerPed(other) or 0
        if role == 'medic' and op ~= 0 then TaskTurnPedToFaceEntity(ped, op, 600) Wait(600) end

        ClearPedTasks(ped)
        TaskPlayAnim(ped, a.dict, a.clip, 4.0, -4.0, a.time or 2500, 0, 0, false, false, false)
        Wait(a.time or 2500)
        ClearPedTasks(ped)
    end)
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if isOpen then SetNuiFocus(false, false) stopAnim() end
end)
