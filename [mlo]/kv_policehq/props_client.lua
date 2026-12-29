local props, spawned = {}, {}
local placing = false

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

-- a point straight ahead of the player, resting on whatever is under it
local function inFront(dist, offset)
    local ped = PlayerPedId()
    local pos = GetOffsetFromEntityInWorldCoords(ped, 0.0, dist, 0.0)
    local ray = StartExpensiveSynchronousShapeTestLosProbe(pos.x, pos.y, pos.z + 0.6, pos.x, pos.y, pos.z - 3.0, 17, ped, 7)
    local _, hit, coords = GetShapeTestResult(ray)
    local floor = hit == 1 and coords.z or pos.z - 1.0
    return vector3(pos.x, pos.y, floor + offset)
end

local function help(text)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, false, -1)
end

local function place(model, existing)
    if placing then return end
    placing = true
    CreateThread(function()
        local pos = GetEntityCoords(PlayerPedId())
        local ghost = make(model, pos.x, pos.y, pos.z, existing and existing.h or GetEntityHeading(PlayerPedId()))
        if not ghost then
            placing = false
            return msg('That model cannot be loaded: ' .. model)
        end
        SetEntityCollision(ghost, false, false)
        SetEntityAlpha(ghost, 180, false)
        if existing and spawned[existing.id] then SetEntityVisible(spawned[existing.id], false, false) end
        local minDim = GetModelDimensions(GetHashKey(model))
        local heading, lift, dist = GetEntityHeading(ghost), 0.0, 1.8
        local target
        while true do
            Wait(0)
            for _, c in ipairs({ 27, 14, 15, 16, 17, 24, 25, 140, 141, 142, 257 }) do DisableControlAction(0, c, true) end
            help('~INPUT_CELLPHONE_SELECT~ Place  ~INPUT_CELLPHONE_CANCEL~ Cancel~n~Scroll: rotate  Arrows up/down: height  Arrows left/right: nearer/further  Shift: fine')
            local fine = IsControlPressed(0, 21)
            local turn = fine and 1.0 or 7.5
            if IsDisabledControlJustPressed(0, 14) then heading = heading - turn end
            if IsDisabledControlJustPressed(0, 15) then heading = heading + turn end
            local step = (fine and 0.1 or 0.5) * GetFrameTime()
            if IsControlPressed(0, 172) then lift = lift + step end
            if IsControlPressed(0, 173) then lift = lift - step end
            local reach = (fine and 0.4 or 1.5) * GetFrameTime()
            if IsControlPressed(0, 174) then dist = math.max(0.6, dist - reach) end
            if IsControlPressed(0, 175) then dist = math.min(8.0, dist + reach) end
            target = inFront(dist, -minDim.z + lift)
            SetEntityCoordsNoOffset(ghost, target.x, target.y, target.z, false, false, false)
            SetEntityHeading(ghost, heading % 360.0)
            if IsControlJustReleased(0, 191) and target then
                TriggerServerEvent('kv_hqprops:save', { id = existing and existing.id, model = model,
                    x = target.x, y = target.y, z = target.z, h = heading % 360.0 })
                break
            end
            if IsControlJustReleased(0, 177) then break end
        end
        DeleteEntity(ghost)
        if existing and spawned[existing.id] then SetEntityVisible(spawned[existing.id], true, false) end
        placing = false
    end)
end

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
    if p then close() place(p.model, p) end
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
