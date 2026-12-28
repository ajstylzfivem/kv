local KV = exports['kv-core']:GetCoreObject()

local byId = {}
for _, ch in ipairs(Config.Channels) do byId[ch.id] = ch end

local function isCommunity(id)
    local C = Config.Community
    return C and C.Enabled and type(id) == 'number' and id % 1 == 0 and id >= C.Min and id <= C.Max
end

local function chLabel(id)
    return byId[id] and byId[id].label or ('Channel ' .. tostring(id))
end

local current = 0          -- channel id, 0 = off
local current2 = 0         -- SECONDARY channel id, 0 = off (kept separately: you stay on your normal channel)
local pinned = false       -- /radioui keeps the handheld on screen
local quietUntil = 0       -- GetGameTimer() value until which channel changes must not pop the handheld up

-- Access (the server checks again, this only decides what the player sees) -----------------
local function hasRadioItem()
    return not Config.RequireRadioItem or KV.Functions.HasItem(Config.RadioItem, 1)
end

local function canSee(ch)
    if not hasRadioItem() then return false end
    if ch.open then return true end
    local pd = KV.Functions.GetPlayerData()
    local job = pd and pd.job
    if not job then return false end
    if Config.RequireDuty and not job.onduty then return false end
    for _, name in ipairs(ch.jobs or {}) do
        if job.name == name then return true end
    end
    return false
end

-- which radial folder a channel sits in for THIS player: ch.group, unless ch.groupByJob has an entry for their job
local function groupOf(ch)
    if ch.groupByJob then
        local pd = KV.Functions.GetPlayerData()
        local job = pd and pd.job and pd.job.name
        if job and ch.groupByJob[job] then return ch.groupByJob[job] end
    end
    return ch.group
end

