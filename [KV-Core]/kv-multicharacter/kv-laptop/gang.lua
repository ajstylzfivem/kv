-- Gang HQ: hiring, ranks, firing, gang bank, notice board and activity log.
-- Every action is checked here on the server, the UI is never trusted.
Gang = {} -- server.lua fills in Gang.allowed(src) and Gang.changed(gang)

-- Your gang list. The Admin tab rewrites everything between the two GANGS lines,
-- so keep those lines. You can also edit the entries by hand, then restart.
-- GANGS START
local GANGS = {
    ["ballas"] = { label = "Ballas", colour = "#9b4dff" },
    ["families"] = { label = "Families", colour = "#2ecc71" },
    ["vagos"] = { label = "Vagos", colour = "#f5c400" },
}
-- GANGS END

for name, g in pairs(GANGS) do Config.Colors[name] = g.colour end
function Gang.exists(name) return GANGS[name] ~= nil end

-- writes the list back into this file; only the part between the markers changes
local function saveFile()
    local res = GetCurrentResourceName()
    local source = LoadResourceFile(res, 'gang.lua')
    local first = source and source:find('\n-- GANGS START', 1, true)
    local last = first and source:find('\n-- GANGS END', first, true)
    if not last then
        print('[kv-laptop] gang.lua not saved: the GANGS START / GANGS END lines are missing')
        return false
    end
    local names = {}
    for name in pairs(GANGS) do names[#names + 1] = name end
    table.sort(names)
    local lines = { '-- GANGS START', 'local GANGS = {' }
    for _, name in ipairs(names) do
        lines[#lines + 1] = ('    [%q] = { label = %q, colour = %q },'):format(name, GANGS[name].label, GANGS[name].colour)
    end
    lines[#lines + 1] = '}'
    local nl = source:find('\r\n', 1, true) and '\r\n' or '\n'
    local out = source:sub(1, first) .. table.concat(lines, nl) .. nl .. source:sub(last + 1)
    if not SaveResourceFile(res, 'gang.lua', out, -1) then
        print('[kv-laptop] gang.lua could not be written, check the folder permissions')
        return false
    end
    return true
end

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_laptop_gangs (
        gang VARCHAR(50) PRIMARY KEY, balance BIGINT NOT NULL DEFAULT 0, notice VARCHAR(500) NOT NULL DEFAULT '')]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_laptop_log (
        id INT AUTO_INCREMENT PRIMARY KEY, gang VARCHAR(50) NOT NULL, text VARCHAR(200) NOT NULL, at BIGINT NOT NULL, INDEX (gang))]])
end)

-- tells the framework about a gang, if it does not know it yet
local function register(name, label)
    if Bridge.gangs()[name] then return end
    local grades = {}
    for i, g in ipairs(Config.GangRanks) do grades[tostring(i - 1)] = { name = g.name, isboss = g.isboss == true } end
    Bridge.addGang(name, { label = label, grades = grades })
end

MySQL.ready(function()
    -- one time: moves gangs made by the old version from the database into this file
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_laptop_ganglist (
        name VARCHAR(50) PRIMARY KEY, label VARCHAR(50) NOT NULL, colour VARCHAR(7) NOT NULL)]])
    local old = MySQL.query.await('SELECT name, label, colour FROM kv_laptop_ganglist')
    for _, g in ipairs(old) do
        GANGS[g.name] = { label = g.label, colour = g.colour }
        Config.Colors[g.name] = g.colour
    end
    if #old > 0 and saveFile() then MySQL.update.await('DELETE FROM kv_laptop_ganglist') end
    for name, g in pairs(GANGS) do register(name, g.label) end
end)

local function notify(src, msg) if Config.ChatMessages then TriggerClientEvent('chat:addMessage', src, { args = { 'Gang', msg } }) end end
local function player(src) return KV.Functions.GetPlayer(src) end

local function nameOf(P)
    local ci = P.PlayerData.charinfo or {}
    local name = (('%s %s'):format(ci.firstname or '', ci.lastname or '')):match('^%s*(.-)%s*$')
    return name ~= '' and name or P.PlayerData.citizenid
