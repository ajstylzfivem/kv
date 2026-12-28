local KV = exports['kv-core']:GetCoreObject()

local byId = {}
for _, ch in ipairs(Config.Channels) do byId[ch.id] = ch end

local function isCommunity(id)
    local C = Config.Community
    return C and C.Enabled and type(id) == 'number' and id % 1 == 0 and id >= C.Min and id <= C.Max
end

-- a job channel from the config, or a community channel (open to everyone)
local function channelFor(id)
    return byId[id] or (isCommunity(id) and { id = id, open = true } or nil)
end

local current = {}   -- [src] = channel id
local current2 = {}  -- [src] = SECONDARY channel id (separate from the normal one)
local members = {}   -- [channel id] = { [src] = true }

-- Access --------------------------------------------------------------------------------
local function canUse(src, ch)
    local Player = KV.Functions.GetPlayer(src)
    if not Player or not ch then return false end
    if Config.RequireRadioItem and not Player.Functions.GetItemByName(Config.RadioItem) then return false end
    if ch.open then return true end
    local job = Player.PlayerData.job
    if not job then return false end
    if Config.RequireDuty and not job.onduty then return false end
    for _, name in ipairs(ch.jobs or {}) do
        if job.name == name then return true end
    end
    return false
end

-- Names ---------------------------------------------------------------------------------
local function defaultName(Player)
    local ci = Player.PlayerData.charinfo or {}
    local first, last = tostring(ci.firstname or ''), tostring(ci.lastname or '')
    if first ~= '' and last ~= '' then return ('%s. %s'):format(first:sub(1, 1):upper(), last) end
    return (first .. last) ~= '' and (first .. last) or 'Unknown'
end

