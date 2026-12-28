-- Stashes on kv-inventory: evidence lockers (by number) and per-incident stashes opened from the MDT.
-- kv-inventory has no stash of its own, only a side panel, so the contents are stored here (resource KVP, survives restarts).
local KV = exports['kv-core']:GetCoreObject()
local EVENT = 'kvp:evidenceMove'
local NEAR = 15.0 -- an incident stash closes itself for moves if you walk further than this from where you opened it

local Stores = {}    -- storage key -> { { slot, name, amount, info, unique }, ... }
local viewing = {}   -- src -> { key, title, mode = 'point' | 'near', origin }
local watchers = {}  -- storage key -> { [src] = true }

local function toInt(v)
    v = tonumber(v)
    if not v or v ~= v or v % 1 ~= 0 then return nil end
    return math.floor(v)
end

local function items(key)
    if not Stores[key] then Stores[key] = getData(key, {}) end
    return Stores[key]
end
local function persist(key) save(key, Stores[key]) end

local function itemDef(name)
    local all = KV.Shared and KV.Shared.Items
    return all and all[name] or {}
end

local function bySlot(list, slot)
    for i, it in ipairs(list) do
        if it.slot == slot then return it, i end
    end
end

local function firstFree(list, cap)
    local used = {}
    for _, it in ipairs(list) do used[it.slot] = true end
    for s = 1, cap do
        if not used[s] then return s end
    end
end

local function totalWeight(list)
    local w = 0
    for _, it in ipairs(list) do w = w + (tonumber(itemDef(it.name).weight) or 0) * it.amount end
    return w
end

local function panelFor(s)
    local out, slots = {}, {}
    for _, it in ipairs(items(s.key)) do
        local d = itemDef(it.name)
        out[#out + 1] = {
            slot = it.slot, name = it.name, label = d.label or it.name, image = d.image, amount = it.amount,
            weight = d.weight, description = d.description, type = d.type, unique = it.unique, info = it.info,
        }
    end
    for i = 1, Config.Evidence.slots do slots[i] = { label = 'Slot ' .. i } end
    return { id = 'kvp_stash_' .. s.key, title = s.title, event = EVENT, slots = slots, items = out,
             hint = 'Drag items in or out. Every move is logged' }
end

local function refresh(key)
    for src in pairs(watchers[key] or {}) do
        local s = viewing[src]
        if s then TriggerClientEvent('kvp:evidencePanel', src, panelFor(s), true) end
    end
end

local function stopViewing(src)
    local s = viewing[src]
    if s and watchers[s.key] then watchers[s.key][src] = nil end
    viewing[src] = nil
end

-- checked on every move: not cuffed, and still where the stash can be used
local function allowed(src, s)
    if Player(src).state.cuffed then return false end
    local ped = GetPlayerPed(src)
    if ped == 0 then return false end
    local pos = GetEntityCoords(ped)
    if s.mode == 'near' then return #(pos - s.origin) <= NEAR end
    local o = officerOf(src)
    if not o or o.grade < (Config.Evidence.minGrade or 0) then return false end
    for _, p in ipairs(Points.evidence or {}) do
        if #(pos - vec3(p.x, p.y, p.z)) <= 6.0 then return true end
    end
    return false
end

local function begin(src, s)
    stopViewing(src)
    viewing[src] = s
    watchers[s.key] = watchers[s.key] or {}
    watchers[s.key][src] = true
    TriggerClientEvent('kvp:evidencePanel', src, panelFor(s), false)
    return true
end

-- evidence lockers by number (called from Bridge.OpenStash)
function KvEvidenceOpen(src, n)
    n = toInt(n)
    if not n then return false end
    return begin(src, { key = 'evidence:' .. n, title = 'Evidence locker ' .. n, mode = 'point' })
end

