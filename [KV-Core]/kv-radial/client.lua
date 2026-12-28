-- [id] = { id, label, icon, order, canShow, onSelect, serverEvent, command, resource, children, onChild }
--
-- Sub menus: give an item `children` (a function(path) -> list of { id, label, icon, off?, branch?, hint? }) and
-- `onChild` (function(path, childId)). `path` is the list of ids opened below the item (empty = its first level).
-- A child with branch = true opens another level, any other child calls onChild and the list refreshes.
local items = {}
local isOpen = false

-- A value can be a plain value or a function (also a function passed in from another resource).
local function isCallable(v)
    return type(v) == 'function' or (type(v) == 'table' and v.__cfx_functionReference ~= nil)
end

local function resolve(v, ...)
    if isCallable(v) then
        local ok, res = pcall(v, ...)
        if ok then return res end
        return nil
    end
    return v
end

-- ---------------------------------------------------------------------------------------------
-- Items
-- ---------------------------------------------------------------------------------------------
local function addItem(id, data)
    if type(id) ~= 'string' or id == '' or type(data) ~= 'table' then return end
    items[id] = {
        id = id,
        label = data.label or id,
        icon = data.icon or 'dots',
        order = tonumber(data.order) or 50,
        canShow = data.canShow,
        onSelect = data.onSelect,
        serverEvent = data.serverEvent,
        command = data.command,
        action = data.action,
        children = data.children,
        onChild = data.onChild,
        resource = GetInvokingResource(),
    }
end

local function removeItem(id)
    items[id] = nil
end

-- Entries other resources add to the sub menu of an EXISTING item (e.g. the General menu), without touching the resource that owns it.
--   exports['kv-radial']:AddChild('general', 'my_id', { label, icon, order, canShow, onSelect })
-- `root` matches the item's id or its label (not case sensitive). label / canShow can be functions.
local extras = {}   -- [lower(root)] = { [childId] = entry }

local function addChild(root, id, data)
    if type(root) ~= 'string' or root == '' or type(id) ~= 'string' or id == '' or type(data) ~= 'table' then return end
    local key = root:lower()
    extras[key] = extras[key] or {}
    extras[key][id] = {
        id = id,
        label = data.label or id,
        icon = data.icon or 'dots',
        order = tonumber(data.order) or 50,
        canShow = data.canShow,
        onSelect = data.onSelect,
        hint = data.hint,
        resource = GetInvokingResource(),
    }
end

local function removeChild(root, id)
    local key = type(root) == 'string' and root:lower()
    if key and extras[key] then extras[key][id] = nil end
end

exports('AddChild', addChild)
exports('RemoveChild', removeChild)

exports('AddItem', addItem)
exports('RemoveItem', removeItem)
exports('IsOpen', function() return isOpen end)

-- the config items
for i, it in ipairs(Config.Items) do
    addItem(it.id, {
        label = it.label, icon = it.icon, command = it.command, action = it.action,
        order = 100 + i,
    })
end

-- remove what a resource added when it stops
AddEventHandler('onClientResourceStop', function(res)
    for id, it in pairs(items) do
        if it.resource == res and res ~= GetCurrentResourceName() then items[id] = nil end
    end
    for _, list in pairs(extras) do
        for id, c in pairs(list) do
            if c.resource == res and res ~= GetCurrentResourceName() then list[id] = nil end
        end
    end
end)

-- Lying on their side after dying (kv-ambulance death screen, state bag kvaLocked): the menu still opens, but only
-- Config.LockedItems show on the ring and, inside them, only the Config.LockedChildren entries (General > Clothing for now).
local function isLocked() return LocalPlayer.state.kvaLocked == true end

local function inList(list, v)
    for _, x in ipairs(list or {}) do if x == v then return true end end
    return false
end

