-- In-game shape editor (/walls). Shapes are drawn every frame and saved on the server.
local items, cache = {}, setmetatable({}, { __mode = 'k' })
local editing, menuOpen = false, false
local sel, draft, modal, wallStart = nil, nil, nil, nil
local undo, pendingNew = {}, {}
-- invisible collision walls: shown only while being made, or when "Show collisions" is ticked
local colMode, colStart, showCols, colHeight, colReady = false, nil, false, 3.0, 0
local COL_COLOUR, COL_THICK = { 255, 214, 0 }, 0.2
local current = { s = 'wall', tex = 'brick', c = 1, solid = true, grid = true }
local COLOURS = { { 255, 255, 255 }, { 205, 205, 200 }, { 90, 100, 120 }, { 60, 90, 180 }, { 190, 70, 60 }, { 80, 150, 90 }, { 230, 200, 90 }, { 45, 45, 45 } }
local SHAPE_NAMES = { 'wall', 'floor', 'box', 'wedge', 'prism', 'pyramid', 'cylinder', 'cone', 'hexagon', 'octagon', 'sphere' }
local SIZES = { wall = { 3.0, 0.2, 3.0 }, floor = { 3.0, 3.0, 0.1 }, box = { 1.0, 1.0, 1.0 } }

-- ---------- shapes: unit meshes from -0.5 to 0.5 ----------
local V = vector3
local function ring(n, z, radius, turn)
    local t = {}
    for i = 1, n do
        local a = (i - 1) / n * math.pi * 2 + (turn or 0.0)
        t[i] = V(math.cos(a) * radius, math.sin(a) * radius, z)
    end
    return t
end

