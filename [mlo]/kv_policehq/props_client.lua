local props, spawned = {}, {}
local placing = false
local canPlace = false -- set by the server from the kv.props permission
RegisterNetEvent('kv_hqprops:allowed', function(v) canPlace = v end)

local function msg(text)
    BeginTextCommandThefeedPost('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandThefeedPostTicker(false, false)
end
RegisterNetEvent('kv_hqprops:msg', msg)

local function load(hash)
    if not IsModelInCdimage(hash) then return false end
    RequestModel(hash)
    local timeout = GetGameTimer() + 3000
    while not HasModelLoaded(hash) do
        if GetGameTimer() > timeout then return false end
        Wait(0)
    end
    return true
end

local function make(model, x, y, z, h)
    local hash = GetHashKey(model)
    if not load(hash) then return nil end
    local obj = CreateObjectNoOffset(hash, x, y, z, false, false, false)
    SetEntityHeading(obj, h)
    FreezeEntityPosition(obj, true)
    SetModelAsNoLongerNeeded(hash)
    return obj
end

local function despawn(id)
    if spawned[id] and DoesEntityExist(spawned[id]) then DeleteEntity(spawned[id]) end
    spawned[id] = nil
end

RegisterNetEvent('kv_hqprops:all', function(t)
    for id in pairs(spawned) do despawn(id) end
    props = {}
    for _, p in ipairs(t) do props[p.id] = p end
end)
RegisterNetEvent('kv_hqprops:set', function(p) despawn(p.id) props[p.id] = p end)
RegisterNetEvent('kv_hqprops:remove', function(id) despawn(id) props[id] = nil end)

-- only spawn props that are close to the player
CreateThread(function()
    TriggerServerEvent('kv_hqprops:request')
    while true do
        local pos = GetEntityCoords(PlayerPedId())
        for id, p in pairs(props) do
            local near = #(pos - vector3(p.x, p.y, p.z)) < 100.0
            if near and not (spawned[id] and DoesEntityExist(spawned[id])) then
                local obj = make(p.model, p.x, p.y, p.z, p.h)
                if props[id] == p then spawned[id] = obj
                elseif obj then DeleteEntity(obj) end
            elseif not near then
                despawn(id)
            end
        end
        Wait(1000)
    end
end)

-- the spot straight ahead of the player, and the floor height there
local function inFront(dist)
    local ped = PlayerPedId()
    local pos = GetOffsetFromEntityInWorldCoords(ped, 0.0, dist, 0.0)
    local ray = StartExpensiveSynchronousShapeTestLosProbe(pos.x, pos.y, pos.z + 0.6, pos.x, pos.y, pos.z - 3.0, 17, ped, 7)
    local _, hit, coords = GetShapeTestResult(ray)
    return pos.x, pos.y, hit == 1 and coords.z or pos.z - 1.0
end

-- flat forward and right directions for a heading in degrees
local function directions(h)
    local r = math.rad(h)
    return vector3(-math.sin(r), math.cos(r), 0.0), vector3(math.cos(r), math.sin(r), 0.0)
end

-- each piece must stay under 99 characters or the game cuts it off
local function help(a, b, c)
    BeginTextCommandDisplayHelp('THREESTRINGS')
    AddTextComponentSubstringPlayerName(a)
    AddTextComponentSubstringPlayerName(b)
    AddTextComponentSubstringPlayerName(c)
    EndTextCommandDisplayHelp(0, false, false, -1)
end

-- start: where the preview begins (nil = in front of you). id: set when moving a placed prop
local function place(model, start, id)
    if placing then return end
    placing = true
    CreateThread(function()
        local pos = GetEntityCoords(PlayerPedId())
        local ghost = make(model, pos.x, pos.y, pos.z, start and start.h or GetEntityHeading(PlayerPedId()))
        if not ghost then
            placing = false
            return msg('That model cannot be loaded: ' .. model)
        end
        SetEntityCollision(ghost, false, false)
        SetEntityAlpha(ghost, 180, false)
        if id and spawned[id] then SetEntityVisible(spawned[id], false, false) end
        local heading = GetEntityHeading(ghost)
        -- the position is worked out once, so the prop stays put when you walk around
        local target
        local canCancel = false -- ignores the right mouse button still held from aiming
        if start then
            target = vector3(start.x, start.y, start.z)
        else
            local x, y, floor = inFront(1.8)
            target = vector3(x, y, floor - GetModelDimensions(GetHashKey(model)).z)
        end
        while true do
            Wait(0)
            for _, c in ipairs({ 10, 11, 172, 173, 174, 175, 27, 14, 15, 16, 17, 24, 25, 140, 141, 142, 257 }) do DisableControlAction(0, c, true) end
            help('~INPUT_CELLPHONE_SELECT~ Place  ~INPUT_CELLPHONE_CANCEL~ Cancel~n~Scroll: rotate  Shift: fine~n~',
                'Arrows up/down: height~n~Arrows left/right: left/right~n~',
                'Page Up/Down: forwards/backwards')
            local fine = IsControlPressed(0, 21)
            local turn = fine and 1.0 or 7.5
            if IsDisabledControlJustPressed(0, 14) then heading = heading - turn end
            if IsDisabledControlJustPressed(0, 15) then heading = heading + turn end
            local step = (fine and 0.1 or 0.5) * GetFrameTime()
            local reach = (fine and 0.4 or 1.5) * GetFrameTime()
            -- left/right and forwards/backwards follow the way the camera is looking
            local forward, right = directions(GetGameplayCamRot(2).z)
            if IsDisabledControlPressed(0, 172) then target = target + vector3(0.0, 0.0, step) end -- arrow up
            if IsDisabledControlPressed(0, 173) then target = target - vector3(0.0, 0.0, step) end -- arrow down
            if IsDisabledControlPressed(0, 174) then target = target - right * reach end -- arrow left
            if IsDisabledControlPressed(0, 175) then target = target + right * reach end -- arrow right
            if IsDisabledControlPressed(0, 10) then target = target + forward * reach end -- page up
            if IsDisabledControlPressed(0, 11) then target = target - forward * reach end -- page down
            SetEntityCoordsNoOffset(ghost, target.x, target.y, target.z, false, false, false)
            SetEntityHeading(ghost, heading % 360.0)
            if IsControlJustReleased(0, 191) then
                TriggerServerEvent('kv_hqprops:save', { id = id, model = model,
                    x = target.x, y = target.y, z = target.z, h = heading % 360.0 })
                break
            end
            if canCancel and IsControlJustReleased(0, 177) then break end
            if not IsControlPressed(0, 177) and not IsDisabledControlPressed(0, 25) then canCancel = true end
        end
        DeleteEntity(ghost)
        if id and spawned[id] then SetEntityVisible(spawned[id], true, false) end
        placing = false
    end)
end

-- side: -1 left, 1 right, 0 a loose copy in front of you
local function clone(p, side)
    if side == 0 then
        local x, y, floor = inFront(1.8)
        local z = floor - GetModelDimensions(GetHashKey(p.model)).z
        if math.abs(p.z - z) < 2.0 then z = p.z end -- same room: keep the original height
        return place(p.model, { x = x, y = y, z = z, h = p.h })
    end
    local min, max = GetModelDimensions(GetHashKey(p.model))
    local _, camRight = directions(GetGameplayCamRot(2).z)
    local front, across = directions(p.h)
    -- use whichever side of the prop is closest to your left/right, so the two sit flush
    local a, b = across.x * camRight.x + across.y * camRight.y, front.x * camRight.x + front.y * camRight.y
    local axis, width = across, max.x - min.x
    local facing = a
    if math.abs(b) > math.abs(a) then axis, width, facing = front, max.y - min.y, b end
    local move = axis * (width * side * (facing < 0 and -1.0 or 1.0))
    place(p.model, { x = p.x + move.x, y = p.y + move.y, z = p.z, h = p.h })
end

-- the placed prop under the crosshair, if any
local function aimedProp()
    local from, rot = GetGameplayCamCoord(), GetGameplayCamRot(2)
    local pitch, yaw = math.rad(rot.x), math.rad(rot.z)
    local to = from + vector3(-math.sin(yaw) * math.cos(pitch), math.cos(yaw) * math.cos(pitch), math.sin(pitch)) * 30.0
    local ray = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 17, PlayerPedId(), 7)
    local _, hit, _, _, entity = GetShapeTestResult(ray)
    if hit ~= 1 then return nil end
    for id, obj in pairs(spawned) do
        if obj == entity then return props[id] end
    end
