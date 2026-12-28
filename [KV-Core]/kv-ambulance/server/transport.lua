-- ---------------------------------------------------------------------------
-- Moving patients: escort, carry, put in / take out of a vehicle, the boot or an ambulance.
-- The server decides who may do what; the clients only play the animations and attach the ped.
-- ---------------------------------------------------------------------------
local KV = exports['kv-core']:GetCoreObject()
local V = Config.Vehicles

local held = {}      -- [patient] = { kind = 'escort'|'carry'|'boot'|'ambulance', medic = src, net = vehicle netId, admin = bool }
local escorts = {}   -- [medic] = patient  (escort / carry in progress)
local slots = {}     -- [vehicle netId] = patient  (one per boot / ambulance)

local function say(src, msg, kind) KV.Functions.Notify(src, msg, kind or 'error') end

local function playerOf(ped)
    if not ped or ped == 0 then return nil end
    for _, s in ipairs(KV.Functions.GetPlayers()) do
        s = tonumber(s)
        if GetPlayerPed(s) == ped then return s end
    end
end

local function near(src, target, dist)
    local a, b = GetPlayerPed(src), GetPlayerPed(target)
    if a == 0 or b == 0 then return false end
    return #(GetEntityCoords(a) - GetEntityCoords(b)) <= dist
end

local function vehicleOf(net)
    net = tonumber(net)
    if not net then return nil end
    local veh = NetworkGetEntityFromNetworkId(net)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return nil end
    return veh, net
end

-- who may use the Vehicles section
local function isMedic(src)
    return KVA_IsOnDutyEMS(src) or KVA_IsAdmin(src)
end

-- escort / carry / seats / boot: EMS and admins, plus everybody when Config.Public is on
local function canMove(src)
    if not V.Enabled then return false end
    if not V.RequireDuty or isMedic(src) then return true end
    return Config.Public and Config.Public.Enabled or false
end

-- the EMS-only tools: stretcher and the back of an ambulance
local function canMedic(src)
    if not V.Enabled then return false end
    if not V.RequireDuty then return true end
    return isMedic(src)
end

-- must the patient be down for this person to move them?
local function mustBeDown(src)
    if isMedic(src) or not V.RequireDuty then return V.RequireDowned end
    return not (Config.Public and Config.Public.RequireDowned == false)
end

-- may this patient be moved? (down, or an admin testing)
local function validPatient(src, target)
    if not target or target == src or GetPlayerPed(target) == 0 then return false, 'There is nobody close enough.' end
    if held[target] then return false, 'That person is already being moved.' end
    if not near(src, target, V.Distance + 1.0) then return false, 'The patient is too far away.' end
    if GetVehiclePedIsIn(GetPlayerPed(target), false) ~= 0 then return false, 'That person is in a vehicle.' end
    if mustBeDown(src) and not (KVA_NoPulse(target) or KVA_IsAdmin(src)) then
        return false, 'You can only move someone who is down.'
    end
    return true
end

-- ---------------------------------------------------------------------------
-- Release
-- ---------------------------------------------------------------------------
local function release(target, why)
    local h = held[target]
    if not h then return end
    held[target] = nil
    if h.medic and escorts[h.medic] == target then
        escorts[h.medic] = nil
        TriggerClientEvent('kv-ambulance:client:transport:medic', h.medic, nil)
    end
    if h.net and slots[h.net] == target then slots[h.net] = nil end
    TriggerClientEvent('kv-ambulance:client:transport:release', target, h.kind, h.net)
    if why and h.medic then say(h.medic, why, 'info') end
end

KVA_ReleaseTransport = release
exports('ReleaseTransport', release)

-- ---------------------------------------------------------------------------
-- Escort / carry (toggle)
-- ---------------------------------------------------------------------------
RegisterNetEvent('kv-ambulance:server:transport:escort', function(kind, targetId)
    local src = source
    if not canMove(src) then return say(src, 'You cannot do that.') end
    if kind ~= 'escort' and kind ~= 'carry' then return end

    -- already holding someone: let go
    local cur = escorts[src]
    if cur then
        release(cur)
        return say(src, 'You let go.', 'info')
    end

    targetId = tonumber(targetId)
    local ok, why = validPatient(src, targetId)
    if not ok then return say(src, why) end

    held[targetId] = { kind = kind, medic = src, admin = KVA_IsAdmin(src) and not KVA_NoPulse(targetId), req = mustBeDown(src) }
    escorts[src] = targetId
    TriggerClientEvent('kv-ambulance:client:transport:attach', targetId, kind, src)
    TriggerClientEvent('kv-ambulance:client:transport:medic', src, kind)
end)

