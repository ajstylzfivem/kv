local S, SQ3 = Config.HexSize, math.sqrt(3)

MySQL.ready(function()
    MySQL.query([[CREATE TABLE IF NOT EXISTS kv_laptop_hexes (
        q INT NOT NULL, r INT NOT NULL, gang VARCHAR(50) NOT NULL, points INT NOT NULL DEFAULT 0,
        PRIMARY KEY (q, r, gang))]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_laptop_mail (
        id INT AUTO_INCREMENT PRIMARY KEY, owner VARCHAR(60) NOT NULL, sender VARCHAR(80) NOT NULL,
        subject VARCHAR(80) NOT NULL, body VARCHAR(1000) NOT NULL, seen TINYINT NOT NULL DEFAULT 0, INDEX (owner))]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_laptop_vpn (
        id VARCHAR(60) PRIMARY KEY, name VARCHAR(100) NOT NULL)]])
    -- adds the upkeep column to tables made by the old version
    local has = MySQL.scalar.await([[SELECT COUNT(*) FROM information_schema.columns
        WHERE table_schema = DATABASE() AND table_name = 'kv_laptop_hexes' AND column_name = 'paid_until']])
    if has == 0 then
        MySQL.query.await('ALTER TABLE kv_laptop_hexes ADD COLUMN paid_until BIGINT NOT NULL DEFAULT 0')
    end
    local hasTest = MySQL.scalar.await([[SELECT COUNT(*) FROM information_schema.columns
        WHERE table_schema = DATABASE() AND table_name = 'kv_laptop_hexes' AND column_name = 'test']])
    if hasTest == 0 then
        MySQL.query.await('ALTER TABLE kv_laptop_hexes ADD COLUMN test TINYINT NOT NULL DEFAULT 0')
    end
    -- one time: moves hexes from the old fixed grid to centre coordinates, in the same place on the map
    local centred = MySQL.scalar.await([[SELECT COUNT(*) FROM information_schema.columns
        WHERE table_schema = DATABASE() AND table_name = 'kv_laptop_hexes' AND column_name = 'centred']])
    if centred == 0 then
        MySQL.query.await('ALTER TABLE kv_laptop_hexes ADD COLUMN centred TINYINT NOT NULL DEFAULT 1')
        MySQL.update.await('UPDATE kv_laptop_hexes SET q = ROUND(? * (q + r / 2)), r = ROUND(? * r)', { S * SQ3, S * 1.5 })
    end
end)

local U = Config.Upkeep
local FULL = Config.SalesToFull
local NEEDED = math.ceil(FULL * U.At / 100) -- sales needed to owe upkeep

-- how long one payment lasts: the admin's timer if one is set, otherwise the config value
local function payMinutes()
    return tonumber(GetResourceKvpString('upkeep:minutes')) or math.floor(U.EveryHours * 60)
end

-- seconds between decay steps: the admin's setting if there is one, otherwise the config value
local function decayEvery()
    return tonumber(GetResourceKvpString('decay:every')) or math.floor((Config.DecayEveryMinutes or 0) * 60)
end

-- hexes lose one sale's worth every step, including time the server was off.
-- Only hexes below the owned line decay; owned ones only drop when their timer runs out.
local function decay(now)
    local every = decayEvery()
    local last = tonumber(GetResourceKvpString('decay:last'))
    if every <= 0 or not last then return SetResourceKvp('decay:last', tostring(now)) end
    local steps = (now - last) // every
    if steps < 1 then return end
    SetResourceKvp('decay:last', tostring(last + steps * every)) -- saved first so it can't apply twice
    MySQL.update.await('UPDATE kv_laptop_hexes SET points = GREATEST(points - ?, 0) WHERE points < ?', { steps, NEEDED })
end

