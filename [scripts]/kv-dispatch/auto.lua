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
    local speed, lastVeh, wasDown = 0.0, 0, false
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
        local down = LocalPlayer.state.kvaDowned == true -- set by kv-ambulance
        if down and not wasDown then report('down') end
        wasDown = down
    end
end)
