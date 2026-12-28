-- ---------------------------------------------------------------------------
-- Moving patients (radial menu -> Ambulance -> Vehicles): escort, carry, put in / take out of a vehicle, the boot or an ambulance.
-- The server decides what is allowed (server/transport.lua); this file picks the closest patient / vehicle,
-- and plays the attach + animation on the patient's own client.
-- ---------------------------------------------------------------------------
local KV = exports['kv-core']:GetCoreObject()
local V = Config.Vehicles

local medicMode = nil     -- 'escort' | 'carry' while YOU are holding someone
local held = nil         -- on the PATIENT: { kind, medicPed } (escort / carry) or { kind, veh } (boot / ambulance)
local testPed, testHold = nil, nil   -- admin test mode (Config.Vehicles.TestPed): a local dummy patient, client side only
local testIn = nil                     -- admin test mode: where the dummy is now { kind = 'seat'|'boot'|'ambulance', veh }
local startTest, stopTest, holdSubject, testVehicleAction

-- ---------------------------------------------------------------------------
-- helpers
-- ---------------------------------------------------------------------------
local function closestPlayer(maxDist)
    local me = PlayerId()
    local c = GetEntityCoords(PlayerPedId())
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

local function closestVehicle()
    local ped = PlayerPedId()
    local c = GetEntityCoords(ped)
    local veh = GetClosestVehicle(c.x, c.y, c.z, 6.0, 0, 70)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return nil end
    if veh == GetVehiclePedIsIn(ped, false) then return nil end
    if not NetworkGetEntityIsNetworked(veh) then return nil end
    return veh, NetworkGetNetworkIdFromEntity(veh)
end

-- the point behind the vehicle (its boot)
local function rearOf(veh)
    local bone = GetEntityBoneIndexByName(veh, 'boot')
    if bone and bone ~= -1 then return GetWorldPositionOfEntityBone(veh, bone) end
    local min = GetModelDimensions(GetEntityModel(veh))
    return GetOffsetFromEntityInWorldCoords(veh, 0.0, min.y, 0.0)
end

local function nearRear(veh)
    return #(GetEntityCoords(PlayerPedId()) - rearOf(veh)) <= (V.Distance or 3.0) + 0.5
end

local function bootAllowed(veh)
    local class = GetVehicleClass(veh)
    for _, c in ipairs(V.BootBlockedClasses or {}) do
        if c == class then return false end
    end
    return true
end

local function loadAnim(a)
    return a and KV.Functions.LoadAnimDict(a.dict)
end

local function playOn(ped, a, flag)
    if loadAnim(a) then TaskPlayAnim(ped, a.dict, a.clip, 8.0, -8.0, -1, flag or 1, 0, false, false, false) end
end

local function playing(ped, a)
    return IsEntityPlayingAnim(ped, a.dict, a.clip, 3)
end

-- ---------------------------------------------------------------------------
-- MEDIC side
-- ---------------------------------------------------------------------------
local pushing = nil     -- the stretcher object you are pushing

local function nearestStretcher()
    local c = GetEntityCoords(PlayerPedId())
    local obj = GetClosestObjectOfType(c.x, c.y, c.z, 3.5, joaat(V.Stretcher.model), false, false, false)
    if obj and obj ~= 0 and DoesEntityExist(obj) and NetworkGetEntityIsNetworked(obj) then return obj end
    return nil
end

local function isAmbulance(veh)
    local m = GetEntityModel(veh)
    for _, name in ipairs(V.AmbulanceModels) do
        if m == joaat(name) then return true end
    end
    return false
end

-- standing right behind a normal vehicle = at its boot (ambulances have no boot, they just seat people)
local function atBoot(veh)
    if isAmbulance(veh) or not bootAllowed(veh) then return false end
    local me = GetEntityCoords(PlayerPedId())
    if #(me - rearOf(veh)) > (V.BootReach or 1.8) then return false end
    return GetOffsetFromEntityGivenWorldCoords(veh, me.x, me.y, me.z).y < 0.0
end

local function stopPushing()
    local obj = pushing
    pushing = nil
    if obj and DoesEntityExist(obj) then
        DetachEntity(obj, true, true)
        FreezeEntityPosition(obj, true)
    end
    ClearPedTasks(PlayerPedId())
end

function KVA_TransportState()
    return { escort = medicMode == 'escort', carry = medicMode == 'carry', stretcher = nearestStretcher() ~= nil, pushing = pushing ~= nil }
