-- ---------------------------------------------------------------------------
-- CT / MRI scanners
--   PATIENT: walk up to the scanner bed -> E -> you lie on it (E again to get up, not while a scan is running).
--   DOCTOR:  walk to the scanner CONSOLE -> E -> the scanner page opens (who is on the bed) -> Start scan ->
--            progress -> the report page opens. The report is for the patient lying on the bed.
-- ---------------------------------------------------------------------------
local KV = exports['kv-core']:GetCoreObject()

local reportClosed = false
local occupied = {}      -- [scannerId] = true while somebody lies on that bed (synced from the server)
local myScanner = nil    -- the scanner bed I (the patient) am lying on
local leaving = false    -- asked the server to get up, waiting for the answer
local operating = nil    -- the console I (the doctor) have open
local running = false    -- a scan started from my console is running
local cancelRun = false

RegisterNUICallback('closeReport', function(_, cb)
    cb('ok')
    reportClosed = true
end)

-- where the doctor stands. Without a console position: 2.2m to the side of the bed (same maths as the server)
local function controlOf(sc)
    if sc.control then return vec3(sc.control.x, sc.control.y, sc.control.z) end
    local r = math.rad(sc.coords.w)
    return vec3(sc.coords.x + math.cos(r) * 2.2, sc.coords.y + math.sin(r) * 2.2, sc.coords.z - 0.9)
end

local function scannerById(id)
    for _, sc in ipairs(Config.Scanners) do
        if sc.id == id then return sc end
    end
end

-- ---------------------------------------------------------------------------
-- PATIENT: lie on the scanner bed
-- ---------------------------------------------------------------------------
local function patientLoop(sc)
    CreateThread(function()
        while myScanner == sc.id do
            local ped = PlayerPedId()
            DisablePlayerFiring(PlayerId(), true)

            if IsEntityDead(ped) then
                -- died on the bed: free it, the death system takes over
                TriggerServerEvent('kv-ambulance:scanner:release')
                FreezeEntityPosition(ped, false)
                myScanner, KVA.scanning, leaving = nil, false, false
                break
            end

            if not leaving and IsControlJustReleased(0, 38) then
                leaving = true
                KV.Functions.TriggerCallback('kv-ambulance:scanner:leave', function(ok, reason)
                    if not ok then
                        leaving = false
                        return KVA.notify(reason or 'You cannot get up right now.', 'warning', 4000)
                    end
                    CreateThread(function()
                        KVA.standUpBeside(sc.coords)
                        myScanner, KVA.scanning, leaving = nil, false, false
                    end)
                end)
            end
            Wait(0)
        end
    end)
end

local function layOnScanner(sc)
    if KVA.isBusy() or KVA.scanning or myScanner then return end
    KVA.setBusy(true)

    KV.Functions.TriggerCallback('kv-ambulance:scanner:lay', function(ok, reason)
        if not ok then
            KVA.setBusy(false)
            return KVA.notify(reason or 'You cannot use this bed.', 'error')
        end

        CreateThread(function()
            exports['kv-notify']:HideAlert()
            local ped = PlayerPedId()
            local p = sc.coords
            local lay = Config.Anim.lay
            KV.Functions.LoadAnimDict(lay.dict)

            KVA.fade(true, 250)
            SetEntityCoords(ped, p.x, p.y, p.z + Config.LayZOffset, false, false, false, false)
            SetEntityHeading(ped, p.w + 180.0)
            TaskPlayAnim(ped, lay.dict, lay.clip, 8.0, 1.0, -1, 1, 0, false, false, false)
            FreezeEntityPosition(ped, true)
            KVA.fade(false, 300)

            myScanner = sc.id
            KVA.scanning = true
            KVA.setBusy(false)
            patientLoop(sc)

            KVA.notify(('Lie still. A paramedic starts the %s from the console.<br>Press E to get up.'):format(sc.type), 'info', 8000)
        end)
    end, sc.id)
end

-- ---------------------------------------------------------------------------
-- DOCTOR: the scanner console
-- ---------------------------------------------------------------------------
local function closeConsole()
    if running then
        cancelRun = true
        TriggerServerEvent('kv-ambulance:scanner:cancel', operating)
    end
    operating = nil
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'scannerClose' })
end

