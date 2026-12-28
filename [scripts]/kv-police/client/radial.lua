-- ---------------------------------------------------------------------------
-- Radial menu: "Police" section for officers ON DUTY, and "PD Admin" for admins.
-- (Needs kv-radial. If it is not running nothing happens, the keys and commands still work.)
-- ---------------------------------------------------------------------------
local RADIAL = 'kv-radial'
local state = LocalPlayer.state

local function points(kind) return (GlobalState.pdPoints or {})[kind] or {} end

local function nearest(kind)
    local pos, best, bestDist = GetEntityCoords(PlayerPedId()), nil, nil
    for _, p in ipairs(points(kind)) do
        local d = #(pos - vec3(p.x, p.y, p.z))
        if not bestDist or d < bestDist then best, bestDist = p, d end
    end
    return best, bestDist
end

local function close(fn)
    CreateThread(function()
        Wait(0)
        exports[RADIAL]:Close()
        if fn then fn() end
    end)
end

local function closestCuffed()
    if Dummy.closest(2.0) then return Dummy.cuffed end
    local id = ClosestPlayer(2.0)
    local player = id and GetPlayerFromServerId(id)
    return player and player ~= -1 and Player(id).state.cuffed
end

local places = {
    { kind = 'duty',    label = 'Front desk' },
    { kind = 'armoury', label = 'Armoury' },
    { kind = 'scanner', label = 'Scanner' },
    { kind = 'garage',  label = 'Garage' },
}

-- buttons other resources add to Police > More
local extra = {}
exports('AddMore', function(id, item)
    if type(id) ~= 'string' or type(item) ~= 'table' then return false end
    extra[id] = { item = item, owner = GetInvokingResource() }
    return true
end)
exports('RemoveMore', function(id) extra[id] = nil end)
AddEventHandler('onResourceStop', function(res)
    for id, e in pairs(extra) do if e.owner == res then extra[id] = nil end end
end)

