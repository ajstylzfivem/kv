local escorting = {} -- officer -> suspect
local pending = {}   -- suspect -> { officer, expires }
local busy = {}      -- suspect -> true while the cuff animation runs
local viewing = {}   -- officer -> identifier on screen

function note(src, msg, kind) TriggerClientEvent('kvp:note', src, msg, kind) end
function getData(key, default)
    local raw = GetResourceKvpString(key)
    if raw then return json.decode(raw) end
    return default
end
function save(key, v) SetResourceKvp(key, json.encode(v)) end

function near(a, b, dist)
    local pa, pb = GetPlayerPed(a), GetPlayerPed(b)
    return pa ~= 0 and pb ~= 0 and #(GetEntityCoords(pa) - GetEntityCoords(pb)) <= dist
end
function atPoint(src, coords) return #(GetEntityCoords(GetPlayerPed(src)) - coords) <= 3.0 end

function officerOf(src)
    if not Bridge.OnDuty(src) then return nil end
    return Bridge.Officer(src)
end

function sync(src)
    Player(src).state:set('police', officerOf(src) or false, true)
    Player(src).state:set('pdAdmin', isAdmin(src), true)
    Player(src).state:set('pdStaff', Bridge.Officer(src) ~= nil, true)
    Player(src).state:set('cuffed', GetResourceKvpInt('cuffed:' .. Bridge.Identifier(src)) == 1, true)
end
RegisterNetEvent('kvp:ready', function() sync(source) end)

function stopEscort(officer)
    local s = escorting[officer]
    if not s then return end
    escorting[officer] = nil
    if GetPlayerPed(officer) ~= 0 then Player(officer).state:set('escorting', false, true) end
    if GetPlayerPed(s) ~= 0 then Player(s).state:set('escortedBy', false, true) end
end

local function setCuffed(target, on)
    Player(target).state:set('cuffed', on, true)
    SetResourceKvpInt('cuffed:' .. Bridge.Identifier(target), on and 1 or 0)
end

-- cuff, escort, vehicle
RegisterNetEvent('kvp:action', function(action, target)
    local src = source
    target = tonumber(target)
    if not officerOf(src) or Player(src).state.cuffed then return end

    if action == 'escort' and escorting[src] then return stopEscort(src) end
    if action == 'vehicle' and escorting[src] then target = escorting[src] end
    if not target or target == src or not near(src, target, 5.0) then return note(src, 'Nobody close enough', 'error') end
    local st = Player(target).state
    if busy[target] then return end

    if action == 'cuff' then
        local on = not st.cuffed
        if not on then
            for officer, s in pairs(escorting) do if s == target then stopEscort(officer) end end
        end
        busy[target] = true
        TriggerClientEvent('kvp:cuffAnim', src, target, on)
        TriggerClientEvent('kvp:cuffedAnim', target, on)
        if on then setCuffed(target, true) end
        SetTimeout(on and 3500 or 3000, function()
            busy[target] = nil
            if GetPlayerPed(target) == 0 then return end
            -- cuffs only come off once the uncuff animation has finished
            if not on then setCuffed(target, false) end
            note(src, on and 'Cuffs on' or 'Cuffs off', 'success')
        end)
    elseif action == 'escort' then
        if st.escortedBy then return note(src, 'Someone else is escorting them', 'error') end
        escorting[src] = target
        st:set('escortedBy', src, true)
        Player(src).state:set('escorting', true, true)
    elseif action == 'vehicle' then
        if not st.cuffed then return note(src, 'Cuff them first', 'error') end
        stopEscort(src)
        TriggerClientEvent('kvp:vehicle', target)
    end
end)

-- armoury
local function armouryById(id)
    for _, a in ipairs(Points.armoury) do
        if a.id == id then return { id = a.id, label = a.label, coords = vec3(a.x, a.y, a.z) } end
    end
end
local function allowed(o, item)
    return not item.cert or o.certs[item.cert] == true
end

local function sendArmoury(src, id)
    local a, o = armouryById(id), officerOf(src)
    if not a or not o or not atPoint(src, a.coords) or Player(src).state.cuffed then return end
    local list = {}
    for _, item in ipairs(Config.Items) do
        -- anything you are not certified for is never sent to you
        if allowed(o, item) then
            list[#list + 1] = { id = item.id, label = item.label, cert = item.cert,
                certLabel = item.cert and (Config.CertNames[item.cert] or (item.cert .. ' certification')) or nil }
        end
    end
    TriggerClientEvent('kvp:ui', src, {
        view = 'armoury', id = id, title = a.label, items = list,
        who = o.certs.arv and 'ARV certified' or 'No firearms certification'
    })
end
RegisterNetEvent('kvp:openArmoury', function(id) sendArmoury(source, id) end)