local function visibleItems()
    local list = {}
    for _, it in pairs(items) do
        local show = true
        if isLocked() and not inList(Config.LockedItems, it.id) then show = false end
        if show and it.canShow ~= nil then show = resolve(it.canShow, it.id) and true or false end
        if show then list[#list + 1] = it end
    end
    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.id < b.id
    end)

    local out = {}
    for i = 1, math.min(#list, Config.MaxItems) do
        local it = list[i]
        out[#out + 1] = {
            id = it.id,
            label = tostring(resolve(it.label, it.id) or it.id),
            icon = tostring(resolve(it.icon, it.id) or 'dots'),
            sub = isCallable(it.children) or nil,
        }
    end
    return out
end

-- sub menu helpers
local function cleanPath(p)
    local out = {}
    if type(p) == 'table' then
        for i, v in ipairs(p) do
            if i <= 4 then out[#out + 1] = tostring(v) end
        end
    end
    return out
end

-- the extra entries other resources added to this item, visible ones only, in order
local function visibleExtras(it)
    local found = {}
    for _, key in ipairs({ tostring(it.id):lower(), tostring(resolve(it.label, it.id) or ''):lower() }) do
        for _, c in pairs(extras[key] or {}) do
            local show = true
            if c.canShow ~= nil then show = resolve(c.canShow, c.id) and true or false end
            if show then found[c.id] = c end
        end
    end
    local list = {}
    for _, c in pairs(found) do list[#list + 1] = c end
    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.id < b.id
    end)
    return list
end

local function getChildren(it, path)
    local out = {}
    if not it or not isCallable(it.children) then return out end
    local list = resolve(it.children, path)
    if type(list) ~= 'table' then return out end
    if #path == 0 then   -- first level: add what other resources put in this menu
        local copy = {}
        for _, c in ipairs(list) do copy[#copy + 1] = c end
        for _, c in ipairs(isLocked() and {} or visibleExtras(it)) do   -- what other resources added is hidden while locked
            copy[#copy + 1] = { id = c.id, label = resolve(c.label, c.id), icon = resolve(c.icon, c.id), hint = c.hint }
        end
        list = copy
    end
    for _, c in ipairs(list) do
        local allowed = not (isLocked() and #path == 0) or inList(Config.LockedChildren, tostring(c.id))
        if allowed and type(c) == 'table' and c.id ~= nil and #out < Config.MaxItems then
            out[#out + 1] = {
                id = tostring(c.id),
                label = tostring(c.label or c.id),
                icon = tostring(c.icon or 'dots'),
                off = c.off and true or false,
                branch = c.branch and true or false,
                hint = c.hint and tostring(c.hint) or nil,
            }
        end
    end
    return out
end

-- ---------------------------------------------------------------------------------------------
-- Open / close
-- ---------------------------------------------------------------------------------------------
local function closeMenu()
    if not isOpen then return end
    isOpen = false
    SetNuiFocusKeepInput(false)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

local function openMenu()
    if isOpen then return end
    local ped = PlayerPedId()
    if IsNuiFocused() or IsPauseMenuActive() or IsEntityDead(ped) or not IsGameplayCamRendering() then return end

    isOpen = true
    -- keep game input flowing while the cursor is active, otherwise the game never sees the key being released
    SetNuiFocusKeepInput(true)
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'open', items = visibleItems() })

    CreateThread(function()
        while isOpen do
            Wait(0)
            -- the mouse is for the menu: no camera movement, shooting or punching while it is open
            DisableControlAction(0, 1, true)    -- look left/right
            DisableControlAction(0, 2, true)    -- look up/down
            DisableControlAction(0, 24, true)   -- attack
            DisableControlAction(0, 25, true)   -- aim
            DisableControlAction(0, 140, true)  -- melee light
            DisableControlAction(0, 141, true)  -- melee heavy
            DisableControlAction(0, 142, true)  -- melee alternate
            DisableControlAction(0, 257, true)  -- attack 2
            DisableControlAction(0, 263, true)  -- melee 1
            DisableControlAction(0, 264, true)  -- melee 2
            if IsEntityDead(PlayerPedId()) or IsPauseMenuActive() then closeMenu() end
        end
    end)
end

-- hold the key to open the menu, let go to close it
RegisterCommand('+kvradial', function() openMenu() end, false)
RegisterCommand('-kvradial', function() closeMenu() end, false)
RegisterKeyMapping('+kvradial', 'Radial menu (hold)', 'keyboard', Config.Key)

exports('Open', openMenu)
exports('Close', closeMenu)

RegisterNUICallback('close', function(_, cb)
    cb({})
    closeMenu()
end)

-- opens a level of a sub menu
RegisterNUICallback('children', function(data, cb)
    local it = type(data) == 'table' and items[data.root]
    cb({ items = isOpen and getChildren(it, cleanPath(data.path)) or {} })
end)

-- clicked an entry of a sub menu that does not open another level: run it, then send the refreshed list back
RegisterNUICallback('childSelect', function(data, cb)
    local it = type(data) == 'table' and items[data.root]
    local path = cleanPath(type(data) == 'table' and data.path)
    if it and isOpen and #path == 0 then
        for _, c in ipairs(visibleExtras(it)) do
            if c.id == tostring(data.id) then
                closeMenu()
                cb({ items = {} })
                CreateThread(function()
                    if isCallable(c.onSelect) then
                        local ok, err = pcall(c.onSelect, c.id)
                        if not ok then print(('[kv-radial] onSelect for %s failed: %s'):format(c.id, tostring(err))) end
                    end
                end)
                return
            end
        end
    end
    if it and isOpen and isCallable(it.onChild) then
        local ok, err = pcall(it.onChild, path, tostring(data.id))
        if not ok then print(('[kv-radial] onChild for %s failed: %s'):format(it.id, tostring(err))) end
    end
    cb({ items = isOpen and getChildren(it, path) or {} })
end)

RegisterNUICallback('select', function(data, cb)
    cb({})
    local it = type(data) == 'table' and items[data.id]
    closeMenu()
    if not it then return end

    CreateThread(function()
        if it.action == 'cancelAnim' then
            ClearPedTasks(PlayerPedId())
        end
        if it.command and it.command ~= '' then ExecuteCommand(it.command) end
        if type(it.serverEvent) == 'string' then TriggerServerEvent(it.serverEvent, it.id) end
        if isCallable(it.onSelect) then
            local ok, err = pcall(it.onSelect, it.id)
            if not ok then print(('[kv-radial] onSelect for %s failed: %s'):format(it.id, tostring(err))) end
        elseif type(it.onSelect) == 'string' then
            TriggerEvent(it.onSelect, it.id)
        end
    end)
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and isOpen then SetNuiFocusKeepInput(false) SetNuiFocus(false, false) end
end)

-- prints what is registered (F8 console): /kvradial_items
RegisterCommand('kvradial_items', function()
    print('[kv-radial] 1.1.1 items:')
    for id, it in pairs(items) do
        print(('  %s  label=%s  sub=%s  from=%s'):format(id, tostring(resolve(it.label, id)), tostring(isCallable(it.children)), tostring(it.resource)))
    end
    print('[kv-radial] extra entries added with AddChild:')
    for root, list in pairs(extras) do
        for id, c in pairs(list) do print(('  %s -> %s (from %s)'):format(root, id, tostring(c.resource))) end
    end
end, false)

