local KV = exports['kv-core']:GetCoreObject()

local MaxSlots = (KV.Config and KV.Config.Player and KV.Config.Player.MaxInvSlots) or 41

local Drops, DropCounter = {}, 0

-- Helpers -------------------------------------------------------------------
local function notify(src, text, ntype)
    KV.Functions.Notify(src, text, ntype or 'error', 4000)
end

local function toInt(v)
    v = tonumber(v)
    if not v or v ~= v or v % 1 ~= 0 then return nil end
    return math.floor(v)
end

local function slotOk(s)
    return s and s >= 1 and s <= MaxSlots
end

local function findBySlot(items, slot)
    for i, it in ipairs(items) do
        if it.slot == slot then return it, i end
    end
end

local function clone(t)
    local c = {}
    for k, v in pairs(t) do
        if type(v) == 'table' then
            local inner = {}
            for k2, v2 in pairs(v) do inner[k2] = v2 end
            c[k] = inner
        else
            c[k] = v
        end
    end
    return c
end

-- Always fetch the player fresh: the object returned through exports is a snapshot
local function getPlayer(src)
    return KV.Functions.GetPlayer(src)
end

local function resync(src)
    TriggerClientEvent('kv-inventory:client:sync', src)
end

-- on their side on the kv-ambulance death screen (state bag set by kv-ambulance). _G.Player is the FiveM native, the parameter below shadows it.
local function lockedOnSide(src)
    local bag = _G.Player(src)
    return bag and bag.state and bag.state.kvaLocked == true or false
end

local function canAct(src, Player)
    local md = Player.PlayerData.metadata or {}
    if md.isdead or md.inlaststand or lockedOnSide(src) then
        notify(src, 'You can\'t do that right now.')
        return false
    end
    return true
end

-- Move / swap / stack ---------------------------------------------------------
RegisterNetEvent('kv-inventory:server:move', function(from, to)
    local src = source
    local Player = getPlayer(src)
    if not Player then return end
    from, to = toInt(from), toInt(to)

    if slotOk(from) and slotOk(to) and from ~= to and not (Player.PlayerData.metadata or {}).isdead and not lockedOnSide(src) then
        local items = Player.PlayerData.items or {}
        local a, ai = findBySlot(items, from)
        if a then
            local b = findBySlot(items, to)
            if not b then
                a.slot = to
            elseif b.name == a.name and not a.unique then
                b.amount = b.amount + a.amount
                table.remove(items, ai)
            else
                a.slot, b.slot = to, from
            end
            Player.Functions.SetInventory(items)
            return
        end
    end
    resync(src)
end)

