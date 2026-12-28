local function spawnPlayer(data)
    local pos = data.position or Config.DefaultSpawn
    local model = (data.charinfo and data.charinfo.gender == 1) and 'mp_f_freemode_01' or 'mp_m_freemode_01'

    exports.spawnmanager:spawnPlayer({
        x = pos.x, y = pos.y, z = pos.z, heading = pos.w or 0.0,
        model = joaat(model), skipFade = false,
    }, function()
        SetPedDefaultComponentVariation(PlayerPedId())
        KV.LoggedIn = true
        TriggerEvent('KV:Client:OnPlayerSpawned')
    end)
end

RegisterNetEvent('KV:Client:OnPlayerLoaded', function(data)
    KV.PlayerData = data
    if not Config.AutoCreateCharacter then
        -- kv-multicharacter (or another spawn resource) handles the spawn itself
        KV.LoggedIn = true
        return
    end
    spawnPlayer(data)
end)

AddEventHandler('KV:Client:OnPlayerSpawned', function()
    TriggerServerEvent('KV:Server:PlayerSpawned')
    local ped = PlayerPedId()
    if Config.Server.PVP then
        SetCanAttackFriendly(ped, true, false)
        NetworkSetFriendlyFireOption(true)
    end
    local md = KV.PlayerData and KV.PlayerData.metadata
    if md and md.isdead then SetEntityHealth(ped, 0) end
end)

RegisterNetEvent('KV:Client:OnPlayerUnload', function()
    KV.LoggedIn = false
    KV.PlayerData = {}
end)

RegisterNetEvent('KV:Player:SetPlayerData', function(data)
    KV.PlayerData = data
end)

RegisterNetEvent('KV:Client:OnJobUpdate', function(job)
    KV.PlayerData.job = job
end)

RegisterNetEvent('KV:Client:OnGangUpdate', function(gang)
    KV.PlayerData.gang = gang
end)

RegisterNetEvent('KV:Client:OnMoneyChange', function(moneytype, amount, action)
    if not Config.MoneyNotify then return end
    local sign = action == 'add' and '+' or '-'
    KV.Functions.Notify(('%s$%s %s'):format(sign, KV.Shared.CommaValue(amount), moneytype),
        action == 'add' and 'success' or 'warning', 3500)
end)

RegisterNetEvent('KV:Client:ItemBox', function(item, action, amount)
    if not Config.ItemNotify then return end
    if action == 'remove' and item.hideRemoveNotify then return end
    local verb = action == 'add' and 'Received' or 'Removed'
    KV.Functions.Notify(('%s %sx %s'):format(verb, amount, item.label), action == 'add' and 'info' or 'warning', 3000)
end)

RegisterNetEvent('KV:Client:Heal', function(amount)
    local ped = PlayerPedId()
    SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped), GetEntityHealth(ped) + (amount or 25)))
end)

RegisterNetEvent('KV:Client:AddArmor', function(amount)
    local ped = PlayerPedId()
    SetPedArmour(ped, math.min(100, GetPedArmour(ped) + (amount or 25)))
end)

RegisterNetEvent('KV:Client:RepairVehicle', function()
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then
        local v, dist = KV.Functions.GetClosestVehicle()
        if v ~= 0 and dist <= 4.0 then veh = v end
    end
    if veh == 0 then return KV.Functions.Notify('No vehicle nearby.', 'error') end
    SetVehicleFixed(veh)
    SetVehicleDeformationFixed(veh)
    SetVehicleEngineHealth(veh, 1000.0)
    SetVehicleBodyHealth(veh, 1000.0)
    SetVehiclePetrolTankHealth(veh, 1000.0)
    SetVehicleDirtLevel(veh, 0.0)
end)

-- Eat / drink / heal / smoke animation with a small prop in hand
local ANIMS = {
    eat   = { dict = 'mp_player_inteat@burger', clip = 'mp_player_int_eat_burger', prop = 'prop_cs_burger_01',
              bone = 18905, pos = vec3(0.13, 0.05, 0.02), rot = vec3(-50.0, 16.0, 60.0), time = 2500 },
    drink = { dict = 'mp_player_intdrink', clip = 'loop_bottle', prop = 'prop_ld_flow_bottle',
              bone = 18905, pos = vec3(0.12, 0.028, 0.001), rot = vec3(10.0, 175.0, 0.0), time = 2500 },
    heal  = { dict = 'missheistdockssetup1clipboard@idle_a', clip = 'idle_a', time = 1800 },
    smoke = { dict = 'amb@world_human_aa_smoke@male@idle_a', clip = 'idle_c', time = 2500 },
}

local animBusy = false

RegisterNetEvent('KV:Client:ItemAnim', function(kind)
    local a = ANIMS[kind]
    if not a or animBusy then return end
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) or IsPedDeadOrDying(ped, true) then return end
    animBusy = true
    CreateThread(function()
        local prop
        if a.prop and KV.Functions.LoadModel(a.prop) then
            local c = GetEntityCoords(ped)
            prop = CreateObject(joaat(a.prop), c.x, c.y, c.z + 0.2, true, true, false)
            AttachEntityToEntity(prop, ped, GetPedBoneIndex(ped, a.bone), a.pos.x, a.pos.y, a.pos.z,
                a.rot.x, a.rot.y, a.rot.z, true, true, false, true, 1, true)
            SetModelAsNoLongerNeeded(joaat(a.prop))
        end
        if KV.Functions.LoadAnimDict(a.dict) then
            TaskPlayAnim(ped, a.dict, a.clip, 8.0, -8.0, a.time, 49, 0, false, false, false)
        end
        Wait(a.time)
        ClearPedTasks(ped)
        if prop and DoesEntityExist(prop) then DeleteEntity(prop) end
        animBusy = false
    end)
end)

-- Admin command helpers ---------------------------------------------------------
RegisterNetEvent('KV:Client:TeleportToCoords', function(x, y, z)
    local ped = PlayerPedId()
    SetPedCoordsKeepVehicle(ped, x, y, z)
end)

RegisterNetEvent('KV:Client:TeleportToWaypoint', function()
    local blip = GetFirstBlipInfoId(8)
    if not DoesBlipExist(blip) then return KV.Functions.Notify('No waypoint set.', 'error') end
    local c = GetBlipInfoIdCoord(blip)
    local ped = PlayerPedId()
    local z = 1000.0
    local found = false
    for height = 1000, 0, -25 do
        SetPedCoordsKeepVehicle(ped, c.x, c.y, height + 0.0)
        Wait(10)
        local ok, groundZ = GetGroundZFor_3dCoord(c.x, c.y, height + 0.0, false)
        if ok then z, found = groundZ, true break end
    end
    SetPedCoordsKeepVehicle(ped, c.x, c.y, found and z or 100.0)
end)

RegisterNetEvent('KV:Client:SpawnVehicle', function(model)
    KV.Functions.SpawnVehicle(model, function(veh)
        KV.Functions.Notify(('Spawned %s'):format(model), 'success', 2500)
    end, nil, true, true)
end)

RegisterNetEvent('KV:Client:DeleteVehicle', function()
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then veh = KV.Functions.GetClosestVehicle() end
    if veh ~= 0 then KV.Functions.DeleteVehicle(veh) end
end)
