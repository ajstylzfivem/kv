-- admin test dummy: a ped you can cuff, uncuff, escort and seat like a player
Dummy = { ped = nil, cuffed = false, escorted = false, busy = false }
local MODEL = `a_m_m_business_01`

local function note(msg, kind) TriggerEvent('kvp:note', msg, kind) end
local function exists() return Dummy.ped and DoesEntityExist(Dummy.ped) end
local function idle() Anims.idle(Dummy.ped) end

function Dummy.remove()
    if exists() then DeleteEntity(Dummy.ped) end
    Dummy.ped, Dummy.cuffed, Dummy.escorted, Dummy.busy = nil, false, false, false
end

function Dummy.spawn()
    if not LocalPlayer.state.pdAdmin then return note('You do not have permission', 'error') end
    Dummy.remove()
    RequestModel(MODEL)
    local stop = GetGameTimer() + 5000
    while not HasModelLoaded(MODEL) and GetGameTimer() < stop do Wait(10) end
    if not HasModelLoaded(MODEL) then return note('Dummy model did not load', 'error') end
    local me = PlayerPedId()
    local c = GetOffsetFromEntityInWorldCoords(me, 0.0, 1.2, 0.0)
    local ped = CreatePed(4, MODEL, c.x, c.y, c.z - 1.0, GetEntityHeading(me), true, false)
    SetModelAsNoLongerNeeded(MODEL)
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedCanRagdoll(ped, false)
    SetEntityInvincible(ped, true)
    Dummy.ped = ped
    note('Test dummy spawned. Cuff and escort it like a player', 'success')
end

-- is the dummy the thing you are aiming the action at?
function Dummy.closest(range)
    if not exists() or not LocalPlayer.state.pdAdmin then return false end
    local pos = GetEntityCoords(PlayerPedId())
    local d = #(pos - GetEntityCoords(Dummy.ped))
    if d > range then return false end
    local id = ClosestPlayer(range)
    return not id or d <= #(pos - GetEntityCoords(GetPlayerPed(GetPlayerFromServerId(id))))
end

local function release()
    Dummy.escorted = false
    DetachEntity(Dummy.ped, true, false)
    ClearPedTasks(Dummy.ped)
    if Dummy.cuffed then idle() end
end

-- returns true when the key press was used on the dummy
function Dummy.action(cmd)
    local range = cmd == 'vehicle' and 4.0 or 2.0
    if Dummy.busy then return true end
    if not (Dummy.escorted or Dummy.closest(range)) then return false end

    if cmd == 'cuff' then
        if IsPedInAnyVehicle(Dummy.ped, false) then note('Take it out of the vehicle first', 'error') return true end
        if Dummy.escorted then release() end
        local on = not Dummy.cuffed
        Dummy.busy = true
        ClearPedTasksImmediately(Dummy.ped)
        Anims.officer(Dummy.ped, on)
        Anims.suspect(Dummy.ped, on)
        local ped = Dummy.ped
        SetTimeout(on and Anims.cuffTime or Anims.uncuffTime, function()
            if Dummy.ped ~= ped or not exists() then return end
            Dummy.cuffed, Dummy.busy = on, false
            SetEnableHandcuffs(ped, on)
            if on then idle() else ClearPedTasks(ped) end
            note(on and 'Cuffs on' or 'Cuffs off', 'success')
        end)
    elseif not Dummy.cuffed and cmd ~= 'escort' then
        note('Cuff them first', 'error')
    elseif cmd == 'escort' then
        if Dummy.escorted then release()
        else
            Dummy.escorted = true
            AttachEntityToEntity(Dummy.ped, PlayerPedId(), 11816, Config.EscortOffset.x, Config.EscortOffset.y, Config.EscortOffset.z, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
            if Dummy.cuffed then idle() end
        end
    elseif cmd == 'vehicle' then
        if Dummy.escorted then release() end
        if IsPedInAnyVehicle(Dummy.ped, false) then
            TaskLeaveVehicle(Dummy.ped, GetVehiclePedIsIn(Dummy.ped, false), 16)
            SetTimeout(500, function() if exists() then idle() end end)
            return true
        end
        local p = GetEntityCoords(Dummy.ped)
        local veh = GetClosestVehicle(p.x, p.y, p.z, 6.0, 0, 71)
        if veh ~= 0 then
            for _, seat in ipairs({ 1, 2, 0 }) do
                if IsVehicleSeatFree(veh, seat) then
                    TaskWarpPedIntoVehicle(Dummy.ped, veh, seat)
                    SetTimeout(500, function() if exists() then idle() end end)
                    return true
                end
            end
        end
        note('No vehicle with a free seat nearby')
    end
    return true
end

CreateThread(function()
    while true do
        if exists() and Dummy.escorted then Anims.walk(Dummy.ped, PlayerPedId()) end
        Wait(250)
    end
end)

RegisterCommand('pddummy', function(_, args)
    if args[1] == 'remove' then Dummy.remove() else Dummy.spawn() end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then Dummy.remove() end
end)
