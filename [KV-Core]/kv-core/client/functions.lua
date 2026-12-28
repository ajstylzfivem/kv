KV.PlayerData = {}
KV.LoggedIn = false

local pending, requestId = {}, 0

-- Player data -------------------------------------------------------------
function KV.Functions.GetPlayerData(cb)
    if not cb then return KV.PlayerData end
    cb(KV.PlayerData)
end

function KV.Functions.HasItem(name, amount)
    local total = 0
    for _, it in ipairs(KV.PlayerData.items or {}) do
        if it.name == name then total = total + it.amount end
    end
    return total >= (amount or 1)
end

-- Callbacks ---------------------------------------------------------------
function KV.Functions.TriggerCallback(name, cb, ...)
    requestId = requestId + 1
    pending[requestId] = cb
    TriggerServerEvent('KV:Server:TriggerCallback', name, requestId, ...)
end

RegisterNetEvent('KV:Client:CallbackResult', function(id, ...)
    local cb = pending[id]
    if cb then
        pending[id] = nil
        cb(...)
    end
end)

-- Notifications / prompts (kv-notify) ---------------------------------------
function KV.Functions.Notify(text, ntype, length, title)
    exports['kv-notify']:Notify(text, ntype or 'info', length or 5000, title)
end

function KV.Functions.ShowPrompt(text, key)
    exports['kv-notify']:ShowPrompt(text, key or 'E')
end

function KV.Functions.HidePrompt()
    exports['kv-notify']:HidePrompt()
end

-- Helpers -----------------------------------------------------------------
function KV.Functions.LoadModel(model)
    model = type(model) == 'string' and joaat(model) or model
    if HasModelLoaded(model) then return true end
    RequestModel(model)
    local started = GetGameTimer()
    while not HasModelLoaded(model) do
        Wait(0)
        if GetGameTimer() - started > 10000 then return false end
    end
    return true
end

function KV.Functions.LoadAnimDict(dict)
    if HasAnimDictLoaded(dict) then return true end
    RequestAnimDict(dict)
    local started = GetGameTimer()
    while not HasAnimDictLoaded(dict) do
        Wait(0)
        if GetGameTimer() - started > 10000 then return false end
    end
    return true
end

function KV.Functions.GetCoords(entity)
    local c = GetEntityCoords(entity)
    return vec4(c.x, c.y, c.z, GetEntityHeading(entity))
end

function KV.Functions.GetPlate(vehicle)
    if not vehicle or vehicle == 0 then return nil end
    return KV.Shared.Trim(GetVehicleNumberPlateText(vehicle))
end

function KV.Functions.GetStreetName(entity)
    local c = GetEntityCoords(entity or PlayerPedId())
    local s1, s2 = GetStreetNameAtCoord(c.x, c.y, c.z)
    return { main = GetStreetNameFromHashKey(s1), cross = GetStreetNameFromHashKey(s2) }
end

function KV.Functions.GetClosestPlayer(coords)
    coords = coords or GetEntityCoords(PlayerPedId())
    local closest, closestDist = -1, -1
    for _, player in ipairs(GetActivePlayers()) do
        if player ~= PlayerId() then
            local dist = #(coords - GetEntityCoords(GetPlayerPed(player)))
            if closestDist == -1 or dist < closestDist then closest, closestDist = player, dist end
        end
    end
    return closest, closestDist
end

function KV.Functions.GetPlayersFromCoords(coords, distance)
    coords = coords or GetEntityCoords(PlayerPedId())
    distance = distance or 5.0
    local list = {}
    for _, player in ipairs(GetActivePlayers()) do
        if #(coords - GetEntityCoords(GetPlayerPed(player))) <= distance then list[#list + 1] = player end
    end
    return list
end

function KV.Functions.GetClosestVehicle(coords)
    coords = coords or GetEntityCoords(PlayerPedId())
    local closest, closestDist = 0, -1
    for _, veh in ipairs(GetGamePool('CVehicle')) do
        local dist = #(coords - GetEntityCoords(veh))
        if closestDist == -1 or dist < closestDist then closest, closestDist = veh, dist end
    end
    return closest, closestDist
end

function KV.Functions.SpawnVehicle(model, cb, coords, isnetworked, teleportInto)
    local ped = PlayerPedId()
    model = type(model) == 'string' and joaat(model) or model
    if not IsModelInCdimage(model) then return end
    if coords then
        coords = vec4(coords.x, coords.y, coords.z, coords.w or 0.0)
    else
        local c = GetEntityCoords(ped)
        coords = vec4(c.x, c.y, c.z, GetEntityHeading(ped))
    end
    isnetworked = isnetworked == nil or isnetworked
    if not KV.Functions.LoadModel(model) then return end

    local veh = CreateVehicle(model, coords.x, coords.y, coords.z, coords.w, isnetworked, false)
    SetVehicleHasBeenOwnedByPlayer(veh, true)
    SetVehicleNeedsToBeHotwired(veh, false)
    SetVehRadioStation(veh, 'OFF')
    if isnetworked then SetNetworkIdCanMigrate(NetworkGetNetworkIdFromEntity(veh), true) end
    SetModelAsNoLongerNeeded(model)
    if teleportInto then TaskWarpPedIntoVehicle(ped, veh, -1) end
    if cb then cb(veh) end
    return veh
end

function KV.Functions.DeleteVehicle(vehicle)
    SetEntityAsMissionEntity(vehicle, true, true)
    DeleteVehicle(vehicle)
end

function KV.Functions.DrawText3D(x, y, z, text)
    SetTextScale(0.35, 0.35)
    SetTextFont(4)
    SetTextProportional(true)
    SetTextColour(255, 255, 255, 215)
    SetTextEntry('STRING')
    SetTextCentre(true)
    AddTextComponentString(text)
    SetDrawOrigin(x, y, z, 0)
    DrawText(0.0, 0.0)
    local factor = #text / 370
    DrawRect(0.0, 0.0125, 0.017 + factor, 0.03, 0, 0, 0, 75)
    ClearDrawOrigin()
end
