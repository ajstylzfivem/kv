-- Framework layer: kv-core, QBox, ESX or QBCore. The rest of the laptop only talks to KV and Bridge.
local function up(res) local s = GetResourceState(res) return s == 'started' or s == 'starting' end

local fw = Config.Framework
if not fw or fw == 'auto' then
    -- qbx before qb: qbx_core also answers to the name qb-core
    fw = up('kv-core') and 'kv' or up('qbx_core') and 'qbx' or up('es_extended') and 'esx' or up('qb-core') and 'qb'
end
assert(fw, '[kv-laptop] no framework found. Start it before kv-laptop, or set Config.Framework')
local ox = up('ox_inventory')

Bridge = {}
KV = { Functions = {}, Shared = {} }

local core
if fw == 'kv' then core = exports['kv-core']:GetCoreObject()
elseif fw == 'qb' then core = exports['qb-core']:GetCoreObject()
elseif fw == 'esx' then core = exports['es_extended']:getSharedObject() end

local function decode(s) return json.decode(s or '{}') or {} end
local function oxHas(src, item) return (exports.ox_inventory:GetItemCount(src, item) or 0) > 0 end

if fw == 'esx' then
    -- ESX has no gangs, so the laptop keeps them itself
    local gangs, members = {}, {}
    local NONE = { name = 'none', label = 'No Gang', isboss = false, grade = { name = 'Unaffiliated', level = 0 } }
    local function account(name) return name == 'dirtymoney' and 'black_money' or name end

    MySQL.ready(function()
        MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_laptop_esx_members (id VARCHAR(60) PRIMARY KEY, gang TEXT NOT NULL)')
        for _, r in ipairs(MySQL.query.await('SELECT id, gang FROM kv_laptop_esx_members')) do members[r.id] = decode(r.gang) end
    end)

    function KV.Functions.GetPlayer(src)
        local x = core.GetPlayerFromId(src)
        if not x then return nil end
        local money = { cash = x.getMoney() }
        local function change(kind, name, amount, reason)
            if name == 'cash' then x[kind .. 'Money'](amount, reason)
            else x[kind .. 'AccountMoney'](account(name), amount, reason) end
            return true
        end
        return {
            PlayerData = {
                citizenid = x.identifier,
                charinfo = { firstname = x.get('firstName') or x.getName(), lastname = x.get('lastName') or '' },
                gang = members[x.identifier] or NONE,
                job = x.job,
                money = money,
            },
            Functions = {
                GetItemByName = function(item)
                    if ox then return oxHas(src, item) or nil end
                    local i = x.getInventoryItem(item)
                    return i and (i.count or 0) > 0 and i or nil
                end,
                RemoveMoney = function(n, a, r) return change('remove', n, a, r) end,
                AddMoney = function(n, a, r) return change('add', n, a, r) end,
            },
        }
    end

    function KV.Functions.CreateUseableItem(item, fn) core.RegisterUsableItem(item, fn) end
    function Bridge.gangs() return gangs end
    function Bridge.addGang(name, def) gangs[name] = def end
    function Bridge.removeGang(name) gangs[name] = nil end

    function Bridge.offline(cid)
        local u = MySQL.single.await('SELECT firstname, lastname FROM users WHERE identifier = ?', { cid })
        if u then return u, members[cid] or NONE end
    end

    function Bridge.members(gang)
        local list = {}
        for id, g in pairs(members) do
            if g.name == gang then
                local ci = Bridge.offline(id)
                if ci then list[#list + 1] = { citizenid = id, charinfo = ci, gang = g } end
            end
        end
        return list
    end

    function Bridge.setGang(cid, job)
        if job.name == 'none' then
            members[cid] = nil
            MySQL.update.await('DELETE FROM kv_laptop_esx_members WHERE id = ?', { cid })
        else
            members[cid] = job
            local s = json.encode(job)
            MySQL.query.await('INSERT INTO kv_laptop_esx_members (id, gang) VALUES (?, ?) ON DUPLICATE KEY UPDATE gang = ?', { cid, s, s })
        end
        return true
    end
else
    local function raw(src)
        if fw == 'qbx' then return exports.qbx_core:GetPlayer(src) end
        return core.Functions.GetPlayer(src)
    end

    local function online(cid)
        for _, s in ipairs(GetPlayers()) do
            local P = raw(tonumber(s))
            if P and P.PlayerData.citizenid == cid then return P end
        end
    end

    function KV.Functions.GetPlayer(src)
        local P = raw(src)
        if not P then return nil end
        return {
            PlayerData = P.PlayerData,
            Functions = {
                GetItemByName = function(item)
                    if ox then return oxHas(src, item) or nil end
                    return P.Functions.GetItemByName(item)
                end,
                RemoveMoney = function(...) return P.Functions.RemoveMoney(...) end,
                AddMoney = function(...) return P.Functions.AddMoney(...) end,
            },
        }
    end

    function KV.Functions.CreateUseableItem(item, fn)
        if fw == 'qbx' then exports.qbx_core:CreateUseableItem(item, fn)
        else core.Functions.CreateUseableItem(item, fn) end
    end

    function Bridge.gangs()
        if fw == 'qbx' then return exports.qbx_core:GetGangs() end
        core.Shared = core.Shared or {}
        core.Shared.Gangs = core.Shared.Gangs or {}
        return core.Shared.Gangs
    end

    function Bridge.addGang(name, def)
        if fw == 'qbx' then
            local grades = {}
            for level, g in pairs(def.grades) do grades[tonumber(level)] = g end
            exports.qbx_core:CreateGangs({ [name] = { label = def.label, grades = grades } })
        else
            Bridge.gangs()[name] = def
            pcall(function() exports[fw == 'kv' and 'kv-core' or 'qb-core']:AddGang(name, def) end)
        end
    end

    function Bridge.removeGang(name)
        if fw == 'qbx' then
            pcall(function() exports.qbx_core:RemoveGang(name) end)
        else
            Bridge.gangs()[name] = nil
            pcall(function() exports[fw == 'kv' and 'kv-core' or 'qb-core']:RemoveGang(name) end)
        end
    end

    function Bridge.offline(cid)
        local row = MySQL.single.await('SELECT gang, charinfo FROM players WHERE citizenid = ?', { cid })
        if row then return decode(row.charinfo), decode(row.gang) end
    end

    function Bridge.members(gang)
        local list = {}
        for _, r in ipairs(MySQL.query.await("SELECT citizenid, charinfo, gang FROM players WHERE JSON_UNQUOTE(JSON_EXTRACT(gang, '$.name')) = ?", { gang })) do
            list[#list + 1] = { citizenid = r.citizenid, charinfo = decode(r.charinfo), gang = decode(r.gang) }
        end
        return list
    end

    function Bridge.setGang(cid, job)
        local level = job.grade.level
        if fw == 'qbx' then
            -- QBox keeps gang membership in its own table, so go through its exports (online or offline)
            local P = online(cid) or exports.qbx_core:GetOfflinePlayer(cid)
            if not P then return false end
            local old = P.PlayerData.gang and P.PlayerData.gang.name
            if old and old ~= 'none' and old ~= job.name then exports.qbx_core:RemovePlayerFromGang(cid, old) end
            if job.name == 'none' then return true end
            if not exports.qbx_core:AddPlayerToGang(cid, job.name, level) then return false end
            return exports.qbx_core:SetPlayerPrimaryGang(cid, job.name) == true
        end
        local P = online(cid)
        if P then
            if P.Functions.SetGang then pcall(P.Functions.SetGang, job.name, tostring(level)) end
            P = online(cid) or P -- fetch again to see whether it applied
            local now = P.PlayerData.gang
            if not now or now.name ~= job.name or (job.name ~= 'none' and tonumber(now.grade and now.grade.level) ~= level) then
                if P.Functions.SetPlayerData then
                    pcall(P.Functions.SetPlayerData, 'gang', job)
                else
                    P.PlayerData.gang = job
                    pcall(function() P.Functions.UpdatePlayerData() end)
                end
            end
        end
        MySQL.update.await('UPDATE players SET gang = ? WHERE citizenid = ?', { json.encode(job), cid })
        return true
    end
end

-- ===== payments: cash, bank or dirty money =====
local function dirtySetup()
    local d = Config.Dirty or {}
    local kind, name = d.Type, d.Name
    if not kind or kind == 'auto' then
        kind = fw == 'qb' and 'markedbills' or fw == 'qbx' and 'item' or 'account'
    end
    name = name or (kind == 'markedbills' and 'markedbills') or (kind == 'item' and 'black_money')
        or (fw == 'esx' and 'black_money') or 'dirtymoney'
    return kind, name
end

local function qbPlayer(src)
    if fw == 'qbx' then return exports.qbx_core:GetPlayer(src) end
    return core.Functions.GetPlayer(src)
end

local function payAccount(src, name, cost, reason)
    if fw == 'esx' then
        local x = core.GetPlayerFromId(src)
        if not x then return false end
        if name == 'cash' then name = 'money' end
        local a = x.getAccount(name)
        if not a or a.money < cost then return false end
        x.removeAccountMoney(name, cost, reason)
        return true
    end
    local P = qbPlayer(src)
    if not P or (P.PlayerData.money[name] or 0) < cost then return false end
    return P.Functions.RemoveMoney(name, cost, reason) ~= false
end

-- the few item actions payments need, for ox_inventory, ESX and qb-style inventories
local function countItem(src, name)
    if ox then return exports.ox_inventory:GetItemCount(src, name) or 0 end
    if fw == 'esx' then
        local i = core.GetPlayerFromId(src).getInventoryItem(name)
        return i and i.count or 0
    end
    local n = 0
    for _, i in pairs(qbPlayer(src).PlayerData.items or {}) do
        if i.name == name then n = n + (i.amount or i.count or 0) end
    end
    return n
end

local function stacks(src, name)
    if ox then return exports.ox_inventory:Search(src, 'slots', name) or {} end
    local list = {}
    for slot, i in pairs(qbPlayer(src).PlayerData.items or {}) do
        if i.name == name then list[#list + 1] = { slot = i.slot or slot, count = i.amount or i.count or 1, metadata = i.info } end
    end
    return list
end

local function removeItem(src, name, count, slot, metadata)
    if ox then return exports.ox_inventory:RemoveItem(src, name, count, metadata, slot) and true or false end
    if fw == 'esx' then core.GetPlayerFromId(src).removeInventoryItem(name, count) return true end
    local P = qbPlayer(src)
    if P.Functions.RemoveItem then return P.Functions.RemoveItem(name, count, slot) and true or false end
    return exports['qb-inventory']:RemoveItem(src, name, count, slot) and true or false
end

local function addItem(src, name, count, metadata)
    if ox then return exports.ox_inventory:AddItem(src, name, count, metadata) and true or false end
    local P = qbPlayer(src)
    if P.Functions.AddItem then return P.Functions.AddItem(name, count, false, metadata) and true or false end
    return exports['qb-inventory']:AddItem(src, name, count, false, metadata) and true or false
end

-- marked bills: take whole bags until the cost is covered, then hand back one bag of change
local function payBills(src, name, cost)
    local bills, total = {}, 0
    for _, s in ipairs(stacks(src, name)) do
        local worth = math.floor(tonumber(type(s.metadata) == 'table' and s.metadata.worth) or 0)
        if worth > 0 then
            for _ = 1, s.count or 1 do
                bills[#bills + 1] = { slot = s.slot, metadata = s.metadata, worth = worth }
                total = total + worth
            end
        end
    end
    if total < cost then return false end
    table.sort(bills, function(a, b) return a.worth > b.worth end) -- fewest bags
    local taken, paid = {}, 0
    local function refund()
        for _, b in ipairs(taken) do addItem(src, name, 1, b.metadata) end
        return false
    end
    for _, b in ipairs(bills) do
        if paid >= cost then break end
        if not removeItem(src, name, 1, b.slot, b.metadata) then return refund() end
        taken[#taken + 1] = b
        paid = paid + b.worth
    end
    if paid > cost and not addItem(src, name, 1, { worth = paid - cost }) then return refund() end
    return true
end

function Bridge.pay(src, with, cost, reason)
    if with == 'cash' or with == 'bank' then return payAccount(src, with, cost, reason) end
    if with ~= 'dirty' then return false end
    local kind, name = dirtySetup()
    if kind == 'account' then return payAccount(src, name, cost, reason) end
    if kind == 'markedbills' then return payBills(src, name, cost) end
    if kind == 'item' then
        return countItem(src, name) >= cost and removeItem(src, name, cost)
    end
    print('[kv-laptop] unknown Config.Dirty.Type: ' .. tostring(kind))
    return false
end

function Bridge.exists(cid) return Bridge.offline(cid) ~= nil end

-- gives each laptop item its own serial, so a new laptop starts at setup
function Bridge.serial(src, used)
    local function new() return ('LT%d%06d'):format(os.time(), math.random(0, 999999)) end
    if ox then
        local item = used and used.slot and exports.ox_inventory:GetSlot(src, used.slot)
        item = item or exports.ox_inventory:GetSlotWithItem(src, Config.Item)
        if not item then return nil end
        local meta = item.metadata or {}
        if not meta.serial then
            meta.serial = new()
            exports.ox_inventory:SetMetadata(src, item.slot, meta)
        end
        return meta.serial
    end
    if fw == 'esx' then return nil end -- default ESX items have no metadata
    local P = fw == 'qbx' and exports.qbx_core:GetPlayer(src) or core.Functions.GetPlayer(src)
    local item = used or P.Functions.GetItemByName(Config.Item)
    local items = P.PlayerData.items
    local own = item and item.slot and items and items[item.slot]
    if not own or (type(own.info) == 'string' and own.info ~= '') then return nil end
    if type(own.info) ~= 'table' then own.info = {} end
    if not own.info.serial then
        own.info.serial = new()
        P.Functions.SetPlayerData('items', items)
    end
    return own.info.serial
end

-- other scripts can ask which gang someone is in (useful on ESX)
exports('GetGang', function(src)
    local P = KV.Functions.GetPlayer(src)
    return P and P.PlayerData.gang
end)

print('[kv-laptop] framework: ' .. fw .. (ox and ' with ox_inventory' or ''))
