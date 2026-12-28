local KV = exports['kv-core']:GetCoreObject()

-- ---------------------------------------------------------------------------
-- helpers
-- ---------------------------------------------------------------------------
local function now() return os.date('%d/%m/%Y %H:%M') end
local function clip(v, n) return tostring(v or ''):sub(1, n) end
-- incident statuses
local function statusOf(v) return (v == 'Closed' or v == 'Active investigation') and v or 'Open' end
local function statusLog(v) return v == 'Closed' and 'Incident closed' or v == 'Open' and 'Incident reopened' or 'Marked as active investigation' end
local function int(v, lo, hi, d) return math.max(lo, math.min(hi, math.floor(tonumber(v) or d or 0))) end
local function marks(n) return (('?,'):rep(n):sub(1, -2)) end
local function fullName(ci) return ((ci.firstname or '') .. ' ' .. (ci.lastname or '')) end
local function money(n) return Config.Currency .. tostring(n):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '') end

local function nameMap(list)
    local seen, args, out = {}, {}, {}
    for _, cid in ipairs(list) do
        if cid and cid ~= '' and not seen[cid] then seen[cid] = true; args[#args + 1] = cid end
    end
    if #args == 0 then return out end
    for _, r in ipairs(MySQL.query.await('SELECT citizenid, charinfo FROM players WHERE citizenid IN (' .. marks(#args) .. ')', args)) do
        out[r.citizenid] = fullName(json.decode(r.charinfo) or {})
    end
    return out
end

local function online(cid)
    for _, id in ipairs(KV.Functions.GetPlayers()) do
        local P = KV.Functions.GetPlayer(id)
        if P and P.PlayerData.citizenid == cid then return P, id end
    end
end

-- ---------------------------------------------------------------------------
-- database
-- ---------------------------------------------------------------------------
MySQL.ready(function()
    CreateThread(function()
        MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_mdt_records (
            id INT AUTO_INCREMENT PRIMARY KEY, dept VARCHAR(30), type VARCHAR(20), title VARCHAR(120), body TEXT,
            cid VARCHAR(50), status VARCHAR(20), extra VARCHAR(50), author VARCHAR(80), updated VARCHAR(20))]])
        MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_mdt_incidents (
            id INT AUTO_INCREMENT PRIMARY KEY, dept VARCHAR(30), title VARCHAR(120), category VARCHAR(40), location VARCHAR(120),
            body TEXT, status VARCHAR(20), author VARCHAR(80), author_cid VARCHAR(50), created VARCHAR(20), updated VARCHAR(20),
            INDEX (dept))]])
        if (MySQL.scalar.await("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'kv_mdt_incidents' AND column_name = 'cert'") or 0) == 0 then
            MySQL.query.await("ALTER TABLE kv_mdt_incidents ADD COLUMN cert VARCHAR(40) NOT NULL DEFAULT ''")
        end
        if (MySQL.scalar.await("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'kv_mdt_incidents' AND column_name = 'stash'") or 0) == 0 then
            MySQL.query.await("ALTER TABLE kv_mdt_incidents ADD COLUMN stash VARCHAR(40) NOT NULL DEFAULT ''")
        end
        MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_mdt_people (
            id INT AUTO_INCREMENT PRIMARY KEY, incident_id INT, cid VARCHAR(50), name VARCHAR(100), role VARCHAR(20), note VARCHAR(200),
            INDEX (incident_id), INDEX (cid))]])
        MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_mdt_charges (
            id INT AUTO_INCREMENT PRIMARY KEY, incident_id INT, cid VARCHAR(50), name VARCHAR(100), penal_id INT, label VARCHAR(120),
            category VARCHAR(40), fine INT, minutes INT, count INT, status VARCHAR(12) DEFAULT 'Pending', author VARCHAR(80),
            created VARCHAR(20), sentenced VARCHAR(20), sentence VARCHAR(120), INDEX (incident_id), INDEX (cid))]])
        MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_mdt_penal (
            id INT AUTO_INCREMENT PRIMARY KEY, dept VARCHAR(30), label VARCHAR(120), category VARCHAR(40), fine INT, minutes INT,
            description VARCHAR(250), INDEX (dept))]])
        MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_mdt_profiles (
            cid VARCHAR(50) PRIMARY KEY, image VARCHAR(255), notes TEXT, markers VARCHAR(255), author VARCHAR(80), updated VARCHAR(20))]])
        MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_mdt_log (
            id INT AUTO_INCREMENT PRIMARY KEY, incident_id INT, entry VARCHAR(250), author VARCHAR(80), logged VARCHAR(20), INDEX (incident_id))]])

        -- first run: load the starter penal code for every department that can charge
        for dept, dep in pairs(Config.Departments) do
            if dep.criminal and (MySQL.scalar.await('SELECT COUNT(*) FROM kv_mdt_penal WHERE dept = ?', { dept }) or 0) == 0 then
                for _, c in ipairs(Config.Charges) do
                    MySQL.insert.await('INSERT INTO kv_mdt_penal (dept,label,category,fine,minutes,description) VALUES (?,?,?,?,?,?)',
                        { dept, c[1], c[2], c[3], c[4], '' })
                end
            end
        end

        -- one-off: move the old single-record incidents into the new incident tables
        if GetResourceKvpInt('migrated_incidents') ~= 1 then
            local old = MySQL.query.await("SELECT * FROM kv_mdt_records WHERE type = 'incident'")
            local names = nameMap((function() local t = {} for _, r in ipairs(old) do t[#t + 1] = r.cid end return t end)())
            for _, r in ipairs(old) do
                local id = MySQL.insert.await('INSERT INTO kv_mdt_incidents (dept,title,category,location,body,status,author,author_cid,created,updated) VALUES (?,?,?,?,?,?,?,?,?,?)',
                    { r.dept, r.title, 'Other', '', r.body, r.status or 'Open', r.author, '', r.updated, r.updated })
                if r.cid and r.cid ~= '' then
                    MySQL.insert.await('INSERT INTO kv_mdt_people (incident_id,cid,name,role,note) VALUES (?,?,?,?,?)',
                        { id, r.cid, names[r.cid] or r.cid, 'civilian', 'Imported from the old MDT' })
                end
            end
            SetResourceKvpInt('migrated_incidents', 1)
            if #old > 0 then print(('[kv-mdt] moved %d old incidents to the new format'):format(#old)) end
        end
    end)
end)

-- ---------------------------------------------------------------------------
-- certifications (stored in KVP, cached)
-- ---------------------------------------------------------------------------
local cache = {}

local function data(dept)
    if cache[dept] then return cache[dept] end
    local raw = GetResourceKvpString('certs:' .. dept)
    local d = raw and json.decode(raw) or { list = {}, person = {} }
    d.perms = d.perms or {}
    d.list, d.person, d.removed = d.list or {}, d.person or {}, d.removed or {}
    d.rank = nil -- rank-based certs were removed, certs are only awarded per person
    -- certs added to config.lua later show up unless a boss deleted them on purpose
    for id, label in pairs(Config.Certs[dept] or {}) do
        if d.list[id] == nil and not d.removed[id] then d.list[id] = label end
    end
    cache[dept] = d
    return d
end
local function store(dept, d)
    SetResourceKvp('certs:' .. dept, json.encode(d))
    cache[dept] = nil
end

local function certsFor(d, cid, grade)
    local out = {}
    for id in pairs(d.person[cid] or {}) do if d.list[id] then out[id] = true end end
    return out
end

local function playerCerts(source)
    local P = KV.Functions.GetPlayer(tonumber(source))
    if not P then return {} end
    local job = P.PlayerData.job
    if not Config.Departments[job.name] then return {} end
    return certsFor(data(job.name), P.PlayerData.citizenid, job.grade.level)
end

-- other resources: exports['kv-mdt']:HasCert(source, 'arv')
exports('HasCert', function(source, id) return playerCerts(source)[id] == true end)
-- exports['kv-mdt']:GetCerts(source) -> { 'arv', 'taser', ... }
exports('GetCerts', function(source)
    local list = {}
    for id in pairs(playerCerts(source)) do list[#list + 1] = id end
    table.sort(list)
    return list
end)
-- exports['kv-mdt']:IsWanted('ABC12345') -> true if they have an open warrant
exports('IsWanted', function(cid)
    return (MySQL.scalar.await("SELECT COUNT(*) FROM kv_mdt_records WHERE type = 'warrant' AND status = 'Open' AND cid = ?", { cid }) or 0) > 0
end)

-- ---------------------------------------------------------------------------
-- request context
-- ---------------------------------------------------------------------------
local PERMS = { 'hire', 'fire', 'rank', 'certs', 'publish', 'penal', 'delete', 'unlock', 'bodycam' }

local function permsFor(c)
    local d, can = data(c.dept), {}
    local held = certsFor(d, c.cid, c.grade)
    for _, perm in ipairs(PERMS) do
        can[perm] = c.boss
        for id in pairs(held) do
            if d.perms[id] and d.perms[id][perm] then can[perm] = true end
        end
    end
    return can
end

local function context(source)
    local P = KV.Functions.GetPlayer(source)
    if not P then return end
    local pd = P.PlayerData
    local job = pd.job
    local dep = Config.Departments[job.name]
    if not dep or (Config.RequireDuty and not job.onduty) then return end
    local def = KV.Shared.Jobs[job.name]
    local grade = def.grades[tostring(job.grade.level)] or {}
    local c = {
        src = source, dept = job.name, dep = dep, def = def, cid = pd.citizenid, name = fullName(pd.charinfo or {}),
        grade = job.grade.level, rank = job.grade.name, criminal = dep.criminal == true,
        boss = grade.isboss == true or IsPlayerAceAllowed(source, 'kvmdt.admin'),
        admin = IsPlayerAceAllowed(source, 'kvmdt.admin'),
    }
    c.can = permsFor(c)
    return c
end

local function allowedType(c, t)
    if t == 'template' or t == 'notice' then return true end
    for _, v in ipairs(c.dep.types) do if v == t then return true end end
    return false
end

local function roleOk(c, role)
    for _, r in ipairs(Config.Roles[c.dept] or {}) do if r.id == role then return true end end
    return false
end

local function canSee(c, cert)
    return not cert or cert == '' or c.can.unlock or certsFor(data(c.dept), c.cid, c.grade)[cert] == true
end

-- blanks out incidents this officer isn't certified for
local function mask(c, rows)
    for _, r in ipairs(rows) do
        if not canSee(c, r.cert) then
            r.title = 'Locked: ' .. (data(c.dept).list[r.cert] or 'restricted')
            r.body, r.location, r.category = '', '', 'Restricted'
        end
    end
    return rows
end

local function ownIncident(c, id)
    local inc = MySQL.single.await('SELECT * FROM kv_mdt_incidents WHERE id = ? AND dept = ?', { tonumber(id) or 0, c.dept })
    if inc and canSee(c, inc.cert) then return inc end
    return nil, inc and 'This incident is locked to a certification you do not have' or 'Incident not found'
end

local function log(incident, text, c)
    MySQL.insert.await('INSERT INTO kv_mdt_log (incident_id,entry,author,logged) VALUES (?,?,?,?)', { incident, clip(text, 250), c.name, now() })
end

local actions = {}

-- ---------------------------------------------------------------------------
-- dashboard
-- ---------------------------------------------------------------------------
-- callsigns: each officer sets their own on the dashboard (stored per citizen id)
local function callsignOf(cid)
    local v = GetResourceKvpString('callsign:' .. tostring(cid))
    return (v and v ~= '') and v or nil
end

function actions.callsign(c, a)
    local v = clip(a.callsign, 12):match('^%s*(.-)%s*$'):upper()
    if v == '' then DeleteResourceKvp('callsign:' .. c.cid) else SetResourceKvp('callsign:' .. c.cid, v) end
    return { ok = true, callsign = v }
end

-- ---------------------------------------------------------------------------
-- live bodycams
-- ---------------------------------------------------------------------------
local cams, watching = {}, {} -- cams[source] = { dept }, watching[viewer] = { target, origin, bucket }

local function viewerCount(target)
    local n = 0
    for _, w in pairs(watching) do if w.target == target then n = n + 1 end end
    return n
end
local function tellWearer(target)
    if cams[target] then TriggerClientEvent('kv-mdt:bodycamViewers', target, Config.Bodycam.ShowViewers and viewerCount(target) or 0) end
end
local function stopWatching(src)
    local w = watching[src]
    if not w then return end
    watching[src] = nil
    if GetPlayerPing(src) > 0 then SetPlayerRoutingBucket(src, w.bucket) end
    tellWearer(w.target)
end
local function camOff(src)
    if not cams[src] then return end
    cams[src] = nil
    TriggerClientEvent('kv-mdt:bodycamState', src, false)
end
local function camInfo(id)
    local P = KV.Functions.GetPlayer(id)
    if not P then return end
    local pd = P.PlayerData
    return { id = id, name = fullName(pd.charinfo or {}), rank = pd.job.grade.name, callsign = callsignOf(pd.citizenid) or '' }
end

function actions.bodycamToggle(c)
    if cams[c.src] then camOff(c.src) return { ok = true, on = false } end
    cams[c.src] = { dept = c.dept }
    TriggerClientEvent('kv-mdt:bodycamState', c.src, true, camInfo(c.src))
    return { ok = true, on = true }
end

function actions.bodycams(c)
    local list = {}
    if c.can.bodycam then
        for id, cam in pairs(cams) do
            if cam.dept == c.dept and id ~= c.src then -- your own is shown separately
                local info = camInfo(id)
                if info then info.viewers = viewerCount(id); list[#list + 1] = info end
            end
        end
        table.sort(list, function(a, b) return a.name < b.name end)
    end
    return { list = list, mine = cams[c.src] ~= nil, me = c.src }
end

local function viewable(c, id)
    return c.can.bodycam and id ~= c.src and cams[id] and cams[id].dept == c.dept and GetPlayerPed(id) ~= 0
end

function actions.bodycamStart(c, a)
    local id = tonumber(a.id)
    if id == c.src then -- your own camera: nothing to hide or move
        if not cams[id] then return { error = 'Turn your bodycam on first' } end
        stopWatching(c.src)
        local p, info = GetEntityCoords(GetPlayerPed(id)), camInfo(id)
        info.x, info.y, info.z, info.self = p.x, p.y, p.z, true
        return info
    end
    if not id or not viewable(c, id) then return { error = 'That bodycam is not available' } end
    local old = watching[c.src]
    local w = { target = id, origin = old and old.origin or GetEntityCoords(GetPlayerPed(c.src)), bucket = old and old.bucket or GetPlayerRoutingBucket(c.src) }
    watching[c.src] = w
    SetPlayerRoutingBucket(c.src, GetPlayerRoutingBucket(id))
    if old then tellWearer(old.target) end
    tellWearer(id)
    local p = GetEntityCoords(GetPlayerPed(id))
    local info = camInfo(id)
    info.x, info.y, info.z = p.x, p.y, p.z
    return info
end

function actions.bodycamPoll(c)
    local w = watching[c.src]
    if not w or not viewable(c, w.target) then return { error = 'Bodycam feed ended' } end
    SetPlayerRoutingBucket(c.src, GetPlayerRoutingBucket(w.target))
    local p = GetEntityCoords(GetPlayerPed(w.target))
    return { x = p.x, y = p.y, z = p.z }
end

RegisterNetEvent('kv-mdt:bodycamStop', function() stopWatching(source) end)
AddEventHandler('playerDropped', function()
    local src = source
    stopWatching(src)
    cams[src] = nil
end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for src in pairs(watching) do stopWatching(src) end
end)
-- cameras switch off when the wearer goes off duty or changes job
CreateThread(function()
    while true do
        Wait(5000)
        for src, cam in pairs(cams) do
            local P = KV.Functions.GetPlayer(src)
            local job = P and P.PlayerData.job
            if not job or job.name ~= cam.dept or (Config.RequireDuty and not job.onduty) then camOff(src) end
        end
    end
end)

function actions.home(c)
    local duty = {}
    for _, id in ipairs(KV.Functions.GetPlayers()) do
        local P = KV.Functions.GetPlayer(id)
        local j = P and P.PlayerData.job
        if j and j.name == c.dept and j.onduty then
            duty[#duty + 1] = { name = fullName(P.PlayerData.charinfo or {}), rank = j.grade.name, cid = P.PlayerData.citizenid, callsign = callsignOf(P.PlayerData.citizenid) }
        end
    end
    local grades = {}
    for level, g in pairs(c.def.grades) do grades[#grades + 1] = { level = tonumber(level), name = g.name } end
    table.sort(grades, function(a, b) return a.level < b.level end)

    local d, mine = data(c.dept), {}
    for id in pairs(certsFor(d, c.cid, c.grade)) do mine[#mine + 1] = d.list[id] end
    table.sort(mine)

    local counts = { incident = MySQL.scalar.await("SELECT COUNT(*) FROM kv_mdt_incidents WHERE dept = ? AND status <> 'Closed'", { c.dept }) or 0 }
    for _, t in ipairs(c.dep.types) do
        if t ~= 'incident' then
            counts[t] = MySQL.scalar.await("SELECT COUNT(*) FROM kv_mdt_records WHERE dept = ? AND type = ? AND status = 'Open'", { c.dept, t }) or 0
        end
    end

    local res = {
        me = { name = c.name, rank = c.rank, boss = c.boss, can = c.can, certs = mine, cid = c.cid, admin = c.admin == true, callsign = callsignOf(c.cid) or '' },
        title = c.dep.title, logo = c.dep.logo, dept = c.dept, types = c.dep.types, grades = grades, duty = duty, counts = counts,
        criminal = c.criminal, currency = Config.Currency, dispatch = c.dep.dispatch == true, vehicles = Config.VehiclesTable ~= nil,
        roles = Config.Roles[c.dept] or {}, categories = Config.Categories[c.dept] or {}, markers = Config.Markers,
        maxMinutes = Config.Jail.MaxMinutes,
        recent = MySQL.query.await('SELECT id, title, category, status, created, cert FROM kv_mdt_incidents WHERE dept = ? ORDER BY id DESC LIMIT 6', { c.dept }),
    }
    mask(c, res.recent)
    local held = certsFor(d, c.cid, c.grade)
    res.lockable = {}
    for id, label in pairs(d.list) do
        if c.boss or held[id] then res.lockable[#res.lockable + 1] = { id = id, label = label } end
    end
    table.sort(res.lockable, function(x, y) return x.label < y.label end)
    if c.criminal then
        local w = MySQL.query.await("SELECT id, title, cid, updated FROM kv_mdt_records WHERE dept = ? AND type = 'warrant' AND status = 'Open' ORDER BY id DESC LIMIT 6", { c.dept })
        local names = nameMap((function() local t = {} for _, r in ipairs(w) do t[#t + 1] = r.cid end return t end)())
        for _, r in ipairs(w) do r.name = names[r.cid] end
        res.warrants = w
        res.bolos = MySQL.query.await("SELECT id, title, updated FROM kv_mdt_records WHERE dept = ? AND type = 'bolo' AND status = 'Open' ORDER BY id DESC LIMIT 5", { c.dept })
    end
    return res
end

-- ---------------------------------------------------------------------------
-- warrants, BOLOs, templates, notices (simple records)
-- ---------------------------------------------------------------------------
function actions.list(c, a)
    if not allowedType(c, a.type) or a.type == 'incident' then return {} end
    local like = '%' .. clip(a.q, 60) .. '%'
    local sql = 'SELECT * FROM kv_mdt_records WHERE dept = ? AND type = ? AND (title LIKE ? OR body LIKE ? OR cid LIKE ?)'
    local args = { c.dept, a.type, like, like, like }
    if a.cid then sql = sql .. ' AND cid = ?'; args[#args + 1] = a.cid end
    local rows = MySQL.query.await(sql .. ' ORDER BY (status = \'Open\') DESC, id DESC LIMIT 60', args)
    local cids = {}
    for _, r in ipairs(rows) do cids[#cids + 1] = r.cid end
    local names = nameMap(cids)
    for _, r in ipairs(rows) do r.name = names[r.cid] end
    return rows
end

function actions.save(c, a)
    if not allowedType(c, a.type) or a.type == 'incident' then return { error = 'Not available to your service' } end
    if (a.type == 'template' or a.type == 'notice') and not c.can.publish then return { error = 'Management only' } end
    local title = clip(a.title, 120)
    if title == '' then return { error = 'Give it a title' } end
    local cid = clip(a.cid, 50)
    if a.type == 'warrant' and cid == '' then return { error = 'Choose who the warrant is for' } end
    local v = { title, clip(a.body, 6000), cid, a.status == 'Closed' and 'Closed' or 'Open', clip(a.extra, 50), c.name, now() }
    if a.id then
        v[#v + 1] = a.id; v[#v + 1] = c.dept; v[#v + 1] = a.type
        MySQL.update.await('UPDATE kv_mdt_records SET title=?, body=?, cid=?, status=?, extra=?, author=?, updated=? WHERE id=? AND dept=? AND type=?', v)
    else
        v[#v + 1] = c.dept; v[#v + 1] = a.type
        MySQL.insert.await('INSERT INTO kv_mdt_records (title,body,cid,status,extra,author,updated,dept,type) VALUES (?,?,?,?,?,?,?,?,?)', v)
    end
    return { ok = true }
end

function actions.delete(c, a)
    if not c.can.delete then return { error = 'You do not have permission to delete' } end
    MySQL.update.await('DELETE FROM kv_mdt_records WHERE id = ? AND dept = ?', { a.id, c.dept })
    return { ok = true }
end

-- ---------------------------------------------------------------------------
-- people
-- ---------------------------------------------------------------------------
local function genderOf(g)
    if g == 0 or g == '0' then return 'Male' end
    if g == 1 or g == '1' then return 'Female' end
    return g and tostring(g) or 'Unknown'
end

function actions.people(c, a)
    local q = clip(a.q, 60):match('^%s*(.-)%s*$')
    local sql, args = 'SELECT citizenid, charinfo FROM players WHERE 1=1', {}
    local words = 0
    for w in q:lower():gmatch('%S+') do
        words = words + 1
        if words > 4 then break end
        sql = sql .. " AND LOWER(CONCAT(citizenid, ' ', charinfo)) LIKE ?"
        args[#args + 1] = '%' .. w .. '%'
    end
    local out, cids = {}, {}
    for _, r in ipairs(MySQL.query.await(sql .. ' LIMIT 100', args)) do
        local ci = json.decode(r.charinfo) or {}
        out[#out + 1] = { cid = r.citizenid, name = fullName(ci), dob = ci.birthdate or 'Unknown', phone = ci.phone or 'Unknown', gender = genderOf(ci.gender) }
        cids[#cids + 1] = r.citizenid
    end
    table.sort(out, function(x, y) return x.name:lower() < y.name:lower() end)
    if c.criminal and #cids > 0 then
        local wanted = {}
        local args2 = { c.dept }
        for _, cid in ipairs(cids) do args2[#args2 + 1] = cid end
        for _, r in ipairs(MySQL.query.await("SELECT cid, COUNT(*) n FROM kv_mdt_records WHERE dept = ? AND type = 'warrant' AND status = 'Open' AND cid IN (" .. marks(#cids) .. ') GROUP BY cid', args2)) do
            wanted[r.cid] = r.n
        end
        for _, p in ipairs(out) do p.wanted = wanted[p.cid] or 0 end
    end
    return out
end

-- every registered vehicle, newest first, listed like incidents. Search by plate, model, owner name or citizen id.
function actions.vehicles(c, a)
    if not Config.VehiclesTable then return {} end
    local t = '`' .. Config.VehiclesTable:gsub('[^%w_]', '') .. '`'
    local sql = 'SELECT v.plate, v.vehicle, v.citizenid, p.charinfo FROM ' .. t .. ' v LEFT JOIN players p ON p.citizenid = v.citizenid WHERE 1=1'
    local args = {}
    local q = clip(a.q, 60):match('^%s*(.-)%s*$')
    local words = 0
    for w in q:lower():gmatch('%S+') do
        words = words + 1
        if words > 4 then break end
        sql = sql .. " AND LOWER(CONCAT(v.plate, ' ', v.vehicle, ' ', v.citizenid, ' ', IFNULL(p.charinfo, ''))) LIKE ?"
        args[#args + 1] = '%' .. w .. '%'
    end
    if a.cid then sql = sql .. ' AND v.citizenid = ?'; args[#args + 1] = clip(a.cid, 50) end
    local ok, rows = pcall(function() return MySQL.query.await(sql .. ' ORDER BY v.plate LIMIT 60', args) end)
    if not ok then return {} end
    local out, cids = {}, {}
    for _, r in ipairs(rows) do
        local ci = r.charinfo and json.decode(r.charinfo) or {}
        out[#out + 1] = { plate = r.plate, vehicle = r.vehicle, cid = r.citizenid, owner = r.charinfo and fullName(ci) or 'Unknown' }
        cids[r.citizenid] = true
    end
    if c.criminal and next(cids) then
        local list, args2 = {}, { c.dept }
        for cid in pairs(cids) do list[#list + 1] = cid; args2[#args2 + 1] = cid end
        local wanted = {}
        for _, r in ipairs(MySQL.query.await("SELECT cid FROM kv_mdt_records WHERE dept = ? AND type = 'warrant' AND status = 'Open' AND cid IN (" .. marks(#list) .. ') GROUP BY cid', args2)) do
            wanted[r.cid] = true
        end
        for _, v in ipairs(out) do v.wanted = wanted[v.cid] == true end
    end
    return out
end

local function calPoints()
    local raw = GetResourceKvpString('dispatch:points')
    return raw and json.decode(raw) or {}
end

local function dispatchBounds()
    local raw = GetResourceKvpString('dispatch:bounds2')
    local saved = raw and json.decode(raw)
    return saved or Config.Dispatch.bounds
end

-- live positions of everyone on duty in the department
function actions.dispatch(c)
    if not c.dep.dispatch then return { error = 'Dispatch is not enabled for your department' } end
    local units = {}
    for _, id in ipairs(KV.Functions.GetPlayers()) do
        local P = KV.Functions.GetPlayer(id)
        local j = P and P.PlayerData.job
        if j and j.name == c.dept and j.onduty then
            local ped = GetPlayerPed(id)
            if ped and ped ~= 0 then
                local pos = watching[id] and watching[id].origin or GetEntityCoords(ped) -- don't give away a viewer's hidden ped
                units[#units + 1] = {
                    id = id, cid = P.PlayerData.citizenid, callsign = callsignOf(P.PlayerData.citizenid), name = fullName(P.PlayerData.charinfo or {}), rank = j.grade.name,
                    x = pos.x, y = pos.y, heading = GetEntityHeading(ped), me = P.PlayerData.citizenid == c.cid,
                    vehicle = GetVehiclePedIsIn(ped, false) ~= 0,
                }
            end
        end
    end
    table.sort(units, function(a, b) return a.name:lower() < b.name:lower() end)
    local calls = GetResourceState('kv-dispatch') == 'started' and exports['kv-dispatch']:GetCalls(c.dept) or {}
    return { calls = calls, units = units, map = Config.Dispatch.map, bounds = dispatchBounds(), refresh = Config.Dispatch.refresh, calibrated = GetResourceKvpString('dispatch:bounds2') ~= nil, points = #calPoints() }
end

-- clear one call (a.id) or every call for the department (a.all)
function actions.dispatchClear(c, a)
    if not c.dep.dispatch then return { error = 'Dispatch is not enabled for your department' } end
    if GetResourceState('kv-dispatch') ~= 'started' then return { error = 'kv-dispatch is not running' } end
    local id = tonumber(a.id)
    if not a.all and not id then return { error = 'Pick a call to clear' } end
    return { ok = true, cleared = exports['kv-dispatch']:ClearCalls(c.dept, (not a.all) and id or nil) }
end

-- management: stand somewhere you can recognise, press Calibrate and click that spot on the map.
-- One spot shifts the map, a second spot far from the first also fixes the scale.
function actions.dispatchCalibrate(c, a)
    if not c.admin then return { error = 'Admins only' } end
    if a.reset then
        DeleteResourceKvp('dispatch:bounds2'); DeleteResourceKvp('dispatch:points')
        return { ok = true }
    end
    local fx, fy = tonumber(a.fx), tonumber(a.fy)
    if not fx or not fy or fx < 0 or fx > 1 or fy < 0 or fy > 1 then return { error = 'Click on the map' } end
    local ped = GetPlayerPed(c.src)
    if not ped or ped == 0 then return { error = 'Could not find your position' } end
    local pos = GetEntityCoords(ped)
    local base = Config.Dispatch.bounds
    local W, H = base.maxX - base.minX, base.maxY - base.minY

    -- keep up to 8 spots; a new spot near an old one replaces it
    local pts, keep = calPoints(), {}
    for _, p in ipairs(pts) do
        if (p.x - pos.x) ^ 2 + (p.y - pos.y) ^ 2 > 400 ^ 2 then keep[#keep + 1] = p end
    end
    keep[#keep + 1] = { x = pos.x, y = pos.y, fx = fx, fy = fy }
    while #keep > 8 do table.remove(keep, 1) end
    SetResourceKvp('dispatch:points', json.encode(keep))

    -- best straight-line fit through every spot (needs spread on an axis to fix its scale, otherwise it only shifts)
    local n = #keep
    local function fit(us, fs, baseSize, sign)
        local mu, mf = 0, 0
        for i = 1, n do mu = mu + us[i]; mf = mf + fs[i] end
        mu, mf = mu / n, mf / n
        local cov, var, lo, hi = 0, 0, fs[1], fs[1]
        for i = 1, n do
            cov = cov + (us[i] - mu) * (fs[i] - mf)
            var = var + (us[i] - mu) ^ 2
            lo, hi = math.min(lo, fs[i]), math.max(hi, fs[i])
        end
        local size = baseSize
        if n >= 2 and hi - lo > 0.04 and var > 0 then
            local fitted = sign / (cov / var)
            if fitted > baseSize * 0.5 and fitted < baseSize * 2 then size = fitted end
        end
        local slope = sign / size
        return size, mf - slope * mu -- size in world units, intercept of fraction = intercept + slope * world
    end
    local xs, ys, fxs, fys = {}, {}, {}, {}
    for i, p in ipairs(keep) do xs[i], ys[i], fxs[i], fys[i] = p.x, p.y, p.fx, p.fy end
    local w, bx = fit(xs, fxs, W, 1)
    local h, by = fit(ys, fys, H, -1)
    W, H = w, h
    local minX = -bx * W          -- fx = (x - minX) / W
    local maxY = by * H           -- fy = (maxY - y) / H
    SetResourceKvp('dispatch:bounds2', json.encode({ minX = minX, maxX = minX + W, minY = maxY - H, maxY = maxY }))
    return { ok = true, points = #keep }
end

function actions.profile(c, a)
    local cid = clip(a.cid, 50)
    local row = MySQL.single.await('SELECT citizenid, charinfo, job FROM players WHERE citizenid = ?', { cid })
    if not row then return { error = 'Person not found' } end
    local ci, job = json.decode(row.charinfo) or {}, json.decode(row.job or '{}') or {}
    local P, id = online(cid)
    local out = {
        cid = cid, name = fullName(ci), dob = ci.birthdate or 'Unknown', phone = ci.phone or 'Unknown',
        gender = genderOf(ci.gender), nationality = ci.nationality or 'Unknown',
        job = job.label or job.name or 'Unemployed', online = id ~= nil,
        incidents = MySQL.query.await([[SELECT i.id, i.title, i.category, i.status, i.created, i.cert, p.role FROM kv_mdt_people p
            JOIN kv_mdt_incidents i ON i.id = p.incident_id WHERE p.cid = ? AND i.dept = ? ORDER BY i.id DESC LIMIT 20]], { cid, c.dept }),
    }
    for i = #out.incidents, 1, -1 do
        if not canSee(c, out.incidents[i].cert) then table.remove(out.incidents, i) end
    end
    if not c.criminal then return out end

    local prof = MySQL.single.await('SELECT * FROM kv_mdt_profiles WHERE cid = ?', { cid }) or {}
    out.image, out.notes = prof.image or '', prof.notes or ''
    out.markers = {}
    for m in tostring(prof.markers or ''):gmatch('[^|]+') do out.markers[#out.markers + 1] = m end
    out.warrants = MySQL.query.await("SELECT * FROM kv_mdt_records WHERE dept = ? AND type = 'warrant' AND cid = ? ORDER BY (status = 'Open') DESC, id DESC LIMIT 15", { c.dept, cid })
    out.charges = MySQL.query.await('SELECT * FROM kv_mdt_charges WHERE cid = ? ORDER BY id DESC LIMIT 25', { cid })
    if Config.VehiclesTable then
        local ok, rows = pcall(function()
            return MySQL.query.await(('SELECT plate, vehicle FROM `%s` WHERE citizenid = ? LIMIT 20'):format(Config.VehiclesTable), { cid })
        end)
        out.vehicles = ok and rows or {}
    end
    return out
end

function actions.profileSave(c, a)
    if not c.criminal then return { error = 'Not available to your service' } end
    local row = MySQL.single.await('SELECT citizenid FROM players WHERE citizenid = ?', { clip(a.cid, 50) })
    if not row then return { error = 'Person not found' } end
    local allowed, picked = {}, {}
    for _, m in ipairs(Config.Markers) do allowed[m] = true end
    for _, m in ipairs(type(a.markers) == 'table' and a.markers or {}) do
        if allowed[m] then picked[#picked + 1] = m end
    end
    local image = clip(a.image, 255)
    if image ~= '' and not image:match('^https?://') then return { error = 'Photo must be a web link starting with http' } end
    MySQL.query.await([[INSERT INTO kv_mdt_profiles (cid,image,notes,markers,author,updated) VALUES (?,?,?,?,?,?)
        ON DUPLICATE KEY UPDATE image=VALUES(image), notes=VALUES(notes), markers=VALUES(markers), author=VALUES(author), updated=VALUES(updated)]],
        { row.citizenid, image, clip(a.notes, 1500), table.concat(picked, '|'), c.name, now() })
    return { ok = true }
end

-- ---------------------------------------------------------------------------
-- incidents
-- ---------------------------------------------------------------------------
function actions.incidents(c, a)
    local sql = [[SELECT i.*, (SELECT COUNT(*) FROM kv_mdt_people WHERE incident_id = i.id) people,
        (SELECT COUNT(*) FROM kv_mdt_charges WHERE incident_id = i.id) charges FROM kv_mdt_incidents i WHERE i.dept = ?]]
    local args = { c.dept }
    local q = clip(a.q, 60)
    if q ~= '' then
        local like = '%' .. q .. '%'
        sql = sql .. ' AND (i.title LIKE ? OR i.body LIKE ? OR i.location LIKE ? OR i.category LIKE ? OR i.id = ?)'
        for _ = 1, 4 do args[#args + 1] = like end
        args[#args + 1] = tonumber(q) or 0
    end
    if a.status == 'Open' or a.status == 'Closed' or a.status == 'Active investigation' then sql = sql .. ' AND i.status = ?'; args[#args + 1] = a.status end
    if a.cid then
        sql = sql .. ' AND EXISTS (SELECT 1 FROM kv_mdt_people WHERE incident_id = i.id AND cid = ?)'
        args[#args + 1] = clip(a.cid, 50)
    end
    local rows = MySQL.query.await(sql .. ' ORDER BY i.id DESC LIMIT 60', args)
    -- searching must not reveal what is inside a locked incident
    if q ~= '' or a.cid then
        for i = #rows, 1, -1 do
            if not canSee(c, rows[i].cert) then table.remove(rows, i) end
        end
    end
    return mask(c, rows)
end

function actions.incident(c, a)
    local inc, why = ownIncident(c, a.id)
    if not inc then return { error = why } end
    local people = MySQL.query.await('SELECT * FROM kv_mdt_people WHERE incident_id = ? ORDER BY id', { inc.id })
    local charges = MySQL.query.await('SELECT * FROM kv_mdt_charges WHERE incident_id = ? ORDER BY id', { inc.id })
    if c.criminal then
        for _, p in ipairs(people) do
            if p.role == 'suspect' then
                local P, id = online(p.cid)
                p.online = id ~= nil
                p.cuffed = id ~= nil and Player(id).state.cuffed == true
            end
        end
    end
    return {
        incident = inc, people = people, charges = c.criminal and charges or {},
        updates = MySQL.query.await('SELECT * FROM kv_mdt_log WHERE incident_id = ? ORDER BY id DESC LIMIT 60', { inc.id }),
    }
end

local function addPerson(c, incident, cid, role, note)
    cid = clip(cid, 50)
    if not roleOk(c, role) then return nil, 'Unknown role' end
    local name = nameMap({ cid })[cid]
    if not name then return nil, 'Person not found' end
    if MySQL.scalar.await('SELECT id FROM kv_mdt_people WHERE incident_id = ? AND cid = ? AND role = ?', { incident, cid, role }) then
        return nil, name .. ' is already added with that role'
    end
    MySQL.insert.await('INSERT INTO kv_mdt_people (incident_id,cid,name,role,note) VALUES (?,?,?,?,?)', { incident, cid, name, role, clip(note, 200) })
    log(incident, ('%s added as %s'):format(name, role), c)
    return true
end

-- live editing: with no "next" it reads, otherwise it saves only if nothing changed since that read
function actions.incidentSync(c, a)
    local inc, why = ownIncident(c, a.id)
    if not inc then return { error = why } end
    local cols = { 'title', 'location', 'body', 'category', 'status', 'cert' }
    if type(a.next) ~= 'table' or type(a.expect) ~= 'table' then
        local fields = {}
        for _, k in ipairs(cols) do fields[k] = inc[k] or '' end
        return { fields = fields }
    end
    local n = a.next
    local cert = clip(n.cert, 40)
    if cert ~= (inc.cert or '') and cert ~= '' and not (data(c.dept).list[cert] and canSee(c, cert)) then
        return { error = 'You can only lock to a certification you hold' }
    end
    local title = clip(n.title, 120)
    if title == '' then title = inc.title end
    local status = statusOf(n.status)
    local args = { title, clip(n.location, 120), clip(n.body, 6000), clip(n.category, 40), status, cert, now(), inc.id }
    local where = ''
    for _, k in ipairs(cols) do
        where = where .. (" AND BINARY COALESCE(%s,'') = BINARY ?"):format(k)
        args[#args + 1] = tostring(a.expect[k] or '')
    end
    local changed = MySQL.update.await('UPDATE kv_mdt_incidents SET title=?, location=?, body=?, category=?, status=?, cert=?, updated=? WHERE id=?' .. where, args)
    local saved = (changed or 0) > 0
    if saved and inc.status ~= status then log(inc.id, statusLog(status), c) end
    return { saved = saved }
end

function actions.incidentSave(c, a)
    if not allowedType(c, 'incident') then return { error = 'Not available to your service' } end
    local title = clip(a.title, 120)
    if title == '' then return { error = 'Give the incident a title' } end
    local status = statusOf(a.status)
    local vals = { title, clip(a.category, 40), clip(a.location, 120), clip(a.body, 6000), status }
    local cert = a.cert and clip(a.cert, 40)
    if cert and cert ~= '' and not (data(c.dept).list[cert] and canSee(c, cert)) then
        return { error = 'You can only lock to a certification you hold' }
    end
    if a.id then
        local old = ownIncident(c, a.id)
        if not old then return { error = 'Incident not found' } end
        MySQL.update.await('UPDATE kv_mdt_incidents SET title=?, category=?, location=?, body=?, status=?, updated=?, cert=? WHERE id=? AND dept=?',
            { vals[1], vals[2], vals[3], vals[4], vals[5], now(), cert or old.cert, old.id, c.dept })
        if old.status ~= status then log(old.id, statusLog(status), c) end
        return { ok = true, id = old.id }
    end
    local id = MySQL.insert.await('INSERT INTO kv_mdt_incidents (dept,title,category,location,body,status,author,author_cid,created,updated,cert) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        { c.dept, vals[1], vals[2], vals[3], vals[4], vals[5], c.name, c.cid, now(), now(), cert or '' })
    log(id, 'Incident created', c)
    addPerson(c, id, c.cid, 'officer', c.rank)
    for i, p in ipairs(type(a.people) == 'table' and a.people or {}) do
        if i > 30 then break end
        if type(p) == 'table' then addPerson(c, id, p.cid, p.role, '') end
    end
    return { ok = true, id = id }
end

-- Each incident has one stash of its own. The first click makes a random id and keeps it on the incident,
-- every click after that opens the same stash. The stash itself is kept by kv-police on kv-inventory.
local STASH_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
local function randomStashId(incident)
    local out = {}
    for i = 1, 6 do
        local n = math.random(#STASH_CHARS)
        out[i] = STASH_CHARS:sub(n, n)
    end
    return ('INC%d-%s'):format(incident, table.concat(out))
end

function actions.incidentStash(c, a)
    local inc, why = ownIncident(c, a.id)
    if not inc then return { error = why } end
    if GetResourceState('kv-police') ~= 'started' or GetResourceState('kv-inventory') ~= 'started' then
        return { error = 'Incident stashes need kv-police and kv-inventory running' }
    end
    local created = false
    if (inc.stash or '') == '' then
        -- only the first writer wins if two officers click at the same time
        created = MySQL.update.await("UPDATE kv_mdt_incidents SET stash = ? WHERE id = ? AND (stash IS NULL OR stash = '')", { randomStashId(inc.id), inc.id }) > 0
        inc.stash = MySQL.scalar.await('SELECT stash FROM kv_mdt_incidents WHERE id = ?', { inc.id })
    end
    if not inc.stash or inc.stash == '' then return { error = 'Could not make the stash' } end
    if created then log(inc.id, 'Evidence stash created', c) end
    -- the MDT closes first, so the inventory is not left without mouse focus
    local src, stash, title = c.src, inc.stash, ('Incident #%d stash'):format(inc.id)
    SetTimeout(400, function()
        if not exports['kv-police']:OpenStash(src, stash, title) then
            KV.Functions.Notify(src, 'Could not open the stash', 'error', 4000)
        end
    end)
    return { ok = true }
end

function actions.incidentDelete(c, a)
    if not c.can.delete then return { error = 'You do not have permission to delete' } end
    local inc = ownIncident(c, a.id)
    if not inc then return { error = 'Incident not found' } end
    MySQL.update.await('DELETE FROM kv_mdt_incidents WHERE id = ?', { inc.id })
    MySQL.update.await('DELETE FROM kv_mdt_people WHERE incident_id = ?', { inc.id })
    MySQL.update.await('DELETE FROM kv_mdt_log WHERE incident_id = ?', { inc.id })
    MySQL.update.await("DELETE FROM kv_mdt_charges WHERE incident_id = ? AND status = 'Pending'", { inc.id }) -- sentenced charges stay on the person's record
    return { ok = true }
end

function actions.incidentNote(c, a)
    local inc = ownIncident(c, a.incident)
    local text = clip(a.text, 250):match('^%s*(.-)%s*$')
    if not inc then return { error = 'Incident not found' } end
    if text == '' then return { error = 'Write an update first' } end
    log(inc.id, text, c)
    return { ok = true }
end

function actions.personAdd(c, a)
    local inc = ownIncident(c, a.incident)
    if not inc then return { error = 'Incident not found' } end
    local ok, err = addPerson(c, inc.id, a.cid, a.role, a.note)
    if not ok then return { error = err } end
    return { ok = true }
end

local function ownPerson(c, id)
    local p = MySQL.single.await([[SELECT p.* FROM kv_mdt_people p JOIN kv_mdt_incidents i ON i.id = p.incident_id
        WHERE p.id = ? AND i.dept = ?]], { tonumber(id) or 0, c.dept })
    if p and ownIncident(c, p.incident_id) then return p end
end

function actions.personUpdate(c, a)
    local p = ownPerson(c, a.id)
    if not p then return { error = 'Not found' } end
    local role = a.role or p.role
    if not roleOk(c, role) then return { error = 'Unknown role' } end
    if role ~= p.role and MySQL.scalar.await('SELECT id FROM kv_mdt_people WHERE incident_id = ? AND cid = ? AND role = ?', { p.incident_id, p.cid, role }) then
        return { error = p.name .. ' is already added with that role' }
    end
    if role ~= 'suspect' and p.role == 'suspect' and (MySQL.scalar.await("SELECT COUNT(*) FROM kv_mdt_charges WHERE incident_id = ? AND cid = ? AND status = 'Pending'", { p.incident_id, p.cid }) or 0) > 0 then
        return { error = 'Remove their pending charges first' }
    end
    MySQL.update.await('UPDATE kv_mdt_people SET role = ?, note = ? WHERE id = ?', { role, a.note ~= nil and clip(a.note, 200) or p.note, p.id })
    if role ~= p.role then log(p.incident_id, ('%s changed to %s'):format(p.name, role), c) end
    return { ok = true }
end

function actions.personRemove(c, a)
    local p = ownPerson(c, a.id)
    if not p then return { error = 'Not found' } end
    if p.role == 'suspect' then
        MySQL.update.await("DELETE FROM kv_mdt_charges WHERE incident_id = ? AND cid = ? AND status = 'Pending'", { p.incident_id, p.cid })
    end
    MySQL.update.await('DELETE FROM kv_mdt_people WHERE id = ?', { p.id })
    log(p.incident_id, ('%s removed from the incident'):format(p.name), c)
    return { ok = true }
end

-- ---------------------------------------------------------------------------
-- penal code and charges
-- ---------------------------------------------------------------------------
function actions.penal(c, a)
    if not c.criminal then return {} end
    local like = '%' .. clip(a.q, 60) .. '%'
    return MySQL.query.await('SELECT * FROM kv_mdt_penal WHERE dept = ? AND (label LIKE ? OR category LIKE ?) ORDER BY category, label', { c.dept, like, like })
end

function actions.penalSave(c, a)
    if not c.criminal then return { error = 'Not available to your service' } end
    if not c.can.penal then return { error = 'You do not have permission' } end
    local label, cat = clip(a.label, 120), clip(a.category, 40)
    if label == '' then return { error = 'Give the charge a name' } end
    if cat == '' then cat = 'Other' end
    local v = { label, cat, int(a.fine, 0, 1000000), int(a.minutes, 0, Config.Jail.MaxMinutes), clip(a.description, 250) }
    if a.id then
        v[#v + 1] = tonumber(a.id); v[#v + 1] = c.dept
        MySQL.update.await('UPDATE kv_mdt_penal SET label=?, category=?, fine=?, minutes=?, description=? WHERE id=? AND dept=?', v)
    else
        v[#v + 1] = c.dept
        MySQL.insert.await('INSERT INTO kv_mdt_penal (label,category,fine,minutes,description,dept) VALUES (?,?,?,?,?,?)', v)
    end
    return { ok = true }
end

function actions.penalDelete(c, a)
    if not c.criminal or not c.can.penal then return { error = 'Management only' } end
    MySQL.update.await('DELETE FROM kv_mdt_penal WHERE id = ? AND dept = ?', { tonumber(a.id) or 0, c.dept })
    return { ok = true }
end

function actions.chargeAdd(c, a)
    if not c.criminal then return { error = 'Not available to your service' } end
    local inc = ownIncident(c, a.incident)
    if not inc then return { error = 'Incident not found' } end
    local p = MySQL.single.await("SELECT * FROM kv_mdt_people WHERE incident_id = ? AND cid = ? AND role = 'suspect'", { inc.id, clip(a.cid, 50) })
    if not p then return { error = 'Only suspects can be charged. Add them as a suspect first' } end
    local pen = MySQL.single.await('SELECT * FROM kv_mdt_penal WHERE id = ? AND dept = ?', { tonumber(a.penal) or 0, c.dept })
    if not pen then return { error = 'Choose a charge' } end
    local count = int(a.count, 1, 10, 1)
    local existing = MySQL.single.await("SELECT id, count FROM kv_mdt_charges WHERE incident_id = ? AND cid = ? AND penal_id = ? AND status = 'Pending'", { inc.id, p.cid, pen.id })
    if existing then
        MySQL.update.await('UPDATE kv_mdt_charges SET count = ? WHERE id = ?', { math.min(10, existing.count + count), existing.id })
    else
        MySQL.insert.await('INSERT INTO kv_mdt_charges (incident_id,cid,name,penal_id,label,category,fine,minutes,count,author,created) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
            { inc.id, p.cid, p.name, pen.id, pen.label, pen.category, pen.fine, pen.minutes, count, c.name, now() })
    end
    log(inc.id, ('%s charged with %s x%d'):format(p.name, pen.label, count), c)
    return { ok = true }
end

function actions.chargeRemove(c, a)
    if not c.criminal then return { error = 'Not available to your service' } end
    local ch = MySQL.single.await([[SELECT ch.* FROM kv_mdt_charges ch JOIN kv_mdt_incidents i ON i.id = ch.incident_id
        WHERE ch.id = ? AND i.dept = ?]], { tonumber(a.id) or 0, c.dept })
    if not ch or not ownIncident(c, ch.incident_id) then return { error = 'Charge not found' } end
    if ch.status ~= 'Pending' then return { error = 'That charge has already been sentenced' } end
    MySQL.update.await('DELETE FROM kv_mdt_charges WHERE id = ?', { ch.id })
    log(ch.incident_id, ('%s: %s removed'):format(ch.name, ch.label), c)
    return { ok = true }
end

-- jail (or fine only) a suspect for their pending charges on this incident
function actions.sentence(c, a)
    if not c.criminal then return { error = 'Not available to your service' } end
    local inc = ownIncident(c, a.incident)
    if not inc then return { error = 'Incident not found' } end
    local cid = clip(a.cid, 50)
    local p = MySQL.single.await("SELECT * FROM kv_mdt_people WHERE incident_id = ? AND cid = ? AND role = 'suspect'", { inc.id, cid })
    if not p then return { error = 'They are not a suspect on this incident' } end
    local charges = MySQL.query.await("SELECT * FROM kv_mdt_charges WHERE incident_id = ? AND cid = ? AND status = 'Pending'", { inc.id, cid })
    if #charges == 0 then return { error = 'Add at least one charge first' } end

    local fine, minutes = 0, 0
    for _, ch in ipairs(charges) do fine = fine + ch.fine * ch.count; minutes = minutes + ch.minutes * ch.count end
    local jail = a.mode ~= 'fine' and minutes > 0
    minutes = math.min(minutes, Config.Jail.MaxMinutes)

    local P, target = online(cid)
    if not P then return { error = p.name .. ' needs to be online' } end
    if target == c.src then return { error = 'You cannot sentence yourself' } end

    local served
    if jail then
        if GetResourceState('kv-police') ~= 'started' then return { error = 'kv-police is not running' } end
        local a1, a2 = GetPlayerPed(c.src), GetPlayerPed(target)
        if a1 == 0 or a2 == 0 or #(GetEntityCoords(a1) - GetEntityCoords(a2)) > Config.Jail.Distance then
            return { error = p.name .. ' needs to be next to you' }
        end
        local reason = ('MDT incident #%d: %s'):format(inc.id, inc.title)
        local ok, res = pcall(function() return exports['kv-police']:Jail(c.src, target, minutes, reason) end)
        if not ok or type(res) ~= 'table' or not res.ok then
            return { error = (ok and type(res) == 'table' and res.error) or 'kv-police could not jail them' }
        end
        served = tonumber(res.minutes) or minutes
    end

    local paid = 'no fine'
    if fine > 0 then
        paid = 'fine ' .. money(fine) .. ' unpaid'
        if Config.Jail.CollectFines and P.Functions.RemoveMoney then
            local ok, res = pcall(P.Functions.RemoveMoney, Config.Jail.Account, fine, 'mdt-fine')
            if ok and res ~= false then paid = 'fined ' .. money(fine) end
        end
    end
    local result = served and (('jailed %d min, %s'):format(served, paid)) or paid
    MySQL.update.await("UPDATE kv_mdt_charges SET status = 'Sentenced', sentenced = ?, sentence = ? WHERE incident_id = ? AND cid = ? AND status = 'Pending'",
        { now(), clip(result, 120), inc.id, cid })

    local closed = 0
    if served and Config.Jail.CloseWarrants then
        closed = MySQL.update.await("UPDATE kv_mdt_records SET status = 'Closed', updated = ? WHERE dept = ? AND type = 'warrant' AND cid = ? AND status = 'Open'", { now(), c.dept, cid }) or 0
    end
    log(inc.id, ('%s sentenced: %s'):format(p.name, result), c)
    return { ok = true, message = ('%s %s%s'):format(p.name, result, closed > 0 and (', %d warrant(s) closed'):format(closed) or '') }
end

-- ---------------------------------------------------------------------------
-- management
-- ---------------------------------------------------------------------------
function actions.staff(c)
    if not (c.can.hire or c.can.fire or c.can.rank or c.can.certs) then return { error = 'Management only' } end
    local d, staff, others, seen = data(c.dept), {}, {}, {}
    local onlineNow = {}
    for _, id in ipairs(KV.Functions.GetPlayers()) do
        local P = KV.Functions.GetPlayer(id)
        if P then onlineNow[P.PlayerData.citizenid] = { id = id, P = P } end
    end
    -- everyone with this job, online or not (so certs can be awarded to off-duty officers)
    local rows = MySQL.query.await('SELECT citizenid, charinfo, job FROM players WHERE job LIKE ? OR job LIKE ?',
        { '%"name":"' .. c.dept .. '"%', '%"name": "' .. c.dept .. '"%' })
    for _, r in ipairs(rows) do
        local job = json.decode(r.job or '{}') or {}
        if job.name == c.dept then
            local g = job.grade
            local live = onlineNow[r.citizenid]
            if live then g = live.P.PlayerData.job.grade end
            staff[#staff + 1] = {
                cid = r.citizenid, name = fullName(json.decode(r.charinfo) or {}), id = live and live.id or nil,
                grade = type(g) == 'table' and g.level or tonumber(g) or 0, certs = d.person[r.citizenid] or {},
            }
            seen[r.citizenid] = true
        end
    end
    for cid, live in pairs(onlineNow) do
        if not seen[cid] then
            local pd = live.P.PlayerData
            if pd.job.name == c.dept then
                staff[#staff + 1] = { cid = cid, name = fullName(pd.charinfo or {}), id = live.id, grade = pd.job.grade.level, certs = d.person[cid] or {} }
            else
                others[#others + 1] = { cid = cid, name = fullName(pd.charinfo or {}), id = live.id }
            end
        end
    end
    table.sort(staff, function(x, y) if x.grade ~= y.grade then return x.grade > y.grade end return x.name < y.name end)
    return { staff = staff, others = others, certs = d.list, perms = d.perms }
end

-- builds a job table the way the framework stores it, from the shared job list
local function buildJob(name, grade, onduty)
    local def = KV.Shared.Jobs[name]
    local gd = def and def.grades[tostring(grade)]
    if not gd then return end
    return {
        name = name, label = def.label, type = def.type, payment = gd.payment or 0,
        onduty = onduty == true, isboss = gd.isboss == true, grade = { name = gd.name, level = tonumber(grade) },
    }
end

-- hire, promote or demote (grade), fire (grade = -1). Works for online and offline people and saves straight away,
-- so nobody needs /setjob afterwards.
function actions.setJob(c, a)
    local P = online(a.cid)
    local job
    if P then
        job = P.PlayerData.job
    else
        local row = MySQL.single.await('SELECT job FROM players WHERE citizenid = ?', { tostring(a.cid) })
        if not row then return { error = 'Person not found' } end
        job = json.decode(row.job or '{}') or {}
        local lvl = type(job.grade) == 'table' and job.grade.level or job.grade
        job.grade = { level = tonumber(lvl) or 0 }
    end
    if a.cid == c.cid and not c.admin then return { error = 'You cannot change your own rank' } end
    if not c.admin and job.name == c.dept and job.grade.level >= c.grade then return { error = 'They are your rank or above' } end
    local g = tonumber(a.grade)
    local need = g == -1 and 'fire' or job.name ~= c.dept and 'hire' or 'rank'
    if not c.can[need] then return { error = 'You do not have permission to do that' } end
    -- without boss rank you can only give ranks below your own
    if not c.boss and g and g >= c.grade then return { error = 'You can only give ranks below your own' } end

    local name, grade
    if g == -1 then
        if job.name ~= c.dept then return { error = 'They do not work here' } end
        local d = data(c.dept)
        d.person[a.cid] = nil
        store(c.dept, d)
        name, grade = 'unemployed', 0
    else
        if not g or not c.def.grades[tostring(g)] then return { error = 'Unknown rank' } end
        if not c.admin and g > c.grade then return { error = 'You cannot promote above your own rank' } end
        name, grade = c.dept, g
    end

    local target = buildJob(name, grade, job.onduty)
    if P then
        P.Functions.SetJob(name, tostring(grade))
        -- if the framework did not apply it, set it directly so the change is real
        local now = P.PlayerData.job
        if now.name ~= name or tonumber(now.grade and now.grade.level) ~= tonumber(grade) then
            if target then
                P.PlayerData.job = target
                pcall(function() P.Functions.UpdatePlayerData() end)
            end
        end
    end
    -- always write it to the database too, so it survives relogs and restarts
    if target then
        MySQL.update.await('UPDATE players SET job = ? WHERE citizenid = ?', { json.encode(target), tostring(a.cid) })
    end
    return { ok = true }
end

function actions.cert(c, a)
    local d = data(c.dept)
    if not c.boss then
        -- cert holders may only hand out certifications that carry no powers, and never to themselves
        local powers = d.perms[a.cert]
        if not c.can.certs or a.op or a.cid == c.cid or (powers and next(powers)) then
            return { error = 'Only management can do that' }
        end
    end
    if a.op == 'perm' then
        local known = false
        for _, perm in ipairs(PERMS) do known = known or perm == a.perm end
        if not known or not d.list[a.cert] then return { error = 'Unknown permission' } end
        d.perms[a.cert] = d.perms[a.cert] or {}
        d.perms[a.cert][a.perm] = a.on and true or nil
        if not next(d.perms[a.cert]) then d.perms[a.cert] = nil end
    elseif a.op == 'create' then
        local label = clip(a.label, 50)
        local id = label:lower():gsub('[^%w]+', '_')
        if id == '' or id == '_' then return { error = 'Give it a name' } end
        if d.list[id] then return { error = 'That certification already exists' } end
        d.list[id] = label
        d.removed[id] = nil
    elseif a.op == 'delete' then
        d.list[a.cert] = nil
        d.removed[a.cert] = true
        d.perms[a.cert] = nil
        for _, held in pairs(d.person) do held[a.cert] = nil end
    elseif d.list[a.cert] then
        local key = tostring(a.cid)
        d.person[key] = d.person[key] or {}
        d.person[key][a.cert] = a.on and true or nil
        if not next(d.person[key]) then d.person[key] = nil end
    end
    store(c.dept, d)
    return { ok = true }
end

KV.Functions.CreateCallback('kv-mdt:req', function(source, cb, action, args)
    local c = context(source)
    if not c then return cb({ error = 'You need to be on duty in a supported job' }) end
    local fn = actions[action]
    if not fn then return cb({ error = 'Unknown request' }) end
    CreateThread(function()
        local ok, res = pcall(fn, c, type(args) == 'table' and args or {})
        if not ok then print('[kv-mdt] ' .. tostring(res)) end
        cb(ok and res or { error = 'Something went wrong, check the server console' })
    end)
end)
