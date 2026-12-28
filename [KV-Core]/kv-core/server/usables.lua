-- Data-driven usable items.
-- Every item in shared/items.lua with `useable = true` and an `effect` table is registered here.
-- Turn an item on/off by changing its `useable` flag there.

local function setStatus(Player, key, amount)
    local value = math.max(0, math.min(100, (Player.PlayerData.metadata[key] or 0) + amount))
    Player.PlayerData.metadata[key] = value
end

local function register(name, def)
    local e = def.effect
    KV.Functions.CreateUseableItem(name, function(src, item)
        local Player = KV.Functions.GetPlayer(src)
        if not Player then return end

        -- re-read the live definition so flipping `useable` takes effect without touching saved items
        local live = KV.Shared.Items[name]
        if not live or not live.useable then
            return KV.Functions.Notify(src, 'You can\'t use that.', 'info')
        end

        if e.remove ~= false and not Player.Functions.RemoveItem(name, 1, item.slot) then return end

        local statusChanged = false
        for _, key in ipairs({ 'hunger', 'thirst', 'stress' }) do
            if e[key] then setStatus(Player, key, e[key]) statusChanged = true end
        end
        if statusChanged then Player.Functions.UpdatePlayerData() end

        if e.health then TriggerClientEvent('KV:Client:Heal', src, e.health) end
        if e.armor then TriggerClientEvent('KV:Client:AddArmor', src, e.armor) end
        if e.repair then TriggerClientEvent('KV:Client:RepairVehicle', src) end
        if e.anim then TriggerClientEvent('KV:Client:ItemAnim', src, e.anim) end
        if e.message then KV.Functions.Notify(src, e.message, 'success') end
    end)
end

for name, def in pairs(KV.Shared.Items) do
    if def.useable and type(def.effect) == 'table' then register(name, def) end
end
