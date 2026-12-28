local KEY = 'placed_walls'
local SHAPES = { box = true, wedge = true, prism = true, pyramid = true, cylinder = true, cone = true, hexagon = true, octagon = true, sphere = true }
local items, nextId = {}, 1

-- walls saved by the first wall editor (start and end point) become box shapes
local function upgrade(w)
    if w.s then return w end
    local dx, dy = w.ex - w.x, w.ey - w.y
    return { id = w.id, s = 'box', tex = 'paint', c = ({ 2, 3, 4, 5, 8, 7 })[w.c] or 2, solid = true,
        x = (w.x + w.ex) / 2, y = (w.y + w.ey) / 2, z = w.z + w.h / 2,
        rx = 0.0, ry = 0.0, rz = math.deg(math.atan(dy, dx)),
        sx = math.max(math.sqrt(dx * dx + dy * dy), 0.05), sy = w.t, sz = w.h }
end

local raw = GetResourceKvpString(KEY)
if raw then
    for _, w in ipairs(json.decode(raw) or {}) do
        items[w.id] = upgrade(w)
        nextId = math.max(nextId, w.id + 1)
    end
end

local function list()
    local t = {}
    for _, w in pairs(items) do t[#t + 1] = w end
    return t
end

local function save()
    local t = list()
    SetResourceKvp(KEY, #t > 0 and json.encode(t) or '[]')
end

local function allowed(src) return IsPlayerAceAllowed(src, Config.Permission) end
local function known(tex)
    for _, t in ipairs(Config.Textures) do if t == tex then return true end end
    return false
end

RegisterNetEvent('kv_walls:load', function() TriggerClientEvent('kv_walls:all', source, list()) end)

RegisterCommand(Config.WallCommand, function(src)
    if src > 0 and allowed(src) then TriggerClientEvent('kv_walls:edit', src) end
end, false)

RegisterNetEvent('kv_walls:save', function(w)
    local src = source
    if not allowed(src) or type(w) ~= 'table' or not SHAPES[w.s] or not known(w.tex) then return end
    local clean = { s = w.s, tex = w.tex, solid = w.solid == true, col = w.col == true or nil }
    for _, k in ipairs({ 'x', 'y', 'z', 'rx', 'ry', 'rz', 'sx', 'sy', 'sz', 'c' }) do
        local v = w[k]
        if type(v) ~= 'number' or v ~= v or math.abs(v) > 100000 then return end
        clean[k] = v
    end
    for _, k in ipairs({ 'sx', 'sy', 'sz' }) do clean[k] = math.min(math.max(clean[k], 0.02), 60.0) end
    local id = type(w.id) == 'number' and math.tointeger(w.id) or nil
    if not (id and id >= 1 and id < nextId) then -- new shape (an old id is allowed so undo can restore it)
        if #list() >= Config.MaxShapes then return end
        id = nextId
        nextId = nextId + 1
    end
    clean.id = id
    items[id] = clean
    save()
    TriggerClientEvent('kv_walls:set', -1, clean)
    TriggerClientEvent('kv_walls:saved', src, id, w.ref)
end)

RegisterNetEvent('kv_walls:delete', function(id)
    if not allowed(source) or not items[id] then return end
    items[id] = nil
    save()
    TriggerClientEvent('kv_walls:gone', -1, id)
end)