end

local function byId(cid)
    for _, s in ipairs(GetPlayers()) do
        local P = player(tonumber(s))
        if P and P.PlayerData.citizenid == cid then return P, tonumber(s) end
    end
end

local function labelOf(gang)
    if GANGS[gang] then return GANGS[gang].label end
    local def = Bridge.gangs()[gang]
    return def and def.label or gang
end

-- the framework's ranks for this gang, or Config.GangRanks if it has none; lowest first
local function ranksOf(gang)
    local def = Bridge.gangs()[gang]
    local ranks = {}
    for level, g in pairs(def and def.grades or {}) do
        ranks[#ranks + 1] = { level = tonumber(level), name = g.name, isboss = g.isboss == true }
    end
    if #ranks == 0 then
        for i, g in ipairs(Config.GangRanks) do ranks[i] = { level = i - 1, name = g.name, isboss = g.isboss == true } end
    end
    table.sort(ranks, function(a, b) return a.level < b.level end)
    return ranks
end

local function context(src)
    local P = player(src)
    local g = P and P.PlayerData.gang
    if not g or not g.name or not GANGS[g.name] then return end
    local admin = IsPlayerAceAllowed(src, Config.AdminAce)
    local level = tonumber(g.grade and g.grade.level) or 0
    return { src = src, P = P, gang = g.name, cid = P.PlayerData.citizenid, name = nameOf(P), admin = admin,
        boss = g.isboss == true, level = level }
end

local function log(gang, text)
    MySQL.insert.await('INSERT INTO kv_laptop_log (gang, text, at) VALUES (?, ?, ?)', { gang, text:sub(1, 200), os.time() })
end

local function account(gang)
    return MySQL.single.await('SELECT balance, notice FROM kv_laptop_gangs WHERE gang = ?', { gang }) or { balance = 0, notice = '' }
end

-- takes money from the gang bank only if there's enough (one statement, so it can't be spent twice)
function Gang.spend(gang, amount)
    return MySQL.update.await('UPDATE kv_laptop_gangs SET balance = balance - ? WHERE gang = ? AND balance >= ?', { amount, gang, amount }) == 1
end

local function deposit(gang, amount)
    MySQL.query.await('INSERT INTO kv_laptop_gangs (gang, balance) VALUES (?, ?) ON DUPLICATE KEY UPDATE balance = balance + ?', { gang, amount, amount })
end

-- puts someone in a gang at a rank (gang 'none' removes them), online or offline, and saves it
local function setGang(cid, gang, level)
    local job = { name = 'none', label = 'No Gang', isboss = false, grade = { name = 'Unaffiliated', level = 0 } }
    if gang ~= 'none' then
        for _, r in ipairs(ranksOf(gang)) do
            if r.level == level then job = { name = gang, label = labelOf(gang), isboss = r.isboss, grade = { name = r.name, level = level } } end
        end
        if job.name == 'none' then return false end
    end
    return Bridge.setGang(cid, job)
end

-- a member of my gang that I'm allowed to manage
local function targetOf(c, cid)
    if type(cid) ~= 'string' then return end
    if cid == c.cid then notify(c.src, 'You cannot change your own rank.') return end
    local P = byId(cid)
    local g, name
    if P then
        g, name = P.PlayerData.gang, nameOf(P)
    else
        local ci, saved = Bridge.offline(cid)
        if not ci then return end
        g = saved
        name = ('%s %s'):format(ci.firstname or '', ci.lastname or '')
    end
    if not g or g.name ~= c.gang then notify(c.src, 'They are not in your gang.') return end
    local level = tonumber(g.grade and g.grade.level) or 0
    if not c.admin and level >= c.level then notify(c.src, 'They are your rank or above.') return end
    return { cid = cid, name = name, level = level }
end

-- the current notice, shown to every member on the map page
function Gang.notice(gang)
    return account(gang).notice
end

