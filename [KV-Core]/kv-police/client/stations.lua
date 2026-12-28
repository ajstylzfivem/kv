local open = false
local taken = {} -- vehicles you signed out

local function say(msg, kind, length) TriggerEvent('kvp:note', msg, kind or 'error', length) end

StationActions = {
    duty = { text = function() return LocalPlayer.state.police and 'go off duty' or 'go on duty' end,
             use = function(p) TriggerServerEvent('kvp:duty', p.id) end },
    armoury = { text = function() return 'open the armoury' end,
             use = function(p) TriggerServerEvent('kvp:openArmoury', p.id) end },
    scanner = { text = function() return 'fingerprint the nearest person' end,
             use = function()
                 local t = ClosestPlayer(3.0)
                 if t then TriggerServerEvent('kvp:scan', t) else say('Nobody to scan') end
             end },
    evidence = { text = function() return 'open the evidence lockers' end,
             use = function(p) TriggerServerEvent('kvp:openEvidence', p.id) end },
    garage = { range = 3.0,
             text = function() return IsPedInAnyVehicle(PlayerPedId(), false) and 'put the vehicle away' or 'open the garage' end,
             use = function(p)
                 local ped = PlayerPedId()
                 if not IsPedInAnyVehicle(ped, false) then return TriggerServerEvent('kvp:openGarage', p.id) end
                 local veh = GetVehiclePedIsIn(ped, false)
                 if not taken[veh] then return say('That is not a vehicle you took out') end
                 taken[veh] = nil
                 SetEntityAsMissionEntity(veh, true, true)
                 DeleteVehicle(veh)
             end },
}

-- "press E" prompts: kv-notify zones, the same as the ambulance beds and equipment point
local zones, last = {}, ''
local ranges = { garage = 3.0 }

local function removeZones()
    if GetResourceState('kv-notify') == 'started' then
        for _, name in ipairs(zones) do exports['kv-notify']:RemoveZone(name) end
    end
    zones = {}
end

local function addZones()
    for kind, action in pairs(StationActions) do
        for _, p in ipairs((GlobalState.pdPoints or {})[kind] or {}) do
            local name = 'kv_police_' .. p.id
            local text = action.text()
            exports['kv-notify']:AddZone(name, {
                coords = vec3(p.x, p.y, p.z),
                radius = ranges[kind] or 1.5,
                text = text:sub(1, 1):upper() .. text:sub(2),
                key = 'E',
                style = 'alert',
                canShow = function()
                    local state = LocalPlayer.state
                    if open or state.cuffed or not state.pdStaff then return false end
                    return kind == 'duty' or (state.police and true or false)
                end,
                onSelect = function() action.use(p) end,
            })
            zones[#zones + 1] = name
        end
    end
end

-- rebuild when the points move or the prompt wording changes
CreateThread(function()
    while true do
        if GetResourceState('kv-notify') == 'started' then
            local now = json.encode(GlobalState.pdPoints or {})
                .. tostring(LocalPlayer.state.police and true or false)
                .. tostring(IsPedInAnyVehicle(PlayerPedId(), false))
            if now ~= last then
                last = now
                removeZones()
                addZones()
            end
        end
        Wait(500)
    end
end)

AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-notify' then
        zones, last = {}, ''
    end
end)

RegisterNetEvent('kvp:spawn', function(model, p)
    local hash = joaat(model)
    if not IsModelInCdimage(hash) then return say('Vehicle model not found') end
    if IsAnyVehicleNearPoint(p.x, p.y, p.z, 2.5) then return say('The bay is blocked') end
    RequestModel(hash)
    while not HasModelLoaded(hash) do Wait(10) end
    local veh = CreateVehicle(hash, p.x, p.y, p.z, p.h or 0.0, true, false)
    SetVehicleNumberPlateText(veh, 'POLICE')
    TaskWarpPedIntoVehicle(PlayerPedId(), veh, -1)
    SetModelAsNoLongerNeeded(hash)
    taken[veh] = true
end)