-- Runs whenever hexes are used, so deadlines still count across restarts.
-- paid_until: 0 = below the threshold, otherwise the time the next payment is due
local function sweep()
    local now = os.time()
    decay(now)
    MySQL.update.await('UPDATE kv_laptop_hexes SET points = ?, paid_until = 0 WHERE points >= ? AND paid_until > 0 AND paid_until < ?',
        { math.floor(FULL * U.DropTo / 100), NEEDED, now - math.floor(U.GraceHours * 3600) })
    -- another gang already holds this hex: the challenger is due straight away and takes it by paying
    MySQL.update.await([[UPDATE kv_laptop_hexes h JOIN kv_laptop_hexes o
        ON o.q = h.q AND o.r = h.r AND o.gang <> h.gang AND o.points >= ? AND o.paid_until > 0
        SET h.paid_until = ? WHERE h.points >= ? AND h.paid_until = 0]], { NEEDED, now, NEEDED })
    MySQL.update.await('UPDATE kv_laptop_hexes SET paid_until = ? WHERE points >= ? AND paid_until = 0',
        { now + payMinutes() * 60, NEEDED }) -- a newly owned hex starts with a full timer
    -- timer ran out: back to the owned line (At %) until someone pays
    MySQL.update.await('UPDATE kv_laptop_hexes SET points = ? WHERE points > ? AND paid_until > 0 AND paid_until <= ?', { NEEDED, NEEDED, now })
end

local function notify(src, msg)
    if Config.ChatMessages then TriggerClientEvent('chat:addMessage', src, { args = { 'Laptop', msg } }) end
end

local function gangOf(src)
    local P = KV.Functions.GetPlayer(src)
    local g = P and P.PlayerData.gang
    if g and g.name and Gang.exists(g.name) then return g.name, g.label or g.name end
end

-- q, r hold a hex centre's world x, y in metres. All hexes sit on one shared honeycomb, so neighbours
-- join edge to edge. The very first hex is centred where you sell, and the rest line up with it.
local W = S * SQ3 -- hex width
local SIDES = { { W, 0 }, { -W, 0 }, { W / 2, S * 1.5 }, { -W / 2, S * 1.5 }, { W / 2, -S * 1.5 }, { -W / 2, -S * 1.5 } }

local function round(n) return math.floor(n + 0.5) end

-- centre of the honeycomb cell covering x, y, lined up with the hex a
local function cellAt(x, y, a)
    local dx, dy = x - a.q, y - a.r
    local q, r = (SQ3 / 3 * dx - dy / 3) / S, (2 / 3 * dy) / S
    local s = -q - r
    local rq, rr, rs = round(q), round(r), round(s)
    local dq, dr, ds = math.abs(rq - q), math.abs(rr - r), math.abs(rs - s)
    if dq > dr and dq > ds then rq = -rr - rs elseif dr > ds then rr = -rq - rs end
    return round(a.q + W * (rq + rr / 2)), round(a.r + S * 1.5 * rr)
end

local function same(x, y, h) return math.abs(x - h.q) < S / 2 and math.abs(y - h.r) < S / 2 end

local function find(x, y, list)
    for _, h in ipairs(list) do if same(x, y, h) then return h end end
end

-- where a sale at x, y counts, and whether that's a new hex
local function hexAt(x, y, hexes)
    local a
    for _, h in ipairs(hexes) do -- always line up with the same one, so rounding can't creep
        if not a or h.q < a.q or (h.q == a.q and h.r < a.r) then a = h end
    end
    if not a then return round(x), round(y), true end
    local q, r = cellAt(x, y, a)
    local h = find(q, r, hexes)
    if h then return h.q, h.r, false end
    return q, r, true
end

