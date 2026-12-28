local FILE = 'placed_props.json'
local resource = GetCurrentResourceName()
local props, nextId = {}, 1

-- The server's KVP store is kept outside the resource folder, so props survive restarts and
-- replacing the folder with a new build. placed_props.json is kept as a backup copy.
local KEY = 'placed_props'
local raw = GetResourceKvpString(KEY) or LoadResourceFile(resource, FILE)
if raw and raw ~= '' then
    local ok, list = pcall(json.decode, raw)
    if ok and type(list) == 'table' then
        for _, p in ipairs(list) do
            props[p.id] = p
            nextId = math.max(nextId, p.id + 1)
        end
    else
        -- keep the unreadable file so the next save does not destroy it
        SaveResourceFile(resource, FILE .. '.broken', raw, -1)
        print('[kv_policehq] could not read placed_props.json, a copy was saved as placed_props.json.broken')
    end
end

local function list()
    local t = {}
    for _, p in pairs(props) do t[#t + 1] = p end
    table.sort(t, function(a, b) return a.id < b.id end)
    return t
end

local function save()
    local t = list()
    local text = #t > 0 and json.encode(t) or '[]'
    SetResourceKvp(KEY, text)
    if not SaveResourceFile(resource, FILE, text, -1) then
        print('[kv_policehq] could not write the backup placed_props.json')
    end
end

-- move props saved by an older version into the KVP store
if next(props) then save() end

local function allowed(src) return IsPlayerAceAllowed(src, Config.Permission) end

RegisterNetEvent('kv_props:load', function()
    TriggerClientEvent('kv_props:all', source, list())
end)

RegisterNetEvent('kv_props:request', function()
    local src = source
    if allowed(src) then TriggerClientEvent('kv_props:open', src)
    else print(('[kv_policehq] %s tried to open the prop placer without permission'):format(GetPlayerName(src))) end
end)

RegisterNetEvent('kv_props:save', function(p)
    if not allowed(source) or type(p) ~= 'table' or type(p.model) ~= 'string' or #p.model > 64 then return end
    for _, k in ipairs({ 'x', 'y', 'z', 'rx', 'ry', 'rz' }) do
        if type(p[k]) ~= 'number' then return end
    end
    local id = p.id
    if not (id and props[id]) then
        id = nextId
        nextId = nextId + 1
    end
    props[id] = { id = id, model = p.model, x = p.x, y = p.y, z = p.z, rx = p.rx, ry = p.ry, rz = p.rz }
    save()
    TriggerClientEvent('kv_props:set', -1, props[id])
end)

RegisterNetEvent('kv_props:delete', function(id)
    if not allowed(source) or not props[id] then return end
    props[id] = nil
    save()
    TriggerClientEvent('kv_props:gone', -1, id)
end)