end

-- a free passenger seat, rear seats first (works for cars and ambulances alike)
local function freeSeat(veh)
    local seats = GetVehicleModelNumberOfSeats(GetEntityModel(veh))
    for s = seats - 2, 1, -1 do
        if IsVehicleSeatFree(veh, s) then return s end
    end
    if seats >= 2 and IsVehicleSeatFree(veh, 0) then return 0 end
end

function KVA_Transport(id)
    local ped = PlayerPedId()
    if IsEntityDead(ped) or KVA.isBusy() then return end

    if id == 'escort' or id == 'carry' then
        if testHold then return stopTest() end   -- letting go of the test patient
        local target = (not medicMode) and closestPlayer(V.Distance) or nil
        if not medicMode and not target then
            if V.TestPed then   -- admin test mode: use a local dummy patient (the server confirms you are an admin)
                if IsPedInAnyVehicle(ped, false) then return KVA.notify('Get out of the vehicle first.', 'error', 3500) end
                KV.Functions.TriggerCallback('kv-ambulance:isAdmin', function(ok)
                    if ok then startTest(id) else KVA.notify('There is nobody close enough.', 'error', 3500) end
                end)
                return
            end
            return KVA.notify('There is nobody close enough.', 'error', 3500)
        end
        if IsPedInAnyVehicle(ped, false) then return KVA.notify('Get out of the vehicle first.', 'error', 3500) end
        TriggerServerEvent('kv-ambulance:server:transport:escort', id, target)
        return
    end

    -- stretcher actions that do not need a vehicle
    if id == 'stretcher_push' then
        if pushing then return stopPushing() end
        local obj = nearestStretcher()
        if not obj then return KVA.notify('There is no stretcher close enough.', 'error', 3500) end
        if IsPedInAnyVehicle(ped, false) then return KVA.notify('Get out of the vehicle first.', 'error', 3500) end
        local t = GetGameTimer()
        while not NetworkHasControlOfEntity(obj) and GetGameTimer() - t < 2000 do
            NetworkRequestControlOfEntity(obj)
            Wait(50)
        end
        local S = V.Stretcher
        FreezeEntityPosition(obj, false)
        AttachEntityToEntity(obj, ped, 0, S.pushX, S.pushY, S.pushZ, 0.0, 0.0, S.pushRotZ, false, false, true, false, 2, true)
        pushing = obj
        playOn(ped, Config.Anim.push, 49)
        CreateThread(function()
            while pushing == obj do
                local p = PlayerPedId()
                if IsEntityDead(p) or IsPedInAnyVehicle(p, false) or not DoesEntityExist(obj) then stopPushing() break end
                if not playing(p, Config.Anim.push) then playOn(p, Config.Anim.push, 49) end
                Wait(500)
            end
        end)
        return
    elseif id == 'stretcher_place' then
        local obj = nearestStretcher()
        if not obj then return KVA.notify('There is no stretcher close enough.', 'error', 3500) end
        TriggerServerEvent('kv-ambulance:server:transport:stretcherPlace', NetworkGetNetworkIdFromEntity(obj), (not medicMode) and closestPlayer(V.Distance) or nil)
        return
    elseif id == 'stretcher_take' then
        local obj = nearestStretcher()
        if not obj then return KVA.notify('There is no stretcher close enough.', 'error', 3500) end
        TriggerServerEvent('kv-ambulance:server:transport:unstore', 'stretcher', NetworkGetNetworkIdFromEntity(obj))
        return
    end

    local veh, net = closestVehicle()
    if not veh then return KVA.notify('There is no vehicle close enough.', 'error', 3500) end

    if V.TestPed and testVehicleAction(id, veh) then return end   -- admin test mode: the local dummy patient

    if id == 'stretcher_out' then
        if not isAmbulance(veh) then return KVA.notify('That is not an ambulance.', 'error', 3500) end
        if not nearRear(veh) then return KVA.notify('Stand at the back of the ambulance.', 'error', 3500) end
        if nearestStretcher() then return KVA.notify('There is already a stretcher here.', 'error', 3500) end
        local model = joaat(V.Stretcher.model)
        if not IsModelInCdimage(model) then return KVA.notify('The stretcher model does not exist. Check Config.Vehicles.Stretcher.model.', 'error', 5000) end
        RequestModel(model)
        local t = GetGameTimer()
        while not HasModelLoaded(model) and GetGameTimer() - t < 5000 do Wait(50) end
        if not HasModelLoaded(model) then return KVA.notify('The stretcher model did not load.', 'error', 4000) end
        local min = GetModelDimensions(GetEntityModel(veh))
        local p = GetOffsetFromEntityInWorldCoords(veh, 0.0, min.y - 1.6, 0.0)
        local obj = CreateObject(model, p.x, p.y, p.z, true, true, false)
        SetModelAsNoLongerNeeded(model)
        SetEntityHeading(obj, GetEntityHeading(veh))
        PlaceObjectOnGroundProperly(obj)
        FreezeEntityPosition(obj, true)
        TriggerServerEvent('kv-ambulance:server:transport:stretcherOut', net, NetworkGetNetworkIdFromEntity(obj))
        return

    elseif id == 'stretcher_away' then
        local obj = nearestStretcher() or pushing
        if not obj then return KVA.notify('There is no stretcher close enough.', 'error', 3500) end
        if not isAmbulance(veh) then return KVA.notify('Bring the stretcher to an ambulance.', 'error', 3500) end
        if pushing then stopPushing() end
        TriggerServerEvent('kv-ambulance:server:transport:stretcherAway', NetworkGetNetworkIdFromEntity(obj), net, freeSeat(veh))
        return

    elseif id == 'medic_bag' then
        if not isAmbulance(veh) then return KVA.notify('That is not an ambulance.', 'error', 3500) end
        if not nearRear(veh) then return KVA.notify('Stand at the back of the ambulance.', 'error', 3500) end
        TriggerServerEvent('kv-ambulance:server:transport:medicBag', net)
        return
    end

    if id == 'in_vehicle' then
        local target = (not medicMode) and closestPlayer(V.Distance) or nil
        if atBoot(veh) then
            TriggerServerEvent('kv-ambulance:server:transport:store', 'boot', net, target)   -- standing at the boot
        else
            local seat = freeSeat(veh)
            if not seat then return KVA.notify('There is no free seat.', 'error', 3500) end
            TriggerServerEvent('kv-ambulance:server:transport:inVehicle', net, seat, target)
        end

    elseif id == 'out_vehicle' then
        TriggerServerEvent('kv-ambulance:server:transport:outVehicle', net, atBoot(veh))

    elseif id == 'in_boot' then
        if not atBoot(veh) then return KVA.notify('Stand at the boot of the vehicle.', 'error', 3500) end
        TriggerServerEvent('kv-ambulance:server:transport:store', 'boot', net, (not medicMode) and closestPlayer(V.Distance) or nil)

    elseif id == 'out_boot' then
        if not atBoot(veh) then return KVA.notify('Stand at the boot of the vehicle.', 'error', 3500) end
        TriggerServerEvent('kv-ambulance:server:transport:outVehicle', net, true)

    elseif id == 'in_ambulance' or id == 'out_ambulance' then
        if not nearRear(veh) then return KVA.notify('Stand at the back of the ambulance.', 'error', 3500) end
        if id == 'in_ambulance' then
            TriggerServerEvent('kv-ambulance:server:transport:store', 'ambulance', net, (not medicMode) and closestPlayer(V.Distance) or nil)
        else
            TriggerServerEvent('kv-ambulance:server:transport:unstore', 'ambulance', net)
        end
    end
