-- ---------------------------------------------------------------------------
-- Notifications (top right)
-- ---------------------------------------------------------------------------
local TYPE_MAP = {
    success = 'success', error = 'error', info = 'info', warning = 'warning',
    primary = 'info', inform = 'info', police = 'info', ambulance = 'info',
}

local function Notify(text, ntype, length, title)
    if type(text) == 'table' then
        title = text.title
        length = text.duration or text.length
        ntype = text.type
        text = text.text or text.description
    end
    SendNUIMessage({
        action = 'notify',
        text = tostring(text or ''),
        type = TYPE_MAP[ntype or 'info'] or 'info',
        duration = tonumber(length) or 5000,
        title = title,
    })
end

exports('Notify', Notify)
RegisterNetEvent('KV:Notify', Notify)

-- Compatibility: scripts written for QBCore keep working
RegisterNetEvent('QBCore:Notify', function(text, ntype, length)
    Notify(text, ntype, length)
end)

-- ---------------------------------------------------------------------------
-- Interaction prompt (bottom left)
-- ---------------------------------------------------------------------------
local function ShowPrompt(text, key)
    SendNUIMessage({ action = 'showPrompt', text = tostring(text or ''), key = key or 'E' })
end

local function HidePrompt()
    SendNUIMessage({ action = 'hidePrompt' })
end

exports('ShowPrompt', ShowPrompt)
exports('HidePrompt', HidePrompt)

-- ---------------------------------------------------------------------------
-- "!" alert: a tiny box above the heart icon of the HUD (no text, no key)
--
-- exports['kv-notify']:ShowAlert()    -- optional: ShowAlert({ shiftX = -599, bottom = '82px' })
-- exports['kv-notify']:HideAlert()
-- exports['kv-notify']:ShowAlertPrompt('Open clothing menu')   -- small box near the bottom centre, text only
-- exports['kv-notify']:ShowAlertPrompt('Open bank', 'Collect paycheck: £500')   -- optional second line underneath
-- exports['kv-notify']:HideAlertPrompt()
--
-- shiftX = pixels from screen centre (negative = left), bottom = distance from the bottom edge.
-- Nudge these defaults if your HUD sits somewhere else.
-- ---------------------------------------------------------------------------
local ALERT_POS = { shiftX = -599, bottom = '82px' }
local alertOwner

local function alertShow(pos)
    SendNUIMessage({ action = 'showAlert', pos = pos or ALERT_POS })
end
local function alertHide()
    SendNUIMessage({ action = 'hideAlert' })   -- also hides the big prompt
end
local function alertPromptShow(text, sub, options, selected)
    SendNUIMessage({
        action = 'showAlertPrompt', text = tostring(text or ''), sub = sub and tostring(sub) or '',
        options = options, selected = selected or 1,
    })
end
local function alertPromptHide()
    SendNUIMessage({ action = 'hideAlertPrompt' })
end

exports('ShowAlert', function(pos)
    alertOwner = GetInvokingResource()
    alertShow(pos)
end)
exports('HideAlert', function()
    alertOwner = nil
    alertHide()
end)
exports('ShowAlertPrompt', function(text, sub) alertPromptShow(text, sub) end)
exports('HideAlertPrompt', alertPromptHide)

-- Live tuning: /alertpos <shiftX> <bottomPx>   e.g. /alertpos -599 82   (then copy the numbers into ALERT_POS)
-- /alertpos with no numbers shows the alert at the current position, /alertoff hides it.
RegisterCommand('alertpos', function(_, args)
    local x, b = tonumber(args[1]), tonumber(args[2])
    if x then ALERT_POS.shiftX = x end
    if b then ALERT_POS.bottom = ('%dpx'):format(b) end
    SendNUIMessage({ action = 'showAlert', pos = ALERT_POS })
    print(('[kv-notify] ALERT_POS = { shiftX = %d, bottom = \'%s\' }'):format(ALERT_POS.shiftX, ALERT_POS.bottom))
end, false)

RegisterCommand('alertoff', function()
    SendNUIMessage({ action = 'hideAlert' })
end, false)

-- Compatibility with qb-core DrawText ("[E] Open door")
local function legacyDraw(text)
    text = tostring(text or '')
    local key, rest = text:match('^%[(.-)%]%s*(.*)$')
    ShowPrompt(rest or text, key or 'E')
