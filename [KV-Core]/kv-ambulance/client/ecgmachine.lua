-- ---------------------------------------------------------------------------
-- ECG machine you put on the floor.
--   Place it:   status screen -> "Place ECG machine" (or /placeecg).
--               Aim with the MOUSE, scroll wheel or arrow keys rotate it, ENTER puts it down, BACKSPACE cancels.
--   Use it:     walk up to it and press E (a menu pops up: Use ECG / Pick up ECG) (attach the leads, read the rhythm, charge, shock).
--   Pick up:    E at the machine -> Pick up ECG (or /pickupecg).
-- The server keeps the list of machines (server/treat.lua) and every client draws the same prop from it.
-- ---------------------------------------------------------------------------
local KV = exports['kv-core']:GetCoreObject()

local M = Config.ECG.Machine

local machines = {}     -- [id] = { id, x, y, z, w }   (from the server)
local props = {}        -- [id] = entity               (local objects, drawn only when you are near)
local zones = {}        -- [id] = true                 (kv-notify "press E" zones)
local placing = false
local ghost = nil       -- the see-through machine you are moving around

-- who may use it
local emsNames = {}
for _, name in ipairs(Config.EMSJobs) do emsNames[name] = true end

local function onDutyEMS()
    local pd = KV.Functions.GetPlayerData()
    local job = pd and pd.job
    return (job and job.onduty and (emsNames[job.name] or job.type == 'ems')) and true or false
end

local isAdmin, adminAsked = false, 0
local function refreshAdmin()
    adminAsked = GetGameTimer()
    KV.Functions.TriggerCallback('kv-ambulance:isAdmin', function(ok) isAdmin = ok and true or false end)
end

-- ---------------------------------------------------------------------------
-- The prop model: the first one in Config.ECG.Machine.Models that exists in this game build
-- ---------------------------------------------------------------------------
local modelHash, modelMinZ, modelWarned

local function ensureModel()
    if not modelHash then
        for _, name in ipairs(M.Models) do
            local hash = joaat(name)
            if IsModelInCdimage(hash) and IsModelValid(hash) then
                modelHash = hash
                break
            end
        end
        if not modelHash then
            if not modelWarned then
                modelWarned = true
                print('^1[kv-ambulance] none of Config.ECG.Machine.Models exist in this game. Add a valid prop name.^7')
            end
            return nil
        end
    end

    if not HasModelLoaded(modelHash) then
        RequestModel(modelHash)
        local t = GetGameTimer()
        while not HasModelLoaded(modelHash) and GetGameTimer() - t < 5000 do Wait(20) end
        if not HasModelLoaded(modelHash) then return nil end
    end

    if not modelMinZ then
        local mn = GetModelDimensions(modelHash)
        modelMinZ = mn and mn.z or 0.0
    end
    return modelHash
end

-- (x, y, z) is the spot on the FLOOR; the prop is lifted so its underside sits on it
local function createProp(x, y, z, heading)
    local hash = ensureModel()
    if not hash then return nil end
    local obj = CreateObject(hash, x, y, z - modelMinZ, false, false, false)
    if not obj or obj == 0 then return nil end
    SetEntityHeading(obj, heading + 0.0)
    FreezeEntityPosition(obj, true)
    return obj
end

local function deleteEntity(e)
    if e and DoesEntityExist(e) then DeleteEntity(e) end
end

-- ---------------------------------------------------------------------------
-- Placing: the machine follows where you aim
-- ---------------------------------------------------------------------------
local function help(text)
    AddTextEntry('KVA_ECG_HELP', text)
    BeginTextCommandDisplayHelp('KVA_ECG_HELP')
    EndTextCommandDisplayHelp(0, false, false, -1)
end

-- straight down from (x, y, fromZ): the floor (or table top) there, if it is flat enough to stand a machine on
local function floorAt(x, y, fromZ, ignore)
    local ray = StartExpensiveSynchronousShapeTestLosProbe(x, y, fromZ, x, y, fromZ - 4.0, 17, ignore or 0, 0)
    local _, hit, pt, normal = GetShapeTestResult(ray)
    if hit == 1 and normal.z > 0.7 then return pt end