local function extrude(bottom, top)
    local faces, n = {}, #bottom
    for i = 1, n do
        local j = i % n + 1
        faces[#faces + 1] = { bottom[i], bottom[j], top[j], top[i] }
    end
    faces[#faces + 1] = bottom
    faces[#faces + 1] = top
    return faces
end

local function point(base, apex)
    local faces, n = {}, #base
    for i = 1, n do faces[#faces + 1] = { base[i], base[i % n + 1], apex } end
    faces[#faces + 1] = base
    return faces
end

local function square(z) return { V(-0.5, -0.5, z), V(0.5, -0.5, z), V(0.5, 0.5, z), V(-0.5, 0.5, z) } end

local function sphere()
    local faces, rows, cols = {}, 6, 10
    local function p(r, c)
        local a, b = r / rows * math.pi - math.pi / 2, c / cols * math.pi * 2
        return V(math.cos(a) * math.cos(b) * 0.5, math.cos(a) * math.sin(b) * 0.5, math.sin(a) * 0.5)
    end
    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            if r == 0 then faces[#faces + 1] = { p(0, 0), p(1, c + 1), p(1, c) }
            elseif r == rows - 1 then faces[#faces + 1] = { p(r, c), p(r, c + 1), p(rows, 0) }
            else faces[#faces + 1] = { p(r, c), p(r, c + 1), p(r + 1, c + 1), p(r + 1, c) } end
        end
    end
    return faces
end

local MESH = {
    box = extrude(square(-0.5), square(0.5)),
    wedge = (function()
        local a, b, c, d = V(-0.5, -0.5, -0.5), V(0.5, -0.5, -0.5), V(0.5, 0.5, -0.5), V(-0.5, 0.5, -0.5)
        local e, f = V(0.5, -0.5, 0.5), V(0.5, 0.5, 0.5)
        return { { a, b, c, d }, { b, c, f, e }, { a, b, e }, { d, c, f }, { a, d, f, e } }
    end)(),
    prism = extrude({ V(-0.5, -0.5, -0.5), V(0.5, -0.5, -0.5), V(0.0, 0.5, -0.5) },
        { V(-0.5, -0.5, 0.5), V(0.5, -0.5, 0.5), V(0.0, 0.5, 0.5) }),
    pyramid = point(square(-0.5), V(0.0, 0.0, 0.5)),
    cylinder = extrude(ring(14, -0.5, 0.5), ring(14, 0.5, 0.5)),
    cone = point(ring(14, -0.5, 0.5), V(0.0, 0.0, 0.5)),
    hexagon = extrude(ring(6, -0.5, 0.5), ring(6, 0.5, 0.5)),
    octagon = extrude(ring(8, -0.5, 0.5, math.pi / 8), ring(8, 0.5, 0.5, math.pi / 8)),
    sphere = sphere(),
}

local function cross(a, b) return V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

local function rotate(p, rx, ry, rz)
    local cx, sx = math.cos(math.rad(rx)), math.sin(math.rad(rx))
    local cy, sy = math.cos(math.rad(ry)), math.sin(math.rad(ry))
    local cz, sz = math.cos(math.rad(rz)), math.sin(math.rad(rz))
    local x, y, z = p.x, p.y * cx - p.z * sx, p.y * sx + p.z * cx
    x, z = x * cy + z * sy, -x * sy + z * cy
    return V(x * cz - y * sz, x * sz + y * cz, z)
end

-- world space faces, texture tiles and collision planes for one shape
local function build(it)
    local centre = V(it.x, it.y, it.z)
    local faces = {}
    for _, f in ipairs(MESH[it.s]) do
        local p = {}
        for i, v in ipairs(f) do p[i] = centre + rotate(V(v.x * it.sx, v.y * it.sy, v.z * it.sz), it.rx, it.ry, it.rz) end
        local n = cross(p[2] - p[1], p[3] - p[1])
        local len = #n
        if len > 0.000001 then
            n = n / len
            local mid = V(0.0, 0.0, 0.0)
            for _, q in ipairs(p) do mid = mid + q end
            mid = mid / #p
            if dot(n, mid - centre) < 0 then n = -n end
            local tris = {}
            if #p == 4 then -- split into tiles of about one metre so textures repeat
                local nu = math.min(6, math.max(1, math.floor(#(p[2] - p[1]) + 0.5)))
                local nv = math.min(6, math.max(1, math.floor(#(p[4] - p[1]) + 0.5)))
                local function at(u, v)
                    local a = p[1] + (p[2] - p[1]) * u
                    local b = p[4] + (p[3] - p[4]) * u
                    return a + (b - a) * v
                end
                for i = 0, nu - 1 do
                    for j = 0, nv - 1 do
                        local a, b = at(i / nu, j / nv), at((i + 1) / nu, j / nv)
                        local c, d = at((i + 1) / nu, (j + 1) / nv), at(i / nu, (j + 1) / nv)
                        tris[#tris + 1] = { a, b, c, 0, 1, 1, 1, 1, 0 }
                        tris[#tris + 1] = { a, c, d, 0, 1, 1, 0, 0, 0 }
                    end
                end
            else
                for i = 2, #p - 1 do tris[#tris + 1] = { p[1], p[i], p[i + 1], 0, 1, 1, 1, 0.5, 0 } end
            end
            local shade = 0.62 + 0.38 * math.max(0.0, dot(n, V(0.35, -0.5, 0.79)))
            faces[#faces + 1] = { n = n, d = dot(n, p[1]), mid = mid, tris = tris, shade = shade, pts = p }
        end
    end
    return { faces = faces, centre = centre, radius = #V(it.sx, it.sy, it.sz) / 2 }
end

-- ---------- physical collision: hidden props stop cars, NPCs, bullets and players ----------
local colModel        -- measured size of the prop in use
local solids, ours = {}, {} -- shape id -> { key, objects }, object -> true

CreateThread(function()
    for _, name in ipairs(Config.CollisionModels) do
        local hash = GetHashKey(name)
        if IsModelInCdimage(hash) then
            RequestModel(hash)
            local timeout = GetGameTimer() + 5000
            while not HasModelLoaded(hash) and GetGameTimer() < timeout do Wait(0) end
            if HasModelLoaded(hash) then
                local lo, hi = GetModelDimensions(hash)
                local dx, dy = hi.x - lo.x, hi.y - lo.y
                colModel = { hash = hash, long = math.max(dx, dy), depth = math.min(dx, dy), high = hi.z - lo.z,
                    turn = dy > dx and 90.0 or 0.0, mid = (lo + hi) / 2 } -- stays loaded while the resource runs
                cache = setmetatable({}, { __mode = 'k' })
                return
            end
        end
    end
    print('[kv_policehq] physical collisions are off or no model loaded: collisions only stop players on foot')
end)

-- a collision is always upright and as thick as its prop
local function shapeOf(it)
    if not (it.col and colModel) then return it end
    local s = {}
    for k, v in pairs(it) do s[k] = v end
    s.rx, s.ry, s.sy = 0.0, 0.0, colModel.depth
    return s
end

local function dropSolid(id)
    local s = solids[id]
    if not s then return end
    for _, obj in ipairs(s.objects) do
        ours[obj] = nil
        if DoesEntityExist(obj) then DeleteEntity(obj) end
    end
    solids[id] = nil
end

-- where each tile goes along one axis: spread evenly, overlapping so there are no gaps
local function spread(total, size)
    if total <= size then return { 0.0 } end
    local n = math.ceil(total / (size * 0.95))
    local t = {}
    for i = 0, n - 1 do t[#t + 1] = -(total - size) / 2 + (total - size) * i / math.max(n - 1, 1) end
    return t
end

local function makeSolid(it, key)
    local m, objects = colModel, {}
    local a = math.rad(it.rz)
    local yaw = it.rz + m.turn
    local b = math.rad(yaw)
    -- the prop's origin is not always its middle
    local ox = m.mid.x * math.cos(b) - m.mid.y * math.sin(b)
    local oy = m.mid.x * math.sin(b) + m.mid.y * math.cos(b)
    local rows = spread(it.sz, m.high)
    if it.sz <= m.high then rows = { (m.high - it.sz) / 2 } end -- low walls still sit on the floor
    for _, along in ipairs(spread(it.sx, m.long)) do
        for _, up in ipairs(rows) do
            local obj = CreateObjectNoOffset(m.hash, it.x + math.cos(a) * along - ox, it.y + math.sin(a) * along - oy,
                it.z + up - m.mid.z, false, false, false)
            if obj ~= 0 then
                SetEntityRotation(obj, 0.0, 0.0, yaw, 2, true)
                FreezeEntityPosition(obj, true)
                SetEntityCollision(obj, true, true)
                SetEntityVisible(obj, false, false)
                objects[#objects + 1] = obj
                ours[obj] = true
            end
        end
    end
    solids[it.id] = { key = key, objects = objects }
end

CreateThread(function()
    while true do
        if colModel then
            local me = GetEntityCoords(PlayerPedId())
            for id, it in pairs(items) do
                if it.col and #(me - V(it.x, it.y, it.z)) < 150.0 then
                    local key = ('%.3f %.3f %.3f %.2f %.3f %.3f'):format(it.x, it.y, it.z, it.rz, it.sx, it.sz)
                    local s = solids[id]
                    if not s or s.key ~= key or (s.objects[1] and not DoesEntityExist(s.objects[1])) then
                        dropSolid(id)
                        makeSolid(it, key)
                    end
                end
            end
            for id, _ in pairs(solids) do
                local it = items[id]
                if not it or not it.col or #(me - V(it.x, it.y, it.z)) > 160.0 then dropSolid(id) end
            end
        end
        Wait(250)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for id in pairs(solids) do dropSolid(id) end
end)

local function mesh(it)
    local c = cache[it]
    if not c then c = build(shapeOf(it)) cache[it] = c end
    return c
end

-- ---------- drawing ----------
local txdReady = {}
CreateThread(function()
    local txd = CreateRuntimeTxd('kv_build')
    for _, name in ipairs(Config.Textures) do
        if name ~= 'paint' and LoadResourceFile(GetCurrentResourceName(), 'textures/' .. name .. '.png') then
            CreateRuntimeTextureFromImage(txd, name, 'textures/' .. name .. '.png')
            txdReady[name] = true
        end
    end
end)

local function outline(m, col)
    for _, f in ipairs(m.faces) do
        for i, a in ipairs(f.pts) do
            local b = f.pts[i % #f.pts + 1]
            DrawLine(a.x, a.y, a.z, b.x, b.y, b.z, col[1], col[2], col[3], 255)
        end
    end
end

local function draw(it, m, cam, highlight, alpha)
    if it.col and not highlight then
        highlight, alpha = COL_COLOUR, 90
        outline(m, COL_COLOUR)
    end
    local col = highlight or COLOURS[it.c] or COLOURS[1]
    local textured = txdReady[it.tex] and not highlight
    for _, f in ipairs(m.faces) do
        if dot(f.n, cam - f.mid) > 0 then
            local r, g, b = math.floor(col[1] * f.shade), math.floor(col[2] * f.shade), math.floor(col[3] * f.shade)
            for _, t in ipairs(f.tris) do
                local p, q, s = t[1], t[2], t[3]
                if textured then
                    DrawSpritePoly(p.x, p.y, p.z, q.x, q.y, q.z, s.x, s.y, s.z, r, g, b, alpha or 255, 'kv_build', it.tex,
                        t[4], t[5], 1.0, t[6], t[7], 1.0, t[8], t[9], 1.0)
                    DrawSpritePoly(s.x, s.y, s.z, q.x, q.y, q.z, p.x, p.y, p.z, r, g, b, alpha or 255, 'kv_build', it.tex,
                        t[8], t[9], 1.0, t[6], t[7], 1.0, t[4], t[5], 1.0)
                else
                    DrawPoly(p.x, p.y, p.z, q.x, q.y, q.z, s.x, s.y, s.z, r, g, b, alpha or 255)
                    DrawPoly(s.x, s.y, s.z, q.x, q.y, q.z, p.x, p.y, p.z, r, g, b, alpha or 255)
                end
            end
        end
    end
end

-- push the player out sideways from solid shapes
local function collide(ped, m)
    local pos = GetEntityCoords(ped)
    if #(pos - m.centre) > m.radius + 2.0 then return end
    for _, h in ipairs({ -0.55, 0.0, 0.55 }) do
        local p = pos + V(0.0, 0.0, h)
        local best, normal = -1000.0, nil
        local side, sideNormal = -1000.0, nil
        for _, f in ipairs(m.faces) do
            local dist = dot(f.n, p) - f.d - 0.28
            if dist > best then best, normal = dist, f.n end
            if math.abs(f.n.z) < 0.7 and dist > side then side, sideNormal = dist, f.n end
        end
        if best < 0.0 and normal and sideNormal and math.abs(normal.z) < 0.7 then
            local flat = V(sideNormal.x, sideNormal.y, 0.0)
            local len = #flat
            if len > 0.1 then
                local to = pos + flat / len * math.min(-side / len, 0.6)
                SetEntityCoordsNoOffset(ped, to.x, to.y, to.z, true, true, true)
                return
            end
        end
    end
end

CreateThread(function()
    while true do
        local wait = 500
        local ped = PlayerPedId()
        local me, cam = GetEntityCoords(ped), GetGameplayCamCoord()
        for id, it in pairs(items) do
            if not (sel == id and draft) and #(me - V(it.x, it.y, it.z)) < 70.0 then
                wait = 0
                local m = mesh(it)
                if not it.col or (editing and showCols) then draw(it, m, cam) end
                if it.col then
                    if not colModel then collide(ped, m) end
                elseif it.solid and not editing then collide(ped, m) end
            end
        end
        Wait(wait)
    end
end)

-- ---------- network ----------
local function copy(t) local n = {} for k, v in pairs(t) do n[k] = v end n.ref = nil return n end

RegisterNetEvent('kv_walls:all', function(list) items = {} for _, w in ipairs(list) do items[w.id] = w end end)
RegisterNetEvent('kv_walls:set', function(w) if items[w.id] then cache[items[w.id]] = nil end items[w.id] = w end)
RegisterNetEvent('kv_walls:gone', function(id) if items[id] then cache[items[id]] = nil end items[id] = nil end)
RegisterNetEvent('kv_walls:saved', function(id, ref)
    if ref and pendingNew[ref] then pendingNew[ref].id = id pendingNew[ref] = nil end
end)
CreateThread(function() TriggerServerEvent('kv_walls:load') end)

local refs = 0
local function create(it)
    refs = refs + 1
    local entry = { id = nil }
    pendingNew[refs] = entry
    undo[#undo + 1] = { kind = 'new', entry = entry }
    local out = copy(it)
    out.id, out.ref = nil, refs
    TriggerServerEvent('kv_walls:save', out)
end

local function change(it)
    if not items[it.id] then return end
    undo[#undo + 1] = { kind = 'old', it = copy(items[it.id]) }
    TriggerServerEvent('kv_walls:save', it)
    items[it.id] = copy(it)
end

local function remove(id)
    if not items[id] then return end
    undo[#undo + 1] = { kind = 'old', it = copy(items[id]) }
    TriggerServerEvent('kv_walls:delete', id)
end

local function undoLast()
    local u = table.remove(undo)
    if not u then return end
    if u.kind == 'new' then
        if u.entry.id then TriggerServerEvent('kv_walls:delete', u.entry.id) end
    else
        TriggerServerEvent('kv_walls:save', u.it)
    end
end

-- ---------- aiming ----------
local function cameraRay()
    local r = GetGameplayCamRot(2)
    local x, z = math.rad(r.x), math.rad(r.z)
    return GetGameplayCamCoord(), V(-math.sin(z) * math.cos(x), math.cos(z) * math.cos(x), math.sin(x))
end

local function aim()
    local from, dir = cameraRay()
    local to = from + dir * 30.0
    local ray = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 + 16, PlayerPedId(), 4)
    local _, hit, pos = GetShapeTestResult(ray)
    local best = hit == 1 and #(pos - from) or 30.0
    local at = hit == 1 and pos or (from + dir * 6.0)
    local found
    for id, it in pairs(items) do
        local near, far = 0.0, best
        if it.col and not showCols then far = -1.0 end -- hidden ones cannot be picked by accident
        for _, f in ipairs(mesh(it).faces) do
            local speed, gap = dot(f.n, dir), f.d - dot(f.n, from)
            if math.abs(speed) < 0.00001 then
                if gap < 0 then near, far = 1.0, 0.0 end
            elseif speed < 0 then near = math.max(near, gap / speed)
            else far = math.min(far, gap / speed) end
        end
        if near <= far and near < best then best, found, at = near, id, from + dir * near end
    end
    return at, found
end

local function snap(v, step) return current.grid and math.floor(v / step + 0.5) * step or v end

-- ---------- menu ----------
local function sendState()
    local t = draft or current
    local cols = 0
    for _, it in pairs(items) do if it.col then cols = cols + 1 end end
    SendNUIMessage({ walls = 'state', showCols = showCols, cols = cols, isCol = draft and draft.col or false, shapes = SHAPE_NAMES, textures = Config.Textures, colours = COLOURS,
        shape = current.s, tex = t.tex, c = t.c, solid = t.solid,
        size = draft and { draft.sx, draft.sy, draft.sz } or false,
        rot = draft and { draft.rx, draft.ry, draft.rz } or false })
end

local function setMenu(open)
    menuOpen = open
    SetNuiFocus(open, open)
    if open then sendState() else SendNUIMessage({ walls = 'close' }) end
end

local function hud(data)
    SendNUIMessage({ walls = 'hud', data = data })
end

local function stopCollision()
    if colMode then hud(false) end
    colMode, colStart = false, nil
end

local function stopEditing()
    stopCollision()
    editing, sel, draft, modal, wallStart = false, nil, nil, nil, nil
    if menuOpen then setMenu(false) end
end

local function select_(id)
    sel = id
    draft = id and items[id] and copy(items[id]) or nil
end

local function touched() if draft then cache[draft] = nil end end

local function duplicate()
    if not draft then return end
    local c = copy(draft)
    c.id, c.x, c.y = nil, c.x + 0.5, c.y + 0.5
    create(c)
    select_(nil)
end

RegisterNUICallback('walls', function(body, cb)
    cb('ok')
    local a, v = body.a, body.v
    local t = draft or current
    local dirty = false
    if a == 'close' then setMenu(false) return
    elseif a == 'addCollision' then
        select_(nil)
        wallStart, colStart, colMode = nil, nil, true
        colReady = GetGameTimer() + 200
        setMenu(false)
        return
    elseif a == 'showCols' then
        showCols = v == true
        if not showCols and draft and draft.col then select_(nil) end
    elseif a == 'shape' then current.s = v wallStart = nil select_(nil)
    elseif a == 'tex' then t.tex, dirty = v, true current.tex = v
    elseif a == 'colour' then t.c, dirty = tonumber(v), true current.c = tonumber(v)
    elseif a == 'solid' then t.solid, dirty = v == true, true current.solid = v == true
    elseif a == 'size' and draft then
        local k = ({ 'sx', 'sy', 'sz' })[tonumber(body.i)]
        local n = tonumber(v)
        if k and n then draft[k], dirty = math.min(math.max(n, 0.02), 60.0), true end
    elseif a == 'rot' and draft then
        local k = ({ 'rx', 'ry', 'rz' })[tonumber(body.i)]
        local n = tonumber(v)
        if k and n then draft[k], dirty = n % 360.0, true end
    elseif a == 'duplicate' then duplicate()
    elseif a == 'delete' and draft then remove(sel) select_(nil)
    elseif a == 'undo' then select_(nil) undoLast()
    elseif a == 'exit' then stopEditing() return
    end
    if dirty and draft then touched() change(draft) end
    sendState()
end)

-- ---------- editor ----------
local BLOCKED = { 14, 15, 16, 17, 23, 24, 25, 26, 37, 44, 45, 47, 73, 74, 140, 141, 142, 199, 200, 246, 257, 263, 303 }
local function pressed(c) return IsDisabledControlJustPressed(0, c) or IsControlJustPressed(0, c) end
local function held(c) return IsDisabledControlPressed(0, c) or IsControlPressed(0, c) end

local function help(text)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, false, -1)
end

local function newShape(at)
    local size = SIZES[current.s] or { 1.0, 1.0, 1.0 }
    local name = (current.s == 'wall' or current.s == 'floor') and 'box' or current.s
    return { s = name, tex = current.tex, c = current.c, solid = current.solid and current.s ~= 'floor',
        x = at.x, y = at.y, z = at.z + size[3] / 2, rx = 0.0, ry = 0.0,
        rz = snap(GetGameplayCamRot(2).z, 15.0), sx = size[1], sy = size[2], sz = size[3] }
end

local function wallBetween(a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    local w = newShape(a)
    w.x, w.y = a.x + dx / 2, a.y + dy / 2
    w.sx = math.max(math.sqrt(dx * dx + dy * dy), 0.05)
    w.rz = math.deg(math.atan(dy, dx))
    return w
end

-- G move, R rotate, F scale: the mouse drives it while the camera stays still
local function transform()
    local m = modal
    m.dx = m.dx + GetDisabledControlNormal(0, 1)
    m.dy = m.dy + GetDisabledControlNormal(0, 2)
    if pressed(73) then m.axis = m.axis ~= 'x' and 'x' or nil end   -- X
    if pressed(246) then m.axis = m.axis ~= 'y' and 'y' or nil end  -- Y
    if pressed(20) then m.axis = m.axis ~= 'z' and 'z' or nil end   -- Z
    local from = m.from
    local fine = held(21) and 0.2 or 1.0
    if m.kind == 'move' then
        local h = math.rad(GetGameplayCamRot(2).z)
        local mx = (math.cos(h) * m.dx + math.sin(h) * m.dy) * 12.0 * fine
        local my = (math.sin(h) * m.dx - math.cos(h) * m.dy) * 12.0 * fine
        local mz = 0.0
        if m.axis == 'x' then mx, my = m.dx * 12.0 * fine, 0.0
        elseif m.axis == 'y' then mx, my = 0.0, -m.dy * 12.0 * fine
        elseif m.axis == 'z' then mx, my, mz = 0.0, 0.0, -m.dy * 8.0 * fine end
        draft.x, draft.y, draft.z = from.x + snap(mx, 0.25), from.y + snap(my, 0.25), from.z + snap(mz, 0.25)
    elseif m.kind == 'rotate' then
        local k = m.axis == 'x' and 'rx' or (m.axis == 'y' and 'ry' or 'rz')
        draft.rx, draft.ry, draft.rz = from.rx, from.ry, from.rz
        draft[k] = (from[k] + snap(m.dx * 360.0 * fine, 15.0)) % 360.0
    else
        local factor = math.max(0.05, 1.0 - m.dy * 3.0 * fine)
        for axis, k in pairs({ x = 'sx', y = 'sy', z = 'sz' }) do
            if not m.axis or m.axis == axis then
                draft[k] = math.min(60.0, math.max(0.05, snap(from[k] * factor, 0.1)))
            else
                draft[k] = from[k]
            end
        end
    end
    touched()
    help(('%s %s~n~Mouse to change   X / Y / Z: lock axis   Shift: fine~n~Click: confirm   Right click: cancel')
        :format(m.kind:upper(), m.axis and m.axis:upper() or ''))
    if pressed(24) or pressed(191) then
        modal = nil
        change(draft)
    elseif pressed(25) or pressed(177) then
        modal, draft = nil, copy(from)
    end
end

local function start(kind)
    modal = { kind = kind, dx = 0.0, dy = 0.0, from = copy(draft) }
end

-- drop a point to the floor, so a collision started by aiming at a wall still begins at the ground
local function floorUnder(p)
    local from = GetGameplayCamCoord()
    local back = from - p
    local q = p + back / math.max(#back, 0.001) * 0.1
    local top = q.z + 0.05
    for _ = 1, 12 do
        local ray = StartExpensiveSynchronousShapeTestLosProbe(q.x, q.y, top, q.x, q.y, q.z - 8.0, 1 + 16, PlayerPedId(), 4)
        local _, hit, pos, _, entity = GetShapeTestResult(ray)
        if hit ~= 1 then break end
        if not ours[entity] then return V(p.x, p.y, pos.z) end
        top = pos.z - 0.1 -- hit one of our collision props: carry on underneath it
    end
    return V(p.x, p.y, p.z)
end

local function collisionBetween(a, b)
    local w = wallBetween(a, b)
    w.s, w.col, w.solid, w.tex, w.c = 'box', true, true, 'paint', 1
    w.sy, w.sz, w.z = colModel and colModel.depth or COL_THICK, colHeight, a.z + colHeight / 2
    return w
end

local function collisionFrame()
    local at = aim() -- not snapped to the grid, so the end sits exactly where you aim
    local wheel = (pressed(15) and 1 or 0) - (pressed(14) and 1 or 0)
    colHeight = math.min(20.0, math.max(0.5, colHeight + wheel * 0.25))
    local length = 0.0
    if colStart then
        local preview = collisionBetween(colStart, at)
        length = preview.sx
        draw(preview, build(preview), GetGameplayCamCoord())
    else
        local base = floorUnder(at)
        DrawLine(base.x, base.y, base.z, base.x, base.y, base.z + colHeight, 255, 214, 0, 255)
    end
    DrawMarker(28, at.x, at.y, at.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.07, 0.07, 0.07, 255, 214, 0, 220, false, false, 2, false, nil, nil, false)
    hud({ started = colStart ~= nil, length = length, height = colHeight })

    if pressed(37) then stopCollision() setMenu(true) return end
    if pressed(25) or pressed(177) then
        if colStart then colStart = nil else stopCollision() setMenu(true) end
        return
    end
    if pressed(24) and GetGameTimer() > colReady then
        if not colStart then
            colStart = floorUnder(at)
        elseif length > 0.2 then
            create(collisionBetween(colStart, at))
            stopCollision()
        end
    end
end

local function editorFrame()
    for _, c in ipairs(BLOCKED) do DisableControlAction(0, c, true) end
    DisablePlayerFiring(PlayerId(), true)
    if menuOpen then
        if draft then draw(draft, mesh(draft), GetGameplayCamCoord()) end
        return
    end
    if draft and not items[sel] then select_(nil) end -- someone else deleted it
    if modal then
        DisableControlAction(0, 1, true)
        DisableControlAction(0, 2, true)
        transform()
        if draft then draw(draft, mesh(draft), GetGameplayCamCoord()) end
        return
    end

    local at, over = aim()
    at = V(snap(at.x, 0.25), snap(at.y, 0.25), at.z)
    DrawRect(0.5, 0.5, 0.003, 0.005, 255, 255, 255, 220)
    if colMode then collisionFrame() return end
    if draft then
        draw(draft, mesh(draft), GetGameplayCamCoord())
        local pulse = (GetGameTimer() // 400) % 2 == 0
        if pulse then draw(draft, mesh(draft), GetGameplayCamCoord(), { 255, 160, 30 }, 70) end
    end

    local wheel = (pressed(15) and 1 or 0) - (pressed(14) and 1 or 0)
    if pressed(37) then setMenu(true) return end                         -- Tab
    if pressed(303) then select_(nil) undoLast() return end              -- U
    if pressed(47) and not draft then current.grid = not current.grid end
    if draft then
        if pressed(47) then start('move')                                -- G
        elseif pressed(45) then start('rotate')                          -- R
        elseif pressed(23) then start('scale')                           -- F
        elseif pressed(26) then duplicate()                              -- C
        elseif pressed(178) then remove(sel) select_(nil)                -- Delete
        elseif pressed(24) then select_(over)
        elseif pressed(177) or pressed(25) then select_(nil)
        elseif wheel ~= 0 then
            draft.sz = math.min(60.0, math.max(0.05, draft.sz + wheel * 0.25))
            draft.z = draft.z + wheel * 0.125
            touched()
            change(draft)
        end
        help('G: move   R: rotate   F: scale   C: copy~n~Delete: remove   Scroll: height   U: undo~n~Tab: textures and shapes   Right click: deselect')
        return
    end

    if current.s == 'wall' and wallStart then
        local preview = wallBetween(wallStart, at)
        draw(preview, build(preview), GetGameplayCamCoord(), { 80, 200, 120 }, 140)
        help(('Wall length %.2f~n~Click: place (next wall starts here)~n~Right click: stop'):format(preview.sx))
        if pressed(24) and preview.sx > 0.2 then
            create(preview)
            wallStart = V(at.x, at.y, wallStart.z)
        elseif pressed(25) or pressed(177) then
            wallStart = nil
        end
        return
    end

    help(('Shape: %s   Texture: %s~n~Tab: menu   Click: add shape   E: select~n~U: undo   G: grid %s   Backspace: exit')
        :format(current.s, current.tex, current.grid and 'on' or 'off'))
    if pressed(38) and over then select_(over)
    elseif pressed(24) then
        if current.s == 'wall' then wallStart = at else create(newShape(at)) end
    elseif pressed(177) then stopEditing() end
end

RegisterNetEvent('kv_walls:edit', function()
    if editing then stopEditing() return end
    editing = true
    setMenu(true) -- open the menu straight away
    CreateThread(function()
        while editing do
            editorFrame()
            Wait(0)
        end
    end)
end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() and menuOpen then SetNuiFocus(false, false) end
end)