-- what the HQ app shows
function Gang.data(src)
    local c = context(src)
    if not c or not c.boss then return end -- the HQ is for gang bosses only
    local acc = account(c.gang)
    local entries = MySQL.query.await('SELECT text, at FROM kv_laptop_log WHERE gang = ? ORDER BY id DESC LIMIT 25', { c.gang })
    for _, e in ipairs(entries) do e.when = os.date('%d/%m %H:%M', e.at) end
    return { boss = c.boss, admin = c.admin, level = c.level, ranks = ranksOf(c.gang), balance = acc.balance, notice = acc.notice,
        log = entries }
end

local busy = {}
local function action(name, bossOnly, fn)
    RegisterNetEvent('kv-laptop:' .. name, function(data)
        local src = source
        local c = context(src)
        if type(data) ~= 'table' or not c or busy[src] or not Gang.allowed(src) then return end
        if bossOnly and not c.boss then return notify(src, 'Only a gang boss can do that.') end
        busy[src] = true -- one at a time per player, so double clicks can't run twice
        local ok, err = pcall(fn, c, data)
        busy[src] = nil
        if not ok then print('[kv-laptop] ' .. name .. ' failed: ' .. tostring(err)) end
        Gang.changed(c.gang)
    end)
end

local invites = {} -- [target source] = invite

-- puts the Y / N prompt on someone's screen
local function sendInvite(target, invite)
    local cfg = Config.Invite
    local label = labelOf(invite.gang)
    local words = { name = invite.by, gang = label }
    invite.expires = os.time() + cfg.Seconds
    invites[target] = invite
    TriggerClientEvent('kv-laptop:invite', target, { title = cfg.Title .. (invite.test and ' (test)' or ''),
        text = (cfg.Text:gsub('{(%a+)}', words)), seconds = cfg.Seconds, colour = Config.Colors[invite.gang] })
end

local function pending(target) return invites[target] and os.time() <= invites[target].expires end

action('gangHire', true, function(c, d)
    local csn = type(d.csn) == 'string' and d.csn:match('^%s*(.-)%s*$'):lower() or ''
    if csn == '' or #csn > 60 then return end
    local P, target
    for _, s in ipairs(GetPlayers()) do
        local other = player(tonumber(s))
        if other and tostring(other.PlayerData.citizenid):lower() == csn then P, target = other, tonumber(s) end
    end
    if not P then return notify(c.src, 'Nobody online has that CSN.') end
    if target == c.src then return notify(c.src, 'That is your own CSN.') end
    local g = P.PlayerData.gang
    if g and g.name and g.name ~= 'none' then return notify(c.src, 'They are already in a gang.') end
    if pending(target) then return notify(c.src, 'They already have an invite waiting.') end
    sendInvite(target, { gang = c.gang, by = c.name, from = c.src, cid = P.PlayerData.citizenid })
    notify(c.src, 'Invite sent to ' .. nameOf(P))
end)

local function answer(src, yes)
    local inv = invites[src]
    invites[src] = nil
    local P = player(src)
    if not inv or not P or P.PlayerData.citizenid ~= inv.cid or os.time() > inv.expires then
        return notify(src, 'You have no gang invite.')
    end
    TriggerClientEvent('kv-laptop:inviteClose', src)
    if inv.test then
        local result = ('Test: %s pressed %s. No gang was changed.'):format(nameOf(P), yes and 'Y (accept)' or 'N (decline)')
        notify(inv.from, result)
        if inv.from ~= src then notify(src, 'That was only a test.') end
        return
    end
    if not yes then return notify(inv.from, nameOf(P) .. ' declined the invite.') end
    local g = P.PlayerData.gang
    if g and g.name and g.name ~= 'none' then return notify(src, 'You are already in a gang.') end
    if not setGang(inv.cid, inv.gang, ranksOf(inv.gang)[1].level) then return end
    log(inv.gang, ('%s hired %s'):format(inv.by, nameOf(P)))
    notify(src, 'You joined ' .. labelOf(inv.gang))
    notify(inv.from, nameOf(P) .. ' joined the gang.')
    Gang.changed(inv.gang) -- refreshes every open laptop, theirs included
    TriggerClientEvent('kv-laptop:joined', src)
