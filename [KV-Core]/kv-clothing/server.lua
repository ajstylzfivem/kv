local KV = exports['kv-core']:GetCoreObject()
local adminFree = {}   -- players who opened the menu with /clothing (free, anywhere)

local function shopById(id)
    for _, s in ipairs(Config.Shops) do
        if s.id == id then return s end
    end
end

local function barberById(id)
    for _, s in ipairs(Config.Barbers or {}) do
        if s.id == id then return s end
    end
end

local function result(src, ok, msg)
    TriggerClientEvent('kv-clothing:client:saved', src, ok, msg)
end

RegisterNetEvent('kv-clothing:server:save', function(mode, shopId, skin)
    local src = source
    local Player = KV.Functions.GetPlayer(src)
    if not Player or type(skin) ~= 'table' then return result(src, false, 'Could not save your look.') end

    local md = Player.PlayerData.metadata or {}
    local gender = Player.PlayerData.charinfo and Player.PlayerData.charinfo.gender == 1 and 1 or 0
    local price = 0

    if mode == 'creator' then
        -- only characters that have no saved look yet
        if not KVSkin.NeedsCreator(md.skin) then return result(src, false, 'You have already picked your look.') end
    elseif mode == 'shop' then
        if adminFree[src] then
            price = 0
        else
            local shop = shopById(shopId)
            if not shop then return result(src, false, 'This is not a clothing store.') end
            local c = GetEntityCoords(GetPlayerPed(src))
            if #(c - shop.coords) > Config.InteractRadius + 6.0 then
                return result(src, false, 'You are too far from the store.')
            end
            price = Config.ShopPrice or 0
        end
    elseif mode == 'barber' then
        if adminFree[src] then
            price = 0
        else
            local spot = barberById(shopId)
            if not spot then return result(src, false, 'This is not a hairdresser.') end
            local c = GetEntityCoords(GetPlayerPed(src))
            if #(c - spot.coords) > Config.InteractRadius + 6.0 then
                return result(src, false, 'You are too far from the hairdresser.')
            end
            price = Config.BarberPrice or 0
        end
    else
        return result(src, false, 'Could not save your look.')
    end

    if price > 0 then
        local paid = false
        for _, account in ipairs(Config.PayWith) do
            if Player.Functions.GetMoney(account) >= price and Player.Functions.RemoveMoney(account, price, 'clothing-store') then
                paid = true
                break
            end
        end
        if not paid then return result(src, false, ('You need $%s to buy this.'):format(KV.Shared.CommaValue(price))) end
    end

    Player.Functions.SetMetaData('skin', KVSkin.Normalize(skin, gender))
    adminFree[src] = nil
    result(src, true)
end)

RegisterNetEvent('kv-clothing:server:closed', function()
    adminFree[source] = nil
end)

AddEventHandler('playerDropped', function()
    adminFree[source] = nil
end)

KV.Commands.Add('clothing', 'Open the clothing menu (free, anywhere)', {}, false, function(src)
    if not KV.Functions.GetPlayer(src) then return end
    adminFree[src] = true
    TriggerClientEvent('kv-clothing:client:open', src, 'shop', nil)
end, 'admin')

KV.Commands.Add('barber', 'Open the hairdresser menu (free, anywhere)', {}, false, function(src)
    if not KV.Functions.GetPlayer(src) then return end
    adminFree[src] = true
    TriggerClientEvent('kv-clothing:client:open', src, 'barber', nil)
end, 'admin')