end

-- the server tells the medic they are now holding someone (or not any more)
RegisterNetEvent('kv-ambulance:client:transport:medic', function(kind)
    local was = medicMode
    medicMode = kind
    if kind == 'carry' or kind == 'escort' then
        local E = Config.Escort
        -- escort: reach out and take the arm (plays once). carry: no pick-up, the patient just goes on the shoulders.
        if kind == 'escort' and Config.Anim.grabMedic then playOn(PlayerPedId(), Config.Anim.grabMedic, 48) end
        CreateThread(function()
            if kind == 'escort' and (E.GrabTime or 0) > 0 then Wait(E.GrabTime) end
            while medicMode == kind do
                local ped = PlayerPedId()
                if IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) then
                    if testHold then stopTest() else TriggerServerEvent('kv-ambulance:server:transport:escort', kind) end   -- let go
                    break
                end
                if kind == 'escort' then
                    -- police escort pose: arm held out and still, long guns put away
                    local grip = Config.Anim.escortGrip
                    SetCurrentPedWeapon(ped, `WEAPON_UNARMED`, true)
                    if not playing(ped, grip) then playOn(ped, grip, 49) end
                    if playing(ped, grip) then SetEntityAnimSpeed(ped, grip.dict, grip.clip, 0.0) end
                end
                if kind == 'carry' and not playing(ped, Config.Anim.carryMedic) then
                    playOn(ped, Config.Anim.carryMedic, 49)
                end
                Wait(kind == 'escort' and 100 or 400)
            end
        end)
    elseif was == 'carry' or was == 'escort' then
        ClearPedTasks(PlayerPedId())
    end
