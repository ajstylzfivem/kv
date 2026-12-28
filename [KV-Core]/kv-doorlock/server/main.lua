-- kv-doorlock (server): door list, lock state, access checks, admin manager
local KV = exports['kv-core']:GetCoreObject()

local doors = {}        -- doors[id] = door
local categories = {}   -- ordered list of category names
local timers = {}       -- [id] = generation of the running auto-lock timer
local lastUse = {}      -- [src] = game timer
local ready = false

local TYPES = { single = true, double = true, sliding = true, garage = true }

local function notify(src, text, kind) KV.Functions.Notify(src, text, kind or 'info', 4000) end

local function isAdmin(src)
    if src == 0 then return true end
    if IsPlayerAceAllowed(src, Config.Admin.Ace) then return true end
    for _, g in ipairs(Config.Admin.Groups or {}) do
        local ok, res = pcall(function() return KV.Functions.HasPermission(src, g) end)
        if ok and res then return true end
    end
    return false
end

-- ---------------------------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------------------------
local function str(v, max)
    return (tostring(v or ''):gsub('%c', ''):gsub('^%s+', ''):gsub('%s+$', '')):sub(1, max)
end

local function num(v, def, min, max)
    v = tonumber(v)
    if not v or v ~= v then return def end
    return math.max(min, math.min(max, v))
end