-- Split -----------------------------------------------------------------------
RegisterNetEvent('kv-inventory:server:split', function(slot, amount)
    local src = source
    local Player = getPlayer(src)
    if not Player or not canAct(src, Player) then return resync(src) end
    slot, amount = toInt(slot), toInt(amount)
    if not slotOk(slot) or not amount then return resync(src) end

    local items = Player.PlayerData.items or {}
    local item = findBySlot(items, slot)
    if not item or item.unique or item.amount < 2 or amount < 1 or amount >= item.amount then
        return resync(src)
    end

    local used = {}
    for _, it in ipairs(items) do used[it.slot] = true end
    local free
    for s = 1, MaxSlots do
        if not used[s] then free = s break end
    end
    if not free then
        notify(src, 'You have no free slot to split into.')
        return resync(src)
    end

    item.amount = item.amount - amount
    local new = clone(item)
    new.amount, new.slot = amount, free
    items[#items + 1] = new
    Player.Functions.SetInventory(items)
end)

-- Use -------------------------------------------------------------------------
local function makeSerial()
    return ('%s%s'):format(KV.Shared.RandomStr(2):upper(), KV.Shared.RandomInt(6))
end

RegisterNetEvent('kv-inventory:server:use', function(slot)
    local src = source
    local Player = getPlayer(src)
    if not Player or not canAct(src, Player) then return resync(src) end
    slot = toInt(slot)
    if not slotOk(slot) then return end

    local items = Player.PlayerData.items or {}
    local item = findBySlot(items, slot)
    if not item then return end

    -- always check the live item definition so changing `useable` in kv-core applies to saved items too
    local def = KV.Shared.Items[item.name]
    if not def then return notify(src, 'That item no longer exists.', 'info') end
    if not def.useable then return notify(src, 'You can\'t use that.', 'info') end

    if def.type == 'weapon' or item.type == 'weapon' then
        if type(item.info) ~= 'table' then item.info = {} end
        local changed = false
        if not item.info.serial then item.info.serial = makeSerial() changed = true end
        if Config.WeaponAmmo[item.name] and item.info.ammo == nil then item.info.ammo = 0 changed = true end
        if changed then Player.Functions.SetInventory(items) end
        return TriggerClientEvent('kv-inventory:client:useWeapon', src, item.name, math.floor(tonumber(item.info.ammo) or 0), item.info.serial)
    end

    if Config.AmmoItems[item.name] then
        return TriggerClientEvent('kv-inventory:client:useAmmo', src, item.name)
    end

    if not KV.Functions.CanUseItem(item.name) then
        return notify(src, 'You can\'t use that.', 'info')
    end
    KV.Functions.UseItem(src, item)
end)

-- Ground drops ----------------------------------------------------------------
local function removeDrop(id)
    if not Drops[id] then return end
    Drops[id] = nil
    TriggerClientEvent('kv-inventory:client:removeDrop', -1, id)
end

local function createDrop(name, amount, x, y, z, info)
    local data = KV.Shared.Items[name]
    if not data then return false end

    -- keep the world tidy: remove the oldest drop when over the cap
    local count, oldest = 0, nil
    for id in pairs(Drops) do
        count = count + 1
        if not oldest or id < oldest then oldest = id end
    end
    if count >= Config.MaxDrops and oldest then removeDrop(oldest) end

    DropCounter = DropCounter + 1
    local drop = {
        id = DropCounter, name = name, label = data.label, amount = amount,
        weight = data.weight, image = data.image, description = data.description,
        type = data.type, unique = data.unique,
        info = info or {}, x = x, y = y, z = z, time = os.time(),
    }
    Drops[drop.id] = drop
    TriggerClientEvent('kv-inventory:client:addDrop', -1, drop)
    return drop.id
end

exports('CreateDrop', function(name, amount, coords, info)
    amount = toInt(amount)
    if not name or not amount or amount < 1 or not coords then return false end
    return createDrop(name, amount, coords.x + 0.0, coords.y + 0.0, coords.z + 0.0, info)
end)

-- Called by kv-core's AddItem when something does not fit in the pockets (no free slot / too heavy): it goes on the floor at the
-- player's feet in a bag. Returns true when the bag was made.
exports('DropOverflow', function(src, name, amount, info)
    amount = toInt(amount)
    if not src or not name or not amount or amount < 1 then return false end
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local c = GetEntityCoords(ped)
    local h = math.rad(GetEntityHeading(ped))
    local x = c.x - math.sin(h) * 0.8 + (math.random() - 0.5) * 0.5
    local y = c.y + math.cos(h) * 0.8 + (math.random() - 0.5) * 0.5
    local id = createDrop(name, amount, x, y, c.z, info)
    if not id then return false end
    notify(src, 'Your pockets are full: the rest was put on the floor in a bag.', 'warning')
    return true
end)

RegisterNetEvent('kv-inventory:server:drop', function(slot, amount)
    local src = source
    local Player = getPlayer(src)
    if not Player or not canAct(src, Player) then return resync(src) end
    slot = toInt(slot)
    if not slotOk(slot) then return resync(src) end

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end
    if GetVehiclePedIsIn(ped, false) ~= 0 then
        notify(src, 'You can\'t drop items from a vehicle.')
        return resync(src)
    end

    local item = findBySlot(Player.PlayerData.items or {}, slot)
    if not item then return resync(src) end

    amount = toInt(amount) or item.amount
    if amount < 1 or amount > item.amount then amount = item.amount end

    local name, info = item.name, item.info
    if not Player.Functions.RemoveItem(name, amount, slot) then return resync(src) end

    local c = GetEntityCoords(ped)
    local h = math.rad(GetEntityHeading(ped))
    local x = c.x - math.sin(h) * 0.8 + (math.random() - 0.5) * 0.5
    local y = c.y + math.cos(h) * 0.8 + (math.random() - 0.5) * 0.5
    createDrop(name, amount, x, y, c.z, info)
    TriggerClientEvent('kv-inventory:client:playAnim', src)
end)

RegisterNetEvent('kv-inventory:server:pickup', function(id, slot)
    local src = source
    local Player = getPlayer(src)
    if not Player or not canAct(src, Player) then return end
    id = toInt(id)
    slot = toInt(slot)
    if not slotOk(slot) then slot = nil end
    local drop = id and Drops[id]
    if not drop then return end

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end
    if GetVehiclePedIsIn(ped, false) ~= 0 then return end
    local c = GetEntityCoords(ped)
    if #(vector3(c.x, c.y, c.z) - vector3(drop.x, drop.y, drop.z)) > Config.PickupRadius + 2.0 then return end

    local before = Player.Functions.GetItemCount(drop.name)
    if not Player.Functions.AddItem(drop.name, drop.amount, slot, drop.info, true) then
        return notify(src, 'You can\'t carry that (no space or too heavy).')
    end
    local added = Player.Functions.GetItemCount(drop.name) - before
    if added <= 0 then return end

    if added >= drop.amount then
        removeDrop(drop.id)
    else
        drop.amount = drop.amount - added
        TriggerClientEvent('kv-inventory:client:updateDrop', -1, drop.id, drop.amount)
        notify(src, 'You only had room for part of the stack.', 'warning')
    end
    TriggerClientEvent('kv-inventory:client:playAnim', src)
end)

RegisterNetEvent('kv-inventory:server:requestDrops', function()
    TriggerClientEvent('kv-inventory:client:setDrops', source, Drops)
end)

-- Expire old drops
CreateThread(function()
    while true do
        Wait(60000)
        if Config.DropLifetime and Config.DropLifetime > 0 then
            local now = os.time()
            for id, d in pairs(Drops) do
                if now - d.time >= Config.DropLifetime * 60 then removeDrop(id) end
            end
        end
    end
end)

-- Give ------------------------------------------------------------------------
RegisterNetEvent('kv-inventory:server:give', function(slot, amount, targetSrc)
    local src = source
    local Player = getPlayer(src)
    if not Player or not canAct(src, Player) then return resync(src) end
    slot, amount, targetSrc = toInt(slot), toInt(amount), toInt(targetSrc)
    if not slotOk(slot) or not amount or not targetSrc or targetSrc == src then return resync(src) end

    local Target = getPlayer(targetSrc)
    if not Target then
        notify(src, 'That player is not available.')
        return resync(src)
    end

    local p1, p2 = GetPlayerPed(src), GetPlayerPed(targetSrc)
    if not p1 or p1 == 0 or not p2 or p2 == 0
        or #(GetEntityCoords(p1) - GetEntityCoords(p2)) > Config.GiveDistance + 1.0 then
        notify(src, 'No one is close enough.')
        return resync(src)
    end

    local item = findBySlot(Player.PlayerData.items or {}, slot)
    if not item then return resync(src) end
    if amount < 1 or amount > item.amount then return resync(src) end

    local name = item.name
    local before = Target.Functions.GetItemCount(name)
    if not Target.Functions.AddItem(name, amount, nil, item.info, true) then
        notify(src, 'They can\'t carry that (no space or too heavy).')
        return resync(src)
    end
    local added = Target.Functions.GetItemCount(name) - before
    if added <= 0 then return resync(src) end

    if not Player.Functions.RemoveItem(name, added, slot) then
        Target.Functions.RemoveItem(name, added) -- roll back
        return resync(src)
    end
end)

-- Weapons / ammo ------------------------------------------------------------------
-- Rounds handed out by a reload that the client has not saved back yet (stops a client from
-- claiming more loaded ammo than it was given).
local Pending = {}

AddEventHandler('playerDropped', function() Pending[source] = nil end)

RegisterNetEvent('kv-inventory:server:saveAmmo', function(serial, name, ammo)
    local src = source
    local Player = getPlayer(src)
    ammo = toInt(ammo)
    if not Player or type(name) ~= 'string' or type(serial) ~= 'string' or not ammo then return end
    ammo = math.max(0, math.min(Config.MaxAmmo, ammo))

    local items = Player.PlayerData.items or {}
    for _, it in ipairs(items) do
        if it.name == name and it.type == 'weapon' and type(it.info) == 'table' and it.info.serial == serial then
            local old = tonumber(it.info.ammo) or 0
            local pending = Pending[src] or 0
            if ammo > old then
                local gain = math.min(ammo - old, pending)
                Pending[src] = pending - gain
                ammo = old + gain
            end
            if old == ammo then return end
            it.info.ammo = ammo
            Player.Functions.SetInventory(items)
            return
        end
    end
end)

-- R pressed in game: take rounds from the matching ammo item and hand them to the client
RegisterNetEvent('kv-inventory:server:reload', function(weapon, need)
    local src = source
    local Player = getPlayer(src)
    need = toInt(need)
    local ammoItem = type(weapon) == 'string' and Config.WeaponAmmo[weapon]

    local function done(rounds)
        TriggerClientEvent('kv-inventory:client:reload', src, rounds)
    end

    if not Player or not ammoItem or not need or need < 1 or not canAct(src, Player) then return done(0) end
    if Player.Functions.GetItemCount(weapon) < 1 then return done(0) end

    need = math.min(need, Config.MaxAmmo)
    local take = math.min(need, Player.Functions.GetItemCount(ammoItem))
    if take < 1 then
        notify(src, 'You have no ammo for this weapon.')
        return done(0)
    end
    if not Player.Functions.RemoveItem(ammoItem, take) then return done(0) end

    Pending[src] = (Pending[src] or 0) + take
    done(take)
end)