end

-- where the machine would stand: the point you aim at (kept inside PlaceDistance), on the floor
local function aimSpot(ped)
    local origin = GetGameplayCamCoord()
    local rot = GetGameplayCamRot(2)
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    local cx = math.abs(math.cos(rx))
    local dir = vec3(-math.sin(rz) * cx, math.cos(rz) * cx, math.sin(rx))
    local far = origin + dir * 15.0

    -- map (1) and objects (16); the ghost itself is ignored
    local ray = StartExpensiveSynchronousShapeTestLosProbe(origin.x, origin.y, origin.z, far.x, far.y, far.z, 17, ghost or 0, 0)
    local _, hit, pt, normal = GetShapeTestResult(ray)

    local pc = GetEntityCoords(ped)
    local px, py
    if hit == 1 then px, py = pt.x, pt.y else px, py = far.x, far.y end

    local dx, dy = px - pc.x, py - pc.y
    local dist = math.sqrt(dx * dx + dy * dy)

    if hit == 1 and normal.z > 0.7 and dist <= M.PlaceDistance then
        return pt
    end
    if dist > M.PlaceDistance then
        px, py = pc.x + dx / dist * M.PlaceDistance, pc.y + dy / dist * M.PlaceDistance
    end
    return floorAt(px, py, pc.z + 0.8, ghost)
end

local function patientCoords(patientId)
    if not patientId then return nil end
    local pid = GetPlayerFromServerId(patientId)
    if pid == -1 then return nil end
    local p = GetPlayerPed(pid)
    if p == 0 or not DoesEntityExist(p) then return nil end
    return GetEntityCoords(p)
end

local function flatDist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local DISABLED = { 24, 25, 37, 14, 15, 16, 17, 140, 141, 142, 257, 263, 264 }