end
exports('DrawText', legacyDraw)
exports('HideText', HidePrompt)
RegisterNetEvent('qb-core:client:DrawText', legacyDraw)
RegisterNetEvent('qb-core:client:ChangeText', legacyDraw)
RegisterNetEvent('qb-core:client:HideText', HidePrompt)

-- ---------------------------------------------------------------------------
-- Interaction zones: shows the prompt when near, fires onSelect when the key is pressed
--
-- exports['kv-notify']:AddZone('bank_1', {
--     coords = vec3(149.9, -1040.5, 29.4), radius = 1.5,
--     text = 'Open bank', key = 'E',
--     style = 'alertmenu', -- the small "!" shows when you are near, `key` (E) fires onSelect straight away
--                          -- (use it to open a menu, like the hospital bed / local doctor menu)
--     style = 'alert',     -- optional two-step mode: the small "!" shows when you are near, `key` (E) then opens
--                          -- a small box with `text`, and Enter (confirmControl, default 191) fires onSelect.
--                          -- (default: small bottom-left prompt, `key` fires onSelect)
--     options = function() return {          -- optional ('alert' style): a list to choose from instead of a single `text`.
--         { label = 'Open bank', onSelect = 'bank:open' },                 -- Up / Down arrows move, Enter runs the highlighted one
--         { label = 'Collect paycheck', sub = '£500 waiting', onSelect = 'bank:collect' },
--     } end,                                  -- a table or a function returning one; `sub` is optional small text
--     subtext = 'Collect paycheck',            -- optional ('alert' style): second line under `text` in the small box.
--                                              -- A string, or a function returning a string (nil = no second line).
--     canShow = function() return true end,   -- optional: return false to hide the prompt / ignore the key
--     onSelect = function(id) print('pressed at', id) end,   -- or an event name string
-- })
-- ---------------------------------------------------------------------------
local KEYS = { E = 38, F = 23, G = 47, H = 74, X = 73, Z = 48, Y = 246, U = 303 }
local zones = {}
local active, zoneShown, promptOpen = nil, false, false
local curOptions, selIndex = nil, 1      -- the choices shown in the small box (zones with `options`) and the highlighted one

exports('AddZone', function(id, data)
    local c = data.coords
    local key = (data.key or 'E'):upper()
    zones[id] = {
        id = id,
        coords = vec3(c.x, c.y, c.z),
        radius = data.radius or 1.5,
        text = data.text or 'Interact',
        subtext = data.subtext,
        options = data.options,
        key = key,
        control = data.control or KEYS[key] or 38,
        style = data.style,
        confirmControl = data.confirmControl or 191,
        canShow = data.canShow,
        onSelect = data.onSelect,
        resource = GetInvokingResource(),
    }
end)

exports('RemoveZone', function(id)
    zones[id] = nil
end)

local shownStyle
local function showZone(z)
    shownStyle = z.style
    promptOpen = false
    if z.style == 'alert' or z.style == 'alertmenu' then
        alertShow()
    else
        ShowPrompt(z.text, z.key)
    end
    zoneShown = true
end

local function clearActive()
    active = nil
    if zoneShown then
        if shownStyle == 'alert' or shownStyle == 'alertmenu' then alertHide() else HidePrompt() end
        promptOpen = false
        curOptions = nil
        zoneShown = false
    end
end

-- the optional second line of the small box: a string, or a function (also one passed in from another resource)
local function subLine(z)
    local s = z.subtext
    if type(s) == 'function' or (type(s) == 'table' and s.__cfx_functionReference) then
        local ok, res = pcall(s, z.id)
        s = ok and res or nil
    end
    if type(s) ~= 'string' or s == '' then return nil end
    return s
end