end)

-- ---------------------------------------------------------------------------
-- PATIENT side
-- ---------------------------------------------------------------------------
local function lockControls()
    CreateThread(function()
        while held do
            DisableControlAction(0, 21, true)   -- sprint
            DisableControlAction(0, 22, true)   -- jump
            DisableControlAction(0, 23, true)   -- enter vehicle
            DisableControlAction(0, 75, true)   -- exit vehicle
            DisableControlAction(0, 44, true)   -- cover
            Wait(0)
        end
    end)
end

local function restoreBody(ped)
    SetEntityVisible(ped, true, false)
    SetEntityCollision(ped, true, true)
end

-- Let go of an escorted / carried patient: off the shoulders, onto the ground beside the medic,
-- standing, out of every animation and free to walk again.
local function standUp(ped, mped)
    DetachEntity(ped, true, true)
    ClearPedTasksImmediately(ped)
    if mped and DoesEntityExist(mped) then
        local D = Config.Escort.DropOffset or { x = 0.9, y = 0.3 }
        local p = GetOffsetFromEntityInWorldCoords(mped, D.x, D.y, 0.0)
        local mc = GetEntityCoords(mped)
        local ok, gz = GetGroundZFor_3dCoord(p.x, p.y, mc.z + 1.0, false)
        SetEntityCoords(ped, p.x, p.y, ok and gz or mc.z, false, false, false, false)
        SetEntityHeading(ped, GetEntityHeading(mped) + 180.0)
    end
    SetEntityRotation(ped, 0.0, 0.0, GetEntityHeading(ped), 2, true)   -- upright again (the carry attach tilts the ped)
    restoreBody(ped)
    FreezeEntityPosition(ped, false)
    SetPedCanRagdoll(ped, true)
    ClearPedSecondaryTask(ped)
    ResetPedMovementClipset(ped, 0.0)
end

-- into the boot / the back of an ambulance: doors, attach, lying animation (used for real patients and the test dummy)
local function storeAttach(ped, kind, veh)
    local doors = kind == 'boot' and { 5 } or (kind == 'ambulance' and (V.Ambulance.doors or { 2, 3 })) or {}
    for _, d in ipairs(doors) do SetVehicleDoorOpen(veh, d, false, false) end
    if #doors > 0 then Wait(600) end

    if kind == 'stretcher' then
        local S = V.Stretcher
        AttachEntityToEntity(ped, veh, 0, S.patientX, S.patientY, S.patientZ, 0.0, 0.0, S.patientRotZ, false, false, false, false, 2, true)
    elseif kind == 'boot' then
        local min, max = GetModelDimensions(GetEntityModel(veh))
        AttachEntityToEntity(ped, veh, 0, -0.1, min.y + 0.85, max.z - 0.87, 0.0, 0.0, 0.0, true, true, true, true, 0, true)
        SetEntityVisible(ped, false, false)
    else
        local A = V.Ambulance
        local bone = GetEntityBoneIndexByName(veh, A.bone or 'chassis')
        if not bone or bone < 0 then bone = 0 end
        AttachEntityToEntity(ped, veh, bone, A.x, A.y, A.z, A.rotX or 0.0, A.rotY or 0.0, A.rotZ or 0.0, false, false, false, false, 2, true)
    end
    SetEntityCollision(ped, false, false)
    playOn(ped, Config.Anim.lying, 1)

    SetTimeout(1800, function()
        if DoesEntityExist(veh) then
            for _, d in ipairs(doors) do SetVehicleDoorShut(veh, d, false) end
        end
    end)
end