local function moreItems()
    local all = {}
    -- the station you are standing at comes first
    for _, p in ipairs(places) do
        local _, d = nearest(p.kind)
        if p.kind ~= 'duty' and d and d < 3.0 then
            all[#all + 1] = { id = 'use_' .. p.kind, label = p.label, icon = 'gear', hint = 'Use it from here' }
        end
    end
    for _, m in ipairs(Config.MoreItems) do
        all[#all + 1] = { id = 'more_' .. m.id, label = m.label, icon = m.icon or 'gear', hint = m.hint }
    end
    local ids = {}
    for id in pairs(extra) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local m = extra[id].item
        all[#all + 1] = { id = 'more_' .. id, label = m.label or id, icon = m.icon or 'gear', hint = m.hint }
    end
    if #all == 0 then all[1] = { id = 'more_none', label = 'Nothing yet', icon = 'dots', hint = 'New scripts appear here' } end
    return all
end

local function policeChildren(path)
    path = type(path) == 'table' and path or {}
    if path[1] == 'more' then return moreItems() end
    if path[1] == 'vehicles' then
        return {
            { id = 'vehicle', label = 'Seat in',  icon = 'car', hint = 'Put your prisoner in the closest vehicle' },
            { id = 'vehicle_out', label = 'Seat out', icon = 'car', hint = 'Take a cuffed person out of the closest seat' },
        }
    end
    if path[1] == 'radio' then
        local rest = {}
        for i = 2, #path do rest[#rest + 1] = path[i] end
        local ok, items = pcall(function() return exports['kv-radio']:RadialChildren(rest) end)
        return ok and items or {}
    end

    local list = {
        { id = 'cuff',     label = closestCuffed() and 'Uncuff' or 'Cuff', icon = 'user', hint = 'The closest person' },
        { id = 'escort',   label = state.escorting and 'Let go' or 'Escort', icon = 'user', hint = 'Walk your prisoner with you' },
        { id = 'search',   label = 'Search',   icon = 'user', hint = 'Seize weapons from a cuffed person' },
        { id = 'vehicles', label = 'Vehicles', icon = 'car', branch = true, hint = 'Move prisoners' },
        { id = 'mdt',      label = 'MDT',      icon = 'gear', hint = 'Open the police computer' },
        { id = 'panic',    label = 'Panic',    icon = 'stop', hint = 'Alert everyone on duty' },
    }
    local ok, hasRadio = pcall(function() return exports['kv-radio']:HasRadio() end)
    if ok and hasRadio then
        table.insert(list, 1, { id = 'radio', label = 'Radio', icon = 'phone', branch = true, hint = 'Channels' })
    end
    list[#list + 1] = { id = 'more', label = 'More', icon = 'dots', branch = true, hint = 'Extra options' }
    return list
end

local function policeChild(_, id)
    if type(id) == 'string' and id:sub(1, 6) == 'radio_' then
        local ok, handled = pcall(function() return exports['kv-radio']:RadialSelect(id) end)
        if ok and handled then close() end
        return
    end
    local more = id:match('^more_(.+)$')
    if more then
        local m = extra[more] and extra[more].item
        for _, c in ipairs(Config.MoreItems) do if c.id == more then m = c end end
        if not m then return end
        return close(function()
            if m.command then ExecuteCommand(m.command)
            elseif m.event then TriggerEvent(m.event) end
        end)
    end
    local kind = id:match('^use_(%a+)$')
    if kind then
        return close(function()
            local p, d = nearest(kind)
            if p and d < 3.0 then StationActions[kind].use(p) end
        end)
    end
    if id == 'mdt' then
        return close(function() ExecuteCommand('mdt') end)
    end
    if id == 'vehicle_out' then
        return close(function() TriggerServerEvent('kvp:seatOut', ClosestPlayer(5.0)) end)
    end
    if id == 'cuff' or id == 'escort' or id == 'search' or id == 'vehicle' or id == 'panic' then
        close(function() ExecuteCommand('pd' .. id) end)
    end
end

local addable = {
    { id = 'duty', label = 'Duty point' }, { id = 'armoury', label = 'Armoury' }, { id = 'scanner', label = 'Scanner' },
    { id = 'garage', label = 'Garage' }, { id = 'evidence', label = 'Evidence' }, { id = 'cell', label = 'Cell' }, { id = 'release', label = 'Release' },
}

local function adminChildren(path)
    if type(path) == 'table' and path[1] == 'dummy' then
        return {
            { id = 'dummy_spawn',   label = 'Spawn',  icon = 'user', hint = 'Put a test dummy in front of you' },
            { id = 'dummy_cuff',    label = Dummy.cuffed and 'Uncuff' or 'Cuff', icon = 'user', hint = 'Stand next to the dummy' },
            { id = 'dummy_escort',  label = Dummy.escorted and 'Let go' or 'Escort', icon = 'user', hint = 'Walk the dummy with you' },
            { id = 'dummy_vehicle', label = 'Seat',   icon = 'car',  hint = 'In or out of the closest vehicle' },
            { id = 'dummy_remove',  label = 'Remove', icon = 'stop', hint = 'Delete the dummy' },
        }
    end
    if type(path) == 'table' and path[1] == 'add' then
        local list = {}
        for _, a in ipairs(addable) do
            list[#list + 1] = { id = 'add_' .. a.id, label = a.label, icon = 'home', hint = 'Add one where you are standing' }
        end
        return list
    end
    return {
        { id = 'menu', label = 'Open menu', icon = 'gear', hint = 'Locations and officers' },
        { id = 'blips', label = 'Blips',    icon = 'dots', hint = 'Create and edit map blips' },
        { id = 'dummy', label = 'Test dummy', icon = 'user', branch = true, hint = 'Try cuffing and escorting' },
        { id = 'add',  label = 'Add here',  icon = 'home', branch = true, hint = 'New location' },
    }
end

local function adminChild(_, id)
    local kind = id:match('^add_(%a+)$')
    local dummy = id:match('^dummy_(%a+)$')
    if dummy then
        close(function()
            if dummy == 'spawn' then Dummy.spawn()
            elseif dummy == 'remove' then Dummy.remove()
            elseif not Dummy.action(dummy) then TriggerEvent('kvp:note', 'Stand next to the dummy', 'error') end
        end)
    elseif kind then
        close(function() TriggerServerEvent('kvp:admin', { action = 'add', type = kind }) end)
    elseif id == 'menu' then
        close(function() ExecuteCommand('pdadmin') end)
    elseif id == 'blips' then
        close(function() ExecuteCommand('pdblips') end)
    end
end

local function register()
    if GetResourceState(RADIAL) ~= 'started' then return end
    exports[RADIAL]:AddItem('kv_police', {
        label = 'Police',
        icon = 'user',
        order = 10,
        canShow = function() return state.police and not state.cuffed and true or false end,
        children = policeChildren,
        onChild = policeChild,
    })
    exports[RADIAL]:AddItem('kv_police_admin', {
        label = 'PD Admin',
        icon = 'gear',
        order = 11,
        canShow = function() return state.pdAdmin and true or false end,
        children = adminChildren,
        onChild = adminChild,
    })
end

CreateThread(function()
    while GetResourceState(RADIAL) ~= 'started' do Wait(500) end
    register()
end)
AddEventHandler('onClientResourceStart', function(res)
    if res == RADIAL then
        Wait(500)
        register()
    end
end)
AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and GetResourceState(RADIAL) == 'started' then
        exports[RADIAL]:RemoveItem('kv_police')
        exports[RADIAL]:RemoveItem('kv_police_admin')
    end
end)
