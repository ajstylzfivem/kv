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

local AXES = { 'x', 'y', 'z' }

-- model size; flat props get a little thickness so they can be clicked
local function dims(model)
    local mn, mx = GetModelDimensions(GetHashKey(model))
    local lo, hi = { x = mn.x, y = mn.y, z = mn.z }, { x = mx.x, y = mx.y, z = mx.z }
    for _, k in ipairs(AXES) do
        if hi[k] - lo[k] < 0.02 then lo[k], hi[k] = lo[k] - 0.01, hi[k] + 0.01 end
    end
    return lo, hi
end

-- the prop's own width, depth and height directions. h = turn, t = tilt (front up or down), roll = lean sideways
local function axisVectors(h, t, roll)
    local r, u = math.rad(h), math.rad(t or 0.0)
    local s, c, su, cu = math.sin(r), math.cos(r), math.sin(u), math.cos(u)
    local x, y, z = vector3(c, s, 0.0), vector3(-s * cu, c * cu, su), vector3(s * su, -c * su, cu)
    local q = math.rad(roll or 0.0)
    local sq, cq = math.sin(q), math.cos(q)
    return { x = x * cq - z * sq, y = y, z = x * sq + z * cq }
end

-- from the prop's origin to the middle of the model
local function middle(e)
    local lo, hi = dims(e.model)
    local axes = axisVectors(e.h, e.t, e.r)
    return axes.x * ((lo.x + hi.x) / 2 * (e.sx or 1.0)) + axes.y * ((lo.y + hi.y) / 2 * (e.sy or 1.0))
        + axes.z * ((lo.z + hi.z) / 2 * (e.sz or 1.0))
end

local scaled, editingId = {}, nil -- props that need their size or tilt re-applied

local function isScaled(p) return (p.sx or 1) ~= 1 or (p.sy or 1) ~= 1 or (p.sz or 1) ~= 1 or (p.t or 0) ~= 0 or (p.r or 0) ~= 0 end

-- places an object with its own width (sx), depth (sy) and height (sz)
local function applyTransform(obj, x, y, z, h, sx, sy, sz, t, roll)
    local a = axisVectors(h, t, roll)
    local right, forward, up = a.x * (sx or 1.0), a.y * (sy or 1.0), a.z * (sz or 1.0)
    SetEntityMatrix(obj, forward.x, forward.y, forward.z, right.x, right.y, right.z, up.x, up.y, up.z, x, y, z)
end

local function despawn(id)
    if spawned[id] and DoesEntityExist(spawned[id]) then DeleteEntity(spawned[id]) end
    spawned[id] = nil
end

RegisterNetEvent('kv_hqprops:all', function(t)
    for id in pairs(spawned) do despawn(id) end
    props, scaled = {}, {}
    for _, p in ipairs(t) do props[p.id] = p if isScaled(p) then scaled[p.id] = true end end
end)
RegisterNetEvent('kv_hqprops:set', function(p) despawn(p.id) props[p.id] = p scaled[p.id] = isScaled(p) or nil end)
RegisterNetEvent('kv_hqprops:remove', function(id) despawn(id) props[id] = nil scaled[id] = nil end)

-- the game can reset an object's size, so it is applied every frame
CreateThread(function()
    while true do
        local busy = false
        for id in pairs(scaled) do
            local p, obj = props[id], spawned[id]
            if p and obj and id ~= editingId and DoesEntityExist(obj) then
                applyTransform(obj, p.x, p.y, p.z, p.h, p.sx, p.sy, p.sz, p.t, p.r)
                busy = true
            end
        end
        Wait(busy and 0 or 500)
    end
end)

-- streaming: only the props you could actually see are spawned
local SMALL_RANGE, MID_RANGE, BIG_RANGE = 18.0, 35.0, 60.0 -- raise if you see things pop in
local KEEP = 4.0             -- extra metres before removing, stops flicker at the edge
local SPAWNS_PER_FRAME = 8   -- spreads the loading out so there is no hitch
local UPPER = 34.2           -- props at or above this height are on the first floor