end
RegisterNetEvent('kv-laptop:inviteAnswer', function(yes)
    local src = source
    if invites[src] then answer(src, yes == true) end
end)

-- admin: preview the prompt on yourself or another player
function Gang.testInvite(src, d)
    local target = math.tointeger(d.id) or src
    local me, them = player(src), player(target)
    if not me or not them then return notify(src, 'That player is not online.') end
    if pending(target) and not invites[target].test then return notify(src, 'They have a real invite waiting.') end
    local mine = me.PlayerData.gang and me.PlayerData.gang.name
    if not mine or mine == 'none' then mine = next(Config.Colors) end
    sendInvite(target, { gang = mine, by = nameOf(me), from = src, cid = them.PlayerData.citizenid, test = true })
    if target ~= src then notify(src, 'Test invite sent.') end
end
RegisterCommand('gangaccept', function(src) if src > 0 then CreateThread(function() answer(src, true) end) end end, false)
RegisterCommand('gangdecline', function(src) if src > 0 then CreateThread(function() answer(src, false) end) end end, false)

action('gangRank', true, function(c, d)
    local level = math.tointeger(d.level)
    local t = level and targetOf(c, d.cid)
    if not t or level == t.level then return end
    if not c.admin and level > c.level then return notify(c.src, 'You cannot promote above your own rank.') end
    if not setGang(t.cid, c.gang, level) then return notify(c.src, 'Unknown rank.') end
    local rank
    for _, r in ipairs(ranksOf(c.gang)) do if r.level == level then rank = r.name end end
    log(c.gang, ('%s %s %s to %s'):format(c.name, level > t.level and 'promoted' or 'demoted', t.name, rank))
end)

action('gangKick', true, function(c, d)
    local t = targetOf(c, d.cid)
    if not t then return end
    if not setGang(t.cid, 'none', 0) then return end
    log(c.gang, ('%s removed %s'):format(c.name, t.name))
    local _, src = byId(t.cid)
    if src then notify(src, 'You were removed from the gang.') end
end)

action('gangLeave', false, function(c)
    setGang(c.cid, 'none', 0)
    log(c.gang, c.name .. ' left the gang')
    notify(c.src, 'You left the gang.')
end)

local function amountOf(d)
    local n = math.tointeger(d.amount)
    if n and n > 0 and n <= 10000000 then return n end
end

action('gangDeposit', false, function(c, d)
    local n = amountOf(d)
    if not n then return end
    if (c.P.PlayerData.money.cash or 0) < n or c.P.Functions.RemoveMoney('cash', n, 'gang-deposit') == false then
        return notify(c.src, 'You do not have that much cash.')
    end
    deposit(c.gang, n)
    log(c.gang, ('%s deposited $%d'):format(c.name, n))
end)

action('gangWithdraw', true, function(c, d)
    local n = amountOf(d)
    if not n then return end
    if not Gang.spend(c.gang, n) then return notify(c.src, 'The gang bank does not have that much.') end
    if c.P.Functions.AddMoney('cash', n, 'gang-withdraw') == false then return deposit(c.gang, n) end
    log(c.gang, ('%s withdrew $%d'):format(c.name, n))
end)

action('gangNotice', true, function(c, d)
    if type(d.text) ~= 'string' then return end
    local text = d.text:sub(1, 500)
    MySQL.query.await('INSERT INTO kv_laptop_gangs (gang, notice) VALUES (?, ?) ON DUPLICATE KEY UPDATE notice = ?', { c.gang, text, text })
    log(c.gang, c.name .. (text == '' and ' deleted the notice' or ' updated the notice board'))
end)

AddEventHandler('playerDropped', function() invites[source] = nil; busy[source] = nil end)
Gang.log = log

-- ===== admin page =====
local function colourOk(c) return type(c) == 'string' and c:match('^#%x%x%x%x%x%x$') ~= nil end

local function allGangs()
    return GANGS
end