local function accessible(group)
    local out = {}
    for _, ch in ipairs(Config.Channels) do
        if (not group or groupOf(ch) == group) and canSee(ch) then out[#out + 1] = ch end
    end
    return out
end

-- UI ----------------------------------------------------------------------------------------
local function pushState()
    local list = {}
    for _, ch in ipairs(accessible()) do
        list[#list + 1] = { id = ch.id, short = ch.short or ch.label, group = Config.Groups[groupOf(ch)].label }
    end
    local C = Config.Community or {}
    SendNUIMessage({
        action = 'state', channels = list, current = current, seconds = Config.DeviceSeconds, rosterAlways = Config.RosterAlways,
        popTx = Config.ShowWhenTransmitting and true or false, popRx = Config.ShowWhenReceiving ~= false,
        community = isCommunity(current) and current or 0, cmin = C.Min or 1, cmax = C.Max or 180,
        quiet = GetGameTimer() < quietUntil,
    })
end

-- on their side after dying (kv-ambulance death screen) nothing on the radio works
local function locked()
    if GetResourceState('kv-ambulance') ~= 'started' then return false end
    local ok, res = pcall(function() return exports['kv-ambulance']:IsLocked() end)
    return ok and res == true
end

local function click()
    if Config.Sounds then SendNUIMessage({ action = 'beep', on = true, volume = Config.TalkSound }) end
end

-- Channel ---------------------------------------------------------------------------------
local function join(id)
    if locked() then return end
    TriggerServerEvent('kv-radio:server:join', id or 0)
end

local function join2(id)
    if locked() then return end
    TriggerServerEvent('kv-radio:server:join2', id or 0)
end

-- is this configured channel one of the secondary ones?
local function isSecondary(id)
    local ch = byId[id]
    return ch ~= nil and Config.Groups[ch.group] ~= nil and Config.Groups[ch.group].secondary == true
end

-- joins / leaves the right radio for a channel id: secondary channels never touch your normal channel
local function joinAny(id)
    if isSecondary(id) then join2(id) else join(id) end
end

RegisterNetEvent('kv-radio:client:channel2', function(id)
    local changed = (id or 0) ~= current2
    current2 = id or 0
    if changed then
        click()
        if current2 ~= 0 then
            KV.Functions.Notify('Secondary radio: ' .. chLabel(current2), 'success')
        else
            KV.Functions.Notify('Secondary radio off', 'info')
        end
    end
end)

RegisterNetEvent('kv-radio:client:channel', function(id)
    local changed = id ~= current
    current = id or 0
    pcall(function() exports['pma-voice']:setVoiceProperty('radioEnabled', current ~= 0) end)
    pushState()
    if changed then
        click()
        if current == 0 then SendNUIMessage({ action = 'roster', channel = 0, list = {} }) end
    end
end)

RegisterNetEvent('kv-radio:client:roster', function(channel, list)
    if channel ~= current then return end
    SendNUIMessage({
        action = 'roster', channel = channel, label = chLabel(channel),
        me = GetPlayerServerId(PlayerId()), list = list,
    })
end)

-- Up / down keys. Job channels: Off > first channel > ... > last channel > Off.
-- On a community channel (or with no job channels) they step through the community numbers instead.
local function cycle(dir)
    if locked() then return end
    quietUntil = GetGameTimer() + 3000        -- no handheld pop-up for 3s (rapid presses just extend it)
    local C = Config.Community
    local list = accessible()
    if C and C.Enabled and (isCommunity(current) or #list == 0) then
        if not hasRadioItem() then return end
        local span = C.Max - C.Min + 2                       -- all numbers + "off"
        local n = current == 0 and 0 or (current - C.Min + 1)
        n = (n + dir) % span
        join(n == 0 and 0 or (C.Min + n - 1))
        return
    end
    if #list == 0 then return end
    local index = 0                               -- 0 = off
    for i, ch in ipairs(list) do if ch.id == current then index = i end end
    index = (index + dir) % (#list + 1)
    join(index == 0 and 0 or list[index].id)
end

RegisterCommand('kvradio_next', function() cycle(1) end, false)
RegisterCommand('kvradio_prev', function() cycle(-1) end, false)
RegisterKeyMapping('kvradio_next', 'Radio: next channel', 'keyboard', Config.NextKey)
RegisterKeyMapping('kvradio_prev', 'Radio: previous channel', 'keyboard', Config.PrevKey)

-- hand-to-radio animation and beeps while you transmit (either radio)
local transmitting = false
local function transmit(on)
    if on == transmitting then return end
    transmitting = on
    -- your own click only: played here, on your screen, so nobody else's key presses make a sound
    SendNUIMessage({ action = 'beep', on = on, volume = Config.TalkSound })
    LocalPlayer.state:set('radioTalking', on, false)
    local a = Config.TalkAnim
    if not a then return end
    local ped = PlayerPedId()
    if not on then return StopAnimTask(ped, a.dict, a.clip, 3.0) end
    if LocalPlayer.state.cuffed or locked() or IsPlayerFreeAiming(PlayerId()) then return end
    CreateThread(function()
        RequestAnimDict(a.dict)
        local stop = GetGameTimer() + 2000
        while not HasAnimDictLoaded(a.dict) and GetGameTimer() < stop do Wait(10) end
        if transmitting then TaskPlayAnim(PlayerPedId(), a.dict, a.clip, 8.0, -4.0, -1, 49, 0.0, false, false, false) end
    end)
end

-- Talk on the SECONDARY radio (pma-voice's second radio slot). Shows up in the key bindings list as "(kv-radio) Radio: talk on secondary radio".
RegisterCommand('+kvradio_talk2', function()
    if locked() then return end
    local ok, res = pcall(function() return exports['pma-voice']:startRadio2Talk() end)
    if not ok then
        print(('[kv-radio] secondary talk failed: %s  (is the updated pma-voice running?)'):format(tostring(res)))
        KV.Functions.Notify('Secondary radio needs the updated pma-voice.', 'error')
    elseif res == 'not_connected' then
        KV.Functions.Notify('You are not on a secondary channel. Radio > Secondary.', 'error')
    elseif res ~= 'ok' then
        print('[kv-radio] secondary talk did not start: ' .. tostring(res))
    else
        transmit(true)
    end
end, false)
RegisterCommand('-kvradio_talk2', function()
    pcall(function() exports['pma-voice']:stopRadio2Talk() end)
    transmit(false)
end, false)
RegisterKeyMapping('+kvradio_talk2', 'Radio: talk on secondary radio', 'keyboard', Config.SecondaryKey)

-- Type a community channel on the handheld ------------------------------------------------
local entryOpen = false

local function closeEntry()
    if not entryOpen then return end
    entryOpen = false
    SetNuiFocus(false, false)
    SetNuiFocusKeepInput(false)
    SendNUIMessage({ action = 'entry', on = false })
end

-- controls that still work while the handheld is open
local MOVE_CONTROLS = {
    21, 22, 23, 30, 31, 32, 33, 34, 35, 36,          -- sprint, jump, enter vehicle, walking, crouch
    59, 60, 61, 62, 63, 64, 71, 72, 75, 76, 86,      -- steering, throttle, brake, exit vehicle, handbrake, horn
    249,                                             -- voice push to talk
}

local function openEntry()
    if locked() then return end
    local C = Config.Community
    if entryOpen or not (C and C.Enabled) then return end
    if IsPauseMenuActive() or IsEntityDead(PlayerPedId()) or IsNuiFocused() then return end
    if not hasRadioItem() then
        KV.Functions.Notify('You need a radio.', 'error')
        return
    end
    entryOpen = true
    SetNuiFocus(true, true)               -- keyboard + mouse cursor go to the handheld while it is open
    SetNuiFocusKeepInput(true)            -- keys still reach the game so you can walk and drive
    SendNUIMessage({ action = 'entry', on = true })
    CreateThread(function()
        local nextFocusCheck = 0
        while entryOpen do
            Wait(0)
            if not entryOpen then break end          -- closed during that frame: do NOT take the cursor back
            -- block everything (camera, shooting, weapon keys, pause menu), then allow movement and driving
            DisableAllControlActions(0)
            for _, control in ipairs(MOVE_CONTROLS) do EnableControlAction(0, control, true) end
            if IsEntityDead(PlayerPedId()) or IsPauseMenuActive() then closeEntry() break end

            -- another script (inventory closing, a notification...) took the cursor away: take it back, so the handheld keeps focus until you close it
            local now = GetGameTimer()
            if now >= nextFocusCheck then
                nextFocusCheck = now + 200
                if not IsNuiFocused() then
                    SetNuiFocus(true, true)
                    SetNuiFocusKeepInput(true)
                end
            end
        end
    end)
end

RegisterCommand('kvradio_enter', openEntry, false)
RegisterKeyMapping('kvradio_enter', 'Radio: type a channel number', 'keyboard', Config.EnterKey)

-- Using the radio item from the inventory
RegisterNetEvent('kv-radio:client:use', function()
    if entryOpen then closeEntry() return end
    pcall(function() exports['kv-inventory']:CloseInventory() end)
    local C = Config.Community
    if not (C and C.Enabled) then                      -- no community channels: just show the handheld
        pinned = not pinned
        SendNUIMessage({ action = 'pin', on = pinned })
        return
    end
    CreateThread(function()
        for _ = 1, 15 do                               -- wait for the inventory to give the cursor back
            if not IsNuiFocused() then break end
            Wait(100)
        end
        openEntry()
    end)
end)

RegisterNUICallback('entrySubmit', function(data, cb)
    cb({})
    local C = Config.Community
    local n = tonumber(type(data) == 'table' and data.channel)
    closeEntry()
    quietUntil = GetGameTimer() + 3000        -- no handheld pop-up for 3s (rapid presses just extend it)
    if not (C and C.Enabled) or not n or n % 1 ~= 0 or n < C.Min or n > C.Max then return end
    join(n)
end)

RegisterNUICallback('entryClose', function(_, cb)
    cb({})
    closeEntry()
end)

-- Red end button on the handheld: close the handheld and leave every radio you are on (normal AND secondary)
RegisterNUICallback('entryDisconnect', function(_, cb)
    cb({})
    closeEntry()
    quietUntil = GetGameTimer() + 3000        -- no handheld pop-up for 3s (rapid presses just extend it)
    join(0)
    join2(0)
end)

-- /ch opens the handheld to type a number. /ch <number> tunes straight away, /ch off leaves the radio
RegisterCommand('ch', function(_, args)
    local C = Config.Community
    if not (C and C.Enabled) then return end
    local arg = args[1] and args[1]:lower()
    if not arg then openEntry() return end
    if arg == 'off' or arg == '0' then join(0) return end
    local n = tonumber(arg)
    if not n or n % 1 ~= 0 or n < C.Min or n > C.Max then
        KV.Functions.Notify(('Pick a channel from %d to %d.'):format(C.Min, C.Max), 'error')
        return
    end
    if not hasRadioItem() then
        KV.Functions.Notify('You need a radio.', 'error')
        return
    end
    join(n)
end, false)

-- /radioui shows or hides the handheld
RegisterCommand('radioui', function()
    pinned = not pinned
    SendNUIMessage({ action = 'pin', on = pinned })
end, false)

-- Who is talking ----------------------------------------------------------------------------------
RegisterNetEvent('pma-voice:setTalkingOnRadio', function(src, on)
    if current == 0 then return end
    SendNUIMessage({ action = 'talk', src = src, on = on and true or false })
end)

AddEventHandler('pma-voice:radioActive', function(on)           -- you pressing the radio key
    transmit(on and true or false)
    if current == 0 then return end
    SendNUIMessage({ action = 'talk', src = GetPlayerServerId(PlayerId()), on = on and true or false, me = true })
end)

-- Radial menu --------------------------------------------------------------------------------------
local function closeRadial() pcall(function() exports['kv-radial']:Close() end) end

-- on-duty police get the Radio inside the Police menu (kv-police)
local function inPoliceMenu()
    return GetResourceState('kv-police') == 'started' and LocalPlayer.state.police and true or false
end

-- prefix is added to every leaf id so another menu (kv-ambulance) can host these entries without id clashes
local function children(path, prefix)
    prefix = prefix or ''
    local out = {}
    local function add(ch)
        out[#out + 1] = {
            id = prefix .. 'ch:' .. ch.id, label = ch.label, icon = Config.Groups[groupOf(ch)].icon,
            hint = (ch.id == current or ch.id == current2) and 'Connected' or nil,
        }
    end
    if #path == 0 then
        -- Radio page: the folders (Shared, then your job's), then every other channel directly, then Radio off
        for _, g in ipairs(Config.GroupOrder) do
            if g ~= 'general' and #accessible(g) > 0 then
                out[#out + 1] = { id = g, label = Config.Groups[g].label, icon = Config.Groups[g].icon, branch = true }
            end
        end
        for _, ch in ipairs(accessible('general')) do add(ch) end
        if current ~= 0 then
            out[#out + 1] = { id = prefix .. 'off', label = 'Radio off', icon = 'stop', hint = 'Leave ' .. (byId[current] and byId[current].label or 'the channel') }
        end
        return out
    end
    for _, ch in ipairs(accessible(path[1])) do add(ch) end
    if Config.Groups[path[1]] and Config.Groups[path[1]].secondary and current2 ~= 0 then
        out[#out + 1] = { id = prefix .. 'off2', label = 'Secondary off', icon = 'stop', hint = 'Leave ' .. chLabel(current2) }
    end
    return out
end

-- Used by kv-ambulance: the Radio entry lives inside Ambulance (on-duty ambulance staff only)
local function inAmbulanceMenu()
    if GetResourceState('kv-ambulance') ~= 'started' then return false end
    local pd = KV.Functions.GetPlayerData()
    local job = pd and pd.job
    return (job and job.name == 'ambulance' and job.onduty) and true or false
end

exports('InAmbulanceMenu', inAmbulanceMenu)
exports('CloseEntry', function() closeEntry() end)
exports('HasRadio', function() return #accessible() > 0 end)
exports('RadialChildren', function(path) return children(type(path) == 'table' and path or {}, 'radio_') end)
exports('RadialSelect', function(id)
    if locked() then return false end
    if type(id) ~= 'string' or id:sub(1, 6) ~= 'radio_' then return false end
    id = id:sub(7)
    quietUntil = GetGameTimer() + 3000        -- no handheld pop-up for 3s (rapid presses just extend it)
    if id == 'off' then join(0) elseif id == 'off2' then join2(0) elseif id:sub(1, 3) == 'ch:' then joinAny(tonumber(id:sub(4))) end
    return true
end)

local function registerRadial()
    local ok = pcall(function()
        exports['kv-radial']:AddItem('kv_radio', {
            label = 'Radio', icon = 'phone', order = 30,
            canShow = function() return #accessible() > 0 and not inAmbulanceMenu() and not inPoliceMenu() and not locked() end,   -- ambulance and police get it inside their own menu
            children = children,
            onChild = function(_, id)
                quietUntil = GetGameTimer() + 3000        -- no handheld pop-up for 3s (rapid presses just extend it)
                if id == 'off' then join(0) elseif id == 'off2' then join2(0) elseif id:sub(1, 3) == 'ch:' then joinAny(tonumber(id:sub(4))) end
                closeRadial()
            end,
        })
    end)
    return ok
end

CreateThread(function()
    local tries = 0
    while not registerRadial() and tries < 30 do tries = tries + 1 Wait(1000) end
end)

AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-radial' then Wait(500) registerRadial() end
    if res == GetCurrentResourceName() then Wait(500) pushState() end
end)

-- Keep the handheld's channel list current (job / duty / item changes), and give up the radio if access is gone
RegisterNetEvent('KV:Client:OnPlayerLoaded', function() Wait(1000) pushState() end)
RegisterNetEvent('KV:Client:OnJobUpdate', function() Wait(300) pushState() end)
RegisterNetEvent('KV:Client:OnPlayerUnload', function()
    current = 0
    current2 = 0
    pushState()
    SendNUIMessage({ action = 'roster', channel = 0, list = {} })
end)

CreateThread(function()
    local last = ''
    while true do
        Wait(2000)
        local sig = {}
        for _, ch in ipairs(accessible()) do sig[#sig + 1] = ch.id end
        sig = table.concat(sig, ',')
        if sig ~= last then last = sig pushState() end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then
        if entryOpen then SetNuiFocus(false, false) end
        pcall(function() exports['pma-voice']:setVoiceProperty('radioEnabled', false) end)
        pcall(function() exports['pma-voice']:setRadio2Channel(0) end)
        pcall(function() exports['pma-voice']:setVoiceProperty('micClicks', true) end)
        pcall(function() exports['kv-radial']:RemoveItem('kv_radio') end)
    end
end)

-- pma-voice plays a click for EVERYONE who keys up, so its clicks are turned off and transmit() plays yours
CreateThread(function()
    while true do
        if GetResourceState('pma-voice') == 'started' then
            pcall(function() exports['pma-voice']:setVoiceProperty('micClicks', false) end)
        end
        Wait(5000)
    end
end)