local function openConsole(sc)
    if operating or KVA.isBusy() or KVA.scanning then return end

    KV.Functions.TriggerCallback('kv-ambulance:scanner:open', function(ok, info)
        if not ok then return KVA.notify(info or 'You cannot use this scanner.', 'error') end
        if operating then return end

        exports['kv-notify']:HideAlert()
        operating, running, cancelRun = sc.id, false, false
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'scanner', state = info })

        -- walking away from the console or dying closes it
        CreateThread(function()
            local pos = controlOf(sc)
            while operating == sc.id do
                Wait(400)
                local ped = PlayerPedId()
                if IsEntityDead(ped) or #(GetEntityCoords(ped) - pos) > (Config.ScanControlRadius or 1.4) + 2.5 then
                    closeConsole()
                    break
                end
            end
        end)
    end, sc.id)
end

-- the page asks for fresh data (somebody lay down / got up)
RegisterNUICallback('scanRefresh', function(_, cb)
    cb('ok')
    if not operating or running then return end
    KV.Functions.TriggerCallback('kv-ambulance:scanner:open', function(ok, info)
        if ok and operating then SendNUIMessage({ action = 'scannerUpdate', state = info }) end
    end, operating)
end)

RegisterNUICallback('scanClose', function(_, cb)
    cb('ok')
    if operating then closeConsole() end
end)

RegisterNUICallback('scanStart', function(_, cb)
    cb('ok')
    local id = operating
    if not id or running then return end

    KV.Functions.TriggerCallback('kv-ambulance:scanner:start', function(ok, duration)
        if not ok then
            KVA.notify(type(duration) == 'string' and duration or 'The scan could not start.', 'error', 4000)
            -- show who is (not) on the bed now
            KV.Functions.TriggerCallback('kv-ambulance:scanner:open', function(ok2, info)
                if ok2 and operating == id then SendNUIMessage({ action = 'scannerUpdate', state = info }) end
            end, id)
            return
        end

        running, cancelRun = true, false
        SendNUIMessage({ action = 'scannerRunning', duration = duration })

        CreateThread(function()
            local t = GetGameTimer()
            while GetGameTimer() - t < duration and operating == id and not cancelRun do Wait(100) end

            if cancelRun or operating ~= id then running = false return end

            KV.Functions.TriggerCallback('kv-ambulance:scanner:finish', function(done, report)
                running = false
                if operating ~= id then return end

                if not done or not report then
                    KVA.notify(type(report) == 'string' and report or 'The scan failed. Try again.', 'error', 5000)
                    KV.Functions.TriggerCallback('kv-ambulance:scanner:open', function(ok2, info)
                        if ok2 and operating == id then SendNUIMessage({ action = 'scannerUpdate', state = info }) end
                    end, id)
                    return
                end

                -- scan finished: console page away, report page up (NUI focus stays on)
                SendNUIMessage({ action = 'scannerClose' })
                reportClosed = false
                SendNUIMessage({ action = 'report', report = report })
                while not reportClosed and not IsEntityDead(PlayerPedId()) do Wait(100) end
                SendNUIMessage({ action = 'reportClose' })
                SetNuiFocus(false, false)
                operating = nil
            end, id)
        end)
    end, id)
end)

-- ---------------------------------------------------------------------------
-- Menu: "!" -> E -> the same menu as the local doctor / hospital bed
-- ---------------------------------------------------------------------------
local menuOpen = false
local menuAction = nil   -- function run when "use" is picked

local function closeMenu()
    if not menuOpen then return end
    menuOpen, menuAction = false, nil
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

local function openMenu(title, label, sub, action)
    if menuOpen or KVA.isBusy() or KVA.scanning or operating then return end
    menuOpen, menuAction = true, action
    SetNuiFocus(true, true)
    SendNUIMessage({
        action = 'open', ctx = 'scan', title = title,
        options = { { id = 'use', label = label, sub = sub } },
    })
end

RegisterNUICallback('scanMenuSelect', function(data, cb)
    cb('ok')
    if not menuOpen then return end
    local fn = menuAction
    closeMenu()
    if data.id == 'use' and fn then fn() end
end)

RegisterNUICallback('scanMenuClose', function(_, cb)
    cb('ok')
    closeMenu()
end)

-- ---------------------------------------------------------------------------
-- Zones: one prompt at the bed (patient), one at the console (doctor)
-- ---------------------------------------------------------------------------
local function bedZone(sc) return 'kv_ambulance_scanbed_' .. sc.id end
local function consoleZone(sc) return 'kv_ambulance_scanctl_' .. sc.id end

