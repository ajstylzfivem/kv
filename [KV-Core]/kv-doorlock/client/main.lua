-- kv-doorlock (client): registers doors, padlock icon, E to lock / unlock, aim-and-click door picker, manager UI
local KV = exports['kv-core']:GetCoreObject()

local doors = {}        -- doors[id] = door
local categories = {}
local hashes = {}       -- hashes[id] = { door system hash, ... }
local panelOpen = false
local picking = nil
local nearest = nil     -- { door = door, dist = number }
local rt = {}          -- rt[id] = { applied = bool, c = vector3, cAt = timer } (kept apart so doors stay plain data for the UI)
local function R(door) local r = rt[door.id] if not r then r = {} rt[door.id] = r end return r end

local function notify(text, kind) KV.Functions.Notify(text, kind or 'info', 4000) end
local function hashOf(id, i) return joaat(('kvdl_%d_%d'):format(id, i)) end
local function isSliding(door) return door.type == 'sliding' or door.type == 'garage' end

-- ---------------------------------------------------------------------------------------------
-- Door system
-- ---------------------------------------------------------------------------------------------
local function unregister(id)
    for _, h in ipairs(hashes[id] or {}) do
        if IsDoorRegisteredWithSystem(h) then RemoveDoorFromSystem(h) end
    end
    hashes[id] = nil
end

