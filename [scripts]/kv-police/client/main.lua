local state = LocalPlayer.state

local function notify(msg, kind, length)
    exports['kv-notify']:Notify(msg, kind or 'info', length or 4500)
end
RegisterNetEvent('kvp:note', notify)

CreateThread(function()
    while not NetworkIsSessionStarted() do Wait(500) end
    TriggerServerEvent('kvp:ready')
end)

function ClosestPlayer(range)
    local me, best, bestDist = PlayerPedId(), nil, range or 2.5
    for _, p in ipairs(GetActivePlayers()) do
        local ped = GetPlayerPed(p)
        local d = #(GetEntityCoords(me) - GetEntityCoords(ped))
        if ped ~= me and d < bestDist then best, bestDist = GetPlayerServerId(p), d end
    end
    return best
end

for cmd, label in pairs({ cuff = 'Cuff / uncuff', escort = 'Escort / let go', vehicle = 'Put in / take out of vehicle' }) do
    RegisterCommand('pd' .. cmd, function()
        if state.cuffed or IsPedInAnyVehicle(PlayerPedId(), false) then return end
        if Dummy.action(cmd) or not state.police then return end
        TriggerServerEvent('kvp:action', cmd, ClosestPlayer(cmd == 'vehicle' and 4.0 or 2.0))
    end)
    RegisterKeyMapping('pd' .. cmd, 'Police: ' .. label, 'keyboard', Config.Keys[cmd])
end

RegisterNetEvent('kvp:cuffAnim', function(target, on)
    local player = GetPlayerFromServerId(target)
    Anims.officer(player ~= -1 and GetPlayerPed(player) or nil, on)
end)
RegisterNetEvent('kvp:cuffedAnim', function(on) Anims.suspect(PlayerPedId(), on) end)

-- cuffed restrictions
CreateThread(function()
    local wasCuffed = false
    while true do
        local ped, wait = PlayerPedId(), 500
        if state.cuffed then
            wait, wasCuffed = 0, true
            for _, c in ipairs({ 21, 22, 23, 24, 25, 37, 44, 45, 47, 58, 75, 140, 141, 142, 143, 257, 263 }) do
                DisableControlAction(0, c, true)
            end
            SetCurrentPedWeapon(ped, `WEAPON_UNARMED`, true)
            SetEnableHandcuffs(ped, true)
            if not Anims.isIdle(ped) and not IsEntityPlayingAnim(ped, 'mp_arrest_paired', 'crook_p2_back_left', 3)
                and not IsEntityPlayingAnim(ped, 'mp_arresting', 'b_uncuff', 3) then
                Anims.idle(ped)
            end
        elseif wasCuffed then
            wasCuffed = false
            SetEnableHandcuffs(ped, false)
            ClearPedTasks(ped)
        end
        Wait(wait)
    end
end)

-- no fighting or drawing weapons while being escorted, cuffed or not
CreateThread(function()
    while true do
        local wait = 250
        if state.escortedBy then
            wait = 0
            for _, c in ipairs({ 21, 22, 23, 24, 25, 37, 140, 141, 142, 257, 263 }) do DisableControlAction(0, c, true) end
            SetCurrentPedWeapon(PlayerPedId(), `WEAPON_UNARMED`, true)
        end
        Wait(wait)
    end
end)

-- being escorted
CreateThread(function()
    local attached = false
    while true do
        local by = state.escortedBy
        local officer = by and GetPlayerFromServerId(by)
        if officer and officer ~= -1 then
            if not attached then
                AttachEntityToEntity(PlayerPedId(), GetPlayerPed(officer), 11816, Config.EscortOffset.x, Config.EscortOffset.y, Config.EscortOffset.z, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
                attached = true
            end
        elseif attached then
            DetachEntity(PlayerPedId(), true, false)
            attached = false
        end
        Wait(200)
    end
end)

RegisterNetEvent('kvp:vehicle', function()
    local ped = PlayerPedId()
    DetachEntity(ped, true, false)
    if IsPedInAnyVehicle(ped, false) then
        return TaskLeaveVehicle(ped, GetVehiclePedIsIn(ped, false), 16)
    end
    local p = GetEntityCoords(ped)
    local veh = GetClosestVehicle(p.x, p.y, p.z, 6.0, 0, 71)
    if veh == 0 then return notify('No vehicle nearby') end
    for _, seat in ipairs({ 1, 2, 0 }) do
        if IsVehicleSeatFree(veh, seat) then return TaskWarpPedIntoVehicle(ped, veh, seat) end
    end
end)

RegisterNetEvent('kvp:weapon', function(weapon, ammo)
    local hash = joaat(weapon)
    GiveWeaponToPed(PlayerPedId(), hash, 0, false, false)
    SetPedAmmo(PlayerPedId(), hash, ammo)
end)
RegisterNetEvent('kvp:returnWeapons', function(items)
    for _, item in ipairs(items) do RemoveWeaponFromPed(PlayerPedId(), joaat(item.weapon)) end
end)

RegisterCommand('pdsearch', function()
    if not state.police or state.cuffed then return end
    local t = ClosestPlayer(2.0)
    if t then TriggerServerEvent('kvp:search', t) else notify('Nobody close enough') end
end)

RegisterNetEvent('kvp:searched', function(officer)
    local found = {}
    for _, item in ipairs(Config.Items) do
        if HasPedGotWeapon(PlayerPedId(), joaat(item.weapon), false) then found[#found + 1] = item.weapon end
    end
    TriggerServerEvent('kvp:searchResult', officer, found)
end)

local release = 0
RegisterNetEvent('kvp:custody', function(seconds, cell)
    release = GetGameTimer() + seconds * 1000
    local ped = PlayerPedId()
    DetachEntity(ped, true, false)
    RemoveAllPedWeapons(ped, true)
    SetEntityCoords(ped, cell.x, cell.y, cell.z, false, false, false, false)
end)
RegisterNetEvent('kvp:release', function(c)
    release = 0
    if c then SetEntityCoords(PlayerPedId(), c.x, c.y, c.z, false, false, false, false) end
    notify('You have been released')
end)
CreateThread(function()
    while true do
        local wait = 500
        if release > GetGameTimer() then
            wait = 0
            DisableControlAction(0, 24, true)
            DisableControlAction(0, 25, true)
            local left = math.ceil((release - GetGameTimer()) / 1000)
            SetTextFont(4)
            SetTextScale(0.45, 0.45)
            SetTextCentre(true)
            SetTextOutline()
            BeginTextCommandDisplayText('STRING')
            AddTextComponentSubstringPlayerName(('In custody: %d:%02d'):format(left // 60, left % 60))
            EndTextCommandDisplayText(0.5, 0.93)
        end
        Wait(wait)
    end
end)

-- escorted players walk with the officer instead of sliding
CreateThread(function()
    local walking = false
    while true do
        local by = state.escortedBy
        local officer = by and GetPlayerFromServerId(by)
        if officer and officer ~= -1 then
            walking = true
            Anims.walk(PlayerPedId(), GetPlayerPed(officer))
        elseif walking then
            walking = false
            Anims.walk(PlayerPedId(), nil)
        end
        Wait(250)
    end
end)

RegisterCommand('pdcoords', function()
    local c = GetEntityCoords(PlayerPedId())
    print(('vec3(%.2f, %.2f, %.2f)'):format(c.x, c.y, c.z))
    notify('Coords printed in F8')
end)