-- out of the boot / the back of an ambulance: doors open, the patient is put on the ground behind the vehicle
local function unstorePlace(ped, kind, veh)
    if not (veh and DoesEntityExist(veh)) then return end
    local doors = kind == 'boot' and { 5 } or (V.Ambulance.doors or { 2, 3 })
    for _, d in ipairs(doors) do SetVehicleDoorOpen(veh, d, false, false) end
    local min = GetModelDimensions(GetEntityModel(veh))
    local p = GetOffsetFromEntityInWorldCoords(veh, 0.0, min.y - 1.1, 0.0)
    local ok, gz = GetGroundZFor_3dCoord(p.x, p.y, p.z + 1.0, false)
    SetEntityCoords(ped, p.x, p.y, ok and gz or p.z, false, false, false, false)
    SetEntityHeading(ped, GetEntityHeading(veh))
    SetTimeout(2500, function()
        if DoesEntityExist(veh) then
            for _, d in ipairs(doors) do SetVehicleDoorShut(veh, d, false) end
        end
    end)
end

local function waitForVehicle(net)
    local t = GetGameTimer()
    while GetGameTimer() - t < 2500 do
        if NetworkDoesNetworkIdExist(net) then
            local veh = NetToEnt(net)
            if veh and veh ~= 0 and DoesEntityExist(veh) then return veh end
        end
        Wait(100)
    end
end

-- Grab / lift, attach, then keep the right animation playing. Shared by real patients and the admin test ped.
--   getPed()  -> the ped that is being held        mped -> the medic's ped
--   active()  -> true while the hold is still on   lost() -> called if the medic disappears / dies
holdSubject = function(getPed, kind, mped, active, lost)
    local E = Config.Escort
    if kind == 'escort' and (E.GrabTime or 0) > 0 then
        TaskTurnPedToFaceEntity(getPed(), mped, 600)
        Wait(E.GrabTime)   -- the medic grabs the arm first. Carry has no wait: straight onto the shoulders
    end
    if not active() then return end   -- let go while the medic was still reaching
    if not DoesEntityExist(mped) or IsEntityDead(mped) then return lost() end
    local ped = getPed()

    if kind == 'carry' then
        playOn(ped, Config.Anim.carryPatient, 33)
        local C = E.CarryOffset
        AttachEntityToEntity(ped, mped, 0, C.x, C.y, C.z, C.rotX, C.rotY, C.rotZ, false, false, false, false, 2, false)
    else
        -- arm in the medic's hold, patient stands at the medic's side and shuffles along when the medic walks
        local O = E.Offset
        ClearPedTasksImmediately(ped)
        AttachEntityToEntity(ped, mped, 11816, O.x, O.y, O.z, 0.0, 0.0, O.rotZ, false, false, false, false, 2, true)
    end

    while active() do
        Wait(kind == 'carry' and 500 or 250)
        if not active() then break end   -- let go during the wait: do NOT replay the carry / walk animation
        ped = getPed()
        if not DoesEntityExist(mped) or IsEntityDead(mped) then
            if not IsEntityDead(ped) then standUp(ped, nil) else DetachEntity(ped, true, true) end
            return lost()
        end
        if not IsEntityDead(ped) then
            if kind == 'carry' then
                if not playing(ped, Config.Anim.carryPatient) then playOn(ped, Config.Anim.carryPatient, 33) end
            else
                local walk = Config.Anim.escortWalk
                local moving = GetEntitySpeed(mped) > 0.3
                if moving and not playing(ped, walk) then
                    playOn(ped, walk, 1)
                elseif not moving and playing(ped, walk) then
                    StopAnimTask(ped, walk.dict, walk.clip, 2.0)
                end
            end
        end
    end
end

-- escorted / carried by a medic
RegisterNetEvent('kv-ambulance:client:transport:attach', function(kind, medicId)
    local mp = GetPlayerFromServerId(medicId)
    local mped = mp ~= -1 and GetPlayerPed(mp) or 0
    if mped == 0 or not DoesEntityExist(mped) then return end

    if held then DetachEntity(PlayerPedId(), true, true) end
    local mine = { kind = kind, medicPed = mped }
    held = mine
    lockControls()

    CreateThread(function()
        holdSubject(PlayerPedId, kind, mped, function() return held == mine end, function() held = nil end)
    end)
end)

