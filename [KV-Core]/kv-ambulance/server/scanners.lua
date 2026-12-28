local KV = exports['kv-core']:GetCoreObject()

-- ---------------------------------------------------------------------------
-- CT / MRI scanners
--   1. the PATIENT lies on the scanner bed            (callback kv-ambulance:scanner:lay)
--   2. a paramedic opens the scanner CONSOLE          (callback kv-ambulance:scanner:open)
--   3. the console starts the scan on whoever lies on the bed   (kv-ambulance:scanner:start)
--   4. when the scan time is up the report is built for the PATIENT and shown to the doctor   (…:finish)
--
-- Scanner positions you set in game with /setscanner and /setscannerconsole are saved to scanners.json in this
-- resource and override Config.Scanners. Delete the file to go back to the config defaults.
-- ---------------------------------------------------------------------------
local FILE = 'scanners.json'
local RES = GetCurrentResourceName()

local lying = {}     -- [scannerId] = src of the patient lying on that bed
local running = {}   -- [scannerId] = { operator = src, patient = src, finishAt = ms }

-- ---------------------------------------------------------------------------
-- Saving / loading positions
-- ---------------------------------------------------------------------------
local function toPlain(list)
    local out = {}
    for _, s in ipairs(list) do
        local e = { id = s.id, type = s.type, x = s.coords.x, y = s.coords.y, z = s.coords.z, w = s.coords.w }
        if s.control then e.cx, e.cy, e.cz, e.cw = s.control.x, s.control.y, s.control.z, s.control.w end
        out[#out + 1] = e
    end
    return out
end

local function save()
    SaveResourceFile(RES, FILE, json.encode(toPlain(Config.Scanners)), -1)
end

local function load()
    local raw = LoadResourceFile(RES, FILE)
    if not raw or raw == '' then return end
    local ok, data = pcall(json.decode, raw)
    if not ok or type(data) ~= 'table' then return print('^1[kv-ambulance]^7 scanners.json is invalid, using config defaults') end
    if #data == 0 then Config.Scanners = {} return end
    local list = {}
    for _, s in ipairs(data) do
        if s.id and Config.Scan[s.type] and s.x and s.y and s.z then
            local e = { id = s.id, type = s.type, coords = vec4(s.x, s.y, s.z, s.w or 0.0) }
            if s.cx and s.cy and s.cz then e.control = vec4(s.cx, s.cy, s.cz, s.cw or 0.0) end
            list[#list + 1] = e
        end
    end
    if #list > 0 then Config.Scanners = list end
end

local function broadcast(target)
    TriggerClientEvent('kv-ambulance:client:scanners', target or -1, toPlain(Config.Scanners))
end

local function broadcastBeds(target)
    TriggerClientEvent('kv-ambulance:client:scannerBeds', target or -1, lying)
end

load()

RegisterNetEvent('kv-ambulance:server:requestScanners', function()
    broadcast(source)
    broadcastBeds(source)
end)

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
local function say(src, text, kind)
    if src then KV.Functions.Notify(src, text, kind or 'info', 6000) end
end

local function findScanner(id)
    for _, s in ipairs(Config.Scanners) do
        if s.id == id then return s end
    end
end

-- where the doctor stands. Without a console position it is 2.2m to the side of the bed (same maths as the client)
local function controlPos(sc)
    if sc.control then return vec3(sc.control.x, sc.control.y, sc.control.z) end
    local r = math.rad(sc.coords.w)
    return vec3(sc.coords.x + math.cos(r) * 2.2, sc.coords.y + math.sin(r) * 2.2, sc.coords.z - 0.9)
end

local function distanceTo(src, pos)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return 9999.0 end
    return #(GetEntityCoords(ped) - pos)
end

local function canOperate(src)
    if Config.ScanRequireMedic == false then return true end
    return (KVA_IsOnDutyEMS and KVA_IsOnDutyEMS(src)) or (KVA_IsAdmin and KVA_IsAdmin(src)) or false
end

local function patientName(src)
    local Player = src and KV.Functions.GetPlayer(src)
    local ci = Player and Player.PlayerData and Player.PlayerData.charinfo or {}
    local name = ('%s %s'):format(ci.firstname or '', ci.lastname or '')
    if name:match('^%s*$') then return 'Unknown patient' end
    return name
end

local function stateOf(sc)
    local def = Config.Scan[sc.type]
    return {
        id = sc.id,
        kind = sc.type,
        label = def.label,
        blurb = def.blurb,
        duration = def.duration,
        patient = lying[sc.id] and patientName(lying[sc.id]) or nil,
        running = running[sc.id] ~= nil,
    }
end

-- a scan that is stopped before it finishes
local function cancelRun(id, why)
    local r = running[id]
    if not r then return end
    running[id] = nil
    say(r.operator, why or 'The scan was cancelled.', 'warning')
    say(r.patient, why or 'The scan was cancelled.', 'warning')
end

-- the patient gets up / leaves / dies / drops: free the bed and stop any scan on it
local function releasePatient(src)
    local changed = false
    for id, owner in pairs(lying) do
        if owner == src then
            lying[id] = nil
            cancelRun(id, 'The patient left the scanner bed. Scan cancelled.')
            changed = true
        end
    end
    if changed then broadcastBeds() end
end

-- the doctor leaves / drops
local function releaseOperator(src)
    for id, r in pairs(running) do
        if r.operator == src then
            running[id] = nil
            say(r.patient, 'The scan was cancelled.', 'warning')
        end
    end
end

AddEventHandler('playerDropped', function()
    local src = source
    releasePatient(src)
    releaseOperator(src)
end)

-- ---------------------------------------------------------------------------
-- 1. The patient lies on the bed
-- ---------------------------------------------------------------------------
KV.Functions.CreateCallback('kv-ambulance:scanner:lay', function(src, cb, id)
    local sc = findScanner(id)
    if not sc then return cb(false, 'Unknown scanner.') end
    if lying[id] and lying[id] ~= src then return cb(false, 'Somebody is already lying on this bed.') end
    if distanceTo(src, vec3(sc.coords.x, sc.coords.y, sc.coords.z)) > (Config.ScannerRadius + 3.0) then
        return cb(false, 'You are too far from the scanner bed.')
    end

    releasePatient(src)   -- one bed at a time
    lying[id] = src
    broadcastBeds()
    cb(true)
end)

-- getting up on purpose: not while the scan is running
KV.Functions.CreateCallback('kv-ambulance:scanner:leave', function(src, cb)
    for id, owner in pairs(lying) do
        if owner == src and running[id] then return cb(false, 'The scan is still running. Lie still.') end
    end
    releasePatient(src)
    cb(true)
end)

-- died / forced out: always free the bed
RegisterNetEvent('kv-ambulance:scanner:release', function()
    releasePatient(source)
end)

-- ---------------------------------------------------------------------------
-- 2. The doctor opens the console
-- ---------------------------------------------------------------------------
KV.Functions.CreateCallback('kv-ambulance:scanner:open', function(src, cb, id)
    local sc = findScanner(id)
    if not sc then return cb(false, 'Unknown scanner.') end
    if not canOperate(src) then return cb(false, 'Only on-duty paramedics can use the scanner.') end
    if distanceTo(src, controlPos(sc)) > (Config.ScanControlRadius + 3.0) then
        return cb(false, 'You are not at the scanner console.')
    end
    cb(true, stateOf(sc))
end)

-- ---------------------------------------------------------------------------
-- 3. The doctor starts the scan
-- ---------------------------------------------------------------------------
KV.Functions.CreateCallback('kv-ambulance:scanner:start', function(src, cb, id)
    local sc = findScanner(id)
    if not sc then return cb(false, 'Unknown scanner.') end
    if not canOperate(src) then return cb(false, 'Only on-duty paramedics can use the scanner.') end
    if distanceTo(src, controlPos(sc)) > (Config.ScanControlRadius + 3.0) then
        return cb(false, 'You are not at the scanner console.')
    end
    if running[id] then return cb(false, 'A scan is already running.') end

    local patient = lying[id]
    if not patient then return cb(false, 'Nobody is lying on the scanner bed.') end
    if distanceTo(patient, vec3(sc.coords.x, sc.coords.y, sc.coords.z)) > (Config.ScannerRadius + 3.0) then
        releasePatient(patient)
        return cb(false, 'The patient is no longer on the bed.')
    end

    local def = Config.Scan[sc.type]
    running[id] = { operator = src, patient = patient, finishAt = GetGameTimer() + def.duration - 1500 }
    say(patient, ('%s started. Lie still.'):format(def.label), 'info')
    cb(true, def.duration)
end)

-- the doctor closed the console / walked away during the scan
RegisterNetEvent('kv-ambulance:scanner:cancel', function(id)
    local r = running[id]
    if r and r.operator == source then cancelRun(id, 'The scan was cancelled.') end
end)

-- ---------------------------------------------------------------------------
-- 4. The scan is done: the report is for the PATIENT on the bed, shown to the doctor
-- ---------------------------------------------------------------------------
KV.Functions.CreateCallback('kv-ambulance:scanner:finish', function(src, cb, id)
    local r = running[id]
    local sc = findScanner(id)
    if not r or not sc or r.operator ~= src then return cb(false, 'There is no scan running.') end
    if GetGameTimer() < r.finishAt then return cb(false, 'The scan is not finished yet.') end

    running[id] = nil
    if lying[id] ~= r.patient then return cb(false, 'The patient left the bed. Scan cancelled.') end

    local report, err = KVA_ScanReport(sc.type, r.patient)
    if not report then return cb(false, err or 'The scan failed. Try again.') end

    say(r.patient, ('%s complete. You can get up now.'):format(Config.Scan[sc.type].label), 'success')
    cb(true, report)
end)

-- ---------------------------------------------------------------------------
-- Admin commands
-- ---------------------------------------------------------------------------
-- /setscanner <ct|mri> [number] [heightAboveFloor]
--   Stand next to the scanner bed, facing the way the patient's head should point.
--   The patient is laid heightAboveFloor (default 0.9) above your feet to sit on the table.
RegisterCommand('setscanner', function(src, args)
    if src == 0 then return print('[kv-ambulance] run this in game') end
    if not KV.Functions.HasPermission(src, 'admin') then return say(src, 'You need admin permission.', 'error') end

    local kind = tostring(args[1] or ''):upper()
    if not Config.Scan[kind] then return say(src, 'Usage: /setscanner <ct|mri> [number] [heightAboveFloor]', 'error') end

    local n = math.floor(tonumber(args[2]) or 1)
    local up = tonumber(args[3]) or 0.9
    local ped = GetPlayerPed(src)
    local c, h = GetEntityCoords(ped), GetEntityHeading(ped)
    local id = kind:lower() .. '_' .. n
    local coords = vec4(c.x, c.y, c.z + up, h)

    local found = false
    for _, s in ipairs(Config.Scanners) do
        if s.id == id then s.coords, found = coords, true end
    end
    if not found then Config.Scanners[#Config.Scanners + 1] = { id = id, type = kind, coords = coords } end

    save()
    broadcast()
    say(src, ('%s scanner "%s": bed set here. Now stand at the computer and use /setscannerconsole %s %d'):format(kind, id, kind:lower(), n), 'success')
end, false)

-- /setscannerconsole <ct|mri> [number]
--   Stand where the doctor should stand to use the scanner (the computer / console).
RegisterCommand('setscannerconsole', function(src, args)
    if src == 0 then return print('[kv-ambulance] run this in game') end
    if not KV.Functions.HasPermission(src, 'admin') then return say(src, 'You need admin permission.', 'error') end

    local kind = tostring(args[1] or ''):upper()
    if not Config.Scan[kind] then return say(src, 'Usage: /setscannerconsole <ct|mri> [number]', 'error') end

    local n = math.floor(tonumber(args[2]) or 1)
    local id = kind:lower() .. '_' .. n
    local sc = findScanner(id)
    if not sc then return say(src, ('There is no scanner "%s". Set its bed first with /setscanner %s %d'):format(id, kind:lower(), n), 'error') end

    local ped = GetPlayerPed(src)
    local c, h = GetEntityCoords(ped), GetEntityHeading(ped)
    sc.control = vec4(c.x, c.y, c.z, h)

    save()
    broadcast()
    say(src, ('%s scanner "%s": console set here. Lie on the bed and use the console to test it.'):format(kind, id), 'success')
end, false)

RegisterCommand('removescanner', function(src, args)
    if src == 0 then return end
    if not KV.Functions.HasPermission(src, 'admin') then return say(src, 'You need admin permission.', 'error') end
    local id = tostring(args[1] or '')
    for i, s in ipairs(Config.Scanners) do
        if s.id == id then
            table.remove(Config.Scanners, i)
            releasePatient(lying[id] or -1)
            save()
            broadcast()
            return say(src, ('Removed scanner "%s".'):format(id), 'success')
        end
    end
    say(src, 'No scanner with that id. Try ct_1 or mri_1.', 'error')
end, false)
