local queue, index, blip = {}, 0, nil
local circles = {} -- call id -> flashing map circle

local function dropCircle(id)
    if circles[id] then RemoveBlip(circles[id]); circles[id] = nil end
end
local function addCircle(c)
    local m = Config.Marker
    local colour = m and m[c.job]
    if not colour or circles[c.id] then return end
    local b = AddBlipForRadius(c.x + 0.0, c.y + 0.0, c.z + 0.0, m.radius + 0.0)
    SetBlipColour(b, colour); SetBlipAlpha(b, m.alpha or 120)
    SetBlipFlashes(b, true); SetBlipFlashInterval(b, 500)
    circles[c.id] = b
    SetTimeout((m.seconds or 120) * 1000, function() dropCircle(c.id) end)
end

local function current()
    for i = #queue, 1, -1 do -- drop calls that have timed out
        if GetGameTimer() > queue[i].untilMs then table.remove(queue, i) end
    end
    index = math.min(math.max(index, 1), #queue)
    return queue[index]
end

-- the key the player actually has bound (special keys have no text name, so say so)
local KEY_LABELS = { RIGHT = 'Right arrow', LEFT = 'Left arrow' }
local function keyName(command, default)
    local b = GetControlInstructionalButton(2, GetHashKey(command) | 0x80000000, true)
    return b:sub(1, 2) == 't_' and b:sub(3) or KEY_LABELS[default] or default
end

local function draw()
    local c = current()
    if not c then return SendNUIMessage({ show = false }) end
    local me = GetEntityCoords(PlayerPedId())
    SendNUIMessage({
        show = true, title = c.title, message = c.message, urgent = c.urgent, units = c.units, gender = c.gender,
        responded = c.responded == true,
        street = GetStreetNameFromHashKey(GetStreetNameAtCoord(c.x, c.y, c.z)),
        metres = math.floor(#(me - vector3(c.x, c.y, c.z))), index = index, total = #queue,
        keys = { respond = keyName('dispatch_respond', Config.Keys.respond), nextcall = keyName('dispatch_next', Config.Keys.nextcall), prevcall = keyName('dispatch_prev', Config.Keys.prevcall) },
    })
end

RegisterNetEvent('kv-dispatch:alert', function(call)
    call.untilMs, call.units = GetGameTimer() + Config.ShowFor * 1000, {}
    queue[#queue + 1] = call
    addCircle(call)
    index = #queue
    PlaySoundFrontend(-1, call.urgent and 'TIMER_STOP' or 'CONFIRM_BEEP', call.urgent and 'HUD_MINI_GAME_SOUNDSET' or 'HUD_MINI_GAME_SOUNDSET', true)
    draw()
end)

RegisterNetEvent('kv-dispatch:clear', function(ids)
    local gone = {}
    for _, id in ipairs(ids) do gone[id] = true; dropCircle(id) end
    for i = #queue, 1, -1 do if gone[queue[i].id] then table.remove(queue, i) end end
    draw()
end)

RegisterNetEvent('kv-dispatch:units', function(id, names)
    for _, c in ipairs(queue) do if c.id == id then c.units = names end end
    draw()
end)

RegisterNetEvent('kv-dispatch:route', function(c)
    SetNewWaypoint(c.x + 0.0, c.y + 0.0)
    if circles[c.id] then SetBlipFlashes(circles[c.id], false) end -- steady once someone is on it
    for _, q in ipairs(queue) do if q.id == c.id then q.responded = true end end
    draw()
    if blip then RemoveBlip(blip) end
    blip = AddBlipForCoord(c.x, c.y, c.z)
    SetBlipSprite(blip, 161); SetBlipColour(blip, c.urgent and 1 or 3); SetBlipScale(blip, 1.1)
    BeginTextCommandSetBlipName('STRING'); AddTextComponentSubstringPlayerName(c.title); EndTextCommandSetBlipName(blip)
    exports['kv-notify']:Notify('Waypoint set: ' .. c.title, 'success')
    local mine = blip
    CreateThread(function() -- clear the marker on arrival
        while blip == mine do
            Wait(1000)
            if #(GetEntityCoords(PlayerPedId()).xy - vector2(c.x, c.y)) < 30.0 then RemoveBlip(mine); blip = nil; dropCircle(c.id) end
        end
    end)
end)

RegisterNetEvent('kv-dispatch:note', function(text, kind) exports['kv-notify']:Notify(text, kind) end)

local function bind(name, label, key, fn)
    RegisterCommand(name, fn, false)
    RegisterKeyMapping(name, label, 'keyboard', key)
end
bind('dispatch_respond', 'Dispatch: respond to call', Config.Keys.respond, function()
    local c = current()
    if c then TriggerServerEvent('kv-dispatch:respond', c.id) end
end)
bind('dispatch_next', 'Dispatch: next call', Config.Keys.nextcall, function()
    if current() then index = index % #queue + 1; draw() end
end)
bind('dispatch_prev', 'Dispatch: previous call', Config.Keys.prevcall, function()
    if current() then index = (index - 2) % #queue + 1; draw() end
end)

CreateThread(function()
    local shown = false
    while true do
        Wait(1000)
        if current() then shown = true; draw() elseif shown then shown = false; draw() end
    end
end)

-- automatic alerts
do
-- spots incidents on this player's side. The server decides who is told and uses its own coordinates.
local function report(kind)
    if Config.Auto[kind] then TriggerServerEvent('kv-dispatch:auto', kind) end
end

local UNARMED, MELEE = GetWeapontypeGroup(`WEAPON_UNARMED`), GetWeapontypeGroup(`WEAPON_KNIFE`)
local QUIET = { [`WEAPON_STUNGUN`] = true, [`WEAPON_FIREEXTINGUISHER`] = true, [`WEAPON_PETROLCAN`] = true, [`WEAPON_SNOWBALL`] = true }

AddEventHandler('gameEventTriggered', function(name, args)
    if name ~= 'CEventNetworkEntityDamage' then return end
    local victim, attacker, weapon = args[1], args[2], args[7]
    local me = PlayerPedId()
    if not IsEntityAPed(victim) or victim == attacker then return end
    local group = GetWeapontypeGroup(weapon)
    if attacker == me then
        if group == UNARMED then report('fight') elseif group == MELEE then report('weapon') end
    end
    if victim == me then
        if weapon == `WEAPON_RUN_OVER_BY_CAR` or weapon == `WEAPON_RAMMED_BY_CAR` then report('runover')
        elseif group == UNARMED then
            if GetEntityHealth(me) < 160 then report('beaten') end
        elseif group == MELEE then report('stabbed')
        elseif not QUIET[weapon] and HasEntityBeenDamagedByWeapon(me, 0, 2) then
            report('shot')
            ClearEntityLastDamageEntity(me)
        end
    end
end)

CreateThread(function() -- gunfire
    while true do
        local ped, wait = PlayerPedId(), 250
        if IsPedArmed(ped, 4) then
            wait = 0
            local weapon = GetSelectedPedWeapon(ped)
            if IsPedShooting(ped) and not QUIET[weapon] and not IsPedCurrentWeaponSilenced(ped) then
                report('shots')
                Wait(1000)
            end
        end
        Wait(wait)
    end
end)

CreateThread(function()
    local speed, lastVeh = 0.0, 0
    while true do
        Wait(200)
        local ped = PlayerPedId()
        local veh = GetVehiclePedIsIn(ped, false)
        if veh ~= 0 and GetPedInVehicleSeat(veh, -1) == ped then
            local now = GetEntitySpeed(veh) * 2.236936
            if veh == lastVeh and speed - now >= Config.CrashSpeed and HasEntityCollidedWithAnything(veh) then report('crash') end
            speed, lastVeh = now, veh
        else
            speed, lastVeh = 0.0, 0
        end
        if IsPedJacking(ped) then report('theft') Wait(2000) end
        local c = GetEntityCoords(ped)
        if IsExplosionInSphere(-1, c.x, c.y, c.z, 30.0) then report('explosion') Wait(3000) end
    end
end)
end

-- admin test panel (the server checks permission)
RegisterNetEvent('kv-dispatch:test', function(list)
    SetNuiFocus(true, true)
    SendNUIMessage({ test = list })
end)
RegisterNUICallback('testSend', function(d, cb) TriggerServerEvent('kv-dispatch:testSend', d.key, d.onlyMe == true); cb('ok') end)
RegisterNUICallback('testClose', function(_, cb) SetNuiFocus(false, false); cb('ok') end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    SetNuiFocus(false, false)
    for id in pairs(circles) do dropCircle(id) end
end)