local SMALL = {}
for m in ([[
    kv_acc_deskplaque kv_aed kv_alarm kv_breathalyzer
    kv_bwv kv_bwv_dock kv_bwv_mount kv_cc_deskplaque
    kv_cell_sink kv_cellcall kv_chronicle kv_computer
    kv_cone kv_cuffs kv_custint_sign kv_custody_sign
    kv_custodypanel kv_dcc_deskplaque kv_door_access kv_doorrelease
    kv_drain kv_firealarm kv_firstaidkit kv_holding_sign
    kv_insphat kv_invsuite_sign kv_laptop kv_latexgloveboxblue
    kv_latexgloveboxgreen kv_nato kv_pchat kv_searcharea
    kv_sepura kv_sgtepps kv_spray kv_stobookout
    kv_stodischargebox kv_supthat kv_taser kv_tidy_sign
    kv_toilet kv_toilet_paper kv_yellowphone prop_box_ammo03a
    prop_gun_case_01 prop_fire_exting_1a
]]):gmatch("%S+") do SMALL[m] = true end
local MID = {}
for m in ([[
    kv_armourysign kv_brush kv_bucket kv_camera
    kv_cell_cctv kv_custody_ent kv_custodyposter kv_int_chair
    kv_kingportrait kv_lecturn kv_monitor kv_openhours
    kv_panicstrip_3 kv_poshield kv_shovel kv_taserlocker
    kv_unauthorised_entry_sign prop_bin_07a prop_watercooler v_med_cor_filingcab
    prop_pot_plant_01a prop_pot_plant_02a prop_plant_int_01a prop_plant_int_02a
]]):gmatch("%S+") do MID[m] = true end

-- which floor you are on: 0 ground, 1 first, 2 roof, nil = outside or on the stairs (show all)
local function floorOf(pos)
    if pos.x < -3877.4 or pos.x > -3831.5 or pos.y < 10.0 or pos.y > 53.3 then return nil end
    if pos.x > -3864.2 and pos.x < -3852.0 and pos.y > 46.0 and pos.z < 38.2 then return nil end -- stairs
    if pos.z < 33.5 then return 0 end
    if pos.z < 34.8 then return nil end
    if pos.z < 38.2 then return 1 end
    return 2
end

local function wanted(p, pos, floor, extra)
    local range = SMALL[p.model] and SMALL_RANGE or MID[p.model] and MID_RANGE or BIG_RANGE
    local big = math.max(p.sx or 1, p.sy or 1, p.sz or 1)
    if big > 1.5 then range = math.max(range, BIG_RANGE) end
    local dist = #(pos - vector3(p.x, p.y, p.z))
    if dist > range + extra then return false end
    -- a solid floor is in the way (only for props inside the building)
    if floor and floorOf(vector3(p.x, p.y, 31.0)) ~= nil and p.z < 38.2 then
        if floor ~= (p.z >= UPPER and 1 or 0) then return false end
    end
    return true, dist, range
end