local function register(door)
    unregister(door.id)
    local list = {}
    for i, d in ipairs(door.doors) do
        local h = hashOf(door.id, i)
        AddDoorToSystem(h, d.model, d.x, d.y, d.z, false, false, false)
        list[#list + 1] = h
    end
    hashes[door.id] = list
    R(door).applied = nil
    R(door).c = nil
end

local apply
function apply(door)
    local list = hashes[door.id]
    if not list then return end
    -- sliding / garage doors lose their "open for traffic" behaviour while locked, so put it back on unlock
    if not door.locked and isSliding(door) and R(door).applied == true then
        -- the game needs a moment to drop the old door before it can be added again
        unregister(door.id)
        CreateThread(function()
            Wait(200)
            if doors[door.id] == door and not hashes[door.id] then register(door) apply(door) end
        end)
        return
    end
    for _, h in ipairs(list) do
        if door.locked then
            if isSliding(door) then
                DoorSystemSetAutomaticDistance(h, 0.0, false, true)
                DoorSystemSetOpenRatio(h, 0.0, false, true)
            end
            DoorSystemSetDoorState(h, 1, false, true)
        else
            DoorSystemSetDoorState(h, 0, false, true)
        end
    end
    -- some doors are left frozen by the map or another script, which keeps them shut after unlocking
    if not door.locked then
        for _, d in ipairs(door.doors) do
            local obj = GetClosestObjectOfType(d.x, d.y, d.z, 1.5, d.model, false, false, false)
            if obj ~= 0 then FreezeEntityPosition(obj, false) end
        end
    end
    R(door).applied = door.locked and true or false
end

local function signature(door) return json.encode({ door.type, door.doors }) end

local function setAll(list, cats)
    local seen = {}
    for _, d in ipairs(list or {}) do
        seen[d.id] = true
        local old = doors[d.id]
        doors[d.id] = d
        if not old or signature(old) ~= signature(d) or not hashes[d.id] then
            register(d)
        end
        apply(d)
    end
    for id in pairs(doors) do
        if not seen[id] then unregister(id) doors[id] = nil rt[id] = nil end
    end
    categories = cats or categories
    if panelOpen then SendNUIMessage({ action = 'sync', doors = list, categories = categories }) end
end

RegisterNetEvent('kv-doorlock:client:sync', setAll)

RegisterNetEvent('kv-doorlock:client:state', function(id, locked)
    local door = doors[id]
    if not door then return end
    door.locked = locked
    apply(door)
    -- lock click, only for players near the door
    local d1 = door.doors[1]
    if #(GetEntityCoords(PlayerPedId()) - vector3(d1.x, d1.y, d1.z)) < 10.0 then
        if door.sound == 'fob' then
            PlaySoundFrontend(-1, 'Remote_Control_Fob', 'PI_Menu_Sounds', true)
        else
            SendNUIMessage({ action = 'click' })
        end
    end
    if panelOpen then SendNUIMessage({ action = 'state', id = id, locked = locked }) end
end)

-- load the doors once the server is ready (retries, so a restart of either side recovers by itself)
CreateThread(function()
    while true do
        local got = nil
        KV.Functions.TriggerCallback('kv-doorlock:get', function(res) got = res or false end)
        local waited = 0
        while got == nil and waited < 5000 do Wait(100) waited = waited + 100 end
        if got then setAll(got.doors, got.categories) return end
        Wait(3000)
    end
end)

-- doors that stream back in sometimes forget their state, so keep the ones close by right
CreateThread(function()
    while true do
        Wait(2000)
        local pc = GetEntityCoords(PlayerPedId())
        for id, door in pairs(doors) do
            local d1 = door.doors[1]
            if #(pc - vector3(d1.x, d1.y, d1.z)) < 80.0 and hashes[id] then
                for _, h in ipairs(hashes[id]) do
                    local st = DoorSystemGetDoorState(h)
                    if (door.locked and st ~= 1) or (not door.locked and st == 1) then
                        apply(door)
                        break
                    end
                end
            end
        end
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Nearest door + the white padlock
-- ---------------------------------------------------------------------------------------------
-- the middle of the door(s), so the padlock sits on the door and not on its hinge
local function centerOf(door)
    local r = R(door)
    if r.c then return r.c end
    -- worked out from the saved (closed) position and heading, so the padlock does not move when the door does
    local sum, n, ready = vector3(0.0, 0.0, 0.0), 0, true
    for _, d in ipairs(door.doors) do
        local mn, mx = GetModelDimensions(d.model)
        if #(mx - mn) < 0.01 then ready = false end      -- model not loaded yet, try again next time
        local c, h = (mn + mx) / 2, math.rad(d.h or 0.0)
        sum = sum + vector3(d.x + c.x * math.cos(h) - c.y * math.sin(h), d.y + c.x * math.sin(h) + c.y * math.cos(h), d.z + c.z)
        n = n + 1
    end
    local center = sum / math.max(1, n)
    if ready then r.c = center end
    return center
end

CreateThread(function()
    while true do
        Wait(250)
        local pc = GetEntityCoords(PlayerPedId())
        local best, bestD = nil, 1e9
        for _, door in pairs(doors) do
            local d1 = door.doors[1]
            if #(pc - vector3(d1.x, d1.y, d1.z)) < 40.0 then
                local dist = #(pc - centerOf(door))
                if dist < bestD then best, bestD = door, dist end
            end
        end
        nearest = best and { door = best, dist = bestD } or nil
    end
end)

CreateThread(function()
    local shown, lx, ly, ll = false, -1, -1, nil
    local function hide()
        if shown then shown = false SendNUIMessage({ action = 'icon', show = false }) end
    end
    while true do
        local n = nearest
        if n and n.dist <= Config.IconDistance and not panelOpen and not picking and not IsPauseMenuActive() then
            local c = centerOf(n.door)
            local on, sx, sy = GetScreenCoordFromWorldCoord(c.x, c.y, c.z)
            if on then
                local rx, ry = math.floor(sx * 1000), math.floor(sy * 1000)
                if not shown or rx ~= lx or ry ~= ly or ll ~= n.door.locked then
                    shown, lx, ly, ll = true, rx, ry, n.door.locked
                    SendNUIMessage({ action = 'icon', show = true, x = sx, y = sy, locked = n.door.locked, key = Config.Key })
                end
            else
                hide()
            end
            Wait(0)
        else
            hide()
            Wait(n and 100 or 300)
        end
    end
end)

-- E (rebindable in the FiveM key bindings)
RegisterCommand('kvdoorlock_toggle', function()
    if panelOpen or picking or IsPauseMenuActive() then return end
    local n = nearest
    if n and n.dist <= math.max(n.door.distance, 1.0) then
        TriggerServerEvent('kv-doorlock:server:toggle', n.door.id)
    end
end, false)
RegisterKeyMapping('kvdoorlock_toggle', 'Doorlock: lock / unlock nearest door', 'keyboard', Config.Key)

-- ---------------------------------------------------------------------------------------------
-- Picking doors: aim a gun, left click
-- ---------------------------------------------------------------------------------------------
local function drawHint(text, y)
    SetTextFont(4)
    SetTextScale(0.0, 0.45)
    SetTextColour(255, 255, 255, 240)
    SetTextOutline()
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.5, y or 0.86)
end

local function camDirection()
    local rot = GetGameplayCamRot(2)
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    local c = math.abs(math.cos(rx))
    return vector3(-math.sin(rz) * c, math.cos(rz) * c, math.sin(rx))
end

local function aimedObject()
    local from = GetGameplayCamCoord()
    local to = from + camDirection() * (Config.PickDistance + 8.0)
    local handle = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 16, PlayerPedId(), 7)
    local _, hit, _, _, entity = GetShapeTestResult(handle)
    if hit == 1 and entity and entity ~= 0 and DoesEntityExist(entity) and IsEntityAnObject(entity) then
        if #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(entity)) <= Config.PickDistance + 8.0 then return entity end
    end
    return nil