local function registerZones()
    for _, sc in ipairs(Config.Scanners) do
        local def = Config.Scan[sc.type]

        exports['kv-notify']:AddZone(bedZone(sc), {
            coords = vec3(sc.coords.x, sc.coords.y, sc.coords.z),
            radius = Config.ScannerRadius,
            text = ('Lie on the %s bed'):format(sc.type),
            key = 'E',
            style = 'alertmenu',
            canShow = function()
                return not menuOpen and not KVA.isBusy() and not KVA.scanning and not myScanner and not occupied[sc.id]
                    and not IsPedInAnyVehicle(PlayerPedId(), false)
                    and not IsEntityDead(PlayerPedId())
            end,
            onSelect = function()
                openMenu(('%s scanner'):format(sc.type), ('Lie on the %s bed'):format(sc.type),
                    'Lie still while the scan is done', function() layOnScanner(sc) end)
            end,
        })

        exports['kv-notify']:AddZone(consoleZone(sc), {
            coords = controlOf(sc),
            radius = Config.ScanControlRadius or 1.4,
            text = ('Use the %s scanner'):format(def and def.label or sc.type),
            key = 'E',
            style = 'alertmenu',
            canShow = function()
                return not menuOpen and not KVA.isBusy() and not KVA.scanning and not operating
                    and not IsPedInAnyVehicle(PlayerPedId(), false)
                    and not IsEntityDead(PlayerPedId())
            end,
            onSelect = function()
                local label = def and def.label or sc.type
                openMenu(('%s scanner'):format(label), ('Use the %s scanner'):format(label),
                    'Start the scan and read the report', function() openConsole(sc) end)
            end,
        })
    end
end

local function removeZones()
    for _, sc in ipairs(Config.Scanners) do
        exports['kv-notify']:RemoveZone(bedZone(sc))
        exports['kv-notify']:RemoveZone(consoleZone(sc))
    end
end

local notifyReady = false

CreateThread(function()
    while GetResourceState('kv-notify') ~= 'started' do Wait(250) end
    notifyReady = true
    registerZones()
    TriggerServerEvent('kv-ambulance:server:requestScanners')
end)

-- which scanner beds have somebody on them
RegisterNetEvent('kv-ambulance:client:scannerBeds', function(list)
    occupied = list or {}
end)

-- scanner positions set in game with /setscanner and /setscannerconsole (saved server side) replace the config defaults
RegisterNetEvent('kv-ambulance:client:scanners', function(list)
    if notifyReady then removeZones() end
    local out = {}
    for _, s in ipairs(list or {}) do
        out[#out + 1] = {
            id = s.id, type = s.type, coords = vec4(s.x, s.y, s.z, s.w or 0.0),
            control = s.cx and vec4(s.cx, s.cy, s.cz, s.cw or 0.0) or nil,
        }
    end
    Config.Scanners = out
    if notifyReady then registerZones() end
end)

-- /ambdebug: stand where you expect a prompt and run this to see why it is (not) showing
RegisterCommand('ambdebug', function()
    local c = GetEntityCoords(PlayerPedId())
    local lines = { ('You are at %.2f, %.2f, %.2f'):format(c.x, c.y, c.z) }
    lines[#lines + 1] = ('kv-notify: %s'):format(GetResourceState('kv-notify'))
    lines[#lines + 1] = ('busy=%s scanning=%s operating=%s'):format(tostring(KVA.isBusy()), tostring(KVA.scanning), tostring(operating))

    local function nearest(list, getCoords, label, radius)
        local best, bestD
        for i, e in ipairs(list) do
            local p = getCoords(e)
            local d = #(c - vec3(p.x, p.y, p.z))
            if not bestD or d < bestD then best, bestD = e.id or i, d end
        end
        if best then
            lines[#lines + 1] = ('nearest %s: %s is %.1fm away (prompt shows within %.1fm)'):format(label, tostring(best), bestD, radius)
        else
            lines[#lines + 1] = ('no %ss configured'):format(label)
        end
    end
    nearest(Config.Beds, function(b) return b end, 'bed', Config.BedRadius)
    nearest(Config.Scanners, function(s) return s.coords end, 'scanner bed', Config.ScannerRadius)
    nearest(Config.Scanners, controlOf, 'scanner console', Config.ScanControlRadius or 1.4)

    for _, l in ipairs(lines) do print('[kv-ambulance] ' .. l) end
    KVA.notify(table.concat(lines, '<br>'), 'info', 12000)
end, false)

AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-notify' then
        Wait(500)
        registerZones()
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    SetNuiFocus(false, false)
    for _, sc in ipairs(Config.Scanners) do
        exports['kv-notify']:RemoveZone(bedZone(sc))
        exports['kv-notify']:RemoveZone(consoleZone(sc))
    end
    if myScanner then FreezeEntityPosition(PlayerPedId(), false) end
end)