-- snaps hexes saved by earlier versions onto the shared honeycomb; the strongest one stays put
local function realign()
    local placed = {}
    for _, h in ipairs(MySQL.query.await('SELECT q, r FROM kv_laptop_hexes GROUP BY q, r ORDER BY MAX(points) DESC, q, r')) do
        local q, r = h.q, h.r
        if placed[1] then
            q, r = cellAt(h.q, h.r, placed[1])
            -- cell already taken: walk outwards to the nearest free one
            local queue, i = { { q = q, r = r } }, 1
            while find(queue[i].q, queue[i].r, placed) do
                for _, o in ipairs(SIDES) do queue[#queue + 1] = { q = round(queue[i].q + o[1]), r = round(queue[i].r + o[2]) } end
                i = i + 1
            end
            q, r = queue[i].q, queue[i].r
        end
        if q ~= h.q or r ~= h.r then
            MySQL.update.await('UPDATE IGNORE kv_laptop_hexes SET q = ?, r = ? WHERE q = ? AND r = ?', { q, r, h.q, h.r })
        end
        placed[#placed + 1] = { q = q, r = r }
    end
end

-- Call from your drug selling script, SERVER side, after a sale succeeds:
--   exports['kv-laptop']:DrugSale(source)
local viewers, sendLaptop = {} -- players with the laptop open

MySQL.ready(function()
    Wait(2000) -- let the table setup above finish
    realign()
end)
local placing = false -- one sale at a time, so two can't claim overlapping spots

local function drugSale(src, amount)
    local gang = gangOf(src)
    if not gang then return false end
    local pos = GetEntityCoords(GetPlayerPed(src))
    local n = math.min(FULL, math.max(1, math.floor(tonumber(amount) or 1)))
    CreateThread(function()
        sweep()
        while placing do Wait(0) end
        placing = true
        local ok, err = pcall(function()
            local q, r = hexAt(pos.x, pos.y, MySQL.query.await('SELECT q, r FROM kv_laptop_hexes'))
            MySQL.insert.await('INSERT INTO kv_laptop_hexes (q, r, gang, points) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE points = LEAST(points + ?, ?), test = 0',
                { q, r, gang, n, n, FULL })
        end)
        placing = false
        if not ok then print('[kv-laptop] sale not saved: ' .. tostring(err)) end
        sweep() -- starts the upkeep clock if this sale crossed the threshold
        for viewer in pairs(viewers) do sendLaptop(viewer, true, true) end -- live map update
    end)
    return true
end
exports('DrugSale', drugSale)

if Config.TestCommand then
    RegisterCommand(Config.TestCommand, function(src)
        if src > 0 and not drugSale(src) then notify(src, 'You are not in a gang.') end
    end, true)
end

local function idOf(src)
    local P = KV.Functions.GetPlayer(src)
    return P and P.PlayerData.citizenid
end

local function inboxOf(id)
    return MySQL.query.await('SELECT id, sender, subject, body, seen FROM kv_laptop_mail WHERE owner = ? ORDER BY id DESC LIMIT 50', { id })
end

-- other scripts can email players: exports['kv-laptop']:SendMail(citizenid, sender, subject, body)
local function sendMail(owner, sender, subject, body)
    MySQL.insert.await('INSERT INTO kv_laptop_mail (owner, sender, subject, body) VALUES (?, ?, ?, ?)',
        { owner, sender:sub(1, 80), subject:sub(1, 80), body:sub(1, 1000) })
    for _, s in ipairs(GetPlayers()) do
        if idOf(tonumber(s)) == owner then notify(tonumber(s), 'New email from ' .. sender) end
    end
end
exports('SendMail', function(...)
    local args = { ... }
    CreateThread(function() sendMail(table.unpack(args)) end)
end)

local function hasVpn(src)
    local P = KV.Functions.GetPlayer(src)
    return P ~= nil and P.Functions.GetItemByName(Config.VpnItem) ~= nil
end

-- the name typed into the VPN, only while the player still carries it
local function vpnName(src)
    if not hasVpn(src) then return nil end
    return MySQL.scalar.await('SELECT name FROM kv_laptop_vpn WHERE id = ?', { idOf(src) })
end

local function isAdmin(src)
    return IsPlayerAceAllowed(src, Config.AdminAce)
end

-- map calibration: the same method as the MDT's, but saved by the laptop itself
local function calPoints()
    local raw = GetResourceKvpString('cal:points')
    return raw and json.decode(raw) or {}
end

local function mapBounds()
    local raw = GetResourceKvpString('cal:bounds')
    return raw and json.decode(raw) or Config.Bounds
end

local function calibrate(src, a)
    if a.reset then
        DeleteResourceKvp('cal:bounds'); DeleteResourceKvp('cal:points')
        return { ok = true }
    end
    local fx, fy = tonumber(a.fx), tonumber(a.fy)
    if not fx or not fy or fx < 0 or fx > 1 or fy < 0 or fy > 1 then return { error = 'Click on the map' } end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return { error = 'Could not find your position' } end
    local pos = GetEntityCoords(ped)
    local base = Config.Bounds
    local W, H = base.maxX - base.minX, base.maxY - base.minY

    -- keep up to 8 spots; a new spot near an old one replaces it
    local pts, keep = calPoints(), {}
    for _, p in ipairs(pts) do
        if (p.x - pos.x) ^ 2 + (p.y - pos.y) ^ 2 > 400 ^ 2 then keep[#keep + 1] = p end
    end
    keep[#keep + 1] = { x = pos.x, y = pos.y, fx = fx, fy = fy }
    while #keep > 8 do table.remove(keep, 1) end
    SetResourceKvp('cal:points', json.encode(keep))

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
    SetResourceKvp('cal:bounds', json.encode({ minX = minX, maxX = minX + W, minY = maxY - H, maxY = maxY }))
    return { ok = true, points = #keep }
end

-- everyone in the gang: saved characters (offline too), overlaid with who is online right now
local rosters = {} -- [gang] = { at = time, rows = saved members }, so the database isn't hit every update

local function member(id, ci, g, online)
    local grade = g.grade or {}
    local name = (('%s %s'):format(ci.firstname or '', ci.lastname or '')):match('^%s*(.-)%s*$')
    return { id = id, name = name ~= '' and name or id, rank = grade.name or 'Member', level = tonumber(grade.level) or 0,
        boss = g.isboss == true, online = online }
end

local serials = {} -- laptop serial each player has open

local function membersOf(gang)
    local c = rosters[gang]
    if not c or os.time() - c.at >= 30 then
        c = { at = os.time(), rows = {} }
        local ok, rows = pcall(Bridge.members, gang)
        if ok then
            for _, r in ipairs(rows) do
                c.rows[r.citizenid] = member(r.citizenid, r.charinfo, r.gang, false)
            end
        else
            print('[kv-laptop] could not read gang members: ' .. tostring(rows))
        end
        rosters[gang] = c
    end
    local all = {}
    for id, m in pairs(c.rows) do all[id] = m end
    for _, s in ipairs(GetPlayers()) do
        local P = KV.Functions.GetPlayer(tonumber(s))
        if P then
            local pd = P.PlayerData
            -- live data wins: someone just hired shows up, someone just removed drops off
            all[pd.citizenid] = (pd.gang and pd.gang.name == gang) and member(pd.citizenid, pd.charinfo or {}, pd.gang, true) or nil
        end
    end
    local list = {}
    for _, m in pairs(all) do list[#list + 1] = m end
    table.sort(list, function(a, b)
        if a.level ~= b.level then return a.level > b.level end
        if a.online ~= b.online then return a.online end
        return a.name:lower() < b.name:lower()
    end)
    return list
end

function sendLaptop(src, refresh, live)
    viewers[src] = true
    local gang, label = gangOf(src)
    sweep()
    local vpn = vpnName(src)
    local admin = isAdmin(src)
    local P = KV.Functions.GetPlayer(src)
    local job = P and P.PlayerData.job
    local police = job ~= nil and Config.PoliceJobs[job.name] == true
    local territory = gang ~= nil -- only gang members get the hexes
    local now, hexes, due = os.time(), {}, 0
    for _, row in ipairs(MySQL.query.await('SELECT q, r, gang, points, paid_until FROM kv_laptop_hexes ORDER BY points DESC, paid_until > UNIX_TIMESTAMP() DESC, paid_until')) do
        row.percent = math.min(100, math.floor(row.points * 100 / FULL))
        row.owned = row.points >= NEEDED
        row.due = row.owned and row.paid_until <= now
        if row.due and row.gang == gang then due = due + 1 end
        -- seconds left to pay (if due) or until the next payment
        if row.owned then row.left = row.paid_until + (row.due and math.floor(U.GraceHours * 3600) or 0) - now end
        hexes[#hexes + 1] = row -- every gang's hex is shown
    end
    local pos = GetEntityCoords(GetPlayerPed(src))
    local gangNames
    if admin then
        gangNames = {}
        for name in pairs(Config.Colors) do gangNames[#gangNames + 1] = name end
        table.sort(gangNames)
    end
    local calibration
    if admin then calibration = { calibrated = GetResourceKvpString('cal:bounds') ~= nil, points = #calPoints() } end
    TriggerClientEvent(live and 'kv-laptop:live' or 'kv-laptop:show', src, {
        police = police, gang = gang, label = label, id = idOf(src), serial = serials[src], mail = inboxOf(idOf(src)), vpn = vpn, pos = { x = pos.x, y = pos.y }, hexes = territory and hexes or {}, size = S, full = FULL, refresh = refresh,
        due = due, at = U.At, cost = U.Cost, payWith = U.PayWith,
        colors = Config.Colors, bounds = mapBounds(),
        admin = admin, calibration = calibration, timer = admin and payMinutes() or nil,
        decay = admin and { hours = math.floor(decayEvery() * (NEEDED - 1) / 3600 + 0.5), from = math.floor((NEEDED - 1) * 100 / FULL) } or nil,
        members = vpn and gang and membersOf(gang) or {}, hq = vpn and gang and Gang.data(src) or nil, notice = vpn and gang and Gang.notice(gang) or nil, gangs = gangNames, manage = admin and Gang.adminData() or nil,
    })
end

local function hasLaptop(src)
    local P = KV.Functions.GetPlayer(src)
    return P ~= nil and P.Functions.GetItemByName(Config.Item) ~= nil
end

local function serialOf(src, used)
    local ok, serial = pcall(Bridge.serial, src, used)
    return ok and serial or nil
end

local function openFor(src, used)
    if not hasLaptop(src) then return notify(src, 'You need a laptop.') end
    serials[src] = serialOf(src, type(used) == 'table' and used or nil)
    sendLaptop(src)
end

KV.Functions.CreateUseableItem(Config.Item, openFor)

RegisterNetEvent('kv-laptop:open', function()
    openFor(source)
end)

local function takeMoney(src)
    return Bridge.pay(src, U.PayWith, U.Cost, 'hex-upkeep')
end

-- pays upkeep on one hex only: the one the player clicked
local function payUpkeep(src, data, take, broke)
    local gang = gangOf(src)
    local q, r = type(data) == 'table' and math.tointeger(data.q), type(data) == 'table' and math.tointeger(data.r)
    if not gang or not q or not r or not hasLaptop(src) or not vpnName(src) then return end
    sweep()
    local now = os.time()
    local h = MySQL.single.await('SELECT paid_until FROM kv_laptop_hexes WHERE q = ? AND r = ? AND gang = ? AND points >= ? AND paid_until <= ?',
        { q, r, gang, NEEDED, now })
    if not h then return sendLaptop(src, true) end -- nothing owed on it
    -- mark as paid first so two people clicking at once can't both be charged
    local claimed = MySQL.update.await('UPDATE kv_laptop_hexes SET paid_until = ? WHERE q = ? AND r = ? AND gang = ? AND paid_until <= ?',
        { now + payMinutes() * 60, q, r, gang, now })
    if claimed == 1 then
        if take(src, gang) then
            MySQL.update.await('UPDATE kv_laptop_hexes SET points = ? WHERE q = ? AND r = ? AND gang = ?', { FULL, q, r, gang }) -- paying fills the hex to 100%
            notify(src, ('Paid upkeep on this hex: $%d'):format(U.Cost))
            -- whoever pays holds the hex: any other gang at the owned line drops back
            MySQL.update.await('UPDATE kv_laptop_hexes SET points = ?, paid_until = 0 WHERE q = ? AND r = ? AND gang <> ? AND points >= ?',
                { math.min(NEEDED - 1, math.floor(FULL * U.DropTo / 100)), q, r, gang, NEEDED })
            local P = KV.Functions.GetPlayer(src)
            local ci = P.PlayerData.charinfo or {}
            Gang.log(gang, ('%s paid upkeep on a hex'):format(ci.firstname or 'Someone'))
        else
            MySQL.update.await('UPDATE kv_laptop_hexes SET paid_until = ? WHERE q = ? AND r = ? AND gang = ?', { h.paid_until, q, r, gang }) -- same deadline as before
            notify(src, broke)
        end
    end
    sendLaptop(src, true)
end

RegisterNetEvent('kv-laptop:pay', function(data)
    payUpkeep(source, data, takeMoney, 'Not enough money to pay the upkeep.')
end)

RegisterNetEvent('kv-laptop:payBank', function(data)
    local src = source
    if not Gang.data(src) then return end -- bosses only
    payUpkeep(src, data, function(_, gang) return Gang.spend(gang, U.Cost) end, 'The gang bank cannot cover that.')
end)

function Gang.allowed(src)
    return hasLaptop(src) and vpnName(src) ~= nil
end

-- something about a gang changed: forget the cached member list and update open laptops
function Gang.changed(gang)
    rosters[gang] = nil
    for viewer in pairs(viewers) do sendLaptop(viewer, true, true) end
end

local lastMail = {}
local function mailAction(name, fn)
    RegisterNetEvent('kv-laptop:' .. name, function(data)
        local src = source
        if type(data) ~= 'table' or not hasLaptop(src) then return end
        local id = idOf(src)
        if fn(src, id, data) then TriggerClientEvent('kv-laptop:mail', src, inboxOf(id)) end
    end)
end

mailAction('mailSend', function(src, id, d)
    if type(d.to) ~= 'string' or type(d.body) ~= 'string' or type(d.subject) ~= 'string' or d.body == '' then return end
    local to = d.to:gsub('%s', ''):gsub('@ls%.mail$', '')
    if to == '' or #to > 60 then return end
    if os.time() - (lastMail[id] or 0) < 5 then notify(src, 'Wait a few seconds before sending again.') return true end
    lastMail[id] = os.time()
    sendMail(to, id .. '@ls.mail', d.subject ~= '' and d.subject or '(no subject)', d.body)
    notify(src, 'Email sent.')
    return true
end)
mailAction('mailRead', function(_, id, d)
    MySQL.update.await('UPDATE kv_laptop_mail SET seen = 1 WHERE id = ? AND owner = ?', { tonumber(d.id), id })
end)
mailAction('mailDelete', function(_, id, d)
    MySQL.update.await('DELETE FROM kv_laptop_mail WHERE id = ? AND owner = ?', { tonumber(d.id), id })
    return true
end)

-- admin tools: every one is checked here, never trust the UI
local function adminAction(name, fn)
    RegisterNetEvent('kv-laptop:' .. name, function(data)
        local src = source
        if type(data) ~= 'table' or not isAdmin(src) or not hasLaptop(src) then return end
        fn(src, data)
        for viewer in pairs(viewers) do sendLaptop(viewer, true, true) end
    end)
end

adminAction('adminCalibrate', function(src, d)
    local res = calibrate(src, { fx = d.fx, fy = d.fy, reset = d.reset == true })
    if res.error then return notify(src, res.error) end
    notify(src, d.reset and 'Map calibration reset.' or ('Map calibrated from %d spot(s).'):format(res.points))
end)

-- percent 0 removes the hex
adminAction('adminHex', function(src, d)
    local q, r, pct = math.tointeger(d.q), math.tointeger(d.r), tonumber(d.percent)
    if not q or not r or not pct or type(d.gang) ~= 'string' then return end
    local points = math.ceil(FULL * math.max(0, math.min(100, pct)) / 100)
    MySQL.update.await('UPDATE kv_laptop_hexes SET points = ?, paid_until = IF(? >= ?, paid_until, 0) WHERE q = ? AND r = ? AND gang = ?',
        { points, points, NEEDED, q, r, d.gang })
    if points == 0 then -- only the admin's Remove button deletes a single hex
        MySQL.update.await('DELETE FROM kv_laptop_hexes WHERE q = ? AND r = ? AND gang = ?', { q, r, d.gang })
    end
    sweep()
end)

-- one timer for every hex: sets the time left on all owned hexes, and how long each payment lasts
-- from now on (saved across restarts). 0 only makes them all due now (the grace time then starts)
adminAction('adminUpkeep', function(src, d)
    local mins = tonumber(d.minutes)
    if not mins or mins ~= mins then return end
    mins = math.floor(math.max(0, math.min(43200, mins))) -- up to 30 days
    if mins > 0 then SetResourceKvp('upkeep:minutes', tostring(mins)) end
    sweep()
    MySQL.update.await([[UPDATE kv_laptop_hexes h LEFT JOIN kv_laptop_hexes o
        ON o.q = h.q AND o.r = h.r AND o.gang <> h.gang AND o.points >= ?
            AND (o.points > h.points OR (o.points = h.points AND o.paid_until < h.paid_until))
        SET h.paid_until = ? WHERE h.points >= ? AND o.gang IS NULL]], { NEEDED, os.time() + mins * 60, NEEDED })
    notify(src, mins > 0 and ('Upkeep timer for all hexes set to %dh %dm.'):format(mins // 60, mins % 60)
        or 'All owned hexes are now due.')
end)

-- hours = how long the highest unowned hex takes to reach 0%; 0 turns decay off
adminAction('adminDecay', function(src, d)
    local hours = tonumber(d.hours)
    if not hours or hours ~= hours then return end
    hours = math.max(0, math.min(720, hours)) -- up to 30 days
    sweep() -- settles anything owed at the old speed
    local every = hours > 0 and math.max(60, math.floor(hours * 3600 / math.max(1, NEEDED - 1))) or 0
    SetResourceKvp('decay:every', tostring(every))
    SetResourceKvp('decay:last', tostring(os.time()))
    notify(src, every > 0 and 'Hex decay speed saved.' or 'Hex decay turned off.')
end)

-- test (admin menu): five fake sales by a gang on the hex the admin is standing in
adminAction('adminHere', function(src, d)
    if type(d.gang) ~= 'string' or not Config.Colors[d.gang] then return end
    local pos = GetEntityCoords(GetPlayerPed(src))
    local n = math.max(1, math.ceil(FULL / 4))
    sweep()
    while placing do Wait(0) end
    placing = true
    local ok, err = pcall(function()
        local q, r = hexAt(pos.x, pos.y, MySQL.query.await('SELECT q, r FROM kv_laptop_hexes'))
        MySQL.insert.await('INSERT INTO kv_laptop_hexes (q, r, gang, points, test) VALUES (?, ?, ?, ?, 1) ON DUPLICATE KEY UPDATE points = LEAST(points + ?, ?)',
            { q, r, d.gang, n, n, FULL })
        sweep()
        local points = MySQL.scalar.await('SELECT points FROM kv_laptop_hexes WHERE q = ? AND r = ? AND gang = ?', { q, r, d.gang })
        notify(src, ('%s is now at %d%% on this hex.'):format(d.gang, math.floor((points or 0) * 100 / FULL)))
    end)
    placing = false
    if not ok then print('[kv-laptop] test sale failed: ' .. tostring(err)) end
end)

-- test: one fake sale by another gang on the clicked hex
adminAction('adminSale', function(src, d)
    local q, r = math.tointeger(d.q), math.tointeger(d.r)
    if not q or not r or type(d.gang) ~= 'string' or not Config.Colors[d.gang] then return end
    if not MySQL.scalar.await('SELECT 1 FROM kv_laptop_hexes WHERE q = ? AND r = ? LIMIT 1', { q, r }) then return end
    sweep()
    -- a new row is marked as a test hex, a gang's existing row keeps its own mark
    MySQL.insert.await('INSERT INTO kv_laptop_hexes (q, r, gang, points, test) VALUES (?, ?, ?, 1, 1) ON DUPLICATE KEY UPDATE points = LEAST(points + 1, ?)',
        { q, r, d.gang, FULL })
    sweep()
end)

adminAction('adminTestInvite', function(src, d) Gang.testInvite(src, d) end)
adminAction('adminCreateGang', function(src, d) Gang.create(src, d) end)
adminAction('adminDeleteGang', function(src, d) Gang.delete(src, d) end)
adminAction('adminColour', function(src, d) Gang.recolour(src, d) end)
adminAction('adminAssign', function(src, d) Gang.assign(src, d) end)

adminAction('adminClear', function(src, d)
    if type(d.gang) ~= 'string' then return end
    MySQL.update.await('DELETE FROM kv_laptop_hexes WHERE gang = ?', { d.gang })
    notify(src, 'Removed all hexes for ' .. d.gang)
end)

-- fake hexes to see how the map looks; marked so they can be removed without touching real ones
adminAction('adminSpawn', function(src, d)
    if d.clear then
        MySQL.update.await('DELETE FROM kv_laptop_hexes WHERE test = 1')
        return notify(src, 'Test hexes removed.')
    end
    if type(d.gang) ~= 'string' or d.gang == '' or #d.gang > 50 then return end
    local pos = GetEntityCoords(GetPlayerPed(src))
    local x, y = tonumber(d.x) or pos.x, tonumber(d.y) or pos.y
    if math.abs(x) > 20000 or math.abs(y) > 20000 then return end
    local points = math.max(1, math.ceil(FULL * math.max(1, math.min(100, tonumber(d.percent) or 100)) / 100))
    while placing do Wait(0) end
    placing = true
    local ok, err = pcall(function()
        local hexes = MySQL.query.await('SELECT q, r FROM kv_laptop_hexes')
        local q, r = hexAt(x, y, hexes)
        local spots = { { q, r } }
        if d.cluster then
            for _, o in ipairs(SIDES) do
                local nq, nr = hexAt(q + o[1], r + o[2], #hexes > 0 and hexes or { { q = q, r = r } })
                spots[#spots + 1] = { nq, nr }
            end
        end
        for _, p in ipairs(spots) do -- IGNORE: never overwrites a hex the gang already has
            MySQL.insert.await('INSERT IGNORE INTO kv_laptop_hexes (q, r, gang, points, test) VALUES (?, ?, ?, ?, 1)', { p[1], p[2], d.gang, points })
        end
    end)
    placing = false
    if not ok then print('[kv-laptop] test hex failed: ' .. tostring(err)) end
    sweep()
end)

KV.Functions.CreateUseableItem(Config.VpnItem, function(src)
    if vpnName(src) then return notify(src, 'Your VPN is already set up.') end
    TriggerClientEvent('kv-laptop:vpn', src)
end)

RegisterNetEvent('kv-laptop:vpnName', function(name)
    local src = source
    if type(name) ~= 'string' or not hasVpn(src) or vpnName(src) then return end
    name = name:match('^%s*(.-)%s*$')
    if name == '' or #name > 100 then return end
    MySQL.query.await('INSERT INTO kv_laptop_vpn (id, name) VALUES (?, ?)', { idOf(src), name })
    notify(src, 'VPN connected as ' .. name)
    if hasLaptop(src) then sendLaptop(src, true) end
end)

RegisterNetEvent('kv-laptop:refresh', function()
    local src = source
    if hasLaptop(src) then sendLaptop(src, true) end
end)

RegisterNetEvent('kv-laptop:closed', function()
    viewers[source] = nil
end)
AddEventHandler('playerDropped', function()
    viewers[source] = nil
end)

-- decays hexes even when nobody has a laptop open
CreateThread(function()
    while true do
        Wait(30000)
        sweep()
    end
end)

-- keeps open laptops up to date
CreateThread(function()
    while true do
        Wait(math.floor(math.max(1, Config.UpdateSeconds) * 1000))
        for viewer in pairs(viewers) do
            if hasLaptop(viewer) then sendLaptop(viewer, true, true) else viewers[viewer] = nil end
        end
    end
end)