end

-- is this object already a locked door? (ignoring the door being edited)
local function takenBy(model, coords, ignoreId)
    for id, door in pairs(doors) do
        if id ~= ignoreId then
            for _, d in ipairs(door.doors) do
                if d.model == model and #(coords - vector3(d.x, d.y, d.z)) < 0.75 then return door.name end
            end
        end
    end
end

-- white outline plus a wire box, so the highlight still shows on doors the game will not outline
local function drawBox(entity)
    local mn, mx = GetModelDimensions(GetEntityModel(entity))
    local p = {}
    for i = 0, 7 do
        p[i] = GetOffsetFromEntityInWorldCoords(entity,
            (i & 1) == 0 and mn.x or mx.x, (i & 2) == 0 and mn.y or mx.y, (i & 4) == 0 and mn.z or mx.z)
    end
    for i = 0, 7 do
        for _, bit in ipairs({ 1, 2, 4 }) do
            if (i & bit) == 0 then
                local a, b = p[i], p[i | bit]
                DrawLine(a.x, a.y, a.z, b.x, b.y, b.z, 255, 255, 255, 255)
            end
        end
    end
end

local function finishPick(result)
    local got = picking and picking.got or {}
    for _, e in ipairs(got) do if DoesEntityExist(e.entity) then SetEntityDrawOutline(e.entity, false) end end
    if picking and picking.hl and DoesEntityExist(picking.hl) then SetEntityDrawOutline(picking.hl, false) end
    picking = nil
    panelOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'picked', doors = result })
end

