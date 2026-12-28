math.randomseed(GetGameTimer())

local chatOpen = false
local suggestions = {}     -- ['/name'] = { name, help, params }
local lastEmoji = 0

local function send(msg) SendNUIMessage(msg) end

-- Suggestions / command list -----------------------------------------------------------
local function addSuggestion(name, help, params)
    if type(name) ~= 'string' or name == '' then return end
    if name:sub(1, 1) ~= '/' then name = '/' .. name end
    suggestions[name] = { name = name, help = help or '', params = type(params) == 'table' and params or {} }
end

local function removeSuggestion(name)
    if type(name) ~= 'string' then return end
    if name:sub(1, 1) ~= '/' then name = '/' .. name end
    suggestions[name] = nil
end

local function commandList()
    local out, seen = {}, {}
    for _, cmd in ipairs(GetRegisteredCommands()) do
        local first = cmd.name:sub(1, 1)
        if first ~= '+' and first ~= '-' and first ~= '_' and IsAceAllowed(('command.%s'):format(cmd.name)) then
            local n = '/' .. cmd.name
            if not seen[n] then
                seen[n] = true
                local s = suggestions[n]
                out[#out + 1] = { name = n, help = s and s.help or '', params = s and s.params or {} }
            end
        end
    end
    for n, s in pairs(suggestions) do
        if not seen[n] then out[#out + 1] = s end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Opening / closing -----------------------------------------------------------------------
local function openChat()
    if chatOpen or IsPauseMenuActive() then return end
    chatOpen = true
    SetNuiFocus(true, true)
    send({ action = 'open', commands = commandList() })
end

local function releaseFocus()
    chatOpen = false
    SetNuiFocus(false, false)
end

RegisterCommand('_kvchat_open', openChat, false)
RegisterKeyMapping('_kvchat_open', 'Open chat', 'keyboard', Config.OpenKey)

RegisterNUICallback('ready', function(_, cb)
    cb({})
    send({
        action = 'init',
        emojis = Config.Emojis,
        fadeAfter = Config.FadeAfter,
        visibleLines = Config.VisibleLines,
        maxHistory = Config.MaxHistory,
    })
end)

RegisterNUICallback('close', function(_, cb)
    cb({})
    releaseFocus()
end)

-- Only commands are ever executed. Anything not starting with "/" is ignored.
RegisterNUICallback('submit', function(data, cb)
    cb({})
    releaseFocus()
    local msg = type(data) == 'table' and tostring(data.message or '') or ''
    msg = msg:gsub('^%s+', '')
    if msg:sub(1, 1) ~= '/' then msg = '/' .. msg end
    local cmd = msg:sub(2)
    if cmd:match('^%s*$') then return end
    ExecuteCommand(cmd)
end)

RegisterNUICallback('emoji', function(data, cb)
    cb({})
    releaseFocus()
    if type(data) ~= 'table' or type(data.emoji) ~= 'string' then return end
    local now = GetGameTimer()
    if now - lastEmoji < Config.EmojiCooldown * 1000 then
        send({ action = 'message', kind = 'chat', color = { 255, 184, 77 }, args = { 'Wait a moment before sending another emoji.' } })
        return
    end
    lastEmoji = now
    TriggerServerEvent('kv-chat:emoji', data.emoji)
end)

-- Messages (compatible with the default chat events) -----------------------------------
local function toColor(c)
    if type(c) == 'table' then
        return { tonumber(c[1]) or 255, tonumber(c[2]) or 255, tonumber(c[3]) or 255 }
    end
    return { 255, 255, 255 }
end

local function addMessage(message)
    if not Config.ShowSystemMessages then return end
    if type(message) == 'string' then message = { args = { message } } end
    if type(message) ~= 'table' then return end
    local args = {}
    if type(message.args) == 'table' then
        for i, a in ipairs(message.args) do args[i] = tostring(a) end
    end
    if #args == 0 then return end
    send({ action = 'message', kind = 'chat', color = toColor(message.color), args = args })
end

RegisterNetEvent('chat:addMessage', addMessage)

RegisterNetEvent('chatMessage', function(author, color, text)
    local args = {}
    if author and author ~= '' then args[#args + 1] = tostring(author) end
    if text and text ~= '' then args[#args + 1] = tostring(text) end
    addMessage({ color = color, args = args })
end)

RegisterNetEvent('chat:addSuggestion', addSuggestion)
RegisterNetEvent('chat:addSuggestions', function(list)
    if type(list) ~= 'table' then return end
    for _, s in ipairs(list) do addSuggestion(s.name, s.help, s.params) end
end)
RegisterNetEvent('chat:removeSuggestion', removeSuggestion)
RegisterNetEvent('chat:clear', function() send({ action = 'clear' }) end)

-- server console prints are not shown in chat
RegisterNetEvent('__cfx_internal:serverPrint', function() end)

-- Unknown commands: tell the player instead of sending it as chat text
AddEventHandler('__cfx_internal:commandFallback', function(command)
    CancelEvent()
    local name = tostring(command or ''):match('^(%S+)') or ''
    send({ action = 'message', kind = 'chat', color = { 255, 90, 90 }, args = { ('Unknown command: /%s'):format(name) } })
end)

-- Block GTA's built-in text chat (the "[ALL]" box and the typing bubble above the head).
-- T / Y / U / script chat would otherwise open it alongside kv-chat.
CreateThread(function()
    while true do
        DisableControlAction(0, 245, true)   -- INPUT_MP_TEXT_CHAT_ALL (T)
        DisableControlAction(0, 246, true)   -- INPUT_MP_TEXT_CHAT_TEAM (Y)
        DisableControlAction(0, 247, true)   -- INPUT_MP_TEXT_CHAT_FRIENDS
        DisableControlAction(0, 248, true)   -- INPUT_MP_TEXT_CHAT_CREW
        Wait(0)
    end
end)

RegisterCommand('clear', function() send({ action = 'clear' }) end, false)

exports('addMessage', function(message) addMessage(message) end)
exports('addSuggestion', addSuggestion)
exports('removeSuggestion', removeSuggestion)
exports('clear', function() send({ action = 'clear' }) end)

-- Discord prompt ------------------------------------------------------------------------
local function showDiscord()
    local d = Config.Discord
    local text = d.Messages and #d.Messages > 0 and d.Messages[math.random(#d.Messages)] or ''
    send({ action = 'message', kind = 'discord', title = d.Title, text = text, link = d.Link, showFor = d.ShowFor })
end

if Config.Discord.Enabled then
    RegisterCommand(Config.Discord.Command or 'discord', showDiscord, false)

    CreateThread(function()
        while not NetworkIsPlayerActive(PlayerId()) do Wait(1000) end
        Wait(math.max(0, Config.Discord.FirstDelay) * 60 * 1000)
        while true do
            if not IsPauseMenuActive() then showDiscord() end
            local base = math.max(1, Config.Discord.Interval) * 60 * 1000
            Wait(math.floor(base * (0.7 + math.random() * 0.6)))
        end
    end)
end

-- Emoji above heads ------------------------------------------------------------------------
-- GTA's own text can't draw emoji, so the position of each head is projected to the screen
-- and the emoji is drawn by the NUI at that spot.
local active = {}          -- [serverId] = { emoji, expires }
local loopRunning = false
local HEAD_BONE = 31086    -- SKEL_Head

local function emojiLoop()
    if loopRunning then return end
    loopRunning = true
    CreateThread(function()
        local myId = GetPlayerServerId(PlayerId())
        while next(active) do
            local now = GetGameTimer()
            local cam = GetGameplayCamCoord()
            local out = {}

            for sid, a in pairs(active) do
                if now >= a.expires then
                    active[sid] = nil
                else
                    local pid = GetPlayerFromServerId(sid)
                    local ped = pid ~= -1 and GetPlayerPed(pid) or 0
                    local hide = ped == 0 or not DoesEntityExist(ped)
                        or (sid == myId and GetFollowPedCamViewMode() == 4)   -- own emoji in first person
                    if not hide then
                        local p = GetPedBoneCoords(ped, HEAD_BONE, 0.0, 0.0, 0.0)
                        local x, y, z = p.x, p.y, p.z + 0.55
                        local dist = #(cam - vector3(x, y, z))
                        if dist <= Config.EmojiViewDistance then
                            local onScreen, sx, sy = GetScreenCoordFromWorldCoord(x, y, z)
                            if onScreen then
                                local left = a.expires - now
                                out[#out + 1] = {
                                    id = sid, e = a.emoji, x = sx, y = sy,
                                    s = math.max(0.45, 1.0 - (dist / Config.EmojiViewDistance) * 0.55),
                                    a = left < 500 and left / 500 or 1.0,
                                }
                            end
                        end
                    end
                end
            end

            send({ action = 'emojis', list = out })
            Wait(0)
        end
        send({ action = 'emojis', list = {} })
        loopRunning = false
    end)
end

RegisterNetEvent('kv-chat:showEmoji', function(sid, emoji)
    if type(emoji) ~= 'string' then return end
    active[sid] = { emoji = emoji, expires = GetGameTimer() + Config.EmojiDuration * 1000 }
    emojiLoop()
end)

CreateThread(function()
    Wait(1500)
    send({
        action = 'init', emojis = Config.Emojis, fadeAfter = Config.FadeAfter,
        visibleLines = Config.VisibleLines, maxHistory = Config.MaxHistory,
    })
end)

-- /me: floating white text across the torso ---------------------------------------------
local meActive = {}          -- [serverId] = { lines, start, expires }
local meRunning = false
local TORSO_BONE = 24818     -- SKEL_Spine2 (chest)

local function wrapText(text, width)
    local lines, line = {}, ''
    for word in text:gmatch('%S+') do
        while #word > width do                       -- break very long words
            if line ~= '' then lines[#lines + 1] = line; line = '' end
            lines[#lines + 1] = word:sub(1, width)
            word = word:sub(width + 1)
        end
        if line == '' then line = word
        elseif #line + 1 + #word <= width then line = line .. ' ' .. word
        else lines[#lines + 1] = line; line = word end
    end
    if line ~= '' then lines[#lines + 1] = line end
    return lines
end

local function drawLine(text, x, y, z, scale, alpha, yOff)
    SetDrawOrigin(x, y, z, 0)
    SetTextFont(Config.Me.Font)
    SetTextScale(0.0, scale)
    SetTextColour(255, 255, 255, alpha)
    SetTextOutline()
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.0, yOff)
    ClearDrawOrigin()
end

local function meLoop()
    if meRunning then return end
    meRunning = true
    CreateThread(function()
        local myId = GetPlayerServerId(PlayerId())
        local M = Config.Me
        while next(meActive) do
            local now = GetGameTimer()
            local cam = GetGameplayCamCoord()

            for sid, a in pairs(meActive) do
                if now >= a.expires then
                    meActive[sid] = nil
                else
                    local pid = GetPlayerFromServerId(sid)
                    local ped = pid ~= -1 and GetPlayerPed(pid) or 0
                    local hide = ped == 0 or not DoesEntityExist(ped)
                        or (sid == myId and GetFollowPedCamViewMode() == 4)
                    if not hide then
                        local p = GetPedBoneCoords(ped, TORSO_BONE, 0.0, 0.0, 0.0)
                        local z = p.z
                        local dist = #(cam - vector3(p.x, p.y, z))
                        if dist <= M.ViewDistance then
                            local left = a.expires - now
                            local alpha = left < 600 and math.floor(255 * left / 600) or 255
                            local scale = M.Scale * math.max(0.7, 1.0 - (dist / M.ViewDistance) * 0.3)
                            local n = #a.lines
                            for i, line in ipairs(a.lines) do
                                drawLine(line, p.x, p.y, z, scale, alpha, (i - n) * 0.024 * (scale / M.Scale))
                            end
                        end
                    end
                end
            end
            Wait(0)
        end
        meRunning = false
    end)
end

RegisterNetEvent('kv-chat:showMe', function(sid, text)
    if type(text) ~= 'string' or text == '' then return end
    local now = GetGameTimer()
    meActive[sid] = {
        lines = wrapText(text, Config.Me.LineLength),
        start = now,
        expires = now + Config.Me.Duration * 1000,
    }
    meLoop()
end)

if Config.Me.Enabled then
    RegisterCommand(Config.Me.Command or 'me', function(_, args)
        local text = table.concat(args, ' ')
        if text:match('^%s*$') then
            send({ action = 'message', kind = 'chat', color = { 255, 90, 90 }, args = { ('Usage: /%s [action]'):format(Config.Me.Command or 'me') } })
            return
        end
        TriggerServerEvent('kv-chat:me', text)
    end, false)

    addSuggestion(Config.Me.Command or 'me', 'Show an action across your character', {
        { name = 'action', help = 'What you are doing, e.g. sits down' },
    })
end

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if chatOpen then SetNuiFocus(false, false) end
end)