-- zone `options` (a table, or a function returning one): the choices shown in the small box
local function resolveOptions(z)
    local o = z.options
    if type(o) == 'function' or (type(o) == 'table' and o.__cfx_functionReference) then
        local ok, res = pcall(o, z.id)
        o = ok and res or nil
    end
    if type(o) ~= 'table' or #o == 0 then return nil end
    local list = {}
    for _, opt in ipairs(o) do
        local sub = opt.sub
        if type(sub) == 'function' or (type(sub) == 'table' and sub.__cfx_functionReference) then
            local ok, res = pcall(sub, z.id)
            sub = ok and res or nil
        end
        list[#list + 1] = { label = tostring(opt.label or ''), sub = type(sub) == 'string' and sub or nil, onSelect = opt.onSelect }
    end
    return list
end

local function showOptions(z)
    local view = {}
    for i, opt in ipairs(curOptions) do view[i] = { label = opt.label, sub = opt.sub } end
    alertPromptShow(z.text, nil, view, selIndex)
end

local function runSelect(z)
    local cb = z.onSelect
    -- a function passed in from another resource arrives as a table with __cfx_functionReference, not a 'function'
    if type(cb) == 'function' or (type(cb) == 'table' and cb.__cfx_functionReference) then
        local ok, err = pcall(cb, z.id)
        if not ok then print(('[kv-notify] onSelect for zone %s failed: %s'):format(tostring(z.id), tostring(err))) end
    elseif type(cb) == 'string' then
        TriggerEvent(cb, z.id)
    end
end

-- Enter pressed while the small box is showing: close it and fire onSelect (only ever fires once per press)
local function confirmAlert()
    local z = active and zones[active]
    if not (z and z.style == 'alert' and promptOpen) then return end
    promptOpen = false
    alertPromptHide()
    if curOptions and curOptions[selIndex] then
        local opt = curOptions[selIndex]
        curOptions = nil
        runSelect({ id = z.id, onSelect = opt.onSelect })
    else
        runSelect(z)
    end
end

-- Enter is also registered as a real key binding, so it works even if another script blocks the control IDs.
RegisterCommand('kvnotify_confirm', confirmAlert, false)
RegisterKeyMapping('kvnotify_confirm', 'Confirm prompt (Enter)', 'keyboard', 'RETURN')

-- Up / Down arrows choose between the options while the small box is open
local lastMove = 0
local function moveSelection(dir)
    local z = active and zones[active]
    if not (z and z.style == 'alert' and promptOpen and curOptions) then return end
    local now = GetGameTimer()
    if now - lastMove < 120 then return end
    lastMove = now
    selIndex = ((selIndex - 1 + dir) % #curOptions) + 1
    showOptions(z)
end
RegisterCommand('kvnotify_up', function() moveSelection(-1) end, false)
RegisterCommand('kvnotify_down', function() moveSelection(1) end, false)
RegisterKeyMapping('kvnotify_up', 'Prompt: previous option (Up arrow)', 'keyboard', 'UP')
RegisterKeyMapping('kvnotify_down', 'Prompt: next option (Down arrow)', 'keyboard', 'DOWN')

local function usable(z)
    if not z.canShow then return true end
    local ok, res = pcall(z.canShow, z.id)
    return ok and res and true or false
end

CreateThread(function()
    local lastCheck = 0
    while true do
        local sleep = 300
        if active and not zones[active] then clearActive() end
        if active then sleep = 0 end

        local now = GetGameTimer()
        if not active or now - lastCheck >= 250 then
            lastCheck = now
            local coords = GetEntityCoords(PlayerPedId())
            local bestId, bestDist
            for id, z in pairs(zones) do
                local dist = #(coords - z.coords)
                if dist <= z.radius and (not bestDist or dist < bestDist) and usable(z) then
                    bestId, bestDist = id, dist
                end
            end
            if bestId ~= active then
                if zoneShown then clearActive() end
                if bestId then
                    active = bestId
                    showZone(zones[bestId])
                end
            end
        end

        if active then
            local z = zones[active]
            if z and not usable(z) then
                clearActive()
            elseif z then
                if z.style == 'alert' then
                    if IsControlJustReleased(0, z.control) then
                        promptOpen = not promptOpen
                        curOptions = nil
                        if promptOpen then
                            curOptions = resolveOptions(z)
                            selIndex = 1
                            if curOptions then showOptions(z) else alertPromptShow(z.text, subLine(z)) end
                        else
                            alertPromptHide()
                        end
                    elseif promptOpen and (IsControlJustReleased(0, z.confirmControl) or IsControlJustReleased(0, 18)
                        or IsControlJustReleased(0, 201) or IsDisabledControlJustReleased(0, z.confirmControl)) then
                        confirmAlert()
                    end
                elseif IsControlJustReleased(0, z.control) then
                    -- 'alertmenu' and the default style both fire onSelect on the key
                    runSelect(z)
                end
            end
        end

        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    for id, z in pairs(zones) do
        if z.resource == res then zones[id] = nil end
    end
    if res == GetCurrentResourceName() then HidePrompt() end
    if alertOwner and res == alertOwner then
        alertOwner = nil
        alertHide()
    end
end)
