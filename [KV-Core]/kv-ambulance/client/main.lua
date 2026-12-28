local KV = exports['kv-core']:GetCoreObject()

local currentBed = nil      -- bed id the player is lying in
local busy = false          -- laying down / getting up / being treated
local menuOpen = false
local occupied = {}         -- ['bedId'] = true, synced from the server

local function notify(text, ntype, length)
    exports['kv-notify']:Notify(text, ntype or 'info', length or 4500)
end

-- ---------------------------------------------------------------------------
-- Blip
-- ---------------------------------------------------------------------------
CreateThread(function()
    local b = Config.Blip
    if not (b and b.enabled) then return end
    local blip = AddBlipForCoord(b.coords.x, b.coords.y, b.coords.z)
    SetBlipSprite(blip, b.sprite)
    SetBlipColour(blip, b.colour)
    SetBlipScale(blip, b.scale)
    SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString(b.label)
    EndTextCommandSetBlipName(blip)
end)

-- ---------------------------------------------------------------------------
-- Bed sync
-- ---------------------------------------------------------------------------
RegisterNetEvent('kv-ambulance:client:beds', function(list)
    occupied = list or {}
end)

-- ---------------------------------------------------------------------------
-- Menu (NUI)
-- ---------------------------------------------------------------------------
local function closeMenu()
    if not menuOpen then return end
    menuOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

local showBedPrompt   -- forward declaration

local function fade(out, ms)
    if out then DoScreenFadeOut(ms or 300) else DoScreenFadeIn(ms or 300) end
    local t = GetGameTimer()
    while (out and not IsScreenFadedOut() or not out and not IsScreenFadedIn()) and GetGameTimer() - t < 1500 do
        Wait(0)
    end
end

-- Stand up from lying at `bed` (vec4) and land on the floor beside it. Shared with the scanners.
local function standUpBeside(bed)
    local ped = PlayerPedId()
    local a = Config.Anim.getUp

    if KV.Functions.LoadAnimDict(a.dict) then
        FreezeEntityPosition(ped, false)
        TaskPlayAnim(ped, a.dict, a.clip, 8.0, -8.0, a.time, 0, 0, false, false, false)
        Wait(a.time)
    end

    -- land beside the bed, on the floor
    fade(true, 250)
    local side = Config.GetOutSideOffset
    local target
    for _, off in ipairs({ side, -side }) do
        local p = GetOffsetFromCoordAndHeadingInWorldCoords(bed.x, bed.y, bed.z, bed.w, off, 0.0, 0.0)
        local found, gz = GetGroundZFor_3dCoord(p.x, p.y, bed.z + 1.0, false)
        if found and math.abs(gz - bed.z) < 2.0 then
            target = vec3(p.x, p.y, gz)
            break
        end
    end
    target = target or vec3(bed.x, bed.y, bed.z - 0.5)

    ClearPedTasks(ped)
    SetEntityCoords(ped, target.x, target.y, target.z, false, false, false, false)
    SetEntityHeading(ped, bed.w + 90.0)
    FreezeEntityPosition(ped, false)
    fade(false, 300)
end

local function leaveBed()
    if not currentBed or busy then return end
    busy = true
    closeMenu()
    exports['kv-notify']:HideAlert()

    standUpBeside(Config.Beds[currentBed])

    TriggerServerEvent('kv-ambulance:server:leaveBed')
    currentBed = nil
    busy = false
end

-- Shared with client/scan.lua
KVA = {
    notify = notify,
    fade = fade,
    standUpBeside = standUpBeside,
    isBusy = function() return busy or currentBed ~= nil or (KVA.isDowned and KVA.isDowned()) or false end,
    isDowned = function() return false end,    -- replaced by client/death.lua
    setBusy = function(v) busy = v and true or false end,
    scanning = false,
}

local function runTreatment(duration)
    busy = true
    closeMenu()
    exports['kv-notify']:HideAlert()
    SendNUIMessage({ action = 'progress', duration = duration, label = 'Local doctor is treating you' })

    local started = GetGameTimer()
    while GetGameTimer() - started < duration do
        if IsEntityDead(PlayerPedId()) or not currentBed then
            SendNUIMessage({ action = 'progressStop' })
            busy = false
            return false
        end
        -- Backspace (cancel control) stops the treatment, nothing is charged
        if IsControlJustReleased(0, 177) or IsDisabledControlJustReleased(0, 177) then
            SendNUIMessage({ action = 'progressStop' })
            TriggerServerEvent('kv-ambulance:server:cancelTreatment')
            notify('You cancelled the treatment.', 'warning', 3000)
            busy = false
            return 'cancelled'
        end
        DisableControlAction(0, 177, true)
        Wait(0)
    end

    SendNUIMessage({ action = 'progressStop' })
    TriggerServerEvent('kv-ambulance:server:finishTreatment')
    busy = false
    return true
end

local function chooseLocalDoctor()
    KV.Functions.TriggerCallback('kv-ambulance:startTreatment', function(ok, info)
        if not ok then
            notify(info or 'The local doctor is not available.', 'error', 5000)
            return
        end
        CreateThread(function()
            local done = runTreatment(info)
            if done == true and Config.LocalDoctor.AutoLeaveBed then
                Wait(1200)
                leaveBed()
            elseif done and currentBed then
                -- finished without auto-leave, or cancelled: back to the "!" in bed
                showBedPrompt()
            end
        end)
    end)
