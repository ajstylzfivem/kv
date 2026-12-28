-- Everything framework-specific lives here (kv-core / kv-notify).
Bridge = {}
local KV = exports['kv-core']:GetCoreObject()

local function getPlayer(src) return KV.Functions.GetPlayer(tonumber(src)) end

local function policeJob(src)
    local P = getPlayer(src)
    local job = P and P.PlayerData and P.PlayerData.job
    if not job then return nil end
    for _, name in ipairs(Config.PoliceJobs) do
        if job.name == name then return job, P end
    end
end

function Bridge.Identifier(src)
    return GetPlayerIdentifierByType(src, 'license') or ('temp:' .. src)
end

local function unitKey(src)
    local P = getPlayer(src)
    return 'unit:' .. ((P and P.PlayerData.citizenid) or Bridge.Identifier(src))
end

-- certifications awarded in the MDT (kv-mdt). Returns a set { arv = true, tsg = true } and a key that changes when they do
local function mdtCerts(src)
    local set, keys = {}, {}
    if GetResourceState('kv-mdt') == 'started' then
        local ok, list = pcall(function() return exports['kv-mdt']:GetCerts(src) end)
        if ok and type(list) == 'table' then
            for _, id in ipairs(list) do set[id] = true; keys[#keys + 1] = id end
        end
    end
    return set, table.concat(keys, ',')
end

-- returns { grade = n, unit = 'arv', certs = { arv = true, ... } } for anyone with the police job, or nil
-- MDT certifications win. The old /pdadmin "unit" still counts as that cert, so nothing breaks if you used it.
function Bridge.Officer(src)
    local job = policeJob(src)
    if not job then return nil end
    local g = job.grade
    if type(g) == 'table' then g = g.level end
    g = math.max(0, math.min(math.floor(tonumber(g) or 0), #Config.Ranks))
    local legacy = GetResourceKvpString(unitKey(src))
    legacy = Config.Units[legacy] and legacy or 'response'
    local certs, key = mdtCerts(src)
    if legacy ~= 'response' then certs[legacy] = true end
    local unit = legacy
    if certs.arv then unit = 'arv' elseif certs.cid and legacy == 'response' then unit = 'cid' end
    return { grade = g, unit = unit, certs = certs, certKey = key .. '|' .. legacy }
end

function Bridge.OnDuty(src)
    local job = policeJob(src)
    return (job and job.onduty) and true or false
end

function Bridge.SetDuty(src, on)
    local job, P = policeJob(src)
    if not job then return end
    if P.Functions.SetJobDuty then pcall(P.Functions.SetJobDuty, on) end
    local fresh = P.PlayerData.job
    if (fresh.onduty and true or false) ~= on then
        fresh.onduty = on
        if P.Functions.UpdatePlayerData then pcall(P.Functions.UpdatePlayerData) end
    end
end

function Bridge.Hire(src, grade, unit)
    local P = getPlayer(src)
    if not P then return false end
    SetResourceKvp(unitKey(src), unit)
    local job = policeJob(src)
    local current = job and (type(job.grade) == 'table' and job.grade.level or job.grade)
    if tonumber(current) ~= grade then
        if not P.Functions.SetJob then return false end
        local ok, res = pcall(P.Functions.SetJob, Config.PoliceJobs[1], tostring(grade))
        return ok and res ~= false
    end
    return true
end

function Bridge.Fire(src)
    local P = getPlayer(src)
    if not P or not P.Functions.SetJob then return end
    DeleteResourceKvp(unitKey(src))
    pcall(P.Functions.SetJob, 'unemployed', '0')
end

function Bridge.Character(src)
    local P = getPlayer(src)
    local ci = P and P.PlayerData.charinfo or {}
    local name = ci.firstname and (ci.firstname .. ' ' .. (ci.lastname or '')) or GetPlayerName(src)
    return { name = name, dob = ci.birthdate or 'Not recorded' }
end

-- replace with your inventory export if weapons are items
function Bridge.GiveWeapon(src, item)
    TriggerClientEvent('kvp:weapon', src, item.weapon, item.ammo or 0)
end

function Bridge.ReturnWeapons(src, items)
    TriggerClientEvent('kvp:returnWeapons', src, items)
end

-- Opens a stash for a player. kv-inventory (built in, see server/evidence.lua), ox_inventory and qb-inventory are detected automatically.
-- Any other inventory: set Config.Evidence.open in config.lua. Returns true if a stash was opened.
function Bridge.OpenStash(src, id, label, slots, weight, number)
    if Config.Evidence.open then
        local ok, res = pcall(Config.Evidence.open, src, id, label, slots, weight)
        return ok and res ~= false
    end
    if GetResourceState('kv-inventory') == 'started' and KvEvidenceOpen then
        return KvEvidenceOpen(src, number)
    end
    if GetResourceState('ox_inventory') == 'started' then
        local ok = pcall(function()
            exports.ox_inventory:RegisterStash(id, label, slots, weight)
            exports.ox_inventory:forceOpenInventory(src, 'stash', id)
        end)
        return ok
    end
    if GetResourceState('qb-inventory') == 'started' then
        local ok = pcall(function()
            exports['qb-inventory']:OpenInventory(src, id, { label = label, maxweight = weight, slots = slots })
        end)
        return ok
    end
    return false
end
