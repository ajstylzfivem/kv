KV.Players = {}
KV.ServerCallbacks = {}
KV.UsableItems = {}

-- Identifiers ---------------------------------------------------------------
function KV.Functions.GetIdentifier(source, idtype)
    local prefix = (idtype or 'license') .. ':'
    for _, identifier in ipairs(GetPlayerIdentifiers(source)) do
        if identifier:sub(1, #prefix) == prefix then return identifier end
    end
    return nil
end

function KV.Functions.GetSource(identifier)
    for src in pairs(KV.Players) do
        for _, id in ipairs(GetPlayerIdentifiers(src)) do
            if id == identifier then return src end
        end
    end
    return 0
end

-- Players -------------------------------------------------------------------
function KV.Functions.GetPlayer(source)
    if type(source) == 'string' then
        source = tonumber(source) or KV.Functions.GetSource(source)
    end
    return KV.Players[source]
end

function KV.Functions.GetPlayerByCitizenId(citizenid)
    for _, Player in pairs(KV.Players) do
        if Player.PlayerData.citizenid == citizenid then return Player end
    end
    return nil
end

function KV.Functions.GetPlayers()
    local list = {}
    for src in pairs(KV.Players) do list[#list + 1] = src end
    return list
end

function KV.Functions.GetKVPlayers() return KV.Players end

-- Notify --------------------------------------------------------------------
function KV.Functions.Notify(source, text, ntype, length)
    TriggerClientEvent('KV:Notify', source, text, ntype or 'info', length or 5000)
end

-- Callbacks -----------------------------------------------------------------
function KV.Functions.CreateCallback(name, cb)
    KV.ServerCallbacks[name] = cb
end

RegisterNetEvent('KV:Server:TriggerCallback', function(name, id, ...)
    local src = source
    local cb = KV.ServerCallbacks[name]
    if not cb then return end
    cb(src, function(...)
        TriggerClientEvent('KV:Client:CallbackResult', src, id, ...)
    end, ...)
end)

-- Permissions (ace based) ---------------------------------------------------
function KV.Functions.GetPermission(source)
    local perms = {}
    for _, perm in ipairs(Config.Server.Permissions) do
        if IsPlayerAceAllowed(source, 'kv.' .. perm) then perms[perm] = true end
    end
    if IsPlayerAceAllowed(source, 'command') then perms.god = true end
    return perms
end

function KV.Functions.HasPermission(source, permission)
    if source == 0 then return true end
    local list = Config.Server.Permissions
    local required
    for i, perm in ipairs(list) do if perm == permission then required = i end end
    if not required then return false end
    local have = KV.Functions.GetPermission(source)
    for i = 1, required do
        if have[list[i]] then return true end
    end
    return false
end

-- Bans / kick ---------------------------------------------------------------
function KV.Functions.IsPlayerBanned(source)
    local license = KV.Functions.GetIdentifier(source, 'license') or 'none'
    local discord = KV.Functions.GetIdentifier(source, 'discord') or 'none'
    local ip = KV.Functions.GetIdentifier(source, 'ip') or 'none'
    local row = MySQL.single.await(
        "SELECT * FROM bans WHERE license = ? OR (discord != '' AND discord = ?) OR (ip != '' AND ip = ?)",
        { license, discord, ip })
    if not row then return false end
    if tonumber(row.expire) < os.time() then
        MySQL.query('DELETE FROM bans WHERE id = ?', { row.id })
        return false
    end
    local t = os.date('*t', tonumber(row.expire))
    return true, ('You are banned: %s\nExpires: %02d/%02d/%d %02d:%02d'):format(
        row.reason or 'No reason', t.day, t.month, t.year, t.hour, t.min)
end

function KV.Functions.Kick(source, reason, setKickReason, deferrals)
    reason = ('\n%s\nServer: %s'):format(reason, Config.ServerName)
    if setKickReason then setKickReason(reason) end
    if deferrals then
        deferrals.done(reason)
    elseif source then
        DropPlayer(source, reason)
    end
end

-- Usable items --------------------------------------------------------------
function KV.Functions.CreateUseableItem(name, cb) KV.UsableItems[name] = cb end
function KV.Functions.CanUseItem(name) return KV.UsableItems[name] ~= nil end
function KV.Functions.UseItem(source, item)
    local cb = KV.UsableItems[item.name]
    if cb then cb(source, item) end
end

RegisterNetEvent('KV:Server:UseItem', function(item)
    local src = source
    local Player = KV.Functions.GetPlayer(src)
    if not Player or type(item) ~= 'table' or not item.name then return end
    local owned = item.slot and Player.Functions.GetItemBySlot(item.slot)
    if owned and owned.name == item.name then KV.Functions.UseItem(src, owned) end
end)

-- Runtime registration ------------------------------------------------------
function KV.Functions.AddJob(name, data)
    if KV.Shared.Jobs[name] then return false, 'job already exists' end
    KV.Shared.Jobs[name] = data
    return true
end

function KV.Functions.AddGang(name, data)
    if KV.Shared.Gangs[name] then return false, 'gang already exists' end
    KV.Shared.Gangs[name] = data
    return true
end

function KV.Functions.AddItem(name, data)
    if KV.Shared.Items[name] then return false, 'item already exists' end
    KV.Shared.Items[name] = data
    return true
end
