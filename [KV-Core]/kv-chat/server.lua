-- Emojis ---------------------------------------------------------------------------------
-- The client asks to show an emoji; the server checks it, rate-limits it and sends it only to
-- players near the sender.
local allowed = {}
for _, cat in ipairs(Config.Emojis) do
    for _, e in ipairs(cat.list) do allowed[e] = true end
end

local lastUse = {}

RegisterNetEvent('kv-chat:emoji', function(emoji)
    local src = source
    if type(emoji) ~= 'string' or not allowed[emoji] then return end

    local now = GetGameTimer()
    if lastUse[src] and now - lastUse[src] < Config.EmojiCooldown * 1000 then return end
    lastUse[src] = now

    local ped = GetPlayerPed(src)
    local coords = ped ~= 0 and GetEntityCoords(ped) or nil
    if coords and #coords < 0.5 then coords = nil end   -- no position known: send to everyone

    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        local send = true
        if coords then
            local p = GetPlayerPed(id)
            if p ~= 0 then send = #(GetEntityCoords(p) - coords) <= Config.EmojiRadius end
        end
        if send then TriggerClientEvent('kv-chat:showEmoji', id, src, emoji) end
    end
end)

-- /me ------------------------------------------------------------------------------------
local lastMe = {}

RegisterNetEvent('kv-chat:me', function(text)
    local src = source
    local M = Config.Me
    if not M.Enabled or type(text) ~= 'string' then return end

    text = text:gsub('[%c~]', ' '):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')
    text = text:sub(1, M.MaxLength)
    if text == '' then return end

    local now = GetGameTimer()
    if lastMe[src] and now - lastMe[src] < M.Cooldown * 1000 then return end
    lastMe[src] = now

    local ped = GetPlayerPed(src)
    local coords = ped ~= 0 and GetEntityCoords(ped) or nil
    if coords and #coords < 0.5 then coords = nil end

    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        local send = true
        if coords then
            local p = GetPlayerPed(id)
            if p ~= 0 then send = #(GetEntityCoords(p) - coords) <= M.Radius end
        end
        if send then TriggerClientEvent('kv-chat:showMe', id, src, text) end
    end
end)

AddEventHandler('playerDropped', function() lastUse[source] = nil; lastMe[source] = nil end)

-- Compatibility with the default chat resource's server exports ------------------------
exports('addMessage', function(target, message)
    TriggerClientEvent('chat:addMessage', target, message)
end)
exports('addSuggestion', function(target, name, help, params)
    TriggerClientEvent('chat:addSuggestion', target, name, help, params)
end)
exports('removeSuggestion', function(target, name)
    TriggerClientEvent('chat:removeSuggestion', target, name)
end)
exports('refreshCommands', function() end)
exports('registerMessageHook', function() end)
exports('registerMode', function() end)
