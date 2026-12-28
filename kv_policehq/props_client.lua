local data, spawned = {}, {}          -- id -> saved prop, id -> entity
local placing, editing, menuOpen = nil, false, false

local function help(text)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, false, -1)
end

local function note(text)
    BeginTextCommandThefeedPost('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandThefeedPostTicker(false, false)
end

local function loadModel(model)
    local hash = type(model) == 'number' and model or GetHashKey(model)
    if not IsModelInCdimage(hash) then return nil end
    RequestModel(hash)
    local timeout = GetGameTimer() + 5000
    while not HasModelLoaded(hash) do
        if GetGameTimer() > timeout then return nil end
        Wait(0)
    end
    return hash
end

local function create(p)
    local hash = loadModel(p.model)
    if not hash then return nil end
    local obj = CreateObjectNoOffset(hash, p.x, p.y, p.z, false, false, false)
    SetEntityRotation(obj, p.rx, p.ry, p.rz, 2, true)
    FreezeEntityPosition(obj, true)
    SetModelAsNoLongerNeeded(hash)
    return obj
end

local function remove(id)
    if spawned[id] and DoesEntityExist(spawned[id]) then DeleteEntity(spawned[id]) end
    spawned[id] = nil
end

RegisterNetEvent('kv_props:all', function(list)
    for id in pairs(spawned) do remove(id) end
    data = {}
    for _, p in ipairs(list) do data[p.id] = p end
end)

RegisterNetEvent('kv_props:set', function(p)
    remove(p.id)
    data[p.id] = p
end)

RegisterNetEvent('kv_props:gone', function(id)
    remove(id)
    data[id] = nil
end)

CreateThread(function()
    TriggerServerEvent('kv_props:load')
    while true do
        local me = GetEntityCoords(PlayerPedId())
        for id, p in pairs(data) do
            local near = #(me - vector3(p.x, p.y, p.z)) < Config.DrawDistance
            local hidden = placing and placing.id == id
            if near and not hidden and not (spawned[id] and DoesEntityExist(spawned[id])) then
                local obj = create(p)
                -- the prop may have been moved or deleted while its model was loading
                if data[id] == p then spawned[id] = obj elseif obj then DeleteEntity(obj) end
            elseif (not near or hidden) and spawned[id] then
                remove(id)
            end
        end
        Wait(500)
    end
end)

-- where the camera is looking
local function aim()
    local from = GetGameplayCamCoord()
    local r = GetGameplayCamRot(2)
    local x, z = math.rad(r.x), math.rad(r.z)
    local dir = vector3(-math.sin(z) * math.cos(x), math.cos(z) * math.cos(x), math.sin(x))
    local to = from + dir * 15.0
    local ray = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 + 16, PlayerPedId(), 4)
    local _, hit, pos, _, entity = GetShapeTestResult(ray)
    return hit == 1, hit == 1 and pos or (from + dir * 4.0), entity
end

local BLOCKED = { 14, 15, 16, 17, 23, 24, 25, 26, 37, 44, 45, 47, 140, 141, 142, 257, 263 }
local function block()
    for _, c in ipairs(BLOCKED) do DisableControlAction(0, c, true) end
    DisablePlayerFiring(PlayerId(), true)
end
local function pressed(c) return IsDisabledControlJustPressed(0, c) or IsControlJustPressed(0, c) end
local function held(c) return IsDisabledControlPressed(0, c) or IsControlPressed(0, c) end

local AXES = { 'rz', 'rx', 'ry' }
local AXIS_NAME = { rz = 'turn', rx = 'tip', ry = 'roll' }

local function stopPlacing()
    if placing and placing.ghost and DoesEntityExist(placing.ghost) then DeleteEntity(placing.ghost) end
    placing = nil
end

