-- The crate layout of the warehouse lives here (saved in crates.json) and is edited by admins with /recycleadmin.
-- Everything an admin asks for is checked again on the server and then sent to every player.
local KV = Bridge.Core()   -- kv-core or QBCore, see bridge/shared.lua

local RES, FILE = GetCurrentResourceName(), 'crates.json'
local CFG = Config.Interior.crates
local crates, nextId = {}, 1
local areas, nextAreaId = RecycleAreas, 1     -- collection points (same table main.lua reads; edited in place)
local walkway = { nodes = {}, links = {}, nextId = 1 }   -- the path the admin draws for the test player
local dirty = false      -- edits made in game that are not in crates.json yet (the Save buttons writes them)

local function isAdmin(src)
    return Bridge.HasPermission(src, (Config.Admin and Config.Admin.Permission) or 'admin')
end

local function say(src, text, t) Bridge.Notify(src, text, t or 'info') end
local function r2(n) return math.floor(n * 100 + 0.5) / 100 end

local function validModel(m)
    for _, st in ipairs(CFG.models) do
        if st.model == m then return true end
    end
    return false
end

local function setAreas(list, nxt)
    for k in pairs(areas) do areas[k] = nil end
    for _, a in ipairs(list) do
        local x, y, z, id = tonumber(a.x), tonumber(a.y), tonumber(a.z), tonumber(a.id)
        if x and y and z and id then areas[#areas + 1] = { id = id, x = x, y = y, z = z } end
    end
    local top = 0
    for _, a in ipairs(areas) do top = math.max(top, a.id) end
    nextAreaId = math.max(tonumber(nxt) or 1, top + 1)
end

local function seedAreas()
    local list = {}
    for i, a in ipairs(Config.Interior.areas) do list[i] = { id = i, x = a.x, y = a.y, z = a.z } end
    setAreas(list, #list + 1)
end

local WALK_FILE = 'walkway.json'   -- the test player walkway has its own file and saves itself on every change (no Save button needed)

local function cleanWalkway(t)
    local w = { nodes = {}, links = {}, nextId = 1 }
    for _, n in ipairs(t.nodes or {}) do
        if tonumber(n.id) and tonumber(n.x) and tonumber(n.y) and tonumber(n.z) then
            w.nodes[#w.nodes + 1] = { id = tonumber(n.id), x = tonumber(n.x), y = tonumber(n.y), z = tonumber(n.z) }
            w.nextId = math.max(w.nextId, tonumber(n.id) + 1)
        end
    end
    for _, l in ipairs(t.links or {}) do
        if tonumber(l[1]) and tonumber(l[2]) then w.links[#w.links + 1] = { tonumber(l[1]), tonumber(l[2]) } end
    end
    return w
end

local walkSaveQueued = false
local function saveWalkway()
    if walkSaveQueued then return end
    walkSaveQueued = true
    SetTimeout(1000, function()      -- several points in a row are written once
        walkSaveQueued = false
        SaveResourceFile(RES, WALK_FILE, json.encode(walkway), -1)
    end)
end

local function save()
    SaveResourceFile(RES, FILE, json.encode({ next = nextId, crates = crates, areas = areas, nextArea = nextAreaId }), -1)
end

local function load()
    local raw = LoadResourceFile(RES, FILE)
    if raw and raw ~= '' then
        local ok, d = pcall(json.decode, raw)
        if ok and type(d) == 'table' and type(d.crates) == 'table' then
            crates, nextId = d.crates, tonumber(d.next) or (#d.crates + 1)
            if type(d.areas) == 'table' and #d.areas > 0 then setAreas(d.areas, d.nextArea) else seedAreas() end
            if type(d.walkway) == 'table' then walkway = cleanWalkway(d.walkway) end   -- older saves kept it in here
            return
        end
    end
    crates, nextId = {}, 1      -- first start: an empty warehouse, you place every crate yourself
    seedAreas()
    save()
end
load()
do   -- the walkway file wins over whatever an older crates.json still holds
    local raw = LoadResourceFile(RES, WALK_FILE)
    if raw and raw ~= '' then
        local ok, d = pcall(json.decode, raw)
        if ok and type(d) == 'table' then walkway = cleanWalkway(d) end
    elseif #walkway.nodes > 0 then
        saveWalkway()      -- first start after this update: move the old walkway into its own file
    end
end

-- only players inside a warehouse need the layout (everybody else fetches it with the callbacks when they walk in)
local function broadcast()
    for _, src in ipairs(RecycleInsideList()) do
        TriggerClientEvent('kv-recycle:client:crates', src, crates, dirty, areas)
    end
end

local function commit(src, msg)
    dirty = true     -- live for everyone now, written to crates.json only when an admin presses a Save button
    broadcast()
    if msg then say(src, msg, 'success') end
end

local function find(id)
    id = tonumber(id)
    for _, c in ipairs(crates) do
        if c.id == id then return c end
    end
end

KV.Functions.CreateCallback('kv-recycle:getCrates', function(src, cb) cb(true, crates) end)
KV.Functions.CreateCallback('kv-recycle:getAreas', function(src, cb) cb(true, areas) end)
KV.Functions.CreateCallback('kv-recycle:isAdmin', function(src, cb) cb(isAdmin(src)) end)

RegisterNetEvent('kv-recycle:admin:add', function(d)
    local src = source
    if not isAdmin(src) or type(d) ~= 'table' then return end
    local x, y, z, h = tonumber(d.x), tonumber(d.y), tonumber(d.z), tonumber(d.h) or 0.0
    if not (x and y and z) then return end
    if not validModel(d.model) then return say(src, 'Unknown crate style.', 'error') end
    if #crates >= ((Config.Admin and Config.Admin.MaxCrates) or 300) then return say(src, 'Crate limit reached.', 'error') end

    local pos = GetEntityCoords(GetPlayerPed(src))
    if #(pos - vec3(Config.Interior.exit.x, Config.Interior.exit.y, Config.Interior.exit.z)) > 120.0 then
        return say(src, 'You can only place crates inside the warehouse.', 'error')
    end
    if #(pos - vec3(x, y, z)) > 8.0 then return end    -- the crate goes where the admin is standing

    local stack = math.max(1, math.min(4, math.floor(tonumber(d.stack) or 1)))
    crates[#crates + 1] = { id = nextId, model = d.model, x = r2(x), y = r2(y), z = r2(z), h = r2(h), stack = stack }
    nextId = nextId + 1
    commit(src, 'Crate added.')
end)

RegisterNetEvent('kv-recycle:admin:remove', function(id)
    local src = source
    if not isAdmin(src) then return end
    local c = find(id)
    if not c then return end
    for i, v in ipairs(crates) do
        if v == c then table.remove(crates, i) break end
    end
    commit(src, 'Crate removed.')
end)

RegisterNetEvent('kv-recycle:admin:setModel', function(id, model)
    local src = source
    if not isAdmin(src) then return end
    local c = find(id)
    if not c or not validModel(model) then return end
    c.model = model
    commit(src, 'Style changed.')
end)

RegisterNetEvent('kv-recycle:admin:setStack', function(id, n)
    local src = source
    if not isAdmin(src) then return end
    local c = find(id)
    if not c then return end
    c.stack = math.max(1, math.min(4, math.floor(tonumber(n) or 1)))
    commit(src)
end)

RegisterNetEvent('kv-recycle:admin:setAllModel', function(model)
    local src = source
    if not isAdmin(src) or not validModel(model) then return end
    for _, c in ipairs(crates) do c.model = model end
    commit(src, ('All %d crates changed.'):format(#crates))
end)

RegisterNetEvent('kv-recycle:admin:purge', function()
    local src = source
    if not isAdmin(src) then return end
    local n = #crates
    crates, nextId = {}, 1
    commit(src, ('Purged %d crates.'):format(n))
end)

KV.Functions.CreateCallback('kv-recycle:getSettings', function(src, cb) cb(true, { rep = RecycleSettings.rep, limit = RecycleLimitOn(), dirty = dirty }) end)

RegisterNetEvent('kv-recycle:admin:setLimit', function(enabled)
    local src = source
    if not isAdmin(src) then return end
    RecycleSettings.limit = enabled and true or false
    RecycleSettingsSave()
    for _, target in ipairs(RecycleInsideList()) do
        TriggerClientEvent('kv-recycle:client:settings', target, { limit = RecycleLimitOn() })
    end
    local cfg = Config.CrateLimit or {}
    say(src, RecycleLimitOn()
        and ('Crate limit enabled: %d crates, then a %d minute break.'):format(tonumber(cfg.max) or 200, tonumber(cfg.cooldownMinutes) or 30)
        or 'Crate limit disabled: players can work without a break.', 'success')
end)

RegisterNetEvent('kv-recycle:admin:setRep', function(enabled)
    local src = source
    if not isAdmin(src) then return end
    RecycleSettings.rep = enabled and true or false
    RecycleSettingsSave()
    for _, target in ipairs(RecycleInsideList()) do
        TriggerClientEvent('kv-recycle:client:settings', target, { rep = RecycleSettings.rep })
    end
    say(src, RecycleSettings.rep and 'Rep system enabled.' or 'Rep system disabled: every center is open and no rep is gained.', 'success')
end)

RegisterNetEvent('kv-recycle:admin:save', function()
    local src = source
    if not isAdmin(src) then return end
    save()
    dirty = false
    broadcast()
    say(src, ('Saved %d crates and %d collection points.'):format(#crates, #areas), 'success')
end)

-- ---------------------------------------------------------------------------
-- collection points (where the piles are sorted): edited in the panel, saved with the Save button
-- ---------------------------------------------------------------------------
local function adminPos(src)
    local pos = GetEntityCoords(GetPlayerPed(src))
    if #(pos - vec3(Config.Interior.exit.x, Config.Interior.exit.y, Config.Interior.exit.z)) > 120.0 then
        say(src, 'You can only edit collection points inside the warehouse.', 'error')
        return nil
    end
    return pos
end

local function findArea(id)
    id = tonumber(id)
    for i, a in ipairs(areas) do
        if a.id == id then return a, i end
    end
end

RegisterNetEvent('kv-recycle:admin:pointAdd', function()
    local src = source
    if not isAdmin(src) then return end
    local pos = adminPos(src)
    if not pos then return end
    if #areas >= ((Config.Admin and Config.Admin.MaxPoints) or 300) then return say(src, 'Collection point limit reached.', 'error') end
    areas[#areas + 1] = { id = nextAreaId, x = r2(pos.x), y = r2(pos.y), z = r2(pos.z) }
    nextAreaId = nextAreaId + 1
    commit(src, 'Collection point added.')
end)

RegisterNetEvent('kv-recycle:admin:pointMove', function(id)
    local src = source
    if not isAdmin(src) then return end
    local a = findArea(id)
    if not a then return end
    local pos = adminPos(src)
    if not pos then return end
    a.x, a.y, a.z = r2(pos.x), r2(pos.y), r2(pos.z)
    commit(src, 'Collection point moved here.')
end)

RegisterNetEvent('kv-recycle:admin:pointRemove', function(id)
    local src = source
    if not isAdmin(src) then return end
    local a, i = findArea(id)
    if not a then return end
    if #areas <= 1 then return say(src, 'You need at least one collection point.', 'error') end
    table.remove(areas, i)
    commit(src, 'Collection point removed.')
    if RecycleOnAreasChanged then RecycleOnAreasChanged() end
end)

-- ---------------------------------------------------------------------------
-- walkway for the admin test player: points on the floor joined by lines, drawn by walking (see the client). Live for the admin
-- right away, written to crates.json by the Save button like the crates and piles.
-- ---------------------------------------------------------------------------
AddEventHandler('onResourceStop', function(res)   -- a change made in the last second still gets written
    if res == RES and walkSaveQueued then SaveResourceFile(RES, WALK_FILE, json.encode(walkway), -1) end
end)

local function wayFind(id)
    id = tonumber(id)
    for i, n in ipairs(walkway.nodes) do
        if n.id == id then return n, i end
    end
end

local function wayLinked(a, b)
    for _, l in ipairs(walkway.links) do
        if (l[1] == a and l[2] == b) or (l[1] == b and l[2] == a) then return true, l end
    end
    return false
end

local function wayPush(src, newId)
    saveWalkway()
    TriggerClientEvent('kv-recycle:client:walkway', src, walkway, dirty, newId)
end

KV.Functions.CreateCallback('kv-recycle:getWalkway', function(src, cb) cb(true, walkway) end)

RegisterNetEvent('kv-recycle:admin:wayNode', function(x, y, z, linkTo)
    local src = source
    if not isAdmin(src) then return end
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not (x and y and z) then return end
    local pos = adminPos(src)
    if not pos then return end
    if #(pos - vec3(x, y, z)) > 8.0 then return end
    if #walkway.nodes >= ((Config.Admin and Config.Admin.MaxWalkNodes) or 800) then return say(src, 'Walkway point limit reached.', 'error') end
    local id = walkway.nextId
    walkway.nextId = id + 1
    walkway.nodes[#walkway.nodes + 1] = { id = id, x = r2(x), y = r2(y), z = r2(z) }
    if linkTo and wayFind(linkTo) then walkway.links[#walkway.links + 1] = { tonumber(linkTo), id } end
    wayPush(src, id)
end)

RegisterNetEvent('kv-recycle:admin:wayLink', function(a, b)
    local src = source
    if not isAdmin(src) then return end
    a, b = tonumber(a), tonumber(b)
    if not (a and b) or a == b or not wayFind(a) or not wayFind(b) or wayLinked(a, b) then return end
    walkway.links[#walkway.links + 1] = { a, b }
    wayPush(src)
end)

RegisterNetEvent('kv-recycle:admin:wayUnlink', function(a, b)
    local src = source
    if not isAdmin(src) then return end
    local has, l = wayLinked(tonumber(a), tonumber(b))
    if not has then return end
    for i, v in ipairs(walkway.links) do
        if v == l then table.remove(walkway.links, i) break end
    end
    wayPush(src)
end)

RegisterNetEvent('kv-recycle:admin:wayUndo', function(id)
    local src = source
    if not isAdmin(src) then return end
    local n, i = wayFind(id)
    if not n then return end
    table.remove(walkway.nodes, i)
    for j = #walkway.links, 1, -1 do
        local l = walkway.links[j]
        if l[1] == n.id or l[2] == n.id then table.remove(walkway.links, j) end
    end
    wayPush(src)
end)

RegisterNetEvent('kv-recycle:admin:wayClear', function()
    local src = source
    if not isAdmin(src) then return end
    walkway = { nodes = {}, links = {}, nextId = 1 }
    wayPush(src)
    say(src, 'Walkway cleared.', 'success')
end)