-- ---------------------------------------------------------------------------
-- Put in a vehicle seat
-- ---------------------------------------------------------------------------
RegisterNetEvent('kv-ambulance:server:transport:inVehicle', function(net, seat, targetId)
    local src = source
    if not canMove(src) then return say(src, 'You cannot do that.') end

    local veh, vnet = vehicleOf(net)
    if not veh then return say(src, 'There is no vehicle close enough.') end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(veh)) > V.Distance + 6.0 then return say(src, 'The vehicle is too far away.') end
    if (GetVehicleDoorLockStatus(veh) or 0) > 1 then return say(src, 'The vehicle is locked.') end
    seat = tonumber(seat)
    if not seat or seat < 0 or seat > 7 or GetPedInVehicleSeat(veh, seat) ~= 0 then return say(src, 'There is no free seat.') end

    -- the person you are escorting, or the closest patient
    local target = escorts[src]
    if not target then
        targetId = tonumber(targetId)
        local ok, why = validPatient(src, targetId)
        if not ok then return say(src, why) end
        target = targetId
    end
    if target then release(target) end   -- stops the escort / carry first
    TriggerClientEvent('kv-ambulance:client:transport:seat', target, vnet, seat)
end)

-- ---------------------------------------------------------------------------
-- Take out of a vehicle seat
-- ---------------------------------------------------------------------------
RegisterNetEvent('kv-ambulance:server:transport:outVehicle', function(net, atBoot)
    local src = source
    if not canMove(src) then return say(src, 'You cannot do that.') end

    local veh, vnet = vehicleOf(net)
    if not veh then return say(src, 'There is no vehicle close enough.') end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(veh)) > V.Distance + 6.0 then return say(src, 'The vehicle is too far away.') end

    -- someone in the boot
    local function fromBoot()
        local t = slots[vnet]
        if t and held[t] and held[t].kind == 'boot' then
            release(t)
            return true
        end
    end
    if atBoot and fromBoot() then return end

    -- someone in a seat
    local mine = GetPlayerPed(src)
    for seat = -1, 7 do
        local ped = GetPedInVehicleSeat(veh, seat)
        if ped ~= 0 and ped ~= mine then
            local pl = playerOf(ped)
            if pl and (not mustBeDown(src) or KVA_NoPulse(pl) or KVA_IsAdmin(src)) then
                TriggerClientEvent('kv-ambulance:client:transport:leave', pl, vnet)
                return
            end
        end
    end

    if fromBoot() then return end
    say(src, mustBeDown(src) and 'Nobody who is down is in that vehicle.' or 'There is nobody in that vehicle.')
end)

-- ---------------------------------------------------------------------------
-- Boot / ambulance (kind = 'boot' | 'ambulance')
-- ---------------------------------------------------------------------------
local function isAmbulanceModel(veh)
    local m = GetEntityModel(veh)
    for _, name in ipairs(V.AmbulanceModels) do
        if m == joaat(name) then return true end
    end
    return false
end

RegisterNetEvent('kv-ambulance:server:transport:store', function(kind, net, targetId)
    local src = source
    if not canMove(src) then return say(src, 'You cannot do that.') end
    if kind ~= 'boot' and kind ~= 'ambulance' then return end
    if kind == 'ambulance' and not canMedic(src) then return say(src, 'You cannot do that.') end

    local veh, vnet = vehicleOf(net)
    if not veh then return say(src, 'There is no vehicle close enough.') end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(veh)) > V.Distance + 6.0 then return say(src, 'The vehicle is too far away.') end
    if kind == 'ambulance' and not isAmbulanceModel(veh) then return say(src, 'That is not an ambulance.') end
    if slots[vnet] then return say(src, kind == 'boot' and 'The boot is already taken.' or 'The ambulance is already loaded.') end
    if kind == 'boot' and (GetVehicleDoorLockStatus(veh) or 0) > 1 then return say(src, 'The vehicle is locked.') end

    local target = escorts[src]
    if not target then
        targetId = tonumber(targetId)
        local ok, why = validPatient(src, targetId)
        if not ok then return say(src, why) end
        target = targetId
    else
        release(target)   -- hand over from the escort / carry
    end

    held[target] = { kind = kind, medic = src, net = vnet, admin = KVA_IsAdmin(src) and not KVA_NoPulse(target), req = mustBeDown(src) }
    slots[vnet] = target
    TriggerClientEvent('kv-ambulance:client:transport:store', target, kind, vnet)
    say(src, kind == 'boot' and 'Patient put in the boot.' or 'Patient loaded into the ambulance.', 'success')