function Gang.adminData()
    local gangs, people = {}, {}
    for name in pairs(allGangs()) do
        gangs[#gangs + 1] = { name = name, label = labelOf(name), colour = Config.Colors[name], ranks = ranksOf(name) }
    end
    table.sort(gangs, function(a, b) return a.name < b.name end)
    for _, s in ipairs(GetPlayers()) do
        local id = tonumber(s)
        local P = player(id)
        if P then
            local g = P.PlayerData.gang or {}
            people[#people + 1] = { id = id, name = nameOf(P), gang = g.name or 'none', rank = g.grade and g.grade.name }
        end
    end
    table.sort(people, function(a, b) return a.id < b.id end)
    return { list = gangs, people = people }
end

local function saveGang(name, label, colour)
    GANGS[name] = { label = label, colour = colour }
    Config.Colors[name] = colour
    return saveFile()
end

function Gang.create(src, d)
    local label = type(d.label) == 'string' and d.label:gsub('%c', ''):match('^%s*(.-)%s*$') or ''
    local name = label:lower():gsub('%s+', '_'):gsub('[^%w_]', '')
    if #name < 2 or #label > 30 or name == 'none' then return notify(src, 'Use a gang name of 2 to 30 letters or numbers.') end
    if not colourOk(d.colour) then return notify(src, 'Colour must look like #ff8800.') end
    if allGangs()[name] then return notify(src, 'That gang already exists.') end
    register(name, label)
    saveGang(name, label, d.colour)
    notify(src, 'Created ' .. label)
end

function Gang.recolour(src, d)
    if type(d.gang) ~= 'string' or not allGangs()[d.gang] then return end
    if not colourOk(d.colour) then return notify(src, 'Colour must look like #ff8800.') end
    saveGang(d.gang, labelOf(d.gang), d.colour)
    notify(src, 'Colour saved for ' .. labelOf(d.gang))
end

-- removes the gang from this file, with its members, territory, bank and notice
function Gang.delete(src, d)
    local name = d.gang
    if type(name) ~= 'string' or not GANGS[name] then return end
    local ids = {}
    for _, m in ipairs(Bridge.members(name)) do ids[m.citizenid] = true end
    for _, s in ipairs(GetPlayers()) do
        local P = player(tonumber(s))
        if P and P.PlayerData.gang and P.PlayerData.gang.name == name then ids[P.PlayerData.citizenid] = true end
    end
    for cid in pairs(ids) do setGang(cid, 'none', 0) end
    for _, q in ipairs({ 'DELETE FROM kv_laptop_hexes WHERE gang = ?', 'DELETE FROM kv_laptop_gangs WHERE gang = ?', 'DELETE FROM kv_laptop_log WHERE gang = ?' }) do
        MySQL.update.await(q, { name })
    end
    for target, inv in pairs(invites) do
        if inv.gang == name then
            invites[target] = nil
            TriggerClientEvent('kv-laptop:inviteClose', target)
        end
    end
    local label = labelOf(name)
    GANGS[name], Config.Colors[name] = nil, nil
    Bridge.removeGang(name)
    saveFile()
    Gang.changed(name)
    notify(src, 'Deleted ' .. label)
end

-- hire, change rank or remove (gang 'none') anyone who is online
function Gang.assign(src, d)
    local id = math.tointeger(d.id)
    local P = id and player(id)
    if not P or type(d.gang) ~= 'string' or (d.gang ~= 'none' and not allGangs()[d.gang]) then return end
    local old = P.PlayerData.gang and P.PlayerData.gang.name
    local level = d.gang == 'none' and 0 or math.tointeger(d.level)
    local name = nameOf(P)
    if not level or not setGang(P.PlayerData.citizenid, d.gang, level) then return notify(src, 'Unknown rank.') end
    local msg = d.gang == 'none' and 'was removed from their gang' or ('is now in ' .. labelOf(d.gang))
    notify(src, name .. ' ' .. msg)
    if id ~= src then notify(id, 'An admin changed your gang.') end
    if old and old ~= 'none' then Gang.changed(old) end
    if d.gang ~= 'none' then Gang.changed(d.gang) end
end
