local KV = exports['kv-core']:GetCoreObject()
local newChar, busy = {}, {}

local function decode(value, default)
    if type(value) ~= 'string' then return default end
    local ok, result = pcall(json.decode, value)
    if ok and result ~= nil then return result end
    return default
end

local function getLicense(src) return KV.Functions.GetIdentifier(src, 'license') end

local function listCharacters(src)
    local rows = MySQL.query.await(
        'SELECT citizenid, cid, charinfo, job, money, metadata, position, last_updated FROM players WHERE license = ? ORDER BY cid ASC',
        { getLicense(src) }) or {}
    local list = {}
    for _, row in ipairs(rows) do
        local ci = decode(row.charinfo, {})
        local job = decode(row.job, {})
        local money = decode(row.money, {})
        local md = decode(row.metadata, {})
        list[#list + 1] = {
            citizenid = row.citizenid, cid = tonumber(row.cid) or 1,
            firstname = ci.firstname, lastname = ci.lastname, birthdate = ci.birthdate,
            nationality = ci.nationality, gender = ci.gender or 0,
            job = job.label and (job.label .. ((job.grade and job.grade.name) and (' - ' .. job.grade.name) or '')) or 'Civilian',
            cash = money.cash or 0, bank = money.bank or 0,
            skin = md.skin, pos = decode(row.position, nil),
            last = tonumber(row.last_updated) or 0,
        }
    end
    return list
end

local function sendCharacters(src)
    TriggerClientEvent('kv-mc:client:open', src, listCharacters(src), {
        max = Config.MaxCharacters,
        allowDelete = Config.AllowDelete,
        serverName = KV.Config.ServerName,
    })
end

local function fail(src, msg)
    TriggerClientEvent('kv-mc:client:error', src, msg)
end

-- kv-core asks us to show character select
AddEventHandler('KV:Server:RequestCharacterSelect', function(src)
    sendCharacters(src)
end)

-- Continue as an existing character --------------------------------------------
RegisterNetEvent('kv-mc:server:select', function(citizenid)
    local src = source
    if busy[src] or type(citizenid) ~= 'string' or KV.Functions.GetPlayer(src) then return end
    busy[src] = true

    local row = MySQL.single.await('SELECT license FROM players WHERE citizenid = ?', { citizenid })
    if not row or row.license ~= getLicense(src) then
        busy[src] = nil
        return
    end

    TriggerClientEvent('kv-mc:client:accepted', src, 'continue')
    local Player = KV.Player.Login(src, citizenid)
    busy[src] = nil
    if not Player then sendCharacters(src) end
end)

-- Create a character -------------------------------------------------------------
local function cleanName(s)
    if type(s) ~= 'string' then return nil end
    s = s:gsub('^%s+', '')
    s = s:gsub('%s+$', '')
    if #s < 2 or #s > 16 then return nil end
    if not s:match("^[%a\128-\255' %-]+$") then return nil end
    return s:sub(1, 1):upper() .. s:sub(2)
end

local function cleanDob(s)
    local y, m, d = tostring(s):match('^(%d%d%d%d)%-(%d%d?)%-(%d%d?)$')
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if not y or not m or not d or m < 1 or m > 12 or d < 1 or d > 31 then return nil end
    local now = tonumber(os.date('%Y'))
    if y < now - 90 or y > now - 18 then return nil end
    return ('%04d-%02d-%02d'):format(y, m, d)
end

RegisterNetEvent('kv-mc:server:create', function(data)
    local src = source
    if busy[src] or type(data) ~= 'table' or KV.Functions.GetPlayer(src) then return end

    local ci = type(data.charinfo) == 'table' and data.charinfo or {}
    local first, last = cleanName(ci.firstname), cleanName(ci.lastname)
    if not first or not last then return fail(src, 'Names must be 2 to 16 letters.') end
    local dob = cleanDob(ci.birthdate)
    if not dob then return fail(src, 'Passengers must be between 18 and 90 years old.') end
    local gender = tonumber(ci.gender) == 1 and 1 or 0
    local nationality = tostring(ci.nationality or 'British'):sub(1, 24)

    busy[src] = true
    local rows = MySQL.query.await('SELECT cid FROM players WHERE license = ?', { getLicense(src) }) or {}
    if #rows >= Config.MaxCharacters then
        busy[src] = nil
        return fail(src, 'All seats are taken.')
    end
    local used = {}
    for _, r in ipairs(rows) do used[tonumber(r.cid)] = true end
    local cid = 1
    while used[cid] do cid = cid + 1 end

    local sp = Config.Airport.spawn
    newChar[src] = true
    TriggerClientEvent('kv-mc:client:accepted', src, 'new')
    local Player = KV.Player.Login(src, false, {
        cid = cid,
        charinfo = { firstname = first, lastname = last, birthdate = dob, gender = gender, nationality = nationality },
        -- no skin yet: kv-clothing opens its creator as soon as the character lands
        position = { x = sp.x, y = sp.y, z = sp.z, w = sp.w },
    })
    busy[src] = nil
    if not Player then
        newChar[src] = nil
        sendCharacters(src)
    end
end)

-- Delete ---------------------------------------------------------------------------
RegisterNetEvent('kv-mc:server:delete', function(citizenid)
    local src = source
    if not Config.AllowDelete or busy[src] or type(citizenid) ~= 'string' or KV.Functions.GetPlayer(src) then return end
    KV.Player.DeleteCharacter(src, citizenid)
    TriggerClientEvent('kv-mc:client:characters', src, listCharacters(src))
end)

-- Client finished the arrival sequence ------------------------------------------------
RegisterNetEvent('kv-mc:server:finished', function()
    local src = source
    if not newChar[src] then return end
    newChar[src] = nil
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    for _, item in ipairs(Config.StarterItems) do
        Player.Functions.AddItem(item[1], item[2])
    end
end)

AddEventHandler('playerDropped', function()
    newChar[source] = nil
    busy[source] = nil
end)

-- /logout -> back to character select --------------------------------------------------
if Config.AllowLogoutCommand then
    KV.Commands.Add('logout', 'Return to character select', {}, false, function(src)
        if not KV.Functions.GetPlayer(src) then return end
        KV.Player.Logout(src)
        sendCharacters(src)
    end, 'user')
end