end)

RegisterNetEvent('kv-ambulance:server:transport:unstore', function(kind, net)
    local src = source
    if not canMove(src) then return say(src, 'You cannot do that.') end
    if kind ~= 'boot' and not canMedic(src) then return say(src, 'You cannot do that.') end
    local veh, vnet = vehicleOf(net)
    if not veh then return say(src, 'There is no vehicle close enough.') end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(veh)) > V.Distance + 6.0 then return say(src, 'The vehicle is too far away.') end

    local target = slots[vnet]
    if not target or not held[target] or held[target].kind ~= kind then
        return say(src, kind == 'boot' and 'There is nobody in the boot.' or kind == 'stretcher' and 'There is nobody on the stretcher.' or 'There is nobody in the ambulance.')
    end
    release(target)
end)

-- ---------------------------------------------------------------------------
-- Stretcher: pulled out of an ambulance (a networked object made by the medic's client), pushed on the client,
-- patients are laid on / taken off here, and "put away" loads the patient into the ambulance with it.
-- ---------------------------------------------------------------------------
local stretchers = {}   -- [object netId] = { owner = src }

local function waitForEntity(net)
    for _ = 1, 15 do
        local e = vehicleOf(net)
        if e then return e end
        Wait(100)
    end
end

local function ambulanceNear(src, vnet)
    local veh, net = vehicleOf(vnet)
    if not veh then return nil, 'There is no ambulance close enough.' end
    if not isAmbulanceModel(veh) then return nil, 'That is not an ambulance.' end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(veh)) > V.Distance + 6.0 then return nil, 'The ambulance is too far away.' end
    return veh, net
end

local function dropStretcher(net)
    local obj = vehicleOf(net)
    stretchers[net] = nil
    if obj then DeleteEntity(obj) end
end

RegisterNetEvent('kv-ambulance:server:transport:stretcherOut', function(vehNet, objNet)
    local src = source
    CreateThread(function()
        local obj = waitForEntity(objNet)
        local function fail(msg)
            if obj then DeleteEntity(obj) end
            say(src, msg)
        end
        if not canMedic(src) then return fail('You cannot do that.') end
        if not obj then return end
        if GetEntityModel(obj) ~= joaat(V.Stretcher.model) then return fail('That is not a stretcher.') end

        local veh, why = ambulanceNear(src, vehNet)
        if not veh then return fail(why) end
        for net, st in pairs(stretchers) do
            if st.owner == src and vehicleOf(net) then return fail('You already have a stretcher out.') end
        end
        stretchers[tonumber(objNet)] = { owner = src }
        say(src, 'Stretcher ready.', 'success')
    end)
end)

-- lay a patient on the stretcher
RegisterNetEvent('kv-ambulance:server:transport:stretcherPlace', function(objNet, targetId)
    local src = source
    if not canMedic(src) then return say(src, 'You cannot do that.') end
    local obj, net = vehicleOf(objNet)
    if not obj or not stretchers[net] then return say(src, 'There is no stretcher close enough.') end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(obj)) > V.Distance + 3.0 then return say(src, 'The stretcher is too far away.') end
    if slots[net] then return say(src, 'The stretcher is already in use.') end

    local target = escorts[src]
    if not target then
        targetId = tonumber(targetId)
        local ok, why = validPatient(src, targetId)
        if not ok then return say(src, why) end
        target = targetId
    else
        release(target)
    end

    held[target] = { kind = 'stretcher', medic = src, net = net, admin = KVA_IsAdmin(src) and not KVA_NoPulse(target), req = mustBeDown(src) }
    slots[net] = target
    TriggerClientEvent('kv-ambulance:client:transport:store', target, 'stretcher', net)
end)