CreateThread(function()
    TriggerServerEvent('kv_hqprops:request')
    while true do
        local pos = GetEntityCoords(PlayerPedId())
        local floor = floorOf(pos)
        local queue = {}
        for id, p in pairs(props) do
            local exists = spawned[id] and DoesEntityExist(spawned[id])
            local show, dist, range = wanted(p, pos, floor, exists and KEEP or 0.0)
            if show and not exists then
                queue[#queue + 1] = { id = id, p = p, dist = dist, range = range }
            elseif not show and spawned[id] then
                despawn(id)
            end
        end
        table.sort(queue, function(a, b) return a.dist < b.dist end) -- nearest first
        for i, q in ipairs(queue) do
            local id, p = q.id, q.p
            if props[id] == p then
                -- "floor" props store the floor height: lift them so their base sits on it
                if p.floor and load(GetHashKey(p.model)) then
                    p.z = p.z - GetModelDimensions(GetHashKey(p.model)).z
                    p.floor = nil
                end
                local obj = make(p.model, p.x, p.y, p.z, p.h)
                if obj then SetEntityLodDist(obj, math.floor(q.range + KEEP)) end
                if props[id] == p and not (spawned[id] and DoesEntityExist(spawned[id])) then spawned[id] = obj
                elseif obj then DeleteEntity(obj) end
            end
            if i % SPAWNS_PER_FRAME == 0 then Wait(0) end
        end
        Wait(500)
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

-- ===== rotation rings: white = turn, red = tilt, green = roll =====
local RINGS = {
    { key = 'h', r = 255, g = 255, b = 255 },
    { key = 't', r = 230, g = 40, b = 40 },
    { key = 'r', r = 40, g = 210, b = 60 },
}

-- change one angle, keeping the middle of the prop where it is
local function rotate(e, key, degrees)
    local before = middle(e)
    e[key] = e[key] + degrees
    if key == 'h' then e.h = e.h % 360.0 else e[key] = (e[key] + 180.0) % 360.0 - 180.0 end
    local after = middle(e)
    e.x, e.y, e.z = e.x + before.x - after.x, e.y + before.y - after.y, e.z + before.z - after.z
end

local function toScreen(v)
    local on, x, y = GetScreenCoordFromWorldCoord(v.x, v.y, v.z)
    if not on then return nil end
    local w, h = GetActiveScreenResolution()
    return x * w, y * h
end

-- point number a (radians) on one ring
local function ringPoint(e, key, centre, radius, a)
    local u, v
    if key == 'h' then
        u, v = vector3(1.0, 0.0, 0.0), vector3(0.0, 1.0, 0.0)
    elseif key == 't' then
        local flat = axisVectors(e.h, 0.0, 0.0)
        u, v = flat.y, vector3(0.0, 0.0, 1.0)
    else
        local axes = axisVectors(e.h, e.t, 0.0)
        u, v = axes.z, axes.x
    end
    return centre + (u * math.cos(a) + v * math.sin(a)) * radius
end

-- draws the rings and handles dragging. drag holds the ring being pulled
local function gizmo(e, drag)
    local lo, hi = dims(e.model)
    local size = math.max((hi.x - lo.x) * e.sx, (hi.y - lo.y) * e.sy, (hi.z - lo.z) * e.sz)
    local radius = math.min(2.5, math.max(0.25, size * 0.5 + 0.15))
    local centre = vector3(e.x, e.y, e.z) + middle(e)
    local mx, my = GetNuiCursorPosition()
    local down = IsDisabledControlPressed(0, 24)

    local hover, best = nil, 18.0 -- pixels
    if not drag then
        for _, ring in ipairs(RINGS) do
            for i = 0, 71 do
                local a = i / 72 * math.pi * 2
                local x, y = toScreen(ringPoint(e, ring.key, centre, radius, a))
                if x then
                    local d = math.sqrt((x - mx) ^ 2 + (y - my) ^ 2)
                    if d < best then best, hover = d, { key = ring.key, a = a } end
                end
            end
        end
        if hover and IsDisabledControlJustPressed(0, 24) then
            -- which way the mouse has to move to turn this ring at the point you grabbed
            local x1, y1 = toScreen(ringPoint(e, hover.key, centre, radius, hover.a))
            local x2, y2 = toScreen(ringPoint(e, hover.key, centre, radius, hover.a + 0.05))
            if x1 and x2 then
                drag = { key = hover.key, tx = (x2 - x1) / 0.05, ty = (y2 - y1) / 0.05, mx = mx, my = my }
            end
        end
    elseif down then
        local len = math.max(drag.tx ^ 2 + drag.ty ^ 2, 1600.0)
        local turned = ((mx - drag.mx) * drag.tx + (my - drag.my) * drag.ty) / len
        if IsControlPressed(0, 21) then turned = turned * 0.2 end -- Shift: fine
        rotate(e, drag.key, math.deg(turned))
        drag.mx, drag.my = mx, my
    else
        drag = nil
    end

    local active = drag and drag.key or hover and hover.key
    centre = vector3(e.x, e.y, e.z) + middle(e)
    for _, ring in ipairs(RINGS) do
        local r, g, b = ring.r, ring.g, ring.b
        if ring.key == active then r, g, b = 255, 220, 0 end
        for _, scale in ipairs({ 0.99, 1.0, 1.01 }) do
            local prev = ringPoint(e, ring.key, centre, radius * scale, 0.0)
            for i = 1, 48 do
                local nextPoint = ringPoint(e, ring.key, centre, radius * scale, i / 48 * math.pi * 2)
                DrawLine(prev.x, prev.y, prev.z, nextPoint.x, nextPoint.y, nextPoint.z, r, g, b, 255)
                prev = nextPoint
            end
        end
    end
    return drag
end

-- ===== ring view: overhead camera you can orbit =====
local view = nil -- set while the rings are open

local function aimCamera(e)
    local c = vector3(e.x, e.y, e.z) + middle(e)
    local yaw, pitch = math.rad(view.yaw), math.rad(view.pitch)
    SetCamCoord(view.cam, c.x + math.sin(yaw) * math.cos(pitch) * view.dist,
        c.y - math.cos(yaw) * math.cos(pitch) * view.dist, c.z + math.sin(pitch) * view.dist)
    PointCamAtCoord(view.cam, c.x, c.y, c.z)
end

local function ringsOn(e)
    local lo, hi = dims(e.model)
    local size = math.max((hi.x - lo.x) * e.sx, (hi.y - lo.y) * e.sy, (hi.z - lo.z) * e.sz)
    view = { cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true), yaw = GetGameplayCamRot(2).z, pitch = 70.0,
        dist = math.min(8.0, math.max(1.4, size * 1.6)) }
    SetCamNearClip(view.cam, 0.05)
    aimCamera(e)
    SetCamActive(view.cam, true)
    RenderScriptCams(true, true, 600, true, true) -- glides there from your normal view
    EnterCursorMode()
end

local function ringsOff()
    if not view then return end
    LeaveCursorMode()
    RenderScriptCams(false, true, 500, true, true)
    DestroyCam(view.cam, false)
    view = nil
end

-- every frame: drag a ring to rotate, drag anywhere else to look around, scroll to zoom
local function ringsUpdate(e)
    DisableControlAction(0, 30, true) -- no walking while the camera is away
    DisableControlAction(0, 31, true)
    SetEntityLocallyInvisible(PlayerPedId()) -- your character is not in the way
    view.drag = gizmo(e, view.drag)
    local mx, my = GetNuiCursorPosition()
    -- show the cursor, plus our own crosshair in case the game's one stays hidden
    SetMouseCursorActiveThisFrame()
    local w, h = GetActiveScreenResolution()
    DrawRect(mx / w, my / h, 14 / w, 2 / h, 255, 220, 0, 255)
    DrawRect(mx / w, my / h, 2 / w, 14 / h, 255, 220, 0, 255)
    if not IsDisabledControlPressed(0, 24) then view.orbit = nil
    elseif IsDisabledControlJustPressed(0, 24) and not view.drag then view.orbit = { mx = mx, my = my } end
    if view.orbit then
        view.yaw = view.yaw - (mx - view.orbit.mx) * 0.3
        view.pitch = math.max(-89.0, math.min(89.0, view.pitch + (my - view.orbit.my) * 0.3))
        view.orbit.mx, view.orbit.my = mx, my
    end
    if not IsDisabledControlPressed(0, 19) then -- Alt+scroll still resizes
        if IsDisabledControlJustPressed(0, 15) then view.dist = math.max(0.5, view.dist * 0.88) end
        if IsDisabledControlJustPressed(0, 14) then view.dist = math.min(12.0, view.dist * 1.14) end
    end
    aimCamera(e)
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
        local wanted = heading -- scrolling moves this, and the prop glides to it
        local tilt = start and start.t or 0.0
        local roll = start and start.r or 0.0
        -- R opens the ring view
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
            for _, c in ipairs({ 10, 11, 172, 173, 174, 175, 27, 14, 15, 16, 17, 24, 25, 140, 141, 142, 257, 38, 44, 23, 47, 58, 75, 45 }) do DisableControlAction(0, c, true) end
            help('~INPUT_CELLPHONE_SELECT~ Place  ~INPUT_CELLPHONE_CANCEL~ Cancel~n~R: ring view~n~',
                'Arrows up/down: height~n~Arrows left/right: left/right~n~F/G: tilt~n~',
                'Page Up/Down: forwards/backwards  Shift: fine')
            local fine = IsControlPressed(0, 21)
            -- hold Q/E to turn smoothly, or scroll for small nudges
            local spin = (fine and 8.0 or 45.0) * GetFrameTime() -- degrees this frame
            local nudge = fine and 0.25 or 2.0 -- degrees per scroll notch
            if IsDisabledControlPressed(0, 44) then wanted, heading = wanted - spin, heading - spin end -- Q
            if IsDisabledControlPressed(0, 38) then wanted, heading = wanted + spin, heading + spin end -- E
            if not view and IsDisabledControlJustPressed(0, 14) then wanted = wanted - nudge end
            if not view and IsDisabledControlJustPressed(0, 15) then wanted = wanted + nudge end
            heading = heading + (wanted - heading) * math.min(1.0, 12.0 * GetFrameTime())
            local step = (fine and 0.1 or 0.5) * GetFrameTime()
            local reach = (fine and 0.4 or 1.5) * GetFrameTime()
            -- left/right and forwards/backwards follow the way the camera is looking
            local forward, right = directions(view and view.yaw or GetGameplayCamRot(2).z)
            if IsDisabledControlPressed(0, 172) then target = target + vector3(0.0, 0.0, step) end -- arrow up
            if IsDisabledControlPressed(0, 173) then target = target - vector3(0.0, 0.0, step) end -- arrow down
            if IsDisabledControlPressed(0, 174) then target = target - right * reach end -- arrow left
            if IsDisabledControlPressed(0, 175) then target = target + right * reach end -- arrow right
            if IsDisabledControlPressed(0, 10) then target = target + forward * reach end -- page up
            if IsDisabledControlPressed(0, 11) then target = target - forward * reach end -- page down
            -- hold F/G to tilt up and down, around the middle of the prop
            local lean = 0.0
            if IsDisabledControlPressed(0, 23) then lean = lean + spin end -- F
            if IsDisabledControlPressed(0, 47) then lean = lean - spin end -- G
            local shape = { model = model, h = heading, t = tilt, r = roll, sx = start and start.sx, sy = start and start.sy, sz = start and start.sz }
            if lean ~= 0.0 then
                local before = middle(shape)
                tilt = (tilt + lean + 180.0) % 360.0 - 180.0
                shape.t = tilt
                target = target + before - middle(shape)
            end
            if IsDisabledControlJustPressed(0, 45) then -- R
                if view then ringsOff()
                else ringsOn({ model = model, x = target.x, y = target.y, z = target.z, h = heading, t = tilt, r = roll,
                    sx = shape.sx or 1.0, sy = shape.sy or 1.0, sz = shape.sz or 1.0 }) end
            end
            if view then
                local e = { model = model, x = target.x, y = target.y, z = target.z, h = heading, t = tilt, r = roll,
                    sx = shape.sx or 1.0, sy = shape.sy or 1.0, sz = shape.sz or 1.0 }
                ringsUpdate(e)
                target, heading, wanted, tilt, roll = vector3(e.x, e.y, e.z), e.h, e.h, e.t, e.r
                shape.r = roll
            end
            SetEntityCoordsNoOffset(ghost, target.x, target.y, target.z, false, false, false)
            applyTransform(ghost, target.x, target.y, target.z, heading % 360.0, shape.sx, shape.sy, shape.sz, tilt, shape.r)
            if IsControlJustReleased(0, 191) then
                TriggerServerEvent('kv_hqprops:save', { id = id, model = model,
                    x = target.x, y = target.y, z = target.z, h = heading % 360.0, t = tilt, r = roll,
                    sx = start and start.sx, sy = start and start.sy, sz = start and start.sz })
                break
            end
            if canCancel and IsControlJustReleased(0, 177) then break end
            if not IsControlPressed(0, 177) and not IsDisabledControlPressed(0, 25) then canCancel = true end
        end
        ringsOff()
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
        return place(p.model, { x = x, y = y, z = z, h = p.h, t = p.t, r = p.r, sx = p.sx, sy = p.sy, sz = p.sz })
    end
    local min, max = GetModelDimensions(GetHashKey(p.model))
    local _, camRight = directions(GetGameplayCamRot(2).z)
    local front, across = directions(p.h)
    -- use whichever side of the prop is closest to your left/right, so the two sit flush
    local a, b = across.x * camRight.x + across.y * camRight.y, front.x * camRight.x + front.y * camRight.y
    local axis, width = across, (max.x - min.x) * (p.sx or 1)
    local facing = a
    if math.abs(b) > math.abs(a) then axis, width, facing = front, (max.y - min.y) * (p.sy or 1), b end
    local move = axis * (width * side * (facing < 0 and -1.0 or 1.0))
    place(p.model, { x = p.x + move.x, y = p.y + move.y, z = p.z, h = p.h, t = p.t, r = p.r, sx = p.sx, sy = p.sy, sz = p.sz })
end

-- ===== pistol editor =====
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

-- which prop, and which side of it, the camera is looking at
local function pick()
    local from, rot = GetGameplayCamCoord(), GetGameplayCamRot(2)
    local pitch, yaw = math.rad(rot.x), math.rad(rot.z)
    local dir = vector3(-math.sin(yaw) * math.cos(pitch), math.cos(yaw) * math.cos(pitch), math.sin(pitch))

    -- the building's own walls block the aim
    local limit = 30.0
    local ray = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z,
        from.x + dir.x * limit, from.y + dir.y * limit, from.z + dir.z * limit, 1, PlayerPedId(), 7)
    local _, hit, coords = GetShapeTestResult(ray)
    if hit == 1 then limit = #(coords - from) + 0.15 end

    local best, bestDist, bestAxis, bestSide = nil, limit, nil, nil
    for id, obj in pairs(spawned) do
        local p = props[id]
        if p and DoesEntityExist(obj) and #(from - vector3(p.x, p.y, p.z)) < 45.0 then
            local lo, hi = dims(p.model)
            local axes = axisVectors(p.h, p.t, p.r)
            local rel = from - vector3(p.x, p.y, p.z)
            local enter, leave, inAxis, inSide, outAxis, outSide = -1e9, 1e9, nil, nil, nil, nil
            for _, k in ipairs(AXES) do
                local s = p['s' .. k] or 1.0
                local o, d = dot(rel, axes[k]), dot(dir, axes[k])
                if math.abs(d) < 1e-6 then
                    if o < lo[k] * s or o > hi[k] * s then leave = -1e9 end
                else
                    local t1, t2 = (lo[k] * s - o) / d, (hi[k] * s - o) / d
                    local s1, s2 = -1, 1
                    if t1 > t2 then t1, t2, s1, s2 = t2, t1, s2, s1 end
                    if t1 > enter then enter, inAxis, inSide = t1, k, s1 end
                    if t2 < leave then leave, outAxis, outSide = t2, k, s2 end
                end
            end
            if leave >= enter and leave > 0 then
                -- standing inside a large prop's box: use the far side
                local t, axis, side = enter, inAxis, inSide
                if enter < 0 then t, axis, side = leave, outAxis, outSide end
                if axis and t < bestDist then best, bestDist, bestAxis, bestSide = p, t, axis, side end
            end
        end
    end
    return best, bestAxis, bestSide