function KVA_StartEcgPlacement(patientId)
    if placing then return end
    local ped = PlayerPedId()
    if IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) then return end
    if not ensureModel() then
        return KVA.notify('The ECG machine model could not be loaded. Check Config.ECG.Machine.Models.', 'error', 6000)
    end

    placing = true
    CreateThread(function()
        local pc = GetEntityCoords(ped)
        local heading = (GetEntityHeading(ped) + 180.0) % 360.0   -- the screen faces you

        ghost = createProp(pc.x, pc.y, pc.z, heading)
        if not ghost then
            placing = false
            return KVA.notify('The ECG machine model could not be loaded.', 'error', 5000)
        end
        SetEntityAlpha(ghost, 170, false)
        SetEntityCollision(ghost, false, false)

        KVA.notify('Aim with the mouse, scroll to rotate, ENTER to place it, BACKSPACE to cancel.', 'info', 6000)

        while placing do
            ped = PlayerPedId()
            if IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) then break end

            for _, c in ipairs(DISABLED) do DisableControlAction(0, c, true) end
            DisablePlayerFiring(PlayerId(), true)

            -- rotate: scroll wheel (clicks) and left / right arrow (smooth)
            if IsDisabledControlJustPressed(0, 15) or IsDisabledControlJustPressed(0, 17) then heading = heading + M.RotateStep end
            if IsDisabledControlJustPressed(0, 14) or IsDisabledControlJustPressed(0, 16) then heading = heading - M.RotateStep end
            if IsControlPressed(0, 175) then heading = heading + 110.0 * GetFrameTime() end
            if IsControlPressed(0, 174) then heading = heading - 110.0 * GetFrameTime() end
            heading = heading % 360.0

            -- follow the aim point
            local spot = aimSpot(ped)
            local valid = spot ~= nil and math.abs(spot.z - GetEntityCoords(ped).z) < 2.5
            local tooFar = false

            local patient = patientCoords(patientId)
            if valid and patient and flatDist(spot, patient) > M.MaxFromPatient then
                valid, tooFar = false, true
            end

            if spot then
                SetEntityCoordsNoOffset(ghost, spot.x, spot.y, spot.z - modelMinZ, false, false, false)
                SetEntityHeading(ghost, heading)
                local r, g, b = 80, 200, 120
                if not valid then r, g, b = 230, 70, 80 end
                DrawMarker(25, spot.x, spot.y, spot.z + 0.03, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.9, 0.9, 0.9, r, g, b, 140,
                    false, false, 2, false, nil, nil, false)
            end

            -- show how close it has to be to the patient
            if patient then
                local found, gz = GetGroundZFor_3dCoord(patient.x, patient.y, patient.z + 0.5, false)
                local z = (found and gz or patient.z - 0.9) + 0.03
                local d = M.MaxFromPatient * 2.0
                DrawMarker(25, patient.x, patient.y, z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, d, d, d, 80, 150, 255, 90,
                    false, false, 2, false, nil, nil, false)
            end

            help('Mouse: aim   Scroll / Left / Right: rotate~n~ENTER: place   BACKSPACE: cancel'
                .. (tooFar and '~n~~r~Too far from the patient~s~' or (spot and '' or '~n~~r~Aim at the floor~s~')))

            if IsControlJustPressed(0, 191) or IsControlJustPressed(0, 201) then
                if valid then
                    local done, ok, res = false, false, nil
                    KV.Functions.TriggerCallback('kv-ambulance:ecg:place', function(o, r)
                        ok, res, done = o, r, true
                    end, spot.x, spot.y, spot.z, heading)
                    local t = GetGameTimer()
                    while not done and GetGameTimer() - t < 4000 do Wait(0) end

                    if ok then
                        KVA.notify('ECG machine placed. Walk up to it and press E.', 'success', 5000)
                    else
                        KVA.notify(type(res) == 'string' and res or 'The server did not accept the machine.', 'error', 5000)
                    end
                    break
                else
                    KVA.notify(tooFar and 'Too far from the patient. Put it closer.' or 'You cannot put it there.', 'error', 2500)
                end
            end

            if IsControlJustPressed(0, 177) or IsControlJustPressed(0, 194) then
                KVA.notify('Cancelled.', 'warning', 2000)
                break
            end

            Wait(0)
        end

        deleteEntity(ghost)
        ghost = nil
        placing = false
    end)
end

-- ---------------------------------------------------------------------------
-- Picking it up
-- ---------------------------------------------------------------------------
local lastPickup = 0
function KVA_PickupEcg()
    if GetGameTimer() - lastPickup < 1200 then return end
    lastPickup = GetGameTimer()
    local pc = GetEntityCoords(PlayerPedId())
    local best, bestD = nil, M.UseRadius + 1.5
    for id, m in pairs(machines) do
        local d = #(pc - vec3(m.x, m.y, m.z))
        if d <= bestD then best, bestD = id, d end
    end
    if not best then return KVA.notify('There is no ECG machine next to you.', 'error') end

    KV.Functions.TriggerCallback('kv-ambulance:ecg:pickup', function(ok, res)
        if ok then
            KVA.notify('ECG machine packed away.', 'success', 3000)
        else
            KVA.notify(type(res) == 'string' and res or 'You cannot pick it up.', 'error')
        end
    end, best)
end

RegisterCommand('placeecg', function() KVA_StartEcgPlacement(nil) end, false)
RegisterCommand('pickupecg', function() KVA_PickupEcg() end, false)

-- may this player use / pick up a machine right now?
local function canUse()
    if GetGameTimer() - adminAsked > 8000 then refreshAdmin() end
    local ped = PlayerPedId()
    return not placing and not KVA_TreatOpen() and not KVA.isBusy()
        and not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false)
        and (onDutyEMS() or isAdmin)
end

-- ---------------------------------------------------------------------------
-- The menu you get when you press E at a machine (same look as the hospital bed menu)
-- ---------------------------------------------------------------------------
local menuOpen = false
local menuMachine = nil

local function closeMenu()
    if not menuOpen then return end
    menuOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

local opening = false