local function radioName(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return GetPlayerName(src) or 'Unknown' end
    local saved = Player.PlayerData.metadata and Player.PlayerData.metadata.radioname
    if type(saved) == 'string' and saved ~= '' then return saved end
    return defaultName(Player)
end

-- Roster --------------------------------------------------------------------------------
local function broadcast(channel)
    local set = members[channel]
    if not set then return end
    local list = {}
    for src in pairs(set) do list[#list + 1] = { src = src, name = radioName(src) } end
    table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
    for src in pairs(set) do TriggerClientEvent('kv-radio:client:roster', src, channel, list) end
end

local function pmaSet(src, channel)
    local ok, err = pcall(function() exports['pma-voice']:setPlayerRadio(src, channel) end)
    if not ok then print(('[kv-radio] pma-voice setPlayerRadio failed: %s'):format(tostring(err))) end
end

local function leave(src, silent)
    local old = current[src]
    if not old then return end
    current[src] = nil
    if members[old] then
        members[old][src] = nil
        if next(members[old]) == nil then members[old] = nil end
    end
    pmaSet(src, 0)
    if not silent then TriggerClientEvent('kv-radio:client:channel', src, 0) end
    broadcast(old)
end

local function join(src, channel)
    if current[src] == channel then return end
    leave(src, true)
    current[src] = channel
    members[channel] = members[channel] or {}
    members[channel][src] = true
    pmaSet(src, channel)
    TriggerClientEvent('kv-radio:client:channel', src, channel)
    broadcast(channel)
end

RegisterNetEvent('kv-radio:server:join', function(channel)
    local src = source
    channel = tonumber(channel) or 0
    if channel == 0 then
        leave(src)
        return
    end
    local ch = channelFor(channel)
    if not ch or not canUse(src, ch) then
        KV.Functions.Notify(src, 'You can\'t use that channel.', 'error')
        TriggerClientEvent('kv-radio:client:channel', src, current[src] or 0)
        return
    end
    join(src, channel)
end)

-- Secondary radio ------------------------------------------------------------------------
local function pmaSet2(src, channel)
    local ok, err = pcall(function() exports['pma-voice']:setPlayerRadio2(src, channel) end)
    if not ok then print(('[kv-radio] pma-voice setPlayerRadio2 failed (is the updated pma-voice with the secondary radio installed?): %s'):format(tostring(err))) end
end

local function leave2(src, silent)
    if not current2[src] then return end
    current2[src] = nil
    pmaSet2(src, 0)
    if not silent then TriggerClientEvent('kv-radio:client:channel2', src, 0) end
end

RegisterNetEvent('kv-radio:server:join2', function(channel)
    local src = source
    channel = tonumber(channel) or 0
    if channel == 0 then leave2(src) return end
    local ch = byId[channel]                         -- secondary channels are only the configured job channels
    if not ch or not canUse(src, ch) then
        KV.Functions.Notify(src, 'You can\'t use that channel.', 'error')
        TriggerClientEvent('kv-radio:client:channel2', src, current2[src] or 0)
        return
    end
    if current2[src] == channel then return end
    current2[src] = channel
    pmaSet2(src, channel)
    TriggerClientEvent('kv-radio:client:channel2', src, channel)
end)

-- Backstop: even if something calls pma-voice directly, these channels still check the job
CreateThread(function()
    Wait(1000)
    local all = {}
    for _, ch in ipairs(Config.Channels) do all[#all + 1] = ch end
    if Config.Community and Config.Community.Enabled then
        for id = Config.Community.Min, Config.Community.Max do all[#all + 1] = channelFor(id) end
    end
    for _, ch in ipairs(all) do
        local ok = pcall(function()
            exports['pma-voice']:addChannelCheck(ch.id, function(source) return canUse(source, ch) end)
        end)
        if not ok then
            print('[kv-radio] this pma-voice has no addChannelCheck; the job check still happens when joining through kv-radio.')
            break
        end
    end
end)

-- Kick people who lost access (clocked off, changed job, dropped the radio item)
CreateThread(function()
    while true do
        Wait(10000)
        for src, channel in pairs(current) do
            if not canUse(src, channelFor(channel)) then
                leave(src)
                KV.Functions.Notify(src, 'You were taken off the radio.', 'info')
            end
        end
        for src, channel in pairs(current2) do
            if not canUse(src, channelFor(channel)) then
                leave2(src)
                KV.Functions.Notify(src, 'You were taken off the secondary radio.', 'info')
            end
        end
    end
end)

AddEventHandler('playerDropped', function() leave(source, true) leave2(source, true) end)
AddEventHandler('KV:Server:OnPlayerUnload', function(src) leave(src, true) leave2(src, true) end)

-- /rn <name> ------------------------------------------------------------------------------
local function clean(text)
    text = tostring(text or ''):gsub('[^%w%s%-%./#\']', ''):gsub('%s+', ' ')
    text = text:match('^%s*(.-)%s*$') or ''
    return text:sub(1, Config.NameMaxLength)
end

RegisterCommand('rn', function(src, args)
    if src == 0 then return end
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end

    if #args == 0 then
        KV.Functions.Notify(src, ('Radio name: %s. Change it with /rn <name>, e.g. /rn Adam-12 Smith. /rn reset puts it back.'):format(radioName(src)), 'info', 7000)
        return
    end

    local text = table.concat(args, ' ')
    if text:lower() == 'reset' then
        Player.Functions.SetMetaData('radioname', nil)
        KV.Functions.Notify(src, ('Radio name reset to %s.'):format(defaultName(Player)), 'success')
    else
        local name = clean(text)
        if name == '' then
            KV.Functions.Notify(src, 'That name has no usable letters or numbers.', 'error')
            return
        end
        Player.Functions.SetMetaData('radioname', name)
        KV.Functions.Notify(src, ('Radio name set to %s.'):format(name), 'success')
    end

    if current[src] then broadcast(current[src]) end
end, false)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for src in pairs(current) do pmaSet(src, 0) end
    for src in pairs(current2) do pmaSet2(src, 0) end
end)

-- The `radio` item: Use it in the inventory and the handheld opens (type a channel, press Enter).
-- (kv-core/shared/items.lua needs `useable = true` on the radio item, see README.)
KV.Functions.CreateUseableItem(Config.RadioItem, function(src)
    TriggerClientEvent('kv-radio:client:use', src)
end)