end

-- aim a pistol at a placed prop to clone or delete it
CreateThread(function()
    local pistols = GetHashKey('GROUP_PISTOL')
    while true do
        local wait = 300
        if canPlace and not placing and GetWeapontypeGroup(GetSelectedPedWeapon(PlayerPedId())) == pistols then
            wait = 0
            local p = IsPlayerFreeAiming(PlayerId()) and aimedProp()
            if p then
                DisablePlayerFiring(PlayerId(), true) -- no accidental shots at the furniture
                help('~INPUT_PICKUP~ Clone', '~n~~INPUT_CELLPHONE_LEFT~ Clone left', '~n~~INPUT_CELLPHONE_RIGHT~ Clone right~n~~INPUT_CELLPHONE_OPTION~ Delete')
                if IsControlJustReleased(0, 38) then clone(p, 0)
                elseif IsControlJustReleased(0, 174) then clone(p, -1)
                elseif IsControlJustReleased(0, 175) then clone(p, 1)
                elseif IsControlJustReleased(0, 178) then TriggerServerEvent('kv_hqprops:delete', p.id) end
            end
        end
        Wait(wait)
    end
end)

local function nearby()
    local pos, t = GetEntityCoords(PlayerPedId()), {}
    for id, p in pairs(props) do
        local d = #(pos - vector3(p.x, p.y, p.z))
        if d < 15.0 then t[#t + 1] = { id = id, model = p.model, dist = math.floor(d * 10) / 10 } end
    end
    table.sort(t, function(a, b) return a.dist < b.dist end)
    return t
end

local function close()
    SetNuiFocus(false, false)
    SendNUIMessage({ open = false })
end

RegisterCommand('props', function() TriggerServerEvent('kv_hqprops:open') end, false)
RegisterNetEvent('kv_hqprops:open', function()
    if placing then return end
    SetNuiFocus(true, true)
    SendNUIMessage({ open = true })
end)

RegisterNUICallback('close', function(_, cb) close() cb({}) end)
RegisterNUICallback('spawn', function(d, cb) close() place(d.model) cb({}) end)
RegisterNUICallback('nearby', function(_, cb) cb(nearby()) end)
RegisterNUICallback('move', function(d, cb)
    local p = props[d.id]
    if p then close() place(p.model, p, p.id) end
    cb({})
end)
RegisterNUICallback('clone', function(d, cb)
    local p = props[d.id]
    if p and load(GetHashKey(p.model)) then close() clone(p, d.side) end
    cb({})
end)
RegisterNUICallback('delete', function(d, cb)
    TriggerServerEvent('kv_hqprops:delete', d.id)
    cb({})
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for id in pairs(spawned) do despawn(id) end
    SetNuiFocus(false, false)
end)