-- existing: a saved prop being moved. copyOf: take its rotation for a new one
local function startPlacing(model, existing, copyOf)
    stopPlacing()
    editing = false
    local hash = loadModel(model)
    if not hash then return note('Model not found: ' .. tostring(model)) end
    local me = GetEntityCoords(PlayerPedId())
    local src = existing or copyOf
    local min = GetModelDimensions(hash)
    local s = {
        model = model, id = existing and existing.id, minZ = min.z,
        rx = src and src.rx or 0.0, ry = src and src.ry or 0.0, rz = src and src.rz or GetEntityHeading(PlayerPedId()),
        lift = 0.0, axis = 1, ground = true, locked = existing ~= nil,
        pos = existing and vector3(existing.x, existing.y, existing.z) or me,
    }
    s.ghost = CreateObjectNoOffset(hash, s.pos.x, s.pos.y, s.pos.z, false, false, false)
    SetEntityCollision(s.ghost, false, false)
    FreezeEntityPosition(s.ghost, true)
    SetEntityAlpha(s.ghost, 180, false)
    SetModelAsNoLongerNeeded(hash)
    placing = s
    if existing then remove(existing.id) end

    CreateThread(function()
        while placing == s do
            block()
            local fine = held(21)
            local step, turn = fine and 0.01 or 0.05, fine and 1.0 or 7.5

            local axis = AXES[s.axis]
            if pressed(15) then s[axis] = (s[axis] + turn) % 360.0 end
            if pressed(14) then s[axis] = (s[axis] - turn) % 360.0 end
            if pressed(45) then s.axis = s.axis % #AXES + 1 end          -- R
            if pressed(47) then s.ground = not s.ground end              -- G
            if pressed(23) then s.locked = not s.locked end              -- F

            local up = (held(10) and 1 or 0) - (held(11) and 1 or 0)      -- PageUp / PageDown
            local rise = up * step * GetFrameTime() * 12.0

            if s.locked then
                s.pos = s.pos + vector3(0.0, 0.0, rise)
                local h = math.rad(GetGameplayCamRot(2).z)
                local fwd, right = vector3(-math.sin(h), math.cos(h), 0.0), vector3(math.cos(h), math.sin(h), 0.0)
                if pressed(172) then s.pos = s.pos + fwd * step end
                if pressed(173) then s.pos = s.pos - fwd * step end
                if pressed(175) then s.pos = s.pos + right * step end
                if pressed(174) then s.pos = s.pos - right * step end
            else
                s.lift = s.lift + rise
                local _, p = aim()
                local base = s.ground and -s.minZ or 0.0
                s.pos = vector3(p.x, p.y, p.z + base + s.lift)
            end

            SetEntityCoordsNoOffset(s.ghost, s.pos.x, s.pos.y, s.pos.z, false, false, false)
            SetEntityRotation(s.ghost, s.rx, s.ry, s.rz, 2, true)

            help(('%s~n~Scroll: %s   R: axis   Shift: fine~n~F: %s   G: sit on surface %s~n~PgUp/PgDn: height%s~n~Enter: place   Backspace: cancel')
                :format(s.model, AXIS_NAME[AXES[s.axis]], s.locked and 'unlock' or 'lock', s.ground and 'on' or 'off',
                    s.locked and '   Arrows: nudge' or ''))

            if pressed(191) then
                local p = { id = s.id, model = s.model, x = s.pos.x, y = s.pos.y, z = s.pos.z, rx = s.rx, ry = s.ry, rz = s.rz }
                TriggerServerEvent('kv_props:save', p)
                if s.id then
                    stopPlacing()
                else
                    s.locked = false -- keep going with the same prop
                end
            elseif pressed(177) then
                stopPlacing()
            end
            Wait(0)
        end
    end)
end

local function idOf(entity)
    for id, obj in pairs(spawned) do
        if obj == entity then return id end
    end
end

local function startEditing()
    stopPlacing()
    if editing then return end
    editing = true
    CreateThread(function()
        while editing do
            block()
            local _, pos, entity = aim()
            local id = entity and entity ~= 0 and idOf(entity)
            if not id then -- props without collision: take the closest one to where you aim
                local best = 0.6
                for i, obj in pairs(spawned) do
                    local d = #(GetEntityCoords(obj) - pos)
                    if d < best then best, id = d, i end
                end
            end
            local p = id and data[id]
            if p then
                DrawMarker(2, p.x, p.y, p.z + 1.2, 0.0, 0.0, 0.0, 180.0, 0.0, 0.0, 0.2, 0.2, 0.2, 255, 200, 0, 220, true, true, 2, false, nil, nil, false)
                help(p.model .. '~n~E: move   C: copy   Delete: remove~n~Backspace: finish')
                if pressed(38) then startPlacing(p.model, p)
                elseif pressed(26) then startPlacing(p.model, nil, p)
                elseif pressed(178) then TriggerServerEvent('kv_props:delete', id) end
            else
                help('Aim at a placed prop~n~Backspace: finish')
            end
            if pressed(177) then editing = false end
            Wait(0)
        end
    end)
end

local function closeMenu()
    menuOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

RegisterNetEvent('kv_props:open', function()
    stopPlacing()
    editing = false
    menuOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'open' })
end)

RegisterCommand(Config.Command, function() TriggerServerEvent('kv_props:request') end, false)

RegisterNUICallback('close', function(_, cb) closeMenu() cb('ok') end)
RegisterNUICallback('edit', function(_, cb) closeMenu() startEditing() cb('ok') end)
RegisterNUICallback('place', function(body, cb)
    closeMenu()
    cb('ok')
    local model = tostring(body.model or ''):gsub('%s', '')
    if model ~= '' then startPlacing(model) end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    stopPlacing()
    for id in pairs(spawned) do remove(id) end
    if menuOpen then SetNuiFocus(false, false) end
end)