local function startPick(count, ignoreId)
    if picking then return end
    picking = { count = count, got = {}, hl = nil }
    panelOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'hide' })
    SetEntityDrawOutlineColor(255, 255, 255, 255)

    CreateThread(function()
        while picking do
            Wait(0)
            local ped = PlayerPedId()
            DisablePlayerFiring(PlayerId(), true)
            DisableControlAction(0, 24, true)

            -- 194 is Backspace only (177 also fires on right mouse, which is the aim button)
            if IsControlJustPressed(0, 194) or IsDisabledControlJustPressed(0, 194) then
                return finishPick(nil)
            end

            local title = ('Picking door %d of %d'):format(#picking.got + 1, picking.count)
            local aiming = true
            if Config.RequireWeapon then
                if not IsPedArmed(ped, 4) then
                    drawHint(title .. '  ~y~Take out a pistol first.~s~   Backspace: cancel')
                    aiming = false
                elseif not IsPlayerFreeAiming(PlayerId()) then
                    drawHint(title .. '  ~y~Aim at the door~s~ (right mouse).   Backspace: cancel')
                    aiming = false
                end
            end

            local entity = aiming and aimedObject() or nil
            if picking.hl and picking.hl ~= entity then
                local keep = false
                for _, e in ipairs(picking.got) do if e.entity == picking.hl then keep = true end end
                if not keep and DoesEntityExist(picking.hl) then SetEntityDrawOutline(picking.hl, false) end
                picking.hl = nil
            end
            if entity then
                picking.hl = entity
                SetEntityDrawOutline(entity, true)
                drawBox(entity)
                drawHint(title .. '  ~g~Left click~s~ to pick this door.   Backspace: cancel')
                if IsDisabledControlJustPressed(0, 24) or IsControlJustPressed(0, 24) then
                    local coords = GetEntityCoords(entity)
                    local model = GetEntityModel(entity)
                    local dup = false
                    for _, e in ipairs(picking.got) do if e.entity == entity then dup = true end end
                    local taken = takenBy(model, coords, ignoreId)
                    if dup then
                        notify('You already picked that one.', 'error')
                    elseif taken then
                        notify('That door is already locked as "' .. taken .. '".', 'error')
                    else
                        picking.got[#picking.got + 1] = {
                            entity = entity, model = model, x = coords.x, y = coords.y, z = coords.z, h = GetEntityHeading(entity),
                        }
                        PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
                        if #picking.got >= picking.count then
                            local out = {}
                            for _, e in ipairs(picking.got) do
                                out[#out + 1] = { model = e.model, x = e.x, y = e.y, z = e.z, h = e.h }
                            end
                            return finishPick(out)
                        end
                    end
                end
            end
        end
    end)
end

-- ---------------------------------------------------------------------------------------------
-- Manager UI
-- ---------------------------------------------------------------------------------------------
local function openPanel()
    if panelOpen or picking then return end
    KV.Functions.TriggerCallback('kv-doorlock:admin', function(res)
        if not res or not res.ok then return notify(res and res.error or 'No answer from the server.', 'error') end
        panelOpen = true
        SetNuiFocus(true, true)
        SendNUIMessage({
            action = 'open', doors = res.doors, categories = res.categories,
            defaults = { category = Config.DefaultCategory, distance = Config.DefaultDistance },
        })
    end, { action = 'open' })
end

RegisterCommand(Config.Admin.Command, openPanel, false)
RegisterKeyMapping(Config.Admin.Command, 'Doorlock: open manager (admins)', 'keyboard', Config.Admin.Key)

RegisterNUICallback('dlClose', function(_, cb)
    panelOpen = false
    SetNuiFocus(false, false)
    cb({})
end)

RegisterNUICallback('dlAdmin', function(data, cb)
    if not panelOpen then return cb({ ok = false, error = 'Manager is closed.' }) end
    KV.Functions.TriggerCallback('kv-doorlock:admin', function(res) cb(res or { ok = false, error = 'No answer from the server.' }) end, data)
end)

RegisterNUICallback('dlPick', function(data, cb)
    cb({})
    if not panelOpen then return end
    startPick(math.max(1, math.min(2, tonumber(data and data.count) or 1)), tonumber(data and data.ignore))
end)

RegisterNUICallback('dlGoto', function(data, cb)
    cb({})
    local door = panelOpen and doors[tonumber(data and data.id)] or nil
    if not door then return end
    local d = door.doors[1]
    SetEntityCoords(PlayerPedId(), d.x, d.y, d.z + 1.0, false, false, false, false)
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for id in pairs(hashes) do unregister(id) end
    if picking then
        for _, e in ipairs(picking.got) do if DoesEntityExist(e.entity) then SetEntityDrawOutline(e.entity, false) end end
        if picking.hl and DoesEntityExist(picking.hl) then SetEntityDrawOutline(picking.hl, false) end
    end
    SetNuiFocus(false, false)
end)