RegisterNetEvent('kvp:armoury', function(data)
    local src = source
    local a, o = armouryById(data.id), officerOf(src)
    if not a or not o or not atPoint(src, a.coords) or Player(src).state.cuffed then return end
    for _, item in ipairs(Config.Items) do
        if item.id == data.item and allowed(o, item) then
            Bridge.GiveWeapon(src, item)
            print(('[kv-police] %s drew %s'):format(GetPlayerName(src), item.label))
            note(src, item.label .. ' issued', 'success')
        end
    end
end)

-- fingerprint scanner
local function atScanner(src)
    for _, c in ipairs(Points.scanner) do if atPoint(src, vec3(c.x, c.y, c.z)) then return true end end
    return false
end

local function runScan(officer, target)
    if not atScanner(officer) or not near(officer, target, 4.0) then return note(officer, 'Scan cancelled, too far away', 'error') end
    local id = Bridge.Identifier(target)
    local rec = getData('print:' .. id, { ref = ('FP-%06d'):format(math.random(0, 999999)), notes = {} })
    local first = not rec.seen
    rec.seen = true
    save('print:' .. id, rec)
    viewing[officer] = id
    local c = Bridge.Character(target)
    TriggerClientEvent('kvp:ui', officer, { view = 'scan', name = c.name, dob = c.dob, ref = rec.ref, notes = rec.notes, first = first })
end

RegisterNetEvent('kvp:scan', function(target)
    local src = source
    target = tonumber(target)
    if not officerOf(src) or not target or target == src or not atScanner(src) or not near(src, target, 4.0) then return end
    if Player(target).state.cuffed then return runScan(src, target) end
    pending[target] = { officer = src, expires = os.time() + 15 }
    TriggerClientEvent('kvp:consent', target)
    note(src, 'Waiting for them to place a finger on the scanner')
end)

RegisterNetEvent('kvp:consentReply', function(yes)
    local src = source
    local p = pending[src]
    pending[src] = nil
    if not p or os.time() > p.expires then return end
    if yes then runScan(p.officer, src) else note(p.officer, 'They refused the scan', 'error') end
end)

RegisterNetEvent('kvp:addNote', function(text)
    local src = source
    local o, id = officerOf(src), viewing[src]
    if not o or not id or not atScanner(src) or type(text) ~= 'string' or text == '' then return end
    local rec = getData('print:' .. id)
    table.insert(rec.notes, 1, { text = text:sub(1, 200), by = GetPlayerName(src), at = os.date('%d/%m/%Y %H:%M') })
    rec.notes[21] = nil
    save('print:' .. id, rec)
end)

function isAdmin(src) return src == 0 or IsPlayerAceAllowed(src, 'kvpolice.admin') end

-- follows job, grade and duty changes made anywhere (job menu, radial clock on/off, boss menu)
local seen = {}
CreateThread(function()
    while true do
        Wait(2000)
        for _, p in ipairs(GetPlayers()) do
            local src = tonumber(p)
            local o, duty = Bridge.Officer(src), Bridge.OnDuty(src)
            local now = o and (o.grade .. o.unit .. o.certKey .. tostring(duty)) or 'none'
            local before = seen[src]
            if before and before.key ~= now and before.duty and not duty then
                stopEscort(src)
                Bridge.ReturnWeapons(src, Config.Items)
            end
            if not before or before.key ~= now then
                seen[src] = { key = now, duty = duty }
                sync(src)
            end
        end
    end
end)
AddEventHandler('playerDropped', function() seen[source] = nil end)

AddEventHandler('playerDropped', function()
    local src = source
    stopEscort(src)
    for officer, s in pairs(escorting) do if s == src then escorting[officer] = nil end end
    pending[src], viewing[src], busy[src] = nil, nil, nil
end)


