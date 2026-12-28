local KV = exports['kv-core']:GetCoreObject()

local state = { open = false, opening = false, mode = nil, origin = nil, scenario = false }

local function notify(text, kind)
    KV.Functions.Notify(text, kind or 'info', 4000)
end

local function setHud(visible)
    DisplayRadar(visible)
    if GetResourceState('kv-hud') == 'started' then
        pcall(function() exports['kv-hud']:SetHudVisible(visible) end)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Open / close
-- ---------------------------------------------------------------------------------------------
local function closeBank()
    if not state.open then return end
    state.open = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
    setHud(true)
    if state.scenario then
        ClearPedTasks(PlayerPedId())
        state.scenario = false
    end
    TriggerServerEvent('kv-bank:server:close')
end

local function openBank(mode)
    if state.open or state.opening then return end
    state.opening = true
    SetTimeout(5000, function() state.opening = false end)   -- never get stuck if the server does not answer

    KV.Functions.TriggerCallback('kv-bank:open', function(res)
        state.opening = false
        if state.open then return end
        if not res or not res.ok then
            notify(res and res.error or 'The bank is unavailable right now.', 'error')
            return
        end

        local ped = PlayerPedId()
        state.open = true
        state.mode = res.mode
        state.origin = GetEntityCoords(ped)

        if res.mode == 'atm' and Config.ATM.Scenario then
            TaskStartScenarioInPlace(ped, Config.ATM.Scenario, 0, true)
            state.scenario = true
        end

        setHud(false)
        SetNuiFocus(true, true)
        SendNUIMessage({
            action = 'open',
            mode = res.mode,
            data = res.data,
            cfg = {
                bankName = Config.Bank.Name,
                currency = Config.Bank.Currency,
                sortCode = Config.Bank.SortCode,
                quick = Config.QuickAmounts,
                limits = Config.Limits,
                atmDeposit = Config.ATM.AllowDeposit,
            },
        })

        -- close if the player dies or walks away
        CreateThread(function()
            while state.open do
                Wait(500)
                local p = PlayerPedId()
                if IsEntityDead(p) or #(GetEntityCoords(p) - state.origin) > 8.0 then closeBank() end
            end
        end)
    end, mode)
end

exports('OpenBank', function() openBank('branch') end)
exports('OpenATM', function() openBank('atm') end)

RegisterNUICallback('close', function(_, cb)
    cb({})
    closeBank()
end)

-- every other NUI action is simply forwarded to the server, which does all the checking
local function proxy(nuiName, serverName)
    RegisterNUICallback(nuiName, function(data, cb)
        KV.Functions.TriggerCallback(serverName, function(res)
            cb(res or { ok = false, error = 'No response from the bank. Try again.' })
        end, data)
    end)
end

proxy('refresh', 'kv-bank:refresh')
proxy('withdraw', 'kv-bank:withdraw')
proxy('deposit', 'kv-bank:deposit')
proxy('lookup', 'kv-bank:lookup')
proxy('transfer', 'kv-bank:transfer')
proxy('addPayee', 'kv-bank:addPayee')
proxy('removePayee', 'kv-bank:removePayee')

-- ---------------------------------------------------------------------------------------------
-- Prompts (kv-notify): near a bank the small "!" shows, E opens the box, Enter opens the bank
-- ---------------------------------------------------------------------------------------------
local function canUseZone()
    if state.open or state.opening then return false end
    local pd = KV.Functions.GetPlayerData()
    if not (pd and pd.citizenid) then return false end
    local ped = PlayerPedId()
    return IsGameplayCamRendering() and not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false)
end

local atmZoneSet = false
local currentAtm = 0

-- the two choices in the small box at a branch: Open bank / Collect paycheck (Up / Down arrows, Enter)
local function branchOptions()
    local pd = KV.Functions.GetPlayerData()
    local waiting = math.floor(tonumber(pd and pd.metadata and pd.metadata.paycheck) or 0)
    return {
        { label = Config.PromptText, onSelect = 'kv-bank:openBranch' },
        {
            label = 'Collect paycheck',
            sub = waiting > 0 and ('%s%s waiting'):format(Config.Bank.Currency, KV.Shared.CommaValue(waiting)) or nil,
            onSelect = 'kv-bank:collectPaycheck',
        },
    }
end

local function registerZones()
    for _, b in ipairs(Config.Branches) do
        exports['kv-notify']:AddZone('kv-bank:' .. b.id, {
            coords = b.coords,
            radius = Config.InteractRadius,
            text = Config.PromptText,
            options = branchOptions,
            key = Config.Key,
            style = 'alert',
            canShow = canUseZone,
            onSelect = 'kv-bank:openBranch',
        })
    end
    atmZoneSet = false   -- the ATM zone is re-added by the scanner below
end

AddEventHandler('kv-bank:openBranch', function() openBank('branch') end)
AddEventHandler('kv-bank:openATM', function() openBank('atm') end)