end

local function openMenu()
    if menuOpen or busy or not currentBed then return end
    exports['kv-notify']:HideAlert()

    KV.Functions.TriggerCallback('kv-ambulance:canLocalDoctor', function(ok, reason)
        if not currentBed or menuOpen then return end
        menuOpen = true
        SetNuiFocus(true, true)
        SendNUIMessage({
            action = 'open',
            options = {
                {
                    id = 'doctor',
                    label = 'Local doctor',
                    sub = ok and ('Get patched up for $' .. KV.Shared.CommaValue(Config.LocalDoctor.Price))
                        or (reason or 'Unavailable'),
                    disabled = not ok,
                },
                { id = 'leave', label = 'Get out of bed', sub = 'Stand up and walk away' },
            },
        })
    end)
end

RegisterNUICallback('select', function(data, cb)
    cb('ok')
    if not menuOpen then return end
    if data.id == 'leave' then
        leaveBed()
    elseif data.id == 'doctor' then
        closeMenu()
        chooseLocalDoctor()
    end
end)

RegisterNUICallback('close', function(_, cb)
    cb('ok')
    closeMenu()
    if currentBed and not busy then showBedPrompt() end
end)

-- ---------------------------------------------------------------------------
-- Lying in bed: second press of E opens the menu
-- ---------------------------------------------------------------------------
function showBedPrompt()
    exports['kv-notify']:ShowAlert()
end

local function bedLoop()
    CreateThread(function()
        while currentBed do
            local ped = PlayerPedId()
            DisablePlayerFiring(PlayerId(), true)

            if IsEntityDead(ped) or (KVA.isDowned and KVA.isDowned()) then
                -- died in bed: free it, the death system takes over
                closeMenu()
                exports['kv-notify']:HideAlert()
                FreezeEntityPosition(ped, false)
                TriggerServerEvent('kv-ambulance:server:leaveBed')
                currentBed = nil
                busy = false
                break
            end

            if not busy and not menuOpen and IsControlJustReleased(0, 38) then
                openMenu()
            end
            Wait(0)
        end
    end)
end

local function layOnBed(bedId)
    if busy or currentBed then return end
    local bed = Config.Beds[bedId]
    if not bed then return end
    busy = true

    KV.Functions.TriggerCallback('kv-ambulance:claimBed', function(ok, reason)
        if not ok then
            busy = false
            return notify(reason or 'You cannot use this bed.', 'error')
        end

        CreateThread(function()
            local ped = PlayerPedId()
            local a = Config.Anim.lay
            KV.Functions.LoadAnimDict(a.dict)

            fade(true, 250)
            SetEntityCoords(ped, bed.x, bed.y, bed.z + Config.LayZOffset, false, false, false, false)
            SetEntityHeading(ped, bed.w + 180.0)
            TaskPlayAnim(ped, a.dict, a.clip, 8.0, 1.0, -1, 1, 0, false, false, false)
            FreezeEntityPosition(ped, true)
            fade(false, 300)

            currentBed = bedId
            busy = false
            bedLoop()

            -- let kv-notify's zone finish hiding its own prompt first, then show ours
            Wait(600)
            if currentBed and not menuOpen and not busy then showBedPrompt() end
        end)
    end, bedId)
end

-- ---------------------------------------------------------------------------
-- Walk-up prompts (kv-notify zones)
-- ---------------------------------------------------------------------------
local function registerZones()
    for i, bed in ipairs(Config.Beds) do
        exports['kv-notify']:AddZone('kv_ambulance_bed_' .. i, {
            coords = vec3(bed.x, bed.y, bed.z),
            radius = Config.BedRadius,
            text = Config.Text.layPrompt,
            key = 'E',
            style = 'alert',
            canShow = function()
                return not currentBed and not busy and not KVA.scanning and not occupied[tostring(i)]
                    and not IsPedInAnyVehicle(PlayerPedId(), false)
                    and not IsEntityDead(PlayerPedId())
            end,
            onSelect = function() layOnBed(i) end,
        })
    end
end

CreateThread(function()
    while GetResourceState('kv-notify') ~= 'started' do Wait(250) end
    registerZones()
    TriggerServerEvent('kv-ambulance:server:requestBeds')
end)

-- kv-notify restarted: its zones are gone, add them again
AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-notify' then
        Wait(500)
        registerZones()
    end
end)

-- ---------------------------------------------------------------------------
-- Helpers / cleanup
-- ---------------------------------------------------------------------------
RegisterCommand('bedpos', function()
    local ped = PlayerPedId()
    local c, h = GetEntityCoords(ped), GetEntityHeading(ped)
    local line = ('vec4(%.2f, %.2f, %.2f, %.2f),'):format(c.x, c.y, c.z, h)
    print('[kv-ambulance] ' .. line)
    notify(line, 'info', 8000)
end, false)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if menuOpen then SetNuiFocus(false, false) end
    if currentBed then
        local ped = PlayerPedId()
        FreezeEntityPosition(ped, false)
        ClearPedTasks(ped)
        exports['kv-notify']:HideAlert()
    end
    for i = 1, #Config.Beds do
        exports['kv-notify']:RemoveZone('kv_ambulance_bed_' .. i)
    end
end)