end

-- outline the prop and colour the chosen side
local function highlight(e, axis, side)
    local lo, hi = dims(e.model)
    local axes = axisVectors(e.h, e.t, e.r)
    local function corner(v)
        local pos = vector3(e.x, e.y, e.z)
        for _, k in ipairs(AXES) do pos = pos + axes[k] * ((v[k] > 0 and hi[k] or lo[k]) * (e['s' .. k] or 1.0)) end
        return pos
    end
    local others = {}
    for _, k in ipairs(AXES) do if k ~= axis then others[#others + 1] = k end end
    local quad = {}
    for i, uv in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
        quad[i] = corner({ [axis] = side, [others[1]] = uv[1], [others[2]] = uv[2] })
    end
    local function poly(a, b, c)
        DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, 47, 111, 224, 110)
    end
    poly(quad[1], quad[2], quad[3]) poly(quad[3], quad[2], quad[1])
    poly(quad[1], quad[3], quad[4]) poly(quad[4], quad[3], quad[1])
    for _, k in ipairs(AXES) do
        local o = {}
        for _, j in ipairs(AXES) do if j ~= k then o[#o + 1] = j end end
        for _, a in ipairs({ -1, 1 }) do
            for _, b in ipairs({ -1, 1 }) do
                local from = corner({ [k] = -1, [o[1]] = a, [o[2]] = b })
                local to = corner({ [k] = 1, [o[1]] = a, [o[2]] = b })
                DrawLine(from.x, from.y, from.z, to.x, to.y, to.z, 255, 255, 255, 220)
            end
        end
    end
end

local function clampScale(v) return math.min(10.0, math.max(0.1, v)) end

-- push or pull one side; the opposite side stays where it is
local function stretch(e, axis, side, metres)
    local lo, hi = dims(e.model)
    local length = hi[axis] - lo[axis]
    if length <= 0.021 then return end -- a flat prop has no thickness to change
    local key = 's' .. axis
    local old = e[key]
    local new = clampScale(old + metres / length)
    local anchor = side > 0 and lo[axis] or hi[axis]
    local move = axisVectors(e.h, e.t, e.r)[axis] * (anchor * (old - new))
    e.x, e.y, e.z, e[key] = e.x + move.x, e.y + move.y, e.z + move.z, new
end

local function centreOffset(e)
    local lo, hi = dims(e.model)
    local axes = axisVectors(e.h, e.t, e.r)
    return axes.x * ((lo.x + hi.x) / 2 * e.sx) + axes.y * ((lo.y + hi.y) / 2 * e.sy), lo.z
end

-- the whole prop bigger or smaller, staying on the same spot
local function resize(e, factor)
    local before, bottom = centreOffset(e)
    local oldZ = e.sz
    e.sx, e.sy, e.sz = clampScale(e.sx * factor), clampScale(e.sy * factor), clampScale(e.sz * factor)
    local after = centreOffset(e)
    e.x, e.y, e.z = e.x + before.x - after.x, e.y + before.y - after.y, e.z + bottom * (oldZ - e.sz)
end

local function edit(p, axis, side, rings)
    placing = true
    CreateThread(function()
        local id, obj = p.id, spawned[p.id]
        editingId = id
        local function copy()
            return { model = p.model, x = p.x, y = p.y, z = p.z, h = p.h, t = p.t or 0.0, r = p.r or 0.0, sx = p.sx or 1.0, sy = p.sy or 1.0, sz = p.sz or 1.0 }
        end
        local e, saved = copy(), false
        if rings then ringsOn(e) end
        while props[id] == p and DoesEntityExist(obj) do
            Wait(0)
            for _, k in ipairs({ 10, 11, 14, 15, 16, 17, 19, 20, 24, 25, 26, 27, 37, 38, 44, 45, 73, 140, 141, 142, 172, 173, 174, 175, 178, 213, 257, 23, 47, 58, 75 }) do
                DisableControlAction(0, k, true)
            end
            DisablePlayerFiring(PlayerId(), true)
            help('R: ring view  Drag off rings: look around~n~Scroll: stretch  Alt+Scroll: size~n~',
                'Arrows: move  PgUp/PgDn: up/down~n~',
                'Home: reset  C/Z/X: copy  Del: delete~n~Enter: save  Back: cancel')
            if IsDisabledControlJustPressed(0, 45) then -- R
                if view then ringsOff() else ringsOn(e) end
            end
            local fine = IsControlPressed(0, 21)
            local amount = fine and 0.02 or 0.2
            local wheel = 0
            if IsDisabledControlJustPressed(0, 15) then wheel = 1 elseif IsDisabledControlJustPressed(0, 14) then wheel = -1 end
            if wheel ~= 0 and (not view or IsDisabledControlPressed(0, 19)) then
                if IsDisabledControlPressed(0, 19) then resize(e, 1.0 + wheel * (fine and 0.01 or 0.05))
                else stretch(e, axis, side, wheel * amount) end
            end
            if not view and IsDisabledControlJustPressed(0, 24) then
                local other, a, s = pick()
                if other and other.id == id then axis, side = a, s end
            end
            local step = (fine and 0.15 or 1.0) * GetFrameTime()
            local forward, right = directions(view and view.yaw or GetGameplayCamRot(2).z)
            local move = vector3(0.0, 0.0, 0.0)
            if IsDisabledControlPressed(0, 172) then move = move + forward * step end
            if IsDisabledControlPressed(0, 173) then move = move - forward * step end
            if IsDisabledControlPressed(0, 175) then move = move + right * step end
            if IsDisabledControlPressed(0, 174) then move = move - right * step end
            if IsDisabledControlPressed(0, 10) then move = move + vector3(0.0, 0.0, step) end
            if IsDisabledControlPressed(0, 11) then move = move - vector3(0.0, 0.0, step) end
            e.x, e.y, e.z = e.x + move.x, e.y + move.y, e.z + move.z
            if IsDisabledControlJustPressed(0, 213) then e = copy() e.sx, e.sy, e.sz, e.t, e.r = 1.0, 1.0, 1.0, 0.0, 0.0 end

            if view then ringsUpdate(e) end
            applyTransform(obj, e.x, e.y, e.z, e.h, e.sx, e.sy, e.sz, e.t, e.r)
            if not view then highlight(e, axis, side) end

            if IsControlJustReleased(0, 191) then
                e.id = id
                TriggerServerEvent('kv_hqprops:save', e)
                -- keep the new shape on screen until the server answers
                p.x, p.y, p.z, p.h, p.t, p.sx, p.sy, p.sz, p.r = e.x, e.y, e.z, e.h, e.t, e.sx, e.sy, e.sz, e.r
                scaled[id] = isScaled(p) or nil
                saved = true
                break
            end
            if IsControlJustReleased(0, 177) then break end
            if IsDisabledControlJustPressed(0, 178) then TriggerServerEvent('kv_hqprops:delete', id) saved = true break end
            local copySide = IsDisabledControlJustPressed(0, 26) and 0 or IsDisabledControlJustPressed(0, 20) and -1
                or IsDisabledControlJustPressed(0, 73) and 1
            if copySide then
                applyTransform(obj, p.x, p.y, p.z, p.h, p.sx, p.sy, p.sz, p.t, p.r)
                editingId, placing = nil, false
                ringsOff()
                return clone(e, copySide) -- copies the shape you see now
            end
        end
        if not saved and DoesEntityExist(obj) then applyTransform(obj, p.x, p.y, p.z, p.h, p.sx, p.sy, p.sz, p.t, p.r) end
        editingId, placing = nil, false
        ringsOff()
    end)
end

-- aim a pistol at a placed prop, then left click to edit it
CreateThread(function()
    local pistols = GetHashKey('GROUP_PISTOL')
    while true do
        local wait = 300
        if canPlace and not placing and GetWeapontypeGroup(GetSelectedPedWeapon(PlayerPedId())) == pistols then
            wait = 0
            if IsPlayerFreeAiming(PlayerId()) then
                local p, axis, side = pick()
                if p then
                    DisablePlayerFiring(PlayerId(), true) -- no shots at the furniture
                    DisableControlAction(0, 24, true)
                    DisableControlAction(0, 45, true) -- no reload
                    highlight(p, axis, side)
                    help('Left click: edit  R: rotate~n~', p.model, '')
                    if IsDisabledControlJustPressed(0, 24) then edit(p, axis, side)
                    elseif IsDisabledControlJustPressed(0, 45) then edit(p, axis, side, true) end
                end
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
    ringsOff()
    SetNuiFocus(false, false)
end)