-- "Use ECG" only shows once the patient next to the machine needs it (CPR failed Config.CPR.MaxFails times)
local function openMenu(m)
    if menuOpen or opening or not canUse() then return end
    opening = true
    local target = KVA_EcgTarget(vec3(m.x, m.y, m.z))
    KV.Functions.TriggerCallback('kv-ambulance:ecg:ready', function(ok, ready)
        opening = false
        if menuOpen or not canUse() then return end

        local options = {}
        if ok and ready then
            options[#options + 1] = { id = 'use', label = 'Use ECG', sub = 'Attach the leads, read the rhythm, charge and shock' }
        end
        options[#options + 1] = { id = 'pickup', label = 'Pick up ECG', sub = 'Pack the machine away' }

        menuOpen, menuMachine = true, m
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'open', ctx = 'ecg', title = 'ECG machine', options = options })
    end, target)
end

RegisterNUICallback('ecgMenuSelect', function(data, cb)
    cb('ok')
    if not menuOpen then return end
    local m = menuMachine
    closeMenu()
    if data.id == 'use' and m then
        KVA_UseEcgMachine(vec3(m.x, m.y, m.z))
    elseif data.id == 'pickup' then
        KVA_PickupEcg()
    end
end)

RegisterNUICallback('ecgMenuClose', function(_, cb)
    cb('ok')
    closeMenu()
end)

-- ---------------------------------------------------------------------------
-- Walk-up prompt: press E at a machine (kv-notify zone, same as the beds)
-- ---------------------------------------------------------------------------
local function zoneName(id) return 'kv_ambulance_ecg_' .. id end

local function addZone(m)
    exports['kv-notify']:AddZone(zoneName(m.id), {
        coords = vec3(m.x, m.y, m.z + 0.4),
        radius = M.UseRadius,
        text = M.Prompt,
        key = 'E',
        style = 'alert',
        canShow = function() return not menuOpen and canUse() end,
        onSelect = function() openMenu(m) end,
    })
    zones[m.id] = true
end

local function syncZones()
    if GetResourceState('kv-notify') ~= 'started' then return end
    for id in pairs(zones) do
        if not machines[id] then
            exports['kv-notify']:RemoveZone(zoneName(id))
            zones[id] = nil
        end
    end
    for id, m in pairs(machines) do
        if not zones[id] then addZone(m) end
    end
end

RegisterNetEvent('kv-ambulance:client:ecgMachines', function(list)
    machines = {}
    for _, m in ipairs(list or {}) do machines[m.id] = m end
    syncZones()
end)

CreateThread(function()
    while GetResourceState('kv-notify') ~= 'started' do Wait(250) end
    TriggerServerEvent('kv-ambulance:server:requestEcgMachines')
    refreshAdmin()
end)

-- kv-notify restarted: its zones are gone, add them again
AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-notify' then
        Wait(500)
        zones = {}
        syncZones()
    end
end)

-- ---------------------------------------------------------------------------
-- Drawing the machines: spawned when you are near, removed when you are far
-- ---------------------------------------------------------------------------
CreateThread(function()
    while true do
        if next(machines) == nil and next(props) == nil then
            Wait(3000)          -- nothing placed anywhere: nothing to spawn or remove
        else
        local pc = GetEntityCoords(PlayerPedId())

        for id, m in pairs(machines) do
            local d = #(pc - vec3(m.x, m.y, m.z))
            local obj = props[id]
            if d < 60.0 and not (obj and DoesEntityExist(obj)) then
                props[id] = createProp(m.x, m.y, m.z, m.w)
            elseif d > 90.0 and obj then
                deleteEntity(obj)
                props[id] = nil
            end
        end

        for id, obj in pairs(props) do
            if not machines[id] then
                deleteEntity(obj)
                props[id] = nil
            end
        end

        Wait(750)
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    placing = false
    if menuOpen then SetNuiFocus(false, false) end
    deleteEntity(ghost)
    for _, obj in pairs(props) do deleteEntity(obj) end
    if GetResourceState('kv-notify') == 'started' then
        for id in pairs(zones) do
            exports['kv-notify']:RemoveZone(zoneName(id))
        end
    end
end)