-- put the stretcher away in the ambulance (a patient on it goes into the ambulance)
RegisterNetEvent('kv-ambulance:server:transport:stretcherAway', function(objNet, vehNet, seat)
    local src = source
    if not canMedic(src) then return say(src, 'You cannot do that.') end
    local obj, net = vehicleOf(objNet)
    if not obj or not stretchers[net] then return say(src, 'There is no stretcher close enough.') end

    local veh, vnet = ambulanceNear(src, vehNet)
    if not veh then return say(src, vnet) end
    if #(GetEntityCoords(obj) - GetEntityCoords(veh)) > 7.0 then return say(src, 'Bring the stretcher to the back of the ambulance.') end

    local patient = slots[net]
    if patient then
        -- the patient goes into a seat, exactly like "Put in car"
        seat = tonumber(seat)
        if not seat or seat < 0 or seat > 7 or GetPedInVehicleSeat(veh, seat) ~= 0 then return say(src, 'There is no free seat in the ambulance.') end
        release(patient)
        TriggerClientEvent('kv-ambulance:client:transport:seat', patient, vnet, seat)
    end
    dropStretcher(net)
    say(src, patient and 'Patient loaded into the ambulance.' or 'Stretcher put away.', 'success')
end)

-- ---------------------------------------------------------------------------
-- Medic bag (from the back of an ambulance)
-- ---------------------------------------------------------------------------
local bagTaken = {}   -- [src] = os.time

RegisterNetEvent('kv-ambulance:server:transport:medicBag', function(vehNet)
    local src = source
    if not (KVA_IsOnDutyEMS(src) or KVA_IsAdmin(src)) then return say(src, 'Only on-duty paramedics can do that.') end
    local veh, why = ambulanceNear(src, vehNet)
    if not veh then return say(src, why) end

    local B = V.MedicBag
    local left = (bagTaken[src] or 0) + B.Cooldown - os.time()
    if left > 0 then return say(src, ('You already have a medic bag. Try again in %d seconds.'):format(left)) end

    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local given, failed = {}, {}
    for _, it in ipairs(B.Items) do
        local ok, added = pcall(function() return Player.Functions.AddItem(it.item, it.amount) end)
        if ok and added then given[#given + 1] = ('%dx %s'):format(it.amount, it.item) else failed[#failed + 1] = it.item end
    end
    if #given == 0 then return say(src, 'Could not carry the medic bag. Check your inventory space and that the items exist in kv-core.') end
    bagTaken[src] = os.time()
    say(src, 'You grabbed a medic bag.' .. (#failed > 0 and (' Could not add: ' .. table.concat(failed, ', ') .. '.') or ''), #failed > 0 and 'warning' or 'success')
end)

-- ---------------------------------------------------------------------------
-- Keeping it honest: let go when the patient is brought back, the medic leaves, or the vehicle is gone
-- ---------------------------------------------------------------------------
CreateThread(function()
    while true do
        if next(held) == nil and next(stretchers) == nil then
            Wait(5000)          -- nobody is being carried / transported: nothing to clean up
        else
            Wait(1500)
        end
        for net in pairs(stretchers) do
            if not vehicleOf(net) then stretchers[net] = nil end
        end
        for target, h in pairs(held) do
            if GetPlayerPed(target) == 0 then
                held[target] = nil
                if escorts[h.medic] == target then escorts[h.medic] = nil end
                if h.net and slots[h.net] == target then slots[h.net] = nil end
            elseif (h.kind == 'escort' or h.kind == 'carry') and (not h.medic or GetPlayerPed(h.medic) == 0) then
                release(target)
            elseif (h.kind == 'boot' or h.kind == 'ambulance' or h.kind == 'stretcher') and not vehicleOf(h.net) then
                release(target)
            elseif h.req and not h.admin and not KVA_NoPulse(target) then
                release(target, 'The patient is awake again.')
            end
        end
    end
end)

AddEventHandler('playerDropped', function()
    local src = source
    bagTaken[src] = nil
    for net, st in pairs(stretchers) do
        if st.owner == src then
            if slots[net] then release(slots[net]) end
            dropStretcher(net)
        end
    end
    if held[src] then
        local h = held[src]
        held[src] = nil
        if escorts[h.medic] == src then
            escorts[h.medic] = nil
            TriggerClientEvent('kv-ambulance:client:transport:medic', h.medic, nil)
        end
        if h.net and slots[h.net] == src then slots[h.net] = nil end
    end
    local patient = escorts[src]
    if patient then
        escorts[src] = nil
        release(patient)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for target in pairs(held) do
        TriggerClientEvent('kv-ambulance:client:transport:release', target, 'escort')
    end
    for net in pairs(stretchers) do dropStretcher(net) end
end)
