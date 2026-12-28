-- Dark Chat: private groups. Every action is checked here, never trust the UI.

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_laptop_chats (
        id INT AUTO_INCREMENT PRIMARY KEY, name VARCHAR(100) NOT NULL, owner VARCHAR(60) NOT NULL)]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_laptop_chat_members (
        chat INT NOT NULL, cid VARCHAR(60) NOT NULL, PRIMARY KEY (chat, cid), INDEX (cid))]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS kv_laptop_chat_msgs (
        id INT AUTO_INCREMENT PRIMARY KEY, chat INT NOT NULL, cid VARCHAR(60) NOT NULL, alias VARCHAR(100) NOT NULL,
        body VARCHAR(1200) NOT NULL, at BIGINT NOT NULL, INDEX (chat))]])
end)

local function notify(src, msg) if Config.ChatMessages then TriggerClientEvent('chat:addMessage', src, { args = { 'Dark Chat', msg } }) end end

local function player(src)
    local P = KV.Functions.GetPlayer(src)
    if P and P.Functions.GetItemByName(Config.Item) then return P end
end

-- the VPN name if they have set one up, otherwise their CSN
local function aliasOf(cid)
    return MySQL.scalar.await('SELECT name FROM kv_laptop_vpn WHERE id = ?', { cid }) or cid
end

local function sendChats(src)
    local P = player(src)
    if not P then return end
    local cid = P.PlayerData.citizenid
    local chats = MySQL.query.await('SELECT c.id, c.name, c.owner FROM kv_laptop_chats c JOIN kv_laptop_chat_members m ON m.chat = c.id WHERE m.cid = ? ORDER BY c.id', { cid })
    for _, c in ipairs(chats) do
        c.members = MySQL.query.await('SELECT m.cid, COALESCE(v.name, m.cid) AS alias FROM kv_laptop_chat_members m LEFT JOIN kv_laptop_vpn v ON v.id = m.cid WHERE m.chat = ?', { c.id })
        c.messages = MySQL.query.await('SELECT * FROM (SELECT id, cid, alias, body, at FROM kv_laptop_chat_msgs WHERE chat = ? ORDER BY id DESC LIMIT 50) t ORDER BY id', { c.id })
    end
    TriggerClientEvent('kv-laptop:chat', src, { me = cid, chats = chats })
end

local function membersOf(chat)
    local set = {}
    for _, r in ipairs(MySQL.query.await('SELECT cid FROM kv_laptop_chat_members WHERE chat = ?', { chat })) do set[r.cid] = true end
    return set
end

-- updates everyone in the set who is online
local function push(set, note, except)
    for _, s in ipairs(GetPlayers()) do
        local src = tonumber(s)
        local P = player(src)
        if P and set[P.PlayerData.citizenid] then
            sendChats(src)
            if note and src ~= except then notify(src, note) end
        end
    end
end

local last = {}
local function action(name, fn)
    RegisterNetEvent('kv-laptop:' .. name, function(data)
        local src = source
        local P = player(src)
        if not P or type(data) ~= 'table' then return end
        fn(src, P.PlayerData.citizenid, data)
    end)
end

-- the group, only if this player is in it
local function mine(cid, id)
    return MySQL.single.await('SELECT c.id, c.name, c.owner FROM kv_laptop_chats c JOIN kv_laptop_chat_members m ON m.chat = c.id WHERE c.id = ? AND m.cid = ?', { math.tointeger(id), cid })
end

local function text(v, max)
    if type(v) ~= 'string' then return end
    v = v:match('^%s*(.-)%s*$')
    local len = utf8.len(v)
    if len and len > 0 and len <= max then return v end
end

action('chatLoad', function(src) sendChats(src) end)

action('chatCreate', function(src, cid, d)
    local name = text(d.name, 24)
    if not name then return end
    if MySQL.scalar.await('SELECT COUNT(*) FROM kv_laptop_chats WHERE owner = ?', { cid }) >= 10 then return notify(src, 'You already own 10 groups.') end
    local id = MySQL.insert.await('INSERT INTO kv_laptop_chats (name, owner) VALUES (?, ?)', { name, cid })
    MySQL.insert.await('INSERT INTO kv_laptop_chat_members (chat, cid) VALUES (?, ?)', { id, cid })
    sendChats(src)
end)

action('chatAdd', function(src, cid, d)
    local c, csn = mine(cid, d.chat), text(d.csn, 60)
    if not c or c.owner ~= cid or not csn then return end
    local found = Bridge.exists(csn) and csn
    if not found then return notify(src, 'Nobody has that CSN.') end
    local set = membersOf(c.id)
    if set[found] then return notify(src, 'They are already in the group.') end
    local count = 0
    for _ in pairs(set) do count = count + 1 end
    if count >= 20 then return notify(src, 'This group is full.') end
    MySQL.insert.await('INSERT IGNORE INTO kv_laptop_chat_members (chat, cid) VALUES (?, ?)', { c.id, found })
    push(membersOf(c.id))
    notify(src, 'Member added.')
end)

action('chatSend', function(src, cid, d)
    local c, body = mine(cid, d.chat), text(d.body, 300)
    if not c or not body then return end
    if GetGameTimer() - (last[cid] or -1000) < 1000 then return notify(src, 'Slow down a little.') end
    last[cid] = GetGameTimer()
    MySQL.insert.await('INSERT INTO kv_laptop_chat_msgs (chat, cid, alias, body, at) VALUES (?, ?, ?, ?, ?)', { c.id, cid, aliasOf(cid), body, os.time() })
    push(membersOf(c.id), 'New message in ' .. c.name, src)
end)

-- the owner removes someone, or a member leaves; the owner leaving deletes the group
action('chatLeave', function(src, cid, d)
    local c = mine(cid, d.chat)
    if not c then return end
    local who = text(d.csn, 60) or cid
    if who ~= cid and c.owner ~= cid then return end
    local set = membersOf(c.id)
    if who == c.owner then
        for _, q in ipairs({ 'DELETE FROM kv_laptop_chat_msgs WHERE chat = ?', 'DELETE FROM kv_laptop_chat_members WHERE chat = ?', 'DELETE FROM kv_laptop_chats WHERE id = ?' }) do
            MySQL.update.await(q, { c.id })
        end
    else
        MySQL.update.await('DELETE FROM kv_laptop_chat_members WHERE chat = ? AND cid = ?', { c.id, who })
    end
    push(set)
end)