-- ---------------------------------------------------------------------------
-- ADMIN TEST MODE (Config.Vehicles.TestPed = true): escort / carry a local dummy ped so you can test alone.
-- Everything here is client side only; the dummy is not networked and nobody else sees it.
-- ---------------------------------------------------------------------------
local function spawnTestPed()
    local me = PlayerPedId()
    if testPed and DoesEntityExist(testPed) then
        if #(GetEntityCoords(testPed) - GetEntityCoords(me)) <= (V.Distance or 3.0) + 1.0 then return testPed end
        DeleteEntity(testPed)
        testPed, testIn = nil, nil
    end
    local model = joaat(V.TestPedModel or 'a_m_m_business_01')
    RequestModel(model)
    local t = GetGameTimer()
    while not HasModelLoaded(model) and GetGameTimer() - t < 3000 do Wait(50) end
    if not HasModelLoaded(model) then return nil end
    local p = GetOffsetFromEntityInWorldCoords(me, 0.0, 1.0, 0.0)
    local ped = CreatePed(4, model, p.x, p.y, p.z, GetEntityHeading(me) + 180.0, false, false)
    SetModelAsNoLongerNeeded(model)
    if not ped or ped == 0 then return nil end
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetEntityInvincible(ped, true)
    testPed = ped
    return ped
end

startTest = function(kind)
    if testIn then return KVA.notify('Take the test patient out of the vehicle first.', 'error', 3500) end
    CreateThread(function()
        local ped = spawnTestPed()
        if not ped then return KVA.notify('Could not spawn the test patient.', 'error', 3500) end
        local mine = { kind = kind }
        testHold = mine
        TriggerEvent('kv-ambulance:client:transport:medic', kind)   -- same medic animation / state as a real escort
        holdSubject(function() return testPed end, kind, PlayerPedId(),
            function() return testHold == mine end,
            function()
                testHold = nil
                if medicMode then TriggerEvent('kv-ambulance:client:transport:medic', nil) end
            end)
    end)
end

stopTest = function()
    testHold = nil
    if testPed and DoesEntityExist(testPed) then standUp(testPed, PlayerPedId()) end
    if medicMode then TriggerEvent('kv-ambulance:client:transport:medic', nil) end
    KVA.notify('Test patient put down.', 'info', 2500)
end

-- Put the dummy in / take it out of a seat, the boot or the back of an ambulance (same radial entries as for a real patient).
-- Returns true when the test dummy handled the action; false lets the normal (server) flow run.
local function testPutIn(id, veh)
    CreateThread(function()
        local kind, seat
        if id == 'in_ambulance' then
            if not isAmbulance(veh) then return KVA.notify('That is not an ambulance.', 'error', 3500) end
            if not nearRear(veh) then return KVA.notify('Stand at the back of the ambulance.', 'error', 3500) end
            kind = 'ambulance'
        elseif id == 'in_boot' then
            if not atBoot(veh) then return KVA.notify('Stand at the boot of the vehicle.', 'error', 3500) end
            if (GetVehicleDoorLockStatus(veh) or 0) > 1 then return KVA.notify('The vehicle is locked.', 'error', 3500) end
            kind = 'boot'
        else
            if (GetVehicleDoorLockStatus(veh) or 0) > 1 then return KVA.notify('The vehicle is locked.', 'error', 3500) end
            if atBoot(veh) then
                kind = 'boot'
            else
                seat = freeSeat(veh)
                if not seat then return KVA.notify('There is no free seat.', 'error', 3500) end
                kind = 'seat'
            end
        end

        local ped
        if testHold then   -- you are escorting / carrying the dummy: hand it over
            ped = testPed
            testHold = nil
            if medicMode then TriggerEvent('kv-ambulance:client:transport:medic', nil) end
        else
            ped = spawnTestPed()
        end
        if not ped then return KVA.notify('Could not spawn the test patient.', 'error', 3500) end

        DetachEntity(ped, true, true)
        if kind == 'seat' then
            SetEntityRotation(ped, 0.0, 0.0, GetEntityHeading(ped), 2, true)
            restoreBody(ped)
            ClearPedTasksImmediately(ped)
            ClearPedSecondaryTask(ped)
            TaskWarpPedIntoVehicle(ped, veh, seat)
        else
            ClearPedTasks(ped)
            storeAttach(ped, kind, veh)
        end
        testIn = { kind = kind, veh = veh }
        KVA.notify('Test patient loaded.', 'info', 2500)
    end)
end