-- Any stash by id. Server side only, so the caller (e.g. kv-mdt) does the permission check.
-- exports['kv-police']:OpenStash(src, 'INC12-K3Q9XA', 'Incident #12 stash') -> true / false
exports('OpenStash', function(src, id, title)
    src = tonumber(src)
    id = tostring(id or ''):gsub('[^%w_%-]', ''):sub(1, 60)
    if not src or id == '' or GetPlayerPed(src) == 0 then return false end
    if GetResourceState('kv-inventory') ~= 'started' then return false end
    return begin(src, { key = 'stash:' .. id, title = tostring(title or 'Stash'):sub(1, 60), mode = 'near',
                        origin = GetEntityCoords(GetPlayerPed(src)) })
end)

local function log(src, verb, amount, name, s)
    print(('[kv-police] %s %s %dx %s (%s)'):format(GetPlayerName(src), verb, amount, itemDef(name).label or name, s.title))
end

RegisterNetEvent(EVENT, function(d)
    local src = source
    local s = viewing[src]
    if not s or type(d) ~= 'table' then return end
    if not allowed(src, s) then
        stopViewing(src)
        return TriggerClientEvent('kvp:evidenceClose', src)
    end
    local P = KV.Functions.GetPlayer(src)
    if not P then return end

    local key = s.key
    local cap, list = Config.Evidence.slots, items(key)
    local slot, toSlot = toInt(d.slot), toInt(d.toSlot)
    if toSlot and (toSlot < 1 or toSlot > cap) then toSlot = nil end
    if not slot then return refresh(key) end

    if d.from == 'inv' and d.to == 'panel' then
        local it = bySlot(P.PlayerData.items or {}, slot)
        if not it then return refresh(key) end
        local dest = toSlot and bySlot(list, toSlot)
        local stack = dest and dest.name == it.name and not it.unique and not dest.unique
        local free = not stack and ((toSlot and not dest) and toSlot or firstFree(list, cap))
        if not stack and not free then
            note(src, 'That stash is full', 'error')
            return refresh(key)
        end
        local limit = Config.Evidence.weight or 0
        if limit > 0 and totalWeight(list) + (tonumber(itemDef(it.name).weight) or 0) * it.amount > limit then
            note(src, 'That stash is too heavy to take any more', 'error')
            return refresh(key)
        end
        local name, amount, info, unique = it.name, it.amount, it.info, it.unique
        if not P.Functions.RemoveItem(name, amount, slot) then return refresh(key) end
        if stack then
            dest.amount = dest.amount + amount
        else
            list[#list + 1] = { slot = free, name = name, amount = amount, info = info, unique = unique }
        end
        persist(key)
        log(src, 'put', amount, name, s)

    elseif d.from == 'panel' and d.to == 'inv' then
        local entry, idx = bySlot(list, slot)
        if not entry then return refresh(key) end
        local before = P.Functions.GetItemCount(entry.name)
        if not P.Functions.AddItem(entry.name, entry.amount, nil, entry.info, true) then
            note(src, 'You cannot carry that (no space or too heavy)', 'error')
            return refresh(key)
        end
        local added = P.Functions.GetItemCount(entry.name) - before
        if added <= 0 then return refresh(key) end
        local name = entry.name
        if added >= entry.amount then
            table.remove(list, idx)
        else
            entry.amount = entry.amount - added
            note(src, 'You only had room for part of the stack', 'warning')
        end
        persist(key)
        log(src, 'took', added, name, s)

    elseif d.from == 'panel' and d.to == 'panel' then
        local a, ai = bySlot(list, slot)
        if not a or not toSlot or toSlot == slot then return refresh(key) end
        local b = bySlot(list, toSlot)
        if not b then
            a.slot = toSlot
        elseif b.name == a.name and not a.unique and not b.unique then
            b.amount = b.amount + a.amount
            table.remove(list, ai)
        else
            a.slot, b.slot = toSlot, slot
        end
        persist(key)
    end
    refresh(key)
end)

RegisterNetEvent('kvp:evidenceClosed', function() stopViewing(source) end)
AddEventHandler('playerDropped', function() stopViewing(source) end)