RegisterCommand('pdpanic', function()
    if LocalPlayer.state.police and not LocalPlayer.state.cuffed then TriggerServerEvent('kvp:panic') end
end)
RegisterKeyMapping('pdpanic', 'Police: panic button', 'keyboard', Config.Keys.panic)

RegisterNetEvent('kvp:panicAlert', function(c, name)
    say('PANIC BUTTON: ' .. name .. '. Marked on your map', 'error', 10000)
    PlaySoundFrontend(-1, 'TIMER_STOP', 'HUD_MINI_GAME_SOUNDSET', true)
    local blip = AddBlipForCoord(c.x, c.y, c.z)
    SetBlipSprite(blip, 161)
    SetBlipColour(blip, 1)
    SetBlipScale(blip, 1.4)
    SetBlipRoute(blip, true)
    SetTimeout(45000, function() RemoveBlip(blip) end)
end)

RegisterNetEvent('kvp:consent', function()
    local ends = GetGameTimer() + 14000
    say('Fingerprint scan requested. Press Y to allow or N to refuse', 'info', 14000)
    while GetGameTimer() < ends do
        if IsControlJustPressed(0, 246) then return TriggerServerEvent('kvp:consentReply', true) end
        if IsControlJustPressed(0, 249) then return TriggerServerEvent('kvp:consentReply', false) end
        Wait(0)
    end
end)

RegisterNetEvent('kvp:ui', function(data)
    open = true
    SetNuiFocus(true, true)
    SendNUIMessage(data)
end)

local function relay(name, fn) RegisterNUICallback(name, function(d, cb) fn(d); cb('ok') end) end
relay('close', function() open = false; SetNuiFocus(false, false) end)
relay('armoury', function(d) TriggerServerEvent('kvp:armoury', d) end)
relay('book', function(d) TriggerServerEvent('kvp:book', d.minutes) end)
relay('note', function(d) TriggerServerEvent('kvp:addNote', d.text) end)
relay('dummy', function(d) if d.remove then Dummy.remove() else Dummy.spawn() end end)
relay('admin', function(d) TriggerServerEvent('kvp:admin', d) end)
-- release the mouse first, then ask for the stash so the inventory does not lose focus
RegisterNUICallback('evidence', function(d, cb)
    cb('ok')
    open = false
    SetNuiFocus(false, false)
    Wait(150)
    TriggerServerEvent('kvp:evidence', d.id, d.number)
end)
relay('garage', function(d) TriggerServerEvent('kvp:garage', d.id, d.model) end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then
        removeZones()
        SetNuiFocus(false, false)
    end
end)

-- /pdcheck: why is there no "press E" prompt? Result is printed in F8.
RegisterCommand('pdcheck', function()
    local state, pos = LocalPlayer.state, GetEntityCoords(PlayerPedId())
    local lines = {
        ('kv-notify: %s, prompts registered: %d'):format(GetResourceState('kv-notify'), #zones),
        ('police job: %s, on duty: %s, cuffed: %s'):format(tostring(state.pdStaff and true or false), tostring(state.police and true or false), tostring(state.cuffed and true or false)),
    }
    local best, bestDist, bestKind
    for kind in pairs(StationActions) do
        for _, p in ipairs((GlobalState.pdPoints or {})[kind] or {}) do
            local d = #(pos - vec3(p.x, p.y, p.z))
            if not bestDist or d < bestDist then best, bestDist, bestKind = p, d, kind end
        end
    end
    lines[#lines + 1] = best and ('nearest point: %s (%s), %.1f m away'):format(best.label, bestKind, bestDist) or 'no points received from the server'
    for _, l in ipairs(lines) do print('[kv-police] ' .. l) end
    TriggerEvent('kvp:note', table.concat(lines, '<br>'), 'info', 12000)
end, false)