local function ensureCategory(name)
    for _, c in ipairs(categories) do if c == name then return end end
    categories[#categories + 1] = name
    MySQL.query('INSERT IGNORE INTO kv_doorlock_categories (name, sort) VALUES (?, ?)', { name, #categories })
end

local function list()
    local out = {}
    for _, d in pairs(doors) do out[#out + 1] = d end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function broadcast()
    TriggerClientEvent('kv-doorlock:client:sync', -1, list(), categories)
end

-- turns what the manager sent into a safe door, or nil + the reason
local function clean(d)
    if type(d) ~= 'table' then return nil, 'Bad data.' end
    local name = str(d.name, 64)
    if name == '' then return nil, 'Give the door a name.' end
    local category = str(d.category, 48)
    if category == '' then category = Config.DefaultCategory end
    local dtype = TYPES[d.type] and d.type or 'single'
    local need = dtype == 'double' and 2 or 1

    local objs = {}
    for _, e in ipairs(type(d.doors) == 'table' and d.doors or {}) do
        if #objs < need and type(e) == 'table' and tonumber(e.model) and tonumber(e.x) and tonumber(e.y) and tonumber(e.z) then
            objs[#objs + 1] = { model = math.floor(tonumber(e.model)), x = tonumber(e.x) + 0.0, y = tonumber(e.y) + 0.0,
                                z = tonumber(e.z) + 0.0, h = tonumber(e.h) or 0.0 }
        end
    end
    if #objs < need then return nil, ('Pick %d door object%s first.'):format(need, need > 1 and 's' or '') end

    local jobs, items, cids = {}, {}, {}
    for _, j in ipairs(type(d.jobs) == 'table' and d.jobs or {}) do
        if type(j) == 'table' and #jobs < 20 then
            local jn = str(j.name, 40):lower()
            if jn ~= '' then jobs[#jobs + 1] = { name = jn, grade = math.floor(num(j.grade, 0, 0, 99)) } end
        end
    end
    for _, i in ipairs(type(d.items) == 'table' and d.items or {}) do
        local n = str(i, 60)
        if n ~= '' and #items < 10 then items[#items + 1] = n end
    end
    for _, c in ipairs(type(d.cids) == 'table' and d.cids or {}) do
        local n = str(c, 20)
        if n ~= '' and #cids < 30 then cids[#cids + 1] = n end
    end

    return {
        name = name, category = category, type = dtype, doors = objs,
        distance = num(d.distance, Config.DefaultDistance, 0.5, 15.0),
        autolock = math.floor(num(d.autolock, 0, 0, 3600)),
        jobs = jobs, items = items, cids = cids,
        sound = d.sound == 'fob' and 'fob' or 'click',
        locked = d.locked ~= false,
    }
end

local function payload(door)
    return json.encode({
        type = door.type, doors = door.doors, distance = door.distance, autolock = door.autolock,
        jobs = door.jobs, items = door.items, cids = door.cids, sound = door.sound,
    })
end

-- ---------------------------------------------------------------------------------------------
-- Startup
-- ---------------------------------------------------------------------------------------------
CreateThread(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_doorlock (
        id INT AUTO_INCREMENT PRIMARY KEY, name VARCHAR(64) NOT NULL, category VARCHAR(48) NOT NULL,
        data LONGTEXT NOT NULL, locked TINYINT(1) NOT NULL DEFAULT 1)]])
    MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_doorlock_categories (name VARCHAR(48) PRIMARY KEY, sort INT NOT NULL DEFAULT 0)')

    for _, row in ipairs(MySQL.query.await('SELECT name FROM kv_doorlock_categories ORDER BY sort, name') or {}) do
        categories[#categories + 1] = row.name
    end
    ensureCategory(Config.DefaultCategory)

    for _, row in ipairs(MySQL.query.await('SELECT id, name, category, data, locked FROM kv_doorlock') or {}) do
        local data = json.decode(row.data) or {}
        if type(data.doors) == 'table' and #data.doors > 0 then
            doors[row.id] = {
                id = row.id, name = row.name, category = row.category, type = data.type or 'single', doors = data.doors,
                distance = data.distance or Config.DefaultDistance, autolock = data.autolock or 0,
                sound = data.sound or 'click', jobs = data.jobs or {}, items = data.items or {}, cids = data.cids or {}, locked = row.locked == 1 or row.locked == true,   -- oxmysql returns TINYINT(1) as true/false
            }
            ensureCategory(row.category)
        end
    end
    ready = true
    print(('^2[kv-doorlock]^7 loaded %d door(s)'):format(#list()))
end)

-- ---------------------------------------------------------------------------------------------
-- Who may use a door
-- ---------------------------------------------------------------------------------------------
local function countItem(P, name)
    local n = 0
    for _, it in pairs(P.PlayerData.items or {}) do
        if it and it.name == name then n = n + (tonumber(it.amount) or 1) end
    end
    return n
end

local function canUse(src, door)
    if Config.Admin.Bypass and isAdmin(src) then return true end
    -- no rules at all = anyone can lock / unlock it
    if #door.jobs == 0 and #door.items == 0 and #door.cids == 0 then return true end
    local P = KV.Functions.GetPlayer(src)
    if not P then return false end
    local pd = P.PlayerData
    local job = pd.job or {}
    local level = type(job.grade) == 'table' and (job.grade.level or job.grade.grade) or job.grade
    level = tonumber(level) or 0
    for _, j in ipairs(door.jobs) do
        if job.name == j.name and level >= (j.grade or 0) then return true end
    end
    for _, cid in ipairs(door.cids) do
        if pd.citizenid == cid then return true end
    end
    for _, item in ipairs(door.items) do
        if countItem(P, item) > 0 then return true end
    end
    return false
end

local function near(src, door)
    local pc = GetEntityCoords(GetPlayerPed(src))
    for _, d in ipairs(door.doors) do
        if #(pc - vector3(d.x, d.y, d.z)) <= door.distance + 6.0 then return true end
    end
    return false
end

-- ---------------------------------------------------------------------------------------------
-- Locking
-- ---------------------------------------------------------------------------------------------
local function setLocked(door, state)
    door.locked = state and true or false
    MySQL.update('UPDATE kv_doorlock SET locked = ? WHERE id = ?', { door.locked and 1 or 0, door.id })
    TriggerClientEvent('kv-doorlock:client:state', -1, door.id, door.locked)

    timers[door.id] = (timers[door.id] or 0) + 1       -- cancels any running auto-lock
    if not door.locked and door.autolock > 0 then
        local gen = timers[door.id]
        SetTimeout(door.autolock * 1000, function()
            local d = doors[door.id]
            if d and timers[door.id] == gen and not d.locked then setLocked(d, true) end
        end)
    end
end

RegisterNetEvent('kv-doorlock:server:toggle', function(id)
    local src = source
    local door = doors[tonumber(id)]
    if not door then return end
    local now = GetGameTimer()
    if lastUse[src] and now - lastUse[src] < 400 then return end
    lastUse[src] = now
    if not near(src, door) then return end
    if not canUse(src, door) then return notify(src, 'You do not have a key for this door.', 'error') end
    setLocked(door, not door.locked)
end)

AddEventHandler('playerDropped', function() lastUse[source] = nil end)

KV.Functions.CreateCallback('kv-doorlock:get', function(src, cb)
    if not ready then return cb(nil) end
    cb({ doors = list(), categories = categories })
end)

-- ---------------------------------------------------------------------------------------------
-- Admin manager
-- ---------------------------------------------------------------------------------------------
local function fail(cb, text) cb({ ok = false, error = text }) end

KV.Functions.CreateCallback('kv-doorlock:admin', function(src, cb, d)
    if not isAdmin(src) then return fail(cb, 'You do not have permission to use the doorlock manager.') end
    if not ready then return fail(cb, 'Doorlock is still loading, try again in a moment.') end
    d = type(d) == 'table' and d or {}
    local action = d.action

    if action == 'open' then
        return cb({ ok = true, doors = list(), categories = categories })

    elseif action == 'save' then
        local c, err = clean(d.door)
        if not c then return fail(cb, err) end
        local id = tonumber(d.door.id)
        if id and doors[id] then
            c.id = id
            doors[id] = c
            MySQL.update('UPDATE kv_doorlock SET name = ?, category = ?, data = ?, locked = ? WHERE id = ?',
                { c.name, c.category, payload(c), c.locked and 1 or 0, id })
        else
            local count = 0
            for _ in pairs(doors) do count = count + 1 end
            if count >= Config.MaxDoors then return fail(cb, 'Door limit reached.') end
            c.id = MySQL.insert.await('INSERT INTO kv_doorlock (name, category, data, locked) VALUES (?,?,?,?)',
                { c.name, c.category, payload(c), c.locked and 1 or 0 })
            doors[c.id] = c
        end
        ensureCategory(c.category)
        timers[c.id] = (timers[c.id] or 0) + 1
        broadcast()
        return cb({ ok = true, id = c.id })

    elseif action == 'delete' then
        local id = tonumber(d.id)
        if not id or not doors[id] then return fail(cb, 'Door not found.') end
        doors[id] = nil
        timers[id] = nil
        MySQL.update('DELETE FROM kv_doorlock WHERE id = ?', { id })
        broadcast()
        return cb({ ok = true })

    elseif action == 'lock' then
        local door = doors[tonumber(d.id)]
        if not door then return fail(cb, 'Door not found.') end
        setLocked(door, d.locked and true or false)
        return cb({ ok = true })

    elseif action == 'catAdd' then
        local name = str(d.name, 48)
        if name == '' then return fail(cb, 'Give the category a name.') end
        ensureCategory(name)
        broadcast()
        return cb({ ok = true })

    elseif action == 'catRename' then
        local from, to = str(d.from, 48), str(d.to, 48)
        if from == '' or to == '' then return fail(cb, 'Give the category a name.') end
        if from == to then return cb({ ok = true }) end
        for _, c in ipairs(categories) do
            if c == to then return fail(cb, 'A category with that name already exists.') end
        end
        for i, c in ipairs(categories) do if c == from then categories[i] = to end end
        MySQL.update('UPDATE kv_doorlock_categories SET name = ? WHERE name = ?', { to, from })
        MySQL.update('UPDATE kv_doorlock SET category = ? WHERE category = ?', { to, from })
        for _, door in pairs(doors) do if door.category == from then door.category = to end end
        broadcast()
        return cb({ ok = true })

    elseif action == 'catDelete' then
        local name = str(d.name, 48)
        if name == Config.DefaultCategory then return fail(cb, 'The default category cannot be deleted.') end
        for i, c in ipairs(categories) do if c == name then table.remove(categories, i) break end end
        MySQL.update('DELETE FROM kv_doorlock_categories WHERE name = ?', { name })
        MySQL.update('UPDATE kv_doorlock SET category = ? WHERE category = ?', { Config.DefaultCategory, name })
        for _, door in pairs(doors) do if door.category == name then door.category = Config.DefaultCategory end end
        broadcast()
        return cb({ ok = true })
    end

    fail(cb, 'Unknown action.')
end)

-- ---------------------------------------------------------------------------------------------
-- Exports for other resources
-- ---------------------------------------------------------------------------------------------
exports('IsDoorLocked', function(id) local d = doors[tonumber(id)] return d and d.locked or nil end)
exports('SetDoorLocked', function(id, state)
    local d = doors[tonumber(id)]
    if not d then return false end
    setLocked(d, state)
    return true
end)