AddEventHandler('kv-bank:collectPaycheck', function()
    if state.open or state.opening then return end
    KV.Functions.TriggerCallback('kv-bank:collectPaycheck', function(res)
        if not res then return notify('The bank is unavailable right now.', 'error') end
        if res.ok then
            notify(res.message, 'success')
        elseif res.none then
            notify(res.error, 'info')           -- no paycheck waiting: top right notification
        else
            notify(res.error or 'The bank is unavailable right now.', 'error')
        end
    end)
end)

CreateThread(function() Wait(500); registerZones() end)
-- if kv-notify is restarted it forgets its zones, so register them again
AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-notify' then Wait(500); registerZones() end
end)

-- ---------------------------------------------------------------------------------------------
-- ATMs: look for an ATM prop next to the player and give kv-notify a zone on it
-- ---------------------------------------------------------------------------------------------
if Config.ATM.Enabled then
    local hashes = {}
    for _, name in ipairs(Config.ATM.Models) do hashes[#hashes + 1] = joaat(name) end
    local function clearAtm()
        if atmZoneSet then
            exports['kv-notify']:RemoveZone('kv-bank:atm')
            atmZoneSet = false
        end
        currentAtm = 0
    end

    CreateThread(function()
        while true do
            Wait(700)
            if state.open then
                -- nothing to scan while the bank is open
            else
                local ped = PlayerPedId()
                local pos = GetEntityCoords(ped)
                local found = 0
                for _, hash in ipairs(hashes) do
                    local obj = GetClosestObjectOfType(pos.x, pos.y, pos.z, Config.ATM.Radius + 0.6, hash, false, false, false)
                    if obj ~= 0 then found = obj break end
                end

                if found == 0 then
                    if atmZoneSet then clearAtm() end
                elseif found ~= currentAtm or not atmZoneSet then
                    local c = GetEntityCoords(found)
                    currentAtm = found
                    exports['kv-notify']:AddZone('kv-bank:atm', {
                        coords = c,
                        radius = Config.ATM.Radius + 0.5,
                        text = Config.ATMPromptText,
                        key = Config.Key,
                        style = 'alert',
                        canShow = canUseZone,
                        onSelect = 'kv-bank:openATM',
                    })
                    atmZoneSet = true
                end
            end
        end
    end)
end


-- ---------------------------------------------------------------------------------------------
-- Radial menu (kv-radial): an "ATM" option shows up when you are next to an ATM, "Bank" inside a branch
-- ---------------------------------------------------------------------------------------------
local nearKind = nil     -- 'branch' | 'atm' | nil

CreateThread(function()
    while true do
        Wait(400)
        nearKind = nil
        if not state.open then
            local pos = GetEntityCoords(PlayerPedId())
            for _, b in ipairs(Config.Branches) do
                if #(pos - b.coords) <= Config.InteractRadius + 1.2 then nearKind = 'branch' break end
            end
            if not nearKind and Config.ATM.Enabled and currentAtm ~= 0 and atmZoneSet then nearKind = 'atm' end
        end
    end
end)

local function registerRadial()
    if GetResourceState('kv-radial') ~= 'started' then return end
    exports['kv-radial']:AddItem('kv-bank', {
        label = function() return nearKind == 'atm' and 'ATM' or 'Bank' end,
        icon = function() return nearKind == 'atm' and 'atm' or 'bank' end,
        order = 1,
        canShow = function() return nearKind ~= nil and canUseZone() end,
        onSelect = function() openBank(nearKind or 'branch') end,
    })
end

CreateThread(function() Wait(800); registerRadial() end)
AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-radial' then Wait(500); registerRadial() end
end)

-- ---------------------------------------------------------------------------------------------
-- Blips + helper command
-- ---------------------------------------------------------------------------------------------
CreateThread(function()
    if not (Config.Blips and Config.Blips.enabled) then return end
    for _, b in ipairs(Config.Branches) do
        local blip = AddBlipForCoord(b.coords.x, b.coords.y, b.coords.z)
        SetBlipSprite(blip, Config.Blips.sprite)
        SetBlipColour(blip, Config.Blips.colour)
        SetBlipScale(blip, Config.Blips.scale)
        SetBlipAsShortRange(blip, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentString(Config.Blips.label)
        EndTextCommandSetBlipName(blip)
    end
end)

-- Copy a new branch spot into config.lua
RegisterCommand('bankpos', function()
    local c = GetEntityCoords(PlayerPedId())
    local s = ('vec3(%.1f, %.1f, %.1f)'):format(c.x, c.y, c.z)
    print('[kv-bank] ' .. s)
    TriggerEvent('chat:addMessage', { args = { 'kv-bank', s } })
end, false)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if state.open then
        SetNuiFocus(false, false)
        setHud(true)
        if state.scenario then ClearPedTasks(PlayerPedId()) end
    end
end)