-- search: weapons only; replace with your inventory if weapons are items
RegisterNetEvent('kvp:search', function(target)
    local src = source
    target = tonumber(target)
    if not officerOf(src) or not target or target == src or not near(src, target, 3.0) then return end
    if not Player(target).state.cuffed then return note(src, 'Cuff them first', 'error') end
    TriggerClientEvent('kvp:searched', target, src)
end)
local searches = {}
RegisterNetEvent('kvp:searchResult', function(officer, found)
    local src = source
    officer = tonumber(officer)
    if not officer or not officerOf(officer) or not near(src, officer, 4.0) or type(found) ~= 'table' then return end
    local names = {}
    for _, item in ipairs(Config.Items) do
        for _, w in ipairs(found) do
            if w == item.weapon then names[#names + 1] = item.label end
        end
    end
    Bridge.ReturnWeapons(src, Config.Items)
    note(officer, #names > 0 and ('Seized: ' .. table.concat(names, ', ')) or 'Nothing found')
end)

-- custody
local serving = {} -- src -> seconds left
local function jailKey(src) return 'jail:' .. Bridge.Identifier(src) end
local cells = {}
local function sendToCell(src, seconds)
    local c = Points.cell[1] and Points.cell[math.random(#Points.cell)]
    if not c then return end
    cells[src] = c
    serving[src] = seconds
    SetResourceKvpInt(jailKey(src), seconds)
    TriggerClientEvent('kvp:custody', src, seconds, vec3(c.x, c.y, c.z))
end

RegisterNetEvent('kvp:book', function(minutes)
    local src = source
    local id = viewing[src]
    minutes = math.floor(tonumber(minutes) or 0)
    if not Points.cell[1] then return note(src, 'No cell set. Add one in /pdadmin', 'error') end
    if not officerOf(src) or not id or not atScanner(src) or minutes < 1 or minutes > Config.MaxMinutes then return end
    for _, p in ipairs(GetPlayers()) do
        local t = tonumber(p)
        if t ~= src and Bridge.Identifier(t) == id then
            if not Player(t).state.cuffed or not near(src, t, 6.0) then return note(src, 'They need to be cuffed and next to you', 'error') end
            for officer, s in pairs(escorting) do if s == t then stopEscort(officer) end end
            setCuffed(t, false)
            sendToCell(t, minutes * 60)
            local rec = getData('print:' .. id)
            table.insert(rec.notes, 1, { text = ('Held in custody for %d minutes'):format(minutes), by = GetPlayerName(src), at = os.date('%d/%m/%Y %H:%M') })
            rec.notes[21] = nil
            save('print:' .. id, rec)
            return note(src, 'Booked into custody', 'success')
        end
    end
    note(src, 'That person has left', 'error')
end)

-- Used by kv-mdt to jail someone from an incident: exports['kv-police']:Jail(officer, target, minutes, reason)
-- returns { ok = true, minutes = n } or { ok = false, error = '...' }. Time is capped at Config.MaxMinutes.
exports('Jail', function(officer, target, minutes, reason)
    officer, target = tonumber(officer), tonumber(target)
    minutes = math.floor(tonumber(minutes) or 0)
    if not target or GetPlayerPed(target) == 0 then return { ok = false, error = 'That person has left' } end
    if not Points.cell[1] then return { ok = false, error = 'No cell set. Add one in /pdadmin' } end
    if minutes < 1 then return { ok = false, error = 'No time to serve' } end
    minutes = math.min(minutes, Config.MaxMinutes)
    for o, s in pairs(escorting) do if s == target then stopEscort(o) end end
    setCuffed(target, false)
    sendToCell(target, minutes * 60)
    local id = Bridge.Identifier(target)
    local rec = getData('print:' .. id, { ref = ('FP-%06d'):format(math.random(0, 999999)), notes = {} })
    local text = ('Held in custody for %d minutes'):format(minutes)
    if type(reason) == 'string' and reason ~= '' then text = text .. ' (' .. reason:sub(1, 120) .. ')' end
    table.insert(rec.notes, 1, { text = text, by = officer and GetPlayerName(officer) or 'MDT', at = os.date('%d/%m/%Y %H:%M') })
    rec.notes[21] = nil
    save('print:' .. id, rec)
    if officer then note(officer, 'Booked into custody', 'success') end
    return { ok = true, minutes = minutes }
end)

RegisterNetEvent('kvp:ready', function()
    local left = GetResourceKvpInt(jailKey(source))
    if left > 0 then sendToCell(source, left) end
end)

CreateThread(function()
    while true do
        Wait(5000)
        for src, left in pairs(serving) do
            left = left - 5
            if GetPlayerPed(src) == 0 then
                serving[src] = nil
            elseif left <= 0 then
                serving[src] = nil
                DeleteResourceKvp(jailKey(src))
                local r = Points.release[1]
                TriggerClientEvent('kvp:release', src, r and vec3(r.x, r.y, r.z))
            else
                serving[src] = left
                SetResourceKvpInt(jailKey(src), left)
                local cell = vec3(cells[src].x, cells[src].y, cells[src].z)
                if #(GetEntityCoords(GetPlayerPed(src)) - cell) > 8.0 then
                    TriggerClientEvent('kvp:custody', src, left, cell)
                end
            end
        end
    end
end)

RegisterNetEvent('kvp:seatOut', function(target)
    local src = source
    target = tonumber(target)
    if not officerOf(src) or not target or target == src or not near(src, target, 6.0) then return note(src, 'Nobody close enough', 'error') end
    if not Player(target).state.cuffed or GetVehiclePedIsIn(GetPlayerPed(target), false) == 0 then return note(src, 'No cuffed person in a seat', 'error') end
    TriggerClientEvent('kvp:vehicle', target)
end)
