local KV = exports['kv-core']:GetCoreObject()
local RES  = GetCurrentResourceName()
local FILE = 'positions.json'

-- item name -> { pos = {x,y,z}, rot = {x,y,z} }   (admin-saved positions, persisted to positions.json)
local overrides = {}

local allowed = {}
for _, e in ipairs(Config.Weapons) do allowed[e.item] = true end

-- ---------------------------------------------------------------------------
-- Validation: the client is never trusted, even for admins
-- ---------------------------------------------------------------------------
local function num(v, limit)
    v = tonumber(v)
    if not v or v ~= v or math.abs(v) > limit then return nil end
    return math.floor(v * 10000 + 0.5) / 10000
end

local function clean(pos, rot)
    if type(pos) ~= 'table' or type(rot) ~= 'table' then return nil end
    local out = { pos = {}, rot = {} }
    for _, k in ipairs({ 'x', 'y', 'z' }) do
        out.pos[k] = num(pos[k], 2.0)      -- metres from the bone
        out.rot[k] = num(rot[k], 720.0)    -- degrees
        if out.pos[k] == nil or out.rot[k] == nil then return nil end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- Persistence
-- ---------------------------------------------------------------------------
local function persist()
    local ok = SaveResourceFile(RES, FILE, json.encode(overrides, { indent = true }), -1)
    if ok == false then
        print(('^1[kv-sling] could not write %s (is the resource zipped or read-only?)^7'):format(FILE))
    end
end

local function load()
    local raw = LoadResourceFile(RES, FILE)
    if not raw or raw == '' then return end
    local ok, data = pcall(json.decode, raw)
    if not ok or type(data) ~= 'table' then
        return print(('^1[kv-sling] %s is not valid JSON, ignoring it^7'):format(FILE))
    end
    for item, o in pairs(data) do
        local c = allowed[item] and type(o) == 'table' and clean(o.pos, o.rot)
        if c then overrides[item] = c end
    end
end

load()

local function broadcast()
    TriggerClientEvent('kv-sling:client:positions', -1, overrides)
end

-- ---------------------------------------------------------------------------
-- Permission
-- ---------------------------------------------------------------------------
local function isAdmin(src)
    local ok, res = pcall(function() return KV.Functions.HasPermission(src, Config.EditPermission) end)
    return ok and res and true or false
end

local function tell(src, msg, kind)
    TriggerClientEvent('kv-sling:client:notify', src, msg, kind or 'info')
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
RegisterNetEvent('kv-sling:server:requestPositions', function()
    TriggerClientEvent('kv-sling:client:positions', source, overrides)
end)

-- /slingedit: only admins get the editor
RegisterNetEvent('kv-sling:server:canEdit', function(slot)
    local src = source
    local admin = isAdmin(src)
    if not admin then
        return tell(src, 'You need ' .. Config.EditPermission .. ' permission (ace kv.' .. Config.EditPermission .. ').', 'error')
    end
    TriggerClientEvent('kv-sling:client:startEdit', src, slot)
end)

RegisterNetEvent('kv-sling:server:save', function(item, pos, rot)
    local src = source
    if not isAdmin(src) then return end
    if type(item) ~= 'string' or not allowed[item] then return end
    local c = clean(pos, rot)
    if not c then return tell(src, 'Those values were rejected.', 'error') end

    overrides[item] = c
    persist()
    broadcast()
    tell(src, ('Saved position for %s.'):format(item), 'success')
end)

-- /slingreset <item|all>: go back to the defaults in config.lua
RegisterNetEvent('kv-sling:server:reset', function(item)
    local src = source
    if not isAdmin(src) then return end
    if item == 'all' then
        overrides = {}
    elseif type(item) == 'string' and overrides[item] then
        overrides[item] = nil
    else
        return tell(src, 'Nothing saved for that item.', 'error')
    end
    persist()
    broadcast()
    tell(src, 'Reset to config defaults.', 'success')
end)

local saved = 0
for _ in pairs(overrides) do saved = saved + 1 end
print(('[kv-sling] server script loaded, %d saved weapon position(s)'):format(saved))
