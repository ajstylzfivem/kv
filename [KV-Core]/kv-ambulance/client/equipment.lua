-- ---------------------------------------------------------------------------
-- Equipment point (no ped any more): walk up to the spot, press E, take the ECG kit and the other medical equipment (NUI list).
-- The server decides who may use it and what is handed out (server/treat.lua).
-- ---------------------------------------------------------------------------
local KV = exports['kv-core']:GetCoreObject()

local cfg = Config.Equipment
local isOpen = false

local emsNames = {}
for _, name in ipairs(Config.EMSJobs) do emsNames[name] = true end

local function onDutyEMS()
    local pd = KV.Functions.GetPlayerData()
    local job = pd and pd.job
    return (job and job.onduty and (emsNames[job.name] or job.type == 'ems')) and true or false
end

-- admins (the server decides)
local isAdmin, adminAsked = false, 0
local function refreshAdmin()
    adminAsked = GetGameTimer()
    KV.Functions.TriggerCallback('kv-ambulance:isAdmin', function(ok) isAdmin = ok and true or false end)
end

-- ---------------------------------------------------------------------------
-- Menu
-- ---------------------------------------------------------------------------
local function closeEquipment()
    if not isOpen then return end
    isOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'equipClose' })
end

local function openEquipment()
    if isOpen or IsEntityDead(PlayerPedId()) then return end
    KV.Functions.TriggerCallback('kv-ambulance:equip:list', function(ok, data)
        if not ok then return KVA.notify(type(data) == 'string' and data or 'You cannot use this.', 'error') end
        isOpen = true
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'equipOpen', data = data })
    end)
end

RegisterNUICallback('equipClose', function(_, cb)
    cb({})
    closeEquipment()
end)

RegisterNUICallback('equipTake', function(data, cb)
    KV.Functions.TriggerCallback('kv-ambulance:equip:take', function(ok, res)
        cb({ ok = ok, res = res })
    end, data.item, data.amount)
end)

-- ---------------------------------------------------------------------------
-- Walk-up prompt (kv-notify zone, same as the beds)
-- ---------------------------------------------------------------------------
local function registerZone()
    local c = cfg.Ped.coords
    exports['kv-notify']:AddZone('kv_ambulance_equipment', {
        coords = vec3(c.x, c.y, c.z),
        radius = cfg.Radius,
        text = cfg.Prompt,
        key = 'E',
        style = 'alert',
        canShow = function()
            if GetGameTimer() - adminAsked > 8000 then refreshAdmin() end
            return not isOpen and not IsEntityDead(PlayerPedId()) and not IsPedInAnyVehicle(PlayerPedId(), false)
                and (onDutyEMS() or isAdmin)
        end,
        onSelect = function() openEquipment() end,
    })
end

CreateThread(function()
    while GetResourceState('kv-notify') ~= 'started' do Wait(250) end
    registerZone()
    refreshAdmin()
end)

AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-notify' then
        Wait(500)
        registerZone()
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if isOpen then SetNuiFocus(false, false) end
    if GetResourceState('kv-notify') == 'started' then exports['kv-notify']:RemoveZone('kv_ambulance_equipment') end
end)