testVehicleAction = function(id, veh)
    if id == 'in_vehicle' or id == 'in_ambulance' or id == 'in_boot' then
        -- a real patient close by (or you holding a real one) goes through the server as usual
        if testIn then return false end
        if not testHold and (medicMode or closestPlayer(V.Distance)) then return false end
        KV.Functions.TriggerCallback('kv-ambulance:isAdmin', function(ok)
            if ok then testPutIn(id, veh) else KVA.notify('There is nobody close enough.', 'error', 3500) end
        end)
        return true

    elseif id == 'out_vehicle' or id == 'out_ambulance' or id == 'out_boot' then
        local t = testIn
        if not (t and t.veh == veh and testPed and DoesEntityExist(testPed)) then return false end
        if id == 'out_ambulance' then
            if t.kind ~= 'ambulance' then return false end
            if not nearRear(veh) then KVA.notify('Stand at the back of the ambulance.', 'error', 3500) return true end
        elseif id == 'out_boot' then
            if t.kind ~= 'boot' or not atBoot(veh) then return false end
        elseif t.kind == 'seat' then
            if atBoot(veh) then return false end
        elseif t.kind == 'boot' then
            if not atBoot(veh) then return false end
        else
            return false
        end

        testIn = nil
        if t.kind == 'seat' then
            TaskLeaveVehicle(testPed, veh, 16)
        else
            DetachEntity(testPed, true, true)
            unstorePlace(testPed, t.kind, veh)
            standUp(testPed, nil)
        end
        KVA.notify('Test patient taken out.', 'info', 2500)
        return true
    end
    return false
end

-- put in a seat
RegisterNetEvent('kv-ambulance:client:transport:seat', function(net, seat)
    local me = PlayerPedId()
    local veh = waitForVehicle(net)
    if not veh then return end
    held = nil
    DetachEntity(me, true, true)
    SetEntityRotation(me, 0.0, 0.0, GetEntityHeading(me), 2, true)
    restoreBody(me)
    ClearPedTasksImmediately(me)
    ClearPedSecondaryTask(me)
    TaskWarpPedIntoVehicle(me, veh, seat)
end)

-- taken out of a seat
RegisterNetEvent('kv-ambulance:client:transport:leave', function(net)
    local me = PlayerPedId()
    local veh = GetVehiclePedIsIn(me, false)
    if veh == 0 then veh = waitForVehicle(net) end
    if not veh then return end
    TaskLeaveVehicle(me, veh, 16)
end)

-- into the boot / the back of an ambulance
RegisterNetEvent('kv-ambulance:client:transport:store', function(kind, net)
    local me = PlayerPedId()
    local veh = waitForVehicle(net)
    if not veh then return end

    held = nil
    DetachEntity(me, true, true)
    ClearPedTasks(me)

    storeAttach(me, kind, veh)

    held = { kind = kind, veh = veh }
    lockControls()

    CreateThread(function()
        local mine = held
        while held == mine do
            Wait(600)
            local p = PlayerPedId()
            if not DoesEntityExist(mine.veh) then
                DetachEntity(p, true, true)
                restoreBody(p)
                held = nil
                break
            end
            if not IsEntityDead(p) and not playing(p, Config.Anim.lying) then playOn(p, Config.Anim.lying, 1) end
        end
    end)
end)

-- let go (escort / carry ends, or out of the boot / ambulance)
RegisterNetEvent('kv-ambulance:client:transport:release', function(kind, net)
    local me = PlayerPedId()
    local veh = held and held.veh
    local medicPed = held and held.medicPed
    held = nil
    DetachEntity(me, true, true)
    restoreBody(me)
    if (kind == 'escort' or kind == 'carry') and not IsEntityDead(me) then standUp(me, medicPed) end

    if kind == 'stretcher' and not veh and net then veh = waitForVehicle(net) end
    if kind == 'boot' or kind == 'ambulance' then
        veh = veh or (net and waitForVehicle(net))
        unstorePlace(me, kind, veh)
    end
    if kind == 'stretcher' and veh and DoesEntityExist(veh) then
        local p = GetOffsetFromEntityInWorldCoords(veh, 1.3, 0.0, 0.0)
        local ok, gz = GetGroundZFor_3dCoord(p.x, p.y, p.z + 1.0, false)
        SetEntityCoords(me, p.x, p.y, ok and gz or p.z, false, false, false, false)
    end
    if not IsEntityDead(me) then ClearPedTasks(me) end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if pushing then stopPushing() end
    if testPed and DoesEntityExist(testPed) then DetachEntity(testPed, true, true) DeleteEntity(testPed) end
    if held then
        local me = PlayerPedId()
        DetachEntity(me, true, true)
        restoreBody(me)
        held = nil
    end
end)
