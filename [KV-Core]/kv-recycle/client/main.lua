print('[kv-recycle] build v6: rebindable minigame key, thin outline')
local KV = Bridge.Core()   -- kv-core or QBCore (blocks until the framework has started, see bridge/shared.lua)

local I = Config.Interior

-- collection points: start from the config, then the server sends the real (edited) list
local areaList = {}
for i, a in ipairs(I.areas) do areaList[i] = { id = i, x = a.x, y = a.y, z = a.z } end
local function areaById(id)
    for _, a in ipairs(areaList) do
        if a.id == id then return a end
    end
end
local inside = nil          -- index of the center we are in (nil = outside)
local stage = 'idle'        -- idle | assigned | collecting | carrying
local limitBreakMins = nil   -- set when the crate limit was hit, used in the end-shift message
local areaIdx = nil
local info = nil            -- rep info of the current center (from the server)
local box = nil
local busy = false
local delivered = 0         -- boxes handed in during this visit (for the every-N-boxes rep popup)

local CARRY = { dict = 'anim@heists@box_carry@', clip = 'idle' }

-- ---------------------------------------------------------------------------
-- helpers
-- ---------------------------------------------------------------------------
local function notify(text, ntype, ms)
    Bridge.Notify(text, ntype or 'info', ms or 4500)
end

-- callback -> blocking call (use inside threads)
local function call(name, ...)
    local p = promise.new()
    KV.Functions.TriggerCallback(name, function(ok, data) if p.state == 0 then p:resolve({ ok, data }) end end, ...)
    SetTimeout(8000, function() if p.state == 0 then p:resolve({ false, 'No answer from the server (' .. name .. ')' }) end end)
    local r = Citizen.Await(p)
    return r[1], r[2]
end
local function isDown()
    return Bridge.IsDown()
end

-- the rep circle only pops up for a few seconds after a delivery
local function hideRep() SendNUIMessage({ action = 'repHide' }) end

local function fraction(i)
    if not i.to then return 1.0 end
    return math.max(0.0, math.min(1.0, (i.xp - i.from) / (i.to - i.from)))
end

local function showRep(prev, now, levelUp)
    SendNUIMessage({
        action = 'rep', center = Config.Centers[inside] and Config.Centers[inside].label or '',
        level = now.level, title = now.title, xp = now.xp, to = now.to,
        fromFrac = levelUp and 0.0 or fraction(prev), toFrac = fraction(now), levelUp = levelUp and true or false,
    })
end

local function teleport(x, y, z, h)
    local ped = PlayerPedId()
    RequestCollisionAtCoord(x, y, z)
    SetEntityCoords(ped, x, y, z, false, false, false, false)
    SetEntityHeading(ped, h or 0.0)
    local t = GetGameTimer()
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() - t < 3000 do Wait(50) end
end

-- physically standing in the warehouse (works after a rejoin / restart, before any session exists)
local function inWarehouse()
    return #(GetEntityCoords(PlayerPedId()) - I.exit) < 150.0
end

-- the center we last came in through (kept across restarts / rejoins, so "Leave" puts you back at the right door)
local function rememberCenter(idx)
    if idx then
        SetResourceKvpInt('kv-recycle:lastCenter', idx)
        SetResourceKvpInt('kv-recycle:pending', idx)   -- "I am inside this center": stays set if we crash / log out / restart inside
    end
end
local function localPending()
    local idx = GetResourceKvpInt('kv-recycle:pending')
    if idx and idx > 0 and Config.Centers[idx] then return idx end
    return nil
end
local function lastCenter()
    local idx = GetResourceKvpInt('kv-recycle:lastCenter')
    if idx and Config.Centers[idx] then return idx end
    return 1
end

-- ---------------------------------------------------------------------------
-- interaction zones (kv-notify on kv, a built-in E prompt on QBCore, see bridge/client.lua). Same as the bank on kv: a small "!" shows when you are close, E opens a small box with the text, Enter confirms.
-- ---------------------------------------------------------------------------
local function registerEntryZone(i, z)
    local c = Config.Centers[i]
    Bridge.AddZone('kv-recycle:entry:' .. i, {
        coords = vec3(c.entry.x, c.entry.y, z or c.entry.z), radius = 2.6,
        text = 'Enter ' .. (c.label or 'recycle center'), key = 'E', style = 'alert',
        canShow = function() return inside == nil and not busy end,
        onSelect = 'kv-recycle:ui:enter',
    })
end

local pileZones = {}
local zoneAt = {}   -- [area id] = vec3: the interaction zone sits on the outlined crate instead of the raw point (set by the main loop)
local function addPileZone(a)
    local id = a.id
    local c = zoneAt[id]
    Bridge.AddZone('kv-recycle:pile:' .. id, {
        coords = c or vec3(a.x, a.y, a.z), radius = c and 3.0 or 2.0, text = 'Sort this pile', key = 'E', style = 'alert',
        canShow = function() return inside ~= nil and stage == 'assigned' and areaIdx == id and not busy end,
        onSelect = 'kv-recycle:ui:pile',
    })
    pileZones[id] = true
end
local function registerPileZones()
    for id in pairs(pileZones) do
        pcall(function() Bridge.RemoveZone('kv-recycle:pile:' .. id) end)   -- if kv-notify has no RemoveZone, AddZone below just replaces the zone
    end
    pileZones = {}
    for _, a in ipairs(areaList) do addPileZone(a) end
end

-- a new point list from the server: re-register the pile zones only when something really changed
local lastAreasJson = nil
local function applyAreas(list)
    if type(list) ~= 'table' or #list == 0 then return end
    local j = json.encode(list)
    if j == lastAreasJson then return end
    lastAreasJson = j
    areaList = list
    registerPileZones()
end

local function registerZones()
    local oka, list = call('kv-recycle:getAreas')
    if oka and type(list) == 'table' and #list > 0 then areaList = list lastAreasJson = json.encode(list) end
    registerPileZones()
    for i = 1, #Config.Centers do registerEntryZone(i) end

    Bridge.AddZone('kv-recycle:exit', {
        coords = I.exit, radius = 1.5, text = 'Leave recycle center', key = 'E', style = 'alert',
        canShow = function() return (inside ~= nil or inWarehouse()) and not busy end,   -- also right after a rejoin / restart, before the session is rebuilt
        onSelect = 'kv-recycle:ui:exit',
    })
    Bridge.AddZone('kv-recycle:start', {
        coords = I.clipboard.xyz, radius = 2.4, text = 'Ask for a job', key = 'E', style = 'alert',
        canShow = function() return inside ~= nil and stage == 'idle' and not busy end,
        onSelect = 'kv-recycle:ui:start',
    })
    Bridge.AddZone('kv-recycle:handin', {
        coords = I.clipboard.xyz, radius = 2.4, text = 'Hand over the box', key = 'E', style = 'alert',
        canShow = function() return inside ~= nil and stage == 'carrying' and not busy end,
        onSelect = 'kv-recycle:ui:handin',
    })
    Bridge.AddZone('kv-recycle:endshift', {
        coords = I.clipboard.xyz, radius = 2.4, text = 'End your shift', key = 'E', style = 'alert',
        canShow = function() return inside ~= nil and stage == 'assigned' and not busy end,   -- carrying a box: E hands it in instead
        onSelect = 'kv-recycle:ui:endshift',
    })
    registerPileZones()
end

CreateThread(function()
    Bridge.WaitZones()
    Wait(500)
    for attempt = 1, 8 do
        local ok, err = pcall(registerZones)
        if ok then return end
        print(('^1[kv-recycle] registerZones failed (try %d): %s^7'):format(attempt, tostring(err)))
        Wait(2000)
    end
end)
AddEventHandler('onClientResourceStart', function(res)
    if Bridge.ZoneResource() and res == Bridge.ZoneResource() then Wait(500) registerZones() end   -- kv-notify restarted: its zones were wiped
end)

-- ---------------------------------------------------------------------------
-- peds (spawned when you are close, removed when you are far)
-- ---------------------------------------------------------------------------
local defs = {}
for i, c in ipairs(Config.Centers) do
    defs[#defs + 1] = { model = Config.Peds.entry, pos = c.entry, scenario = 'WORLD_HUMAN_STAND_IMPATIENT', snap = true, center = i }
end
defs[#defs + 1] = { model = Config.Peds.clipboard, pos = I.clipboard, scenario = 'WORLD_HUMAN_CLIPBOARD', snap = false }

local function spawnPed(d)
    local hash = joaat(d.model)
    RequestModel(hash)
    local t = GetGameTimer()
    while not HasModelLoaded(hash) and GetGameTimer() - t < 4000 do Wait(20) end
    if not HasModelLoaded(hash) then return end

    local z = d.pos.z
    if d.snap then
        RequestCollisionAtCoord(d.pos.x, d.pos.y, z)
        local found, gz = GetGroundZFor_3dCoord(d.pos.x, d.pos.y, z + 3.0, false)
        if found then z = gz end
    end
    d.z = z
    if d.center then registerEntryZone(d.center, z) end

    local ped = CreatePed(4, hash, d.pos.x, d.pos.y, z, d.pos.w, false, false)
    SetEntityInvincible(ped, true)
    FreezeEntityPosition(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanRagdoll(ped, false)
    SetPedFleeAttributes(ped, 0, false)
    SetPedDiesWhenInjured(ped, false)
    TaskStartScenarioInPlace(ped, d.scenario, 0, true)
    SetModelAsNoLongerNeeded(hash)
    d.ped = ped
end

-- warehouse interior streaming: only loaded while the player is near a center (or already in the warehouse), unloaded when far away.
-- (before: 3 IPLs were requested + pinned in memory for EVERY player from the moment they joined)
local whState = 'off'        -- off | loading | on
local ownIpls = {}           -- IPLs this script requested itself (we never remove one somebody else loaded)
local loadWarehouse, unloadWarehouse

CreateThread(function()
    while true do
        local pos = GetEntityCoords(PlayerPedId())
        local nearest = #(pos - I.exit)
        for _, d in ipairs(defs) do
            local dist = #(pos - d.pos.xyz)
            if dist < nearest then nearest = dist end
            if dist < 70.0 and not (d.ped and DoesEntityExist(d.ped)) then
                spawnPed(d)
            elseif dist > 110.0 and d.ped then
                if DoesEntityExist(d.ped) then DeleteEntity(d.ped) end
                d.ped = nil
            end
        end
        if nearest < 250.0 then
            if whState == 'off' and loadWarehouse then CreateThread(loadWarehouse) end
        elseif nearest > 600.0 and whState == 'on' and not inside and not busy and I.unloadWhenFar ~= false then
            unloadWarehouse()
        end
        -- the farther away, the less often we look (walking speed never beats these margins)
        Wait(nearest > 400.0 and 3000 or (nearest > 150.0 and 1500 or 1000))
    end
end)

CreateThread(function()
    if not (Config.Blip and Config.Blip.enabled) then return end
    for _, c in ipairs(Config.Centers) do
        local b = AddBlipForCoord(c.entry.x, c.entry.y, c.entry.z)
        SetBlipSprite(b, Config.Blip.sprite)
        SetBlipColour(b, Config.Blip.colour)
        SetBlipScale(b, Config.Blip.scale)
        SetBlipAsShortRange(b, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentString(Config.Blip.label)   -- same name on all 4, so a list that groups by name shows one entry
        EndTextCommandSetBlipName(b)
    end
end)

-- ---------------------------------------------------------------------------
-- the box
-- ---------------------------------------------------------------------------
local function pickUpBox()
    local ped = PlayerPedId()
    local hash = joaat(Config.BoxModel)
    RequestModel(hash)
    while not HasModelLoaded(hash) do Wait(0) end
    box = CreateObject(hash, 0.0, 0.0, 0.0, true, true, false)
    AttachEntityToEntity(box, ped, GetPedBoneIndex(ped, 60309), 0.025, 0.08, 0.255, -145.0, 290.0, 0.0, true, true, false, true, 1, true)
    SetModelAsNoLongerNeeded(hash)
    if Bridge.LoadAnimDict(CARRY.dict) then
        TaskPlayAnim(ped, CARRY.dict, CARRY.clip, 4.0, -4.0, -1, 49, 0.0, false, false, false)
    end
end

local function dropBox()
    if box then
        DetachEntity(box, true, true)
        if DoesEntityExist(box) then DeleteEntity(box) end
        box = nil
    end
    ClearPedTasks(PlayerPedId())
end

local function resetJob()
    dropBox()
    stage = 'idle'
    areaIdx = nil
    Bridge.ProgressStop()
    SendNUIMessage({ action = 'mgClose' })
end

-- ---------------------------------------------------------------------------
-- crates: the vanilla warehouse is empty, so we put crate props in it (local to this player, removed on leave).
-- The layout comes from the server (crates.json) and is edited with /recycleadmin.
-- ---------------------------------------------------------------------------
local props = {}          -- every spawned object
local propsById = {}      -- [crate id] = { x, y, top }
local loaded = {}         -- [model name] = hash | false
local crateList = {}
local selected = nil      -- crate highlighted in the admin menu
local repEnabled = true   -- the admin switch (server owns it)
local limitEnabled = true -- crate limit switch (server owns it)
local crateDirty = false  -- crate edits not saved to crates.json yet
local selectedPoint = nil -- collection point highlighted in the admin menu
local propsVersion = 0
local spawnedJson = nil      -- json of the crate list that is currently spawned (identical list = nothing to respawn)
local dimsCache = {}         -- [model hash] = height
local dimsBox = {}           -- [model hash] = { mn, mx } model bounds (for the box drawn around the pile)
local adminOpen = false
local glowPreview = false   -- admin check 1: "my glow" = every pile shows its outline + frame on MY screen
local simPile = nil         -- admin check 2: "other players' glow" = the glow exactly as a normal player sees it: ONE pile (index in areaList)
local dummy = nil          -- admin test player (a local ped that does the job like a real player), see spawnDummy
local removeDummy = function() end   -- replaced further down

-- walkway: the path the admin draws on the floor for the test player (nodes + links, kept on the server, see server/crates.lua)
local walk = { nodes = {}, links = {}, byId = {}, adj = {} }
local walkShow = false        -- draw the walkway lines on the floor
local walkDraw = nil          -- set while the admin is drawing (walking along the floor)

local function clearProps()
    for _, o in ipairs(props) do
        if DoesEntityExist(o) then DeleteEntity(o) end
    end
    props, propsById = {}, {}
    propsVersion = propsVersion + 1   -- also drops the pile -> crate cache
    spawnedJson = nil
    for _, h in pairs(loaded) do
        if h then SetModelAsNoLongerNeeded(h) end
    end
    loaded = {}
end

local function hashFor(name)
    if loaded[name] ~= nil then return loaded[name] or nil end
    local h = joaat(name)
    local ok = IsModelInCdimage(h)
    if ok then
        RequestModel(h)
        local t = GetGameTimer()
        while not HasModelLoaded(h) and GetGameTimer() - t < 3000 do Wait(10) end
        ok = HasModelLoaded(h)
    end
    loaded[name] = ok and h or false
    return loaded[name] or nil
end

local function fallbackHash()
    for _, st in ipairs(I.crates.models) do
        local h = hashFor(st.model)
        if h then return h end
    end
end

local function spawnCrates()
    local listJson = json.encode(crateList)
    clearProps()
    spawnedJson = listJson
    propsVersion = propsVersion + 1
    if not (I.crates and I.crates.enabled) then return end
    for i, cr in ipairs(crateList) do
        if not inside then break end
        if i % 20 == 0 then Wait(0) end      -- spread the spawning over several frames (300 crates in one frame = a hitch)
        local h = hashFor(cr.model) or fallbackHash()
        if h then
            local height = dimsCache[h]
            if not height then
                local mn, mx = GetModelDimensions(h)
                height = mx.z - mn.z
                dimsCache[h] = height
                dimsBox[h] = { mn = mn, mx = mx }
            end
            local n = cr.stack or 1
            local base
            local objs = {}
            for k = 1, n do
                local o = CreateObject(h, cr.x, cr.y, cr.z + 0.6 + (k - 1) * height, false, false, false)
                if k == 1 then
                    PlaceObjectOnGroundProperly(o)
                    base = GetEntityCoords(o).z
                else
                    SetEntityCoords(o, cr.x, cr.y, base + (k - 1) * height, false, false, false, false)
                end
                SetEntityHeading(o, cr.h or 0.0)
                FreezeEntityPosition(o, true)
                props[#props + 1] = o
                objs[#objs + 1] = o
            end
            propsById[cr.id] = { x = cr.x, y = cr.y, top = (base or cr.z) + n * height, objs = objs,
                                 box = dimsBox[h], base = base or cr.z, n = n, height = height, hdg = cr.h or 0.0 }
        end
    end
    propsVersion = propsVersion + 1   -- the crates exist now: recompute which one gets the outline
end

-- a change arrives while we are still spawning: run once more afterwards
local spawning, pendingSpawn = false, false
local function refreshCrates()
    if spawning then pendingSpawn = true return end
    if spawnedJson and inside and json.encode(crateList) == spawnedJson then return end   -- only collection points changed: keep the props
    spawning = true
    repeat
        pendingSpawn = false
        local okSpawn, errSpawn = pcall(spawnCrates)
        if not okSpawn then print('^1[kv-recycle] spawnCrates failed: ' .. tostring(errSpawn) .. '^7') end
    until not pendingSpawn
    spawning = false
    if not inside then clearProps() end
end

-- ---------------------------------------------------------------------------
-- crate editor (/recycleadmin)
-- ---------------------------------------------------------------------------
local function pushAdmin()
    if not adminOpen then return end
    local pos = GetEntityCoords(PlayerPedId())
    local list = {}
    for _, cr in ipairs(crateList) do
        list[#list + 1] = { id = cr.id, model = cr.model, stack = cr.stack, dist = #(pos - vec3(cr.x, cr.y, cr.z)) }
    end
    table.sort(list, function(a, b) return a.dist < b.dist end)
    local out = {}
    for i = 1, math.min(#list, 40) do out[i] = list[i] end
    local styles = {}
    for _, st in ipairs(I.crates.models) do styles[#styles + 1] = { model = st.model, label = st.label } end
    local pts = {}
    for n, a in ipairs(areaList) do pts[n] = { id = a.id, n = n, dist = #(pos - vec3(a.x, a.y, a.z)) } end
    SendNUIMessage({ action = 'adminData', crates = out, total = #crateList, styles = styles, selected = selected, repEnabled = repEnabled, limitEnabled = limitEnabled, glowSelf = glowPreview, simPile = simPile, dummyOn = dummy ~= nil, simTotal = #areaList, dirty = crateDirty, points = pts, selectedPoint = selectedPoint, walkNodes = #walk.nodes, walkShow = walkShow, walkDrawing = walkDraw ~= nil })
end

local function closeAdmin()
    if not adminOpen then return end
    adminOpen = false
    selected, selectedPoint = nil, nil
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'adminClose' })
end

RegisterNetEvent('kv-recycle:client:settings', function(st)
    if type(st) == 'table' and st.rep ~= nil then repEnabled = st.rep and true or false end
    if type(st) == 'table' and st.limit ~= nil then limitEnabled = st.limit and true or false end
    pushAdmin()
end)

RegisterNetEvent('kv-recycle:client:newArea', function(id)
    if inside and stage == 'assigned' and id then
        areaIdx = id
        notify('Your pile was moved. Head for the new marked pile.', 'info')
    end
end)

RegisterNetEvent('kv-recycle:client:crates', function(list, dirty, areas)
    crateList = list or {}
    crateDirty = dirty and true or false
    if areas then applyAreas(areas) end
    if inside then CreateThread(refreshCrates) end
    pushAdmin()
end)


-- ---------------------------------------------------------------------------
-- walkway editor: the admin walks along the floor and a point drops every WALK_STEP metres, joined to the last one. The test
-- player follows these lines (shortest way along them) instead of guessing a route through the racks.
-- ---------------------------------------------------------------------------
local WALK_STEP = 1.5

local walkNearAt = 0   -- when the list of nearby walkway lines is rebuilt (0 = now)

local function applyWalkway(w, dirty, newId)
    walkNearAt = 0
    walk.nodes, walk.links = {}, {}
    walk.byId, walk.adj = {}, {}
    if type(w) == 'table' then
        for _, n in ipairs(w.nodes or {}) do
            local nd = { id = n.id, x = n.x, y = n.y, z = n.z }
            walk.nodes[#walk.nodes + 1] = nd
            walk.byId[nd.id] = nd
            walk.adj[nd.id] = {}
        end
        for _, l in ipairs(w.links or {}) do
            local a, b = walk.byId[l[1]], walk.byId[l[2]]
            if a and b then
                walk.links[#walk.links + 1] = { a, b }
                local d = #(vec2(a.x, a.y) - vec2(b.x, b.y))
                table.insert(walk.adj[a.id], { b.id, d })
                table.insert(walk.adj[b.id], { a.id, d })
            end
        end
    end
    if dirty ~= nil then crateDirty = dirty and true or false end
    if newId and walkDraw then
        walkDraw.stack[#walkDraw.stack + 1] = { id = newId, own = true }
        walkDraw.last = newId
        walkDraw.pending = false
    end
    pushAdmin()
end

RegisterNetEvent('kv-recycle:client:walkway', applyWalkway)

-- nearest node within maxd of (x, y), ignoring the ids in skip
local function walkNearest(x, y, maxd, skip)
    local best, bd = nil, (maxd or 1e9) ^ 2
    for _, nd in ipairs(walk.nodes) do
        if not (skip and skip[nd.id]) then
            local d = (nd.x - x) ^ 2 + (nd.y - y) ^ 2
            if d < bd then best, bd = nd, d end
        end
    end
    return best, best and math.sqrt(bd) or nil
end

local function walkSendNode(st, p, linkTo)
    st.pending = true
    TriggerServerEvent('kv-recycle:admin:wayNode', p.x, p.y, p.z, linkTo)
    SetTimeout(2000, function() if walkDraw == st then st.pending = false end end)
end

local function walkHelp(text)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, false, -1)
end

local function walkDrawStart()
    if walkDraw or not inside then return end
    closeAdmin()
    walkShow = true
    local st = { last = nil, stack = {}, pending = false, hold = 0 }
    walkDraw = st
    CreateThread(function()
        local p = GetEntityCoords(PlayerPedId())
        local near = walkNearest(p.x, p.y, 1.2)
        if near then
            st.last = near.id
            st.stack[1] = { id = near.id, own = false }
        end
        while walkDraw == st and inside do
            Wait(0)
            p = GetEntityCoords(PlayerPedId())
            walkHelp('Drawing the test player walkway: walk along the floor, a point drops every ' .. WALK_STEP .. ' m.\n~INPUT_FRONTEND_ACCEPT~ finish   ~INPUT_FRONTEND_CANCEL~ undo last point')
            if IsControlJustPressed(0, 201) then break end
            if IsControlJustPressed(0, 177) then
                local e = table.remove(st.stack)
                if e then
                    local prev = st.stack[#st.stack]
                    if e.own then TriggerServerEvent('kv-recycle:admin:wayUndo', e.id)
                    elseif prev then TriggerServerEvent('kv-recycle:admin:wayUnlink', prev.id, e.id) end
                    st.last = prev and prev.id or nil
                    st.hold = GetGameTimer() + 1500
                end
            end
            if not st.pending and GetGameTimer() > st.hold then
                local ln = st.last and walk.byId[st.last]
                if not st.last then
                    walkSendNode(st, p, nil)
                elseif ln and #(vec2(p.x, p.y) - vec2(ln.x, ln.y)) >= WALK_STEP then
                    -- walked into an existing point (a crossing of two aisles): join to it and carry on from there
                    local skip = { [st.last] = true }
                    for _, e in ipairs(walk.adj[st.last] or {}) do skip[e[1]] = true end
                    local j = walkNearest(p.x, p.y, 1.0, skip)
                    if j then
                        TriggerServerEvent('kv-recycle:admin:wayLink', st.last, j.id)
                        st.stack[#st.stack + 1] = { id = j.id, own = false }
                        st.last = j.id
                        st.hold = GetGameTimer() + 400
                    else
                        walkSendNode(st, p, st.last)
                    end
                end
            end
        end
        if walkDraw == st then walkDraw = nil end
        notify(('Walkway drawn (%d points). It is saved automatically.'):format(#walk.nodes), 'success', 6000)
    end)
end

CreateThread(function()
    local nearLinks, nearNodes = {}, {}
    while true do
        if walkShow and inside and #walk.nodes > 0 then
            Wait(0)
            local now = GetGameTimer()
            if now >= walkNearAt then   -- only the lines around you, worked out twice a second instead of every frame
                walkNearAt = now + 500
                local pp = GetEntityCoords(PlayerPedId())
                local px, py = pp.x, pp.y
                nearLinks, nearNodes = {}, {}
                for _, l in ipairs(walk.links) do
                    local a, b = l[1], l[2]
                    local dx, dy = a.x - px, a.y - py
                    if dx * dx + dy * dy < 3600.0 then nearLinks[#nearLinks + 1] = { a.x, a.y, a.z - 0.9, b.x, b.y, b.z - 0.9 } end
                end
                for _, nd in ipairs(walk.nodes) do
                    local dx, dy = nd.x - px, nd.y - py
                    if dx * dx + dy * dy < 1600.0 then nearNodes[#nearNodes + 1] = { nd.x, nd.y, nd.z - 0.9 } end
                end
            end
            for i = 1, #nearLinks do
                local l = nearLinks[i]
                DrawLine(l[1], l[2], l[3], l[4], l[5], l[6], 90, 255, 140, 255)
            end
            for i = 1, #nearNodes do
                local n = nearNodes[i]
                DrawMarker(28, n[1], n[2], n[3], 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.16, 0.16, 0.16, 255, 210, 60, 220, false, false, 2, false, nil, nil, false)
            end
        else
            walkNearAt = 0
            Wait(500)
        end
    end
end)

RegisterNUICallback('adminWalkDraw', function(_, cb) cb({}) walkDrawStart() end)
RegisterNUICallback('adminWalkShow', function(_, cb) walkShow = not walkShow pushAdmin() cb({}) end)
RegisterNUICallback('adminWalkClear', function(_, cb) TriggerServerEvent('kv-recycle:admin:wayClear') cb({}) end)

-- the way the test player goes: shortest way along the drawn walkway, ending at (tx, ty). nil = no usable walkway (the grid path finder takes over)
local function walkRoute(sx, sy, tx, ty)
    if #walk.nodes < 1 then return nil end
    local a = walkNearest(sx, sy, 20.0)
    local b = walkNearest(tx, ty, 20.0)
    if not a or not b then return nil end
    local out = {}
    if a.id ~= b.id then
        -- Dijkstra with a binary heap
        local heap, hn = {}, 0
        local function push(id, d)
            hn = hn + 1
            heap[hn] = { id, d }
            local i = hn
            while i > 1 do
                local par = i // 2
                if heap[par][2] <= heap[i][2] then break end
                heap[par], heap[i] = heap[i], heap[par]
                i = par
            end
        end
        local function pop()
            local top = heap[1]
            heap[1] = heap[hn]
            heap[hn] = nil
            hn = hn - 1
            local i = 1
            while true do
                local l, r, sm = i * 2, i * 2 + 1, i
                if l <= hn and heap[l][2] < heap[sm][2] then sm = l end
                if r <= hn and heap[r][2] < heap[sm][2] then sm = r end
                if sm == i then break end
                heap[sm], heap[i] = heap[i], heap[sm]
                i = sm
            end
            return top
        end
        local dist, prev, done = { [a.id] = 0 }, {}, {}
        push(a.id, 0)
        local found = false
        while hn > 0 do
            local top = pop()
            local cur, cd = top[1], top[2]
            if not done[cur] then
                done[cur] = true
                if cur == b.id then found = true break end
                for _, e in ipairs(walk.adj[cur] or {}) do
                    local nd = cd + e[2]
                    if not dist[e[1]] or nd < dist[e[1]] then
                        dist[e[1]] = nd
                        prev[e[1]] = cur
                        push(e[1], nd)
                    end
                end
            end
        end
        if not found then return nil end   -- the two ends are not joined by the walkway
        local ids, c = {}, b.id
        while c do ids[#ids + 1] = c c = prev[c] end
        for k = #ids, 1, -1 do
            local nd = walk.byId[ids[k]]
            out[#out + 1] = { x = nd.x, y = nd.y }
        end
    else
        out[1] = { x = a.x, y = a.y }
    end
    out[#out + 1] = { x = tx, y = ty }
    return out
end

RegisterCommand((Config.Admin and Config.Admin.Command) or 'recycleadmin', function()
    if adminOpen then return closeAdmin() end
    CreateThread(function()
        if not inside then return notify('Go inside a recycling center first.', 'error') end
        local ok = call('kv-recycle:isAdmin')
        if not ok then return notify('You need admin permission.', 'error') end
        local oks, st = call('kv-recycle:getSettings')
        if oks and type(st) == 'table' then
            if st.rep ~= nil then repEnabled = st.rep and true or false end
            if st.limit ~= nil then limitEnabled = st.limit and true or false end
            crateDirty = st.dirty and true or false
        end
        local okw, wy = call('kv-recycle:getWalkway')
        if okw then applyWalkway(wy) end
        adminOpen = true
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'adminOpen' })
        pushAdmin()
    end)
end, false)

RegisterNUICallback('adminGlowSelf', function(_, cb)
    glowPreview = not glowPreview
    pushAdmin()
    cb({})
end)
-- every click shows the next pile the way a player gets it; the click after the last pile turns it off
RegisterNUICallback('adminGlowOthers', function(_, cb)
    if #areaList == 0 then notify('There are no collection points yet.', 'error')
    elseif not simPile then simPile = 1
    elseif simPile < #areaList then simPile = simPile + 1
    else simPile = nil end
    pushAdmin()
    cb({})
end)

-- one click turns both glow checks off (no need to click through every pile)
RegisterNUICallback('adminDummy', function(_, cb)
    if dummy then removeDummy() else CreateThread(function() SpawnDummy() end) end
    SetTimeout(300, pushAdmin)
    cb({})
end)
RegisterNUICallback('adminGlowOff', function(_, cb)
    glowPreview, simPile = false, nil
    pushAdmin()
    cb({})
end)

RegisterNUICallback('adminClose', function(_, cb) closeAdmin() cb({}) end)
RegisterNUICallback('adminSelect', function(d, cb) selected = tonumber(d.id) cb({}) end)
RegisterNUICallback('adminAdd', function(d, cb)
    local ped = PlayerPedId()
    local p = GetOffsetFromEntityInWorldCoords(ped, 0.0, 1.8, 0.0)
    TriggerServerEvent('kv-recycle:admin:add', { model = d.model, stack = tonumber(d.stack), x = p.x, y = p.y, z = p.z - 1.0, h = GetEntityHeading(ped) })
    cb({})
end)
RegisterNUICallback('adminRemove', function(d, cb)
    TriggerServerEvent('kv-recycle:admin:remove', tonumber(d.id))
    if selected == tonumber(d.id) then selected = nil end
    cb({})
end)
RegisterNUICallback('adminStyle', function(d, cb) TriggerServerEvent('kv-recycle:admin:setModel', tonumber(d.id), d.model) cb({}) end)
RegisterNUICallback('adminStack', function(d, cb) TriggerServerEvent('kv-recycle:admin:setStack', tonumber(d.id), tonumber(d.stack)) cb({}) end)
RegisterNUICallback('adminAll', function(d, cb) TriggerServerEvent('kv-recycle:admin:setAllModel', d.model) cb({}) end)
RegisterNUICallback('adminLimit', function(d, cb) TriggerServerEvent('kv-recycle:admin:setLimit', d.enabled and true or false) cb({}) end)
RegisterNUICallback('adminRep', function(d, cb) TriggerServerEvent('kv-recycle:admin:setRep', d.enabled and true or false) cb({}) end)
RegisterNUICallback('adminSave', function(_, cb) TriggerServerEvent('kv-recycle:admin:save') cb({}) end)
RegisterNUICallback('adminPointSelect', function(d, cb) selectedPoint = tonumber(d.id) cb({}) end)
RegisterNUICallback('adminPointAdd', function(_, cb) TriggerServerEvent('kv-recycle:admin:pointAdd') cb({}) end)
RegisterNUICallback('adminPointMove', function(d, cb) TriggerServerEvent('kv-recycle:admin:pointMove', tonumber(d.id)) cb({}) end)
RegisterNUICallback('adminPointRemove', function(d, cb)
    TriggerServerEvent('kv-recycle:admin:pointRemove', tonumber(d.id))
    if selectedPoint == tonumber(d.id) then selectedPoint = nil end
    cb({})
end)
RegisterNUICallback('adminPointGoto', function(d, cb)
    local a = areaById(tonumber(d.id))
    if a then SetEntityCoords(PlayerPedId(), a.x + 1.5, a.y, a.z, false, false, false, false) end
    cb({})
end)
RegisterNUICallback('adminPurge', function(_, cb) TriggerServerEvent('kv-recycle:admin:purge') selected = nil cb({}) end)
RegisterNUICallback('adminGoto', function(d, cb)
    for _, cr in ipairs(crateList) do
        if cr.id == tonumber(d.id) then
            SetEntityCoords(PlayerPedId(), cr.x + 1.8, cr.y, cr.z + 1.0, false, false, false, false)
            break
        end
    end
    cb({})
end)

-- ---------------------------------------------------------------------------
-- enter / leave
-- ---------------------------------------------------------------------------
-- the GTA Online warehouse is NOT loaded by default: without its IPL the spawn point is an empty void (black screen)
local DEFAULT_IPLS = { 'ex_exec_warehouse_placement_interior_2_int_warehouse_l_dlc_milo' }   -- the LARGE warehouse (the spawn point is in it)

loadWarehouse = function()
    if whState == 'on' then return end
    if whState == 'loading' then
        while whState == 'loading' do Wait(50) end
        return
    end
    whState = 'loading'
    for _, ipl in ipairs(I.ipls or DEFAULT_IPLS) do
        if not IsIplActive(ipl) then RequestIpl(ipl) ownIpls[ipl] = true end
    end
    local t = GetGameTimer()
    local int = 0
    while GetGameTimer() - t < 8000 do
        int = GetInteriorAtCoords(I.spawn.x, I.spawn.y, I.spawn.z)
        if int ~= 0 and IsValidInterior(int) then break end
        Wait(100)
    end
    if int == 0 then
        print('^1[kv-recycle] warehouse interior did not load at Config.Interior.spawn - check the IPL names / coords^7')
        whState = 'off'
        return
    end
    PinInteriorInMemory(int)
    t = GetGameTimer()
    while not IsInteriorReady(int) and GetGameTimer() - t < 6000 do Wait(50) end
    whState = 'on'
end

unloadWarehouse = function()
    local int = GetInteriorAtCoords(I.spawn.x, I.spawn.y, I.spawn.z)
    if int ~= 0 and IsValidInterior(int) then UnpinInterior(int) end
    for ipl in pairs(ownIpls) do RemoveIpl(ipl) end
    ownIpls = {}
    whState = 'off'
end

local function enter(idx)
    if busy then return end
    busy = true
    DoScreenFadeOut(450)
    local f0 = GetGameTimer()
    while not IsScreenFadedOut() and GetGameTimer() - f0 < 2000 do Wait(0) end

    local ok, data = call('kv-recycle:enter', idx, GetClockHours())
    if not ok then
        DoScreenFadeIn(300)
        notify(data or 'You cannot enter right now.', 'error')
        busy = false
        return
    end

    info, inside, stage = data, idx, 'idle'
    rememberCenter(idx)
    local good, err = pcall(function()
        loadWarehouse()
        teleport(I.spawn.x, I.spawn.y, I.spawn.z, I.spawn.w)
        local oka, alist = call('kv-recycle:getAreas')
        if oka then applyAreas(alist) end
        local okc, list = call('kv-recycle:getCrates')
        if okc and type(list) == 'table' then crateList = list end
        refreshCrates()
    end)
    if not good then
        print('^1[kv-recycle] enter failed: ' .. tostring(err) .. '^7')
    end
    DoScreenFadeIn(500)   -- always, even when something above failed
    busy = false
end

-- keep = true: we are only logging out / loading another character, the server must REMEMBER that this character was inside
-- (so the next login puts it back inside the center instead of in the apartment). Auto-detected on QBCore while not logged in.
local function cleanupInside(keep)
    removeDummy()
    closeAdmin()
    resetJob()
    clearProps()
    inside, info = nil, nil
    delivered = 0
    hideRep()
    if keep == nil then keep = (Bridge.Framework() == 'qbcore' and LocalPlayer.state.isLoggedIn == false) end
    if not keep then SetResourceKvpInt('kv-recycle:pending', 0) end
    TriggerServerEvent('kv-recycle:leave', keep and true or false)
end

-- the spot right outside the door of a center
local function outsidePos(idx)
    local c = Config.Centers[idx]
    local rad = math.rad(c.entry.w)
    local x, y = c.entry.x - math.sin(rad) * 1.7, c.entry.y + math.cos(rad) * 1.7
    local z = c.entry.z
    for _, d in ipairs(defs) do if d.center == idx and d.z then z = d.z end end
    return x, y, z, (c.entry.w + 180.0) % 360.0
end

-- logged in again after being inside a center (also after a server restart): you come back INSIDE the warehouse and leave through the
-- exit door like normal. The screen is black while the apartment scripts do their thing, and if one of them still throws you
-- out of the warehouse we undo it.
local rejoinHold = false
local rejoining = false
local function rejoinInside(idx)
    if not Config.Centers[idx] or rejoining then return end
    rejoining = true
    busy = true
    DoScreenFadeOut(0)
    local untilT = GetGameTimer() + (Config.RejoinDelay or 2500)
    while GetGameTimer() < untilT do
        if not IsScreenFadedOut() and not IsScreenFadingOut() then DoScreenFadeOut(0) end
        Wait(50)
    end
    local ok, data = call('kv-recycle:resume')   -- the server rebuilds the session from the saved character
    if ok and type(data) == 'table' and data.inside then
        info, inside, stage = data.info, data.center, 'idle'
        rememberCenter(data.center)
        local good, err = pcall(function()
            loadWarehouse()
            teleport(I.spawn.x, I.spawn.y, I.spawn.z, I.spawn.w)
            local oka, alist = call('kv-recycle:getAreas')
            if oka then applyAreas(alist) end
            local okc, list = call('kv-recycle:getCrates')
            if okc and type(list) == 'table' then crateList = list end
            refreshCrates()
        end)
        if not good then print('^1[kv-recycle] rejoin failed: ' .. tostring(err) .. '^7') end
    else
        -- the server could not rebuild the session: at least do not leave the player in the apartment
        local x, y, z, h = outsidePos(idx)
        teleport(x, y, z, h)
    end
    SetResourceKvpInt('kv-recycle:pending', 0)
    DoScreenFadeIn(500)
    busy = false
    -- if an apartment script throws us out of the warehouse afterwards, undo it (45 s)
    CreateThread(function()
        local untilGuard = GetGameTimer() + 45000
        while GetGameTimer() < untilGuard and inside do
            Wait(200)
            if inside and #(GetEntityCoords(PlayerPedId()) - I.exit) > 150.0 then
                DoScreenFadeOut(0)
                TriggerServerEvent('kv-recycle:fixBucket')
                Wait(200)
                loadWarehouse()
                teleport(I.spawn.x, I.spawn.y, I.spawn.z, I.spawn.w)
                DoScreenFadeIn(300)
            end
        end
        rejoining = false
    end)
end

local function leave()
    if busy then return end
    busy = true
    local idx = inside or lastCenter()   -- no session yet (just rejoined): use the center we came in through
    DoScreenFadeOut(450)
    while not IsScreenFadedOut() do Wait(0) end
    if stage == 'carrying' then notify('You left the box behind.', 'info') end
    cleanupInside()

    local x, y, z, h = outsidePos(idx)
    teleport(x, y, z, h)
    DoScreenFadeIn(500)
    busy = false
end

-- ---------------------------------------------------------------------------
-- the script was restarted while we were standing in the warehouse: ask the server to rebuild our session,
-- then bring back the crates, the pile zones and the exit prompt
-- ---------------------------------------------------------------------------
local function resumeInside()
    local ok, data = call('kv-recycle:resume')
    if not (ok and type(data) == 'table') then return false end   -- character not loaded yet: try again later
    if data.inside and not inside and not busy then
        busy = true
        info, inside, stage = data.info, data.center, 'idle'
        rememberCenter(data.center)
        local good, err = pcall(function()
            loadWarehouse()
            local oka, alist = call('kv-recycle:getAreas')
            if oka then applyAreas(alist) end
            local okc, list = call('kv-recycle:getCrates')
            if okc and type(list) == 'table' then crateList = list end
            refreshCrates()
        end)
        if not good then print('^1[kv-recycle] resume failed: ' .. tostring(err) .. '^7') end
        busy = false
    end
    return true
end

-- Rejoin / restart: the character spawns in the warehouse before its interior is streamed in, which would drop you through the floor.
-- Load it right away and hold the ped still until it is ready.
local heldByUs = false
CreateThread(function()
    while true do
        local wait = 500
        if inWarehouse() then
            if whState == 'off' then CreateThread(loadWarehouse) Wait(0) end
            local ped = PlayerPedId()
            if whState == 'loading' and not heldByUs and not IsEntityDead(ped) and not IsEntityPositionFrozen(ped) then
                heldByUs = true   -- (we never touch a ped that qb-multicharacter / qb-spawn froze themselves)
                FreezeEntityPosition(ped, true)
            end
            wait = 100
        end
        if heldByUs and whState ~= 'loading' then
            heldByUs = false
            FreezeEntityPosition(PlayerPedId(), false)
        end
        Wait(wait)
    end
end)
AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and heldByUs then FreezeEntityPosition(PlayerPedId(), false) end
end)

-- QBCore / Qbox: the character is fully loaded (multicharacter + spawn finished) -> rebuild the session straight away
-- instead of waiting for the next 2 s tick. Harmless on kv-core (the event never fires there).
-- A character that logged out / got kicked while inside a center is put OUTSIDE that center now (not in the apartment, not inside).
local function onPlayerLoaded()
    rejoinHold = true
    if localPending() then DoScreenFadeOut(0) end   -- hide the apartment before anything else happens
    CreateThread(function()
        local idx
        for _ = 1, 4 do
            local ok, data = call('kv-recycle:takeRejoin')
            if ok then idx = tonumber(data) break end
            Wait(1500)
        end
        idx = idx or localPending()   -- server had nothing saved: trust the local flag
        if idx then rejoinInside(idx) end
        rejoinHold = false
    end)
end
RegisterNetEvent('QBCore:Client:OnPlayerLoaded', onPlayerLoaded)

-- qb-multicharacter / qb-spawn / qb-apartments events that put a character in an apartment or open the spawn selector:
-- if we know the character was inside a center, black out the moment they fire and take over (we put them back inside the warehouse)
for _, ev in ipairs({ 'apartments:client:setupSpawnUI', 'qb-spawn:client:setupSpawns', 'qb-spawn:client:openUI',
                      'apartments:client:SpawnInApartment', 'qb-apartments:client:LastLocationHouse', 'qb-apartments:client:SpawnInApartment' }) do
    RegisterNetEvent(ev)
    AddEventHandler(ev, function()
        local idx = localPending()
        if idx then
            DoScreenFadeOut(0)
            CreateThread(function() rejoinInside(idx) end)
        end
    end)
end
-- logout to the character screen / switching character while inside: drop the local state (the server session is cleared too)
RegisterNetEvent('QBCore:Client:OnPlayerUnload', function()
    if inside and not busy then cleanupInside(true) end
end)

-- Not a one-shot check any more: after a server restart the resource starts while the player is still on the
-- multicharacter screen, and the character only spawns inside the warehouse (last location) later.
-- So keep watching: whenever we are physically in the warehouse but have no session, rebuild it.
CreateThread(function()
    Wait(1500)
    while true do
        if inside == nil and not busy and not rejoinHold then
            local p = GetEntityCoords(PlayerPedId())
            if #(p - I.exit) < 150.0 then resumeInside() end
        end
        Wait(2000)
    end
end)

-- ---------------------------------------------------------------------------
-- the three steps of a collection
-- ---------------------------------------------------------------------------
-- The minigame key is a normal FiveM key binding: players change it in Settings > Key Bindings > FiveM ("Recycle job: stop the marker").
-- Config.Minigame.Key ('space' or 'enter') is only the DEFAULT for players who never changed it.
local actionPressed = false
RegisterCommand('+kv_recycle_action', function() actionPressed = true end, false)
RegisterCommand('-kv_recycle_action', function() end, false)
RegisterKeyMapping('+kv_recycle_action', 'Recycle job: stop the marker', 'keyboard',
    tostring(Config.Minigame.Key or 'space'):lower() == 'enter' and 'RETURN' or 'SPACE')

-- name of the key the player has bound right now (for the on-screen hint)
local function actionKeyLabel()
    local ok, btn = pcall(GetControlInstructionalButton, 0, joaat('+kv_recycle_action') | 0x80000000, true)
    if ok and btn and btn ~= '' then
        btn = btn:gsub('^t_', ''):gsub('^b_', '')
        if btn == 'RETURN' then btn = 'Enter' elseif btn == 'SPACE' then btn = 'Space' end
        return btn
    end
    return tostring(Config.Minigame.Key or 'space'):lower() == 'enter' and 'Enter' or 'Space'
end

local function runMinigame()
    busy = true
    local ok, err = call('kv-recycle:mgStart')
    if not ok then notify(err or 'Not now.', 'error') busy = false return end

    local zoneW = info.zone
    local zoneStart = math.random() * (1.0 - zoneW)
    local speed = info.speed
    local t0 = GetGameTimer()
    local deadline = t0 + Config.Minigame.TimeoutMs
    local result = false
    local cancelled = false
    local lastPos = 0.0
    -- the same triangle wave the NUI draws: 0 -> 1 -> 0 ...
    local function cursorAt(now)
        local phase = ((now - t0) / 1000.0 * speed) % 2.0
        return phase < 1.0 and phase or (2.0 - phase)
    end

    FreezeEntityPosition(PlayerPedId(), true)
    -- ONE message: the page animates the cursor with requestAnimationFrame (before: a NUI message every single frame)
    actionPressed = false
    SendNUIMessage({ action = 'mgOpen', zoneStart = zoneStart, zoneW = zoneW, speed = speed, key = actionKeyLabel() })
    Wait(350)   -- a moment to read the bar before the key counts
    actionPressed = false   -- a press during that moment does not count
    local frame = 0
    while true do
        Wait(0)
        frame = frame + 1
        local now = GetGameTimer()
        DisableControlAction(0, 22, true)   -- Space must not make the ped jump
        local pressed = actionPressed
        if pressed then
            actionPressed = false
            lastPos = cursorAt(now)
            result = lastPos >= zoneStart and lastPos <= zoneStart + zoneW
            break
        end
        if IsControlJustPressed(0, 177) or (frame % 10 == 0 and isDown()) then cancelled = true break end
        if now > deadline then lastPos = cursorAt(now) break end
    end
    FreezeEntityPosition(PlayerPedId(), false)

    if cancelled then
        SendNUIMessage({ action = 'mgClose' })
        TriggerServerEvent('kv-recycle:cancel')
        busy = false
        return
    end

    SendNUIMessage({ action = 'mgResult', ok = result, pos = lastPos })
    local accepted = call('kv-recycle:mgResult', result)
    Wait(700)
    SendNUIMessage({ action = 'mgClose' })

    if result and accepted then
        stage = 'collecting'
        busy = false
        CreateThread(function() Collect() end)
        return
    end
    notify('You missed. Try again.', 'error', 2500)
    busy = false
end

local sortAnimOn = false
function playSortAnim(ped)
    local an = Config.CollectAnim
    sortAnimOn = false
    if an and an.dict and DoesAnimDictExist(an.dict) then
        RequestAnimDict(an.dict)
        local t = GetGameTimer()
        while not HasAnimDictLoaded(an.dict) and GetGameTimer() - t < 3000 do Wait(10) end
        if HasAnimDictLoaded(an.dict) then
            TaskPlayAnim(ped, an.dict, an.clip, 4.0, -4.0, -1, an.flag or 1, 0.0, false, false, false)
            sortAnimOn = true
            return
        end
    end
    TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_GARDENER_PLANT', 0, true)   -- fallback if the clip is missing
end

function Collect()
    busy = true
    local ped = PlayerPedId()
    local ok, err = call('kv-recycle:collectStart')
    if not ok then notify(err or 'Not now.', 'error') stage = 'assigned' busy = false return end

    local spot = areaById(areaIdx)
    if not spot then notify('That pile is gone. Check the new marker.', 'error') stage = 'assigned' busy = false return end
    local dur = Config.CollectSeconds * 1000
    playSortAnim(ped)
    local barDone, barOk = false, true
    local external = Bridge.ProgressStart('Sorting recyclables', dur, function(ok) barDone, barOk = true, ok end)

    local t0 = GetGameTimer()
    local cancelled = false
    local spotPos = vec3(spot.x, spot.y, spot.z)
    local frame = 0
    local limit = external and (dur + 3000) or dur   -- an external bar tells us when it is done; the extra time is only a safety net
    while GetGameTimer() - t0 < limit do
        Wait(0)
        if external and barDone then   -- finished (barOk) or cancelled with the bar's own cancel key
            if not barOk then cancelled = true end
            break
        end
        frame = frame + 1
        DisableControlAction(0, 21, true)    -- these two have to be set every frame
        DisableControlAction(0, 22, true)
        if IsControlJustPressed(0, 177) or not inside then cancelled = true break end
        if frame % 10 == 0 then              -- the rest ~6x a second is plenty
            if isDown() or #(GetEntityCoords(ped) - spotPos) > 4.5 then cancelled = true break end
            if sortAnimOn and not IsEntityPlayingAnim(ped, Config.CollectAnim.dict, Config.CollectAnim.clip, 3) then playSortAnim(ped) end
        end
    end
    Bridge.ProgressStop()
    sortAnimOn = false
    ClearPedTasks(ped)

    if cancelled then
        TriggerServerEvent('kv-recycle:cancel')
        if inside then stage = 'assigned' end
        busy = false
        return
    end

    local ok2, err2 = call('kv-recycle:collected')
    if not ok2 then notify(err2 or 'Something went wrong.', 'error') stage = 'assigned' busy = false return end

    pickUpBox()
    stage = 'carrying'
    notify('Take the box back to the clipboard guy. No sprinting while you carry it.', 'info', 5000)
    busy = false
end

local function startJob()
    busy = true
    local ok, data = call('kv-recycle:startJob')
    if ok then
        stage, areaIdx = 'assigned', data
        limitBreakMins = nil
        notify('Head for the marked pile.', 'info')
    else
        notify(data or 'Not now.', 'error')
    end
    busy = false
end

local function handIn()
    busy = true
    local ok, data = call('kv-recycle:handIn')
    if not ok then notify(data or 'Not now.', 'error') busy = false return end
    dropBox()
    local prev = info
    stage, areaIdx, info = 'assigned', data.area, data.info
    if data.repEnabled ~= false then
        delivered = delivered + 1
        local mode = Config.RepPopup or 'levelup'     -- 'levelup' | 'always' | 'every' | 'never'
        local nth = math.max(1, tonumber(Config.RepPopupEvery) or 2)
        if mode == 'always' or (mode ~= 'never' and data.levelUp) or (mode == 'every' and delivered % nth == 0) then
            showRep(prev, info, data.levelUp)
        end
    end
    local got = #data.items > 0 and (table.concat(data.items, ', ') .. ' + ') or ''
    notify(('Handed in: %s$%d'):format(got, data.money), 'success', 6000)
    if data.repEnabled ~= false and data.levelUp then notify(('Rep level up: %s'):format(info.title), 'success', 5000) end
    for _, c in ipairs(data.repEnabled ~= false and Config.Centers or {}) do   -- a center opened with this delivery
        local need = c.minRep or 0
        if prev.xp < need and info.xp >= need then notify(('%s is now unlocked.'):format(c.label), 'success', 6000) end
    end
    if data.limitReached then   -- crate limit hit: the job is over, the player has to wait before starting again
        stage, areaIdx = 'assigned', nil   -- no next pile: the clipboard guy's "End your shift" is the only thing left
        local mins = math.floor(tonumber(data.cooldownMinutes) or 0)
        limitBreakMins = mins
        notify(('You have handed in %d crates. Go to the clipboard guy to end your job, then take a %d minute break before you start again.'):format(
            data.limitMax or 0, mins), 'info', 10000)
    else
        notify('Next pile is marked.', 'info', 3000)
    end
    busy = false
end

-- ---------------------------------------------------------------------------
-- zone events (kv-notify fires these when you confirm with Enter)
-- ---------------------------------------------------------------------------
AddEventHandler('kv-recycle:ui:enter', function(id)
    local idx = tonumber(tostring(id):match(':(%d+)$'))
    if idx and inside == nil and not busy then CreateThread(function() enter(idx) end) end
end)
AddEventHandler('kv-recycle:ui:exit',   function() if (inside or inWarehouse()) and not busy then CreateThread(leave) end end)
AddEventHandler('kv-recycle:ui:endshift', function()
    if not inside or stage ~= 'assigned' or busy then return end
    resetJob()
    TriggerServerEvent('kv-recycle:endShift')
    if limitBreakMins then
        notify(('Shift ended. Take a %d minute break before you ask for a job again.'):format(limitBreakMins), 'info', 7000)
        limitBreakMins = nil
    else
        notify('Shift ended. Ask for a job any time.', 'info')
    end
end)
AddEventHandler('kv-recycle:ui:start',  function() if inside and stage == 'idle' and not busy then CreateThread(startJob) end end)
AddEventHandler('kv-recycle:ui:handin', function() if inside and stage == 'carrying' and not busy then CreateThread(handIn) end end)
AddEventHandler('kv-recycle:ui:pile',   function() if inside and stage == 'assigned' and not busy then CreateThread(runMinigame) end end)

-- ---------------------------------------------------------------------------
-- main loop: markers, the box, clean-up
-- ---------------------------------------------------------------------------
-- Only runs every frame when something is really drawn / disabled that frame (carrying the box, admin editor open,
-- close to the marked pile). Idle inside the warehouse it ticks 4x a second.
local PILE_DRAW_DIST = 45.0
-- the native outline around the pile: colour + thickness. Config.OutlineShader picks the line style (try 0, 1 or 2 if you want it thinner/thicker)
local function outlineStyle()
    SetEntityDrawOutlineColor(70, 200, 255, 255)
    SetEntityDrawOutlineShader(tonumber(Config.OutlineShader) or 1)
end

-- /recycleoutline <0-3>: switch the outline style live to find the thickness you like, then put that number in Config.OutlineShader
RegisterCommand('recycleoutline', function(_, args)
    local v = tonumber(args[1])
    if not v then
        print(('[kv-recycle] outline style is %s. Use /recycleoutline 0, 1, 2 or 3'):format(tostring(Config.OutlineShader)))
        return
    end
    Config.OutlineShader = math.floor(v)
    print(('[kv-recycle] outline style set to %d (put it in Config.OutlineShader to keep it)'):format(Config.OutlineShader))
end, false)

local glowIds = {}   -- crate ids that currently show an admin glow check
local PILE_CRATE_RADIUS = 4.0   -- the crate stack closest to the collection point (within this many metres) is the one that gets outlined

-- the crate stack that belongs to a collection point = the closest one (points are saved where the admin stood, next to the crate)
local pileCache, pileCacheVer = {}, -1
local function pileCrateId(a)
    if pileCacheVer ~= propsVersion then pileCache, pileCacheVer = {}, propsVersion end
    local key = a.x .. ',' .. a.y
    local hit = pileCache[key]
    if hit ~= nil then
        if hit then return hit[1], hit[2] end
        return nil, nil
    end
    local best, bestPr, bestD = nil, nil, PILE_CRATE_RADIUS * PILE_CRATE_RADIUS
    for id, pr in pairs(propsById) do
        local dx, dy = pr.x - a.x, pr.y - a.y
        local d = dx * dx + dy * dy
        if d < bestD then best, bestPr, bestD = id, pr, d end
    end
    pileCache[key] = best and { best, bestPr } or false
    return best, bestPr
end

-- Blue box drawn around the WHOLE stack of the assigned pile, only when the player is close (Config.PileBoxDistance).
-- The native outline is only a silhouette and disappears wherever another (warehouse) crate is in front of it, so up close it
-- often shows just a sliver. This box is a few cm bigger than the stack, so it stays visible from every angle.
local BOX_EDGES = { {1,2},{2,3},{3,4},{4,1},{5,6},{6,7},{7,8},{8,5},{1,5},{2,6},{3,7},{4,8} }
local BOX_FACES = { {1,2,3,4}, {5,6,7,8}, {1,2,6,5}, {2,3,7,6}, {3,4,8,7}, {4,1,5,8} }
local BOX_THICK = { {0,0,0}, {0.008,0,0}, {-0.008,0,0}, {0,0.008,0}, {0,-0.008,0}, {0,0,0.008}, {0,0,-0.008} }
local BOX_FILL_ALPHA = 28   -- 0 = edges only, higher = stronger glow on the faces
local BOX_GAP = 0.02        -- how far the box sits outside each crate (metres)

-- one box per crate: every crate of the stack gets its own outline that follows that crate's real position + rotation
local function drawCrateBox(o, b)
    local g = BOX_GAP
    local x0, x1, y0, y1 = b.mn.x - g, b.mx.x + g, b.mn.y - g, b.mx.y + g
    local z0, z1 = b.mn.z - g, b.mx.z + g
    local function w(lx, ly, lz) local v = GetOffsetFromEntityInWorldCoords(o, lx, ly, lz) return v.x, v.y, v.z end
    local p = { {w(x0,y0,z0)}, {w(x1,y0,z0)}, {w(x1,y1,z0)}, {w(x0,y1,z0)},
                {w(x0,y0,z1)}, {w(x1,y0,z1)}, {w(x1,y1,z1)}, {w(x0,y1,z1)} }
    if BOX_FILL_ALPHA > 0 then
        for _, f in ipairs(BOX_FACES) do   -- DrawPoly is one-sided, so each triangle is drawn both ways
            local a, c, d, e = p[f[1]], p[f[2]], p[f[3]], p[f[4]]
            DrawPoly(a[1],a[2],a[3], c[1],c[2],c[3], d[1],d[2],d[3], 70, 200, 255, BOX_FILL_ALPHA)
            DrawPoly(a[1],a[2],a[3], d[1],d[2],d[3], c[1],c[2],c[3], 70, 200, 255, BOX_FILL_ALPHA)
            DrawPoly(a[1],a[2],a[3], d[1],d[2],d[3], e[1],e[2],e[3], 70, 200, 255, BOX_FILL_ALPHA)
            DrawPoly(a[1],a[2],a[3], e[1],e[2],e[3], d[1],d[2],d[3], 70, 200, 255, BOX_FILL_ALPHA)
        end
    end
    for _, e in ipairs(BOX_EDGES) do
        local a, d = p[e[1]], p[e[2]]
        for _, t in ipairs(BOX_THICK) do
            DrawLine(a[1] + t[1], a[2] + t[2], a[3] + t[3], d[1] + t[1], d[2] + t[2], d[3] + t[3], 70, 200, 255, 255)
        end
    end
end

local function drawStackBox(pr)
    local b = pr.box
    if not b or not pr.objs then return end
    for _, o in ipairs(pr.objs) do
        if DoesEntityExist(o) then drawCrateBox(o, b) end
    end
end


-- ---------------------------------------------------------------------------
-- admin test player: a local ped (only you see it) that does the job like a real player: it gets a pile, walks there, sorts it,
-- carries the box to the clipboard guy, hands it in and gets the next pile. Its CURRENT pile gets the same outline a real player
-- gets, so you can watch it from the outside. (Each player's outline only exists on their own screen: this is how it looks to
-- somebody who is NOT the one working that pile.)
-- ---------------------------------------------------------------------------
local function dummyPickPile(me)
    local n = #areaList
    if n == 0 then return nil end
    if n == 1 then return areaList[1] end
    local a
    repeat a = areaList[math.random(n)] until not me.last or a.id ~= me.last
    me.last = a.id
    return a
end

-- ---- test player path finding: a flat grid over the warehouse floor with every crate stack blocked (plus some clearance for the ped's body),
-- A* over it, then the path is pulled tight so it only bends around the corners of the stacks ----
local NAV_CELL = 0.4      -- grid cell size (m)
local NAV_CLEAR = 0.5     -- how far the ped keeps away from a crate (m)
local nav = nil           -- cached grid, rebuilt when the crates change

local function navBuild(ped)
    local minx, miny, maxx, maxy = 1e9, 1e9, -1e9, -1e9
    for _, pr in pairs(propsById) do
        minx, maxx = math.min(minx, pr.x), math.max(maxx, pr.x)
        miny, maxy = math.min(miny, pr.y), math.max(maxy, pr.y)
    end
    for _, a in ipairs(areaList) do
        minx, maxx = math.min(minx, a.x), math.max(maxx, a.x)
        miny, maxy = math.min(miny, a.y), math.max(maxy, a.y)
    end
    local c0 = I.clipboard
    if c0 then
        minx, maxx = math.min(minx, c0.x), math.max(maxx, c0.x)
        miny, maxy = math.min(miny, c0.y), math.max(maxy, c0.y)
    end
    if minx > maxx then return nil end
    local m = 4.0
    local g = { ox = minx - m, oy = miny - m, blocked = {} }
    g.w = math.ceil((maxx - minx + 2 * m) / NAV_CELL)
    g.h = math.ceil((maxy - miny + 2 * m) / NAV_CELL)
    for _, pr in pairs(propsById) do
        local b = pr.box
        local mnx, mny, mxx, mxy = -0.5, -0.5, 0.5, 0.5
        if b then mnx, mny, mxx, mxy = b.mn.x, b.mn.y, b.mx.x, b.mx.y end
        local r = math.rad(pr.hdg or 0.0)
        local c, s = math.cos(r), math.sin(r)
        local reach = math.max(math.abs(mnx), math.abs(mxx), math.abs(mny), math.abs(mxy)) * 1.5 + NAV_CLEAR
        local ix0 = math.max(0, math.floor((pr.x - reach - g.ox) / NAV_CELL))
        local ix1 = math.min(g.w - 1, math.floor((pr.x + reach - g.ox) / NAV_CELL))
        local iy0 = math.max(0, math.floor((pr.y - reach - g.oy) / NAV_CELL))
        local iy1 = math.min(g.h - 1, math.floor((pr.y + reach - g.oy) / NAV_CELL))
        for iy = iy0, iy1 do
            local dy = g.oy + (iy + 0.5) * NAV_CELL - pr.y
            for ix = ix0, ix1 do
                local dx = g.ox + (ix + 0.5) * NAV_CELL - pr.x
                local lx, ly = dx * c + dy * s, -dx * s + dy * c
                if lx >= mnx - NAV_CLEAR and lx <= mxx + NAV_CLEAR and ly >= mny - NAV_CLEAR and ly <= mxy + NAV_CLEAR then
                    g.blocked[iy * g.w + ix + 1] = true
                end
            end
        end
    end
    -- the real world collision (warehouse racks, walls, pillars, anything the crate list doesn't know about): probe every cell that
    -- is still free with a body-sized capsule, a few hundred per frame
    if ped and DoesEntityExist(ped) then
        local ok, err = pcall(function()
            local floorZ = GetEntityCoords(ped).z - 1.0
            local total = g.w * g.h
            local idx = 0
            while idx < total do
                local pend, n = {}, 0
                while idx < total and n < 300 do
                    local k = idx + 1
                    if not g.blocked[k] then
                        local x = g.ox + (idx % g.w + 0.5) * NAV_CELL
                        local y = g.oy + (idx // g.w + 0.5) * NAV_CELL
                        local h = StartShapeTestCapsule(x, y, floorZ + 0.3, x, y, floorZ + 1.8, 0.4, 17, ped, 7)
                        n = n + 1
                        pend[n] = { k, h }
                    end
                    idx = idx + 1
                end
                for _ = 1, 4 do
                    Wait(0)
                    local left = {}
                    for _, e in ipairs(pend) do
                        local rv, hit = GetShapeTestResult(e[2])
                        if rv == 1 then left[#left + 1] = e
                        elseif rv == 2 and hit == 1 then g.blocked[e[1]] = true end
                    end
                    pend = left
                    if #pend == 0 then break end
                end
            end
        end)
        if not ok then print('^3[kv-recycle] test player collision probe failed: ' .. tostring(err) .. '^7') end
    end
    -- clearance map: how far (m) every cell is from the nearest obstacle. The path finder uses it to stay in the middle of the walkways
    local W, H = g.w, g.h
    local clear = {}
    for i = 1, W * H do clear[i] = g.blocked[i] and 0 or 999 end
    local D1, D2 = NAV_CELL, NAV_CELL * 1.4142
    for iy = 0, H - 1 do
        for ix = 0, W - 1 do
            local k = iy * W + ix + 1
            local v = clear[k]
            if v > 0 then
                if ix > 0 then v = math.min(v, clear[k - 1] + D1) end
                if iy > 0 then
                    v = math.min(v, clear[k - W] + D1)
                    if ix > 0 then v = math.min(v, clear[k - W - 1] + D2) end
                    if ix < W - 1 then v = math.min(v, clear[k - W + 1] + D2) end
                end
                clear[k] = v
            end
        end
    end
    for iy = H - 1, 0, -1 do
        for ix = W - 1, 0, -1 do
            local k = iy * W + ix + 1
            local v = clear[k]
            if v > 0 then
                if ix < W - 1 then v = math.min(v, clear[k + 1] + D1) end
                if iy < H - 1 then
                    v = math.min(v, clear[k + W] + D1)
                    if ix < W - 1 then v = math.min(v, clear[k + W + 1] + D2) end
                    if ix > 0 then v = math.min(v, clear[k + W - 1] + D2) end
                end
                clear[k] = v
            end
        end
    end
    g.clear = clear
    return g
end

local function navCell(g, x, y)
    return math.floor((x - g.ox) / NAV_CELL), math.floor((y - g.oy) / NAV_CELL)
end

local function navFree(g, ix, iy)
    return ix >= 0 and iy >= 0 and ix < g.w and iy < g.h and not g.blocked[iy * g.w + ix + 1]
end

-- nearest free cell to (ix, iy) (the start / the pile point can sit inside the clearance zone of a crate)
local function navNearestFree(g, ix, iy)
    if navFree(g, ix, iy) then return ix, iy end
    for rad = 1, 60 do
        local best, bx, by = nil, nil, nil
        for dy = -rad, rad do
            for dx = -rad, rad do
                if math.max(math.abs(dx), math.abs(dy)) == rad and navFree(g, ix + dx, iy + dy) then
                    local d = dx * dx + dy * dy
                    if not best or d < best then best, bx, by = d, ix + dx, iy + dy end
                end
            end
        end
        if best then return bx, by end
    end
    return nil
end

local NAV_WIDE = 0.6      -- cells closer than this to an obstacle cost more to walk through
local NAV_KEEP = 1.0      -- shortcuts must keep at least this far (m) from racks / crates / walls ...
local NAV_END = 1.6       -- ... except within this distance of the segment's ends
local function navLineFree(g, x0, y0, x1, y1)
    local dx, dy = x1 - x0, y1 - y0
    local dist = math.sqrt(dx * dx + dy * dy)
    local steps = math.max(1, math.ceil(dist / (NAV_CELL * 0.5)))
    for i = 0, steps do
        local t = i / steps
        local ix, iy = navCell(g, x0 + dx * t, y0 + dy * t)
        if not navFree(g, ix, iy) then return false end
        local d = t * dist
        if d > NAV_END and dist - d > NAV_END and g.clear[iy * g.w + ix + 1] < NAV_KEEP then return false end
    end
    return true
end

-- returns a list of { x, y } waypoints from (sx, sy) to (tx, ty), or nil when there is no way through
local function navPath(sx, sy, tx, ty, ped)
    if not nav or nav.version ~= propsVersion then
        nav = navBuild(ped) or false
        if nav then nav.version = propsVersion end
    end
    local g = nav
    if not g then return nil end
    local six, siy = navCell(g, sx, sy)
    local tix, tiy = navCell(g, tx, ty)
    six, siy = navNearestFree(g, six, siy)
    tix, tiy = navNearestFree(g, tix, tiy)
    if not six or not tix then return nil end
    local W = g.w
    local function key(ix, iy) return iy * W + ix + 1 end
    local goal = key(tix, tiy)
    local function hfun(ix, iy)
        local dx, dy = math.abs(ix - tix), math.abs(iy - tiy)
        return (dx + dy) + (1.4142 - 2) * math.min(dx, dy)
    end
    -- binary heap on f
    local heap, hn = {}, 0
    local function push(k, f)
        hn = hn + 1
        heap[hn] = { k, f }
        local i = hn
        while i > 1 do
            local par = i // 2
            if heap[par][2] <= heap[i][2] then break end
            heap[par], heap[i] = heap[i], heap[par]
            i = par
        end
    end
    local function pop()
        local top = heap[1]
        heap[1] = heap[hn]
        heap[hn] = nil
        hn = hn - 1
        local i = 1
        while true do
            local l, r, sm = i * 2, i * 2 + 1, i
            if l <= hn and heap[l][2] < heap[sm][2] then sm = l end
            if r <= hn and heap[r][2] < heap[sm][2] then sm = r end
            if sm == i then break end
            heap[sm], heap[i] = heap[i], heap[sm]
            i = sm
        end
        return top[1]
    end
    local gScore, came, closed = {}, {}, {}
    local startK = key(six, siy)
    gScore[startK] = 0
    push(startK, hfun(six, siy))
    local found, iter = false, 0
    local dirs = { {1,0,1}, {-1,0,1}, {0,1,1}, {0,-1,1}, {1,1,1.4142}, {1,-1,1.4142}, {-1,1,1.4142}, {-1,-1,1.4142} }
    while hn > 0 do
        local k = pop()
        if not closed[k] then
            closed[k] = true
            if k == goal then found = true break end
            local ix, iy = (k - 1) % W, (k - 1) // W
            for _, d in ipairs(dirs) do
                local nx, ny = ix + d[1], iy + d[2]
                if navFree(g, nx, ny) and (d[3] == 1 or (navFree(g, ix + d[1], iy) and navFree(g, ix, iy + d[2]))) then   -- no corner cutting
                    local nk = key(nx, ny)
                    if not closed[nk] then
                        local cl = g.clear[nk]
                        local pen = cl < NAV_WIDE and (NAV_WIDE - cl) / NAV_WIDE * 4.0 or 0.0
                        local ng = gScore[k] + d[3] * (1.0 + pen)
                        if not gScore[nk] or ng < gScore[nk] then
                            gScore[nk] = ng
                            came[nk] = k
                            push(nk, ng + hfun(nx, ny))
                        end
                    end
                end
            end
            iter = iter + 1
            if iter % 3000 == 0 then Wait(0) end
        end
    end
    if not found then return nil end
    local cells, k = {}, goal
    while k do
        local ix, iy = (k - 1) % W, (k - 1) // W
        table.insert(cells, 1, { x = g.ox + (ix + 0.5) * NAV_CELL, y = g.oy + (iy + 0.5) * NAV_CELL })
        k = came[k]
    end
    -- pull the path tight: from each point jump to the farthest point that can still be walked to in a straight line
    local pts = { { x = sx, y = sy } }
    for i = 1, #cells do pts[#pts + 1] = cells[i] end
    local out, i = {}, 1
    while i < #pts do
        local j = #pts
        while j > i + 1 and not navLineFree(g, pts[i].x, pts[i].y, pts[j].x, pts[j].y) do j = j - 1 end
        out[#out + 1] = pts[j]
        i = j
    end
    return out
end

local function dummyWalk(me, x, y, carry)
    local p0 = GetEntityCoords(me.ped)
    local path = walkRoute(p0.x, p0.y, x, y)   -- the walkway the admin drew, if there is one ...
    if not path then path = navPath(p0.x, p0.y, x, y, me.ped) end   -- ... else the automatic grid path finder
    if not path or #path == 0 then path = { { x = x, y = y } } end   -- no route found: fall back to the old straight walk
    if carry and Bridge.LoadAnimDict(CARRY.dict) then
        TaskPlayAnim(me.ped, CARRY.dict, CARRY.clip, 4.0, -4.0, -1, 49, 0.0, false, false, false)
    end
    -- keep walking: the next point is taken as soon as the ped is near the current one (the ped never has to arrive and stop on it),
    -- and every leg is given the direction of the one after it so the ped doesn't turn on the spot at a point
    local ADV = 1.4
    local idx, issued, tick = 1, 0, 0
    local tMove, tIssue = GetGameTimer(), 0
    local function issue()
        local wp, nx = path[idx], path[idx + 1]
        local pp = GetEntityCoords(me.ped)
        local hdg
        if nx then hdg = GetHeadingFromVector_2d(nx.x - wp.x, nx.y - wp.y)
        else hdg = GetHeadingFromVector_2d(wp.x - pp.x, wp.y - pp.y) end
        TaskGoStraightToCoord(me.ped, wp.x, wp.y, me.z, 1.0, -1, hdg, 0.3)
        issued, tIssue = idx, GetGameTimer()
    end
    while true do
        if dummy ~= me or not DoesEntityExist(me.ped) then return false end
        local pp = GetEntityCoords(me.ped)
        local px, py = pp.x, pp.y
        if idx >= #path then
            local lw = path[#path]
            if (px - x) ^ 2 + (py - y) ^ 2 < 1.44 or (px - lw.x) ^ 2 + (py - lw.y) ^ 2 < 0.25 then return true end
        else
            while idx < #path and (px - path[idx].x) ^ 2 + (py - path[idx].y) ^ 2 < ADV * ADV do
                idx = idx + 1
                tMove = GetGameTimer()
            end
        end
        local now = GetGameTimer()
        if now - tMove > 12000 then   -- stuck: put it on the point it was heading for
            SetEntityCoords(me.ped, path[idx].x, path[idx].y, me.z, false, false, false, false)
            tMove = now
        end
        if issued ~= idx or (now - tIssue > 1000 and GetEntitySpeed(me.ped) < 0.3) then issue() end
        tick = tick + 1
        if carry and tick % 10 == 0 and not IsEntityPlayingAnim(me.ped, CARRY.dict, CARRY.clip, 3) then
            TaskPlayAnim(me.ped, CARRY.dict, CARRY.clip, 4.0, -4.0, -1, 49, 0.0, false, false, false)
        end
        Wait(50)
    end
end

removeDummy = function()
    local me = dummy
    dummy = nil
    if not me then return end
    if me.box and DoesEntityExist(me.box) then DeleteEntity(me.box) end
    if me.ped and DoesEntityExist(me.ped) then DeleteEntity(me.ped) end
end

function SpawnDummy()
    if dummy then return end
    if not inside then return notify('Go inside a recycling center first.', 'error') end
    if #areaList == 0 then return notify('There are no collection points yet.', 'error') end
    local hash = joaat(Config.DummyModel or 'a_m_y_business_01')
    RequestModel(hash)
    local t = GetGameTimer()
    while not HasModelLoaded(hash) and GetGameTimer() - t < 5000 do Wait(10) end
    if not HasModelLoaded(hash) then return notify('Could not load the test player model.', 'error') end
    -- spawn right in front of the clipboard guy (1.4 m ahead of where he faces), looking at him
    local cb = I.clipboard
    local hr = math.rad(cb.w)
    local sx, sy = cb.x - math.sin(hr) * 1.4, cb.y + math.cos(hr) * 1.4
    local ped = CreatePed(4, hash, sx, sy, cb.z, (cb.w + 180.0) % 360.0, false, false)
    SetModelAsNoLongerNeeded(hash)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanRagdoll(ped, false)
    SetPedFleeAttributes(ped, 0, false)
    local me = { ped = ped, z = cb.z, area = nil, last = nil }
    dummy = me
    notify('Test player added: it works the piles like a real player. Its current pile is outlined.', 'info', 5000)
    CreateThread(function()
        local clip = I.clipboard
        local okw, wy = call('kv-recycle:getWalkway')
        if okw then applyWalkway(wy) end
        while dummy == me and inside and DoesEntityExist(ped) do
            -- 1. get a pile and walk to it (the pile is outlined now, like a player's assigned pile)
            local a = dummyPickPile(me)
            if not a then break end
            me.area = a
            me.z = a.z
            if not dummyWalk(me, a.x, a.y, false) then break end
            -- 2. sort it
            local cid, pr = pileCrateId(a)
            if pr then TaskTurnPedToFaceCoord(ped, pr.x, pr.y, a.z, 800) Wait(900) end
            local an = Config.CollectAnim
            if an and an.dict and Bridge.LoadAnimDict(an.dict) then
                TaskPlayAnim(ped, an.dict, an.clip, 4.0, -4.0, -1, an.flag or 1, 0.0, false, false, false)
            else
                TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_GARDENER_PLANT', 0, true)
            end
            local until_ = GetGameTimer() + (tonumber(Config.CollectSeconds) or 10) * 1000
            while dummy == me and GetGameTimer() < until_ do Wait(250) end
            if dummy ~= me then break end
            -- 3. pick up the box: no pile is outlined while carrying (same as a real player)
            ClearPedTasks(ped)
            me.area = nil
            local bh = joaat(Config.BoxModel)
            RequestModel(bh)
            local bt = GetGameTimer()
            while not HasModelLoaded(bh) and GetGameTimer() - bt < 3000 do Wait(10) end
            me.box = CreateObject(bh, 0.0, 0.0, 0.0, false, false, false)
            AttachEntityToEntity(me.box, ped, GetPedBoneIndex(ped, 60309), 0.025, 0.08, 0.255, -145.0, 290.0, 0.0, true, true, false, true, 1, true)
            SetModelAsNoLongerNeeded(bh)
            me.z = clip.z
            if not dummyWalk(me, clip.x + 1.0, clip.y, true) then break end
            -- 4. hand it in
            ClearPedTasks(ped)
            if me.box and DoesEntityExist(me.box) then DeleteEntity(me.box) end
            me.box = nil
            Wait(2000)
        end
        if dummy == me then removeDummy() pushAdmin() end
    end)
end

RegisterCommand('recyclediag', function()
    local n = 0 for _ in pairs(propsById) do n = n + 1 end
    local a = areaIdx and areaById(areaIdx)
    local id = a and pileCrateId(a)
    print(('[kv-recycle diag] inside=%s stage=%s areaIdx=%s areaFound=%s areas=%d crateList=%d spawnedCrates=%d pileCrate=%s spawning=%s'):format(
        tostring(inside), tostring(stage), tostring(areaIdx), tostring(a ~= nil), #areaList, #crateList, n, tostring(id), tostring(spawning)))
end, false)

CreateThread(function()
    local tick = 0
    local lastKey, lastVer = nil, nil
    local pileId = nil   -- crate stack outlined for the assigned pile (nil = none found, the arrow is drawn instead)
    while true do
        local wait = 500
        if inside then
            wait = 250
            tick = tick + 1
            local ped = PlayerPedId()
            local pos = GetEntityCoords(ped)

            if not busy and #(pos - I.exit) > 150.0 then
                cleanupInside()   -- teleported / respawned away from the inside
            elseif not busy and stage ~= 'idle' and isDown() then
                closeAdmin()
                resetJob()
                clearProps()
                TriggerServerEvent('kv-recycle:leave')
                inside = nil
                hideRep()
            else
                -- outlined crates: the one selected in the editor, and the pile you were sent to (instead of an arrow).
                -- Updated only when the selection, the assigned pile or the props change.
                local pileArea = (stage == 'assigned' and areaIdx) and areaById(areaIdx) or nil
                local sel = adminOpen and selected or 0
                if simPile and simPile > #areaList then simPile = nil end
                local key = sel .. ':' .. tostring(pileArea and pileArea.id or 0) .. ':' .. (pileArea and (pileArea.x .. ',' .. pileArea.y) or '') .. (glowPreview and ':g' .. #areaList or '') .. ':s' .. tostring(simPile or 0) .. ':d' .. tostring(dummy and dummy.area and dummy.area.id or 0)
                if key ~= lastKey or propsVersion ~= lastVer then
                    lastKey, lastVer = key, propsVersion
                    local pr
                    pileId, pr = nil, nil
                    if pileArea then pileId, pr = pileCrateId(pileArea) end
                    -- walking up to the outlined crate must work: put the "Sort this pile" zone on the crate, not on the point
                    local want = pileId and vec3(pr.x, pr.y, pileArea.z) or nil
                    local have = pileArea and zoneAt[pileArea.id] or nil
                    if pileArea and ((want and not have) or (have and not want) or (want and have and #(want - have) > 0.01)) then
                        zoneAt[pileArea.id] = want
                        addPileZone(pileArea)
                    end
                    local previewIds = {}
                    if glowPreview then
                        for _, a in ipairs(areaList) do
                            local cid = pileCrateId(a)
                            if cid then previewIds[cid] = true end
                        end
                    end
                    if simPile and areaList[simPile] then
                        local cid = pileCrateId(areaList[simPile])
                        if cid then previewIds[cid] = true end
                    end
                    if dummy and dummy.area then   -- the test player's current pile
                        local cid = pileCrateId(dummy.area)
                        if cid then previewIds[cid] = true end
                    end
                    glowIds = previewIds
                    for id, pr in pairs(propsById) do
                        local on = (adminOpen and id == selected) or id == pileId or previewIds[id] == true
                        for _, o in ipairs(pr.objs or {}) do
                            if DoesEntityExist(o) then SetEntityDrawOutline(o, on and true or false) end
                        end
                    end
                end
                if glowPreview or simPile or (dummy and dummy.area) then   -- admin glow checks: outline colour + frame, redrawn every frame
                    wait = 0
                    outlineStyle()
                    -- TEST: "my glow" also draws the square box (Config.GlowTestBox) so you can compare it with the plain outline
                    -- players get ("other players' glow" never draws the box)
                    local boxDist = tonumber(Config.PileBoxDistance) or 7.0
                    if glowPreview and not simPile and Config.GlowTestBox and boxDist > 0 then
                        for id in pairs(glowIds) do
                            local prp = propsById[id]
                            if prp and #(pos - vec3(prp.x, prp.y, prp.base)) < boxDist then drawStackBox(prp) end
                        end
                    end
                end
                if adminOpen then   -- show where the collection points are while you edit them
                    wait = 0
                    if selected then outlineStyle() end
                    for _, a in ipairs(areaList) do
                        local on = a.id == selectedPoint
                        DrawMarker(2, a.x, a.y, a.z + 1.25, 0, 0, 0, 0, 0, 0, 0.45, 0.45, 0.45,
                            on and 70 or 232, on and 200 or 185, on and 255 or 35, 220, true, false, 2, true, nil, nil, false)
                    end
                end
                if stage == 'carrying' then   -- the box makes you walk (needs to be set every frame)
                    wait = 0
                    DisableControlAction(0, 21, true)    -- sprint
                    DisableControlAction(0, 22, true)    -- jump
                    DisableControlAction(0, 23, true)    -- enter vehicle
                    DisableControlAction(0, 24, true)
                    DisableControlAction(0, 25, true)
                    DisableControlAction(0, 140, true)
                    DisableControlAction(0, 141, true)
                    DisableControlAction(0, 142, true)
                    if tick % 20 == 0 and not IsEntityPlayingAnim(ped, CARRY.dict, CARRY.clip, 3) then
                        TaskPlayAnim(ped, CARRY.dict, CARRY.clip, 4.0, -4.0, -1, 49, 0.0, false, false, false)
                    end
                elseif stage == 'assigned' and areaIdx then
                    local a = areaById(areaIdx)
                    -- the crate stack of the pile is outlined (blue, like in the editor); the outline colour is set every frame
                    -- while you are close enough to see it. Only if no crate is found next to the point (e.g. crates turned off,
                    -- the boxes come from an MLO) the old arrow is drawn so the pile can still be found.
                    if a and #(pos - vec3(a.x, a.y, a.z)) < PILE_DRAW_DIST then
                        wait = 0
                        if not pileId and tick % 8 == 0 and next(propsById) then pileId = (pileCrateId(a)) end
                        if pileId then
                            outlineStyle()
                            local prp = propsById[pileId]
                            if prp then
                                for _, o in ipairs(prp.objs or {}) do
                                    if DoesEntityExist(o) then SetEntityDrawOutline(o, true) end
                                end
                                -- the native outline only renders where the silhouette meets the floor, so players get the glow box too
                                if Config.PileBoxForPlayers ~= false then
                                    local boxDist = tonumber(Config.PileBoxDistance) or 7.0
                                    if boxDist > 0 and #(pos - vec3(prp.x, prp.y, prp.base)) < boxDist then drawStackBox(prp) end
                                end
                            end
                        else
                            DrawMarker(2, a.x, a.y, a.z + 1.25, 0, 0, 0, 0, 0, 0, 0.45, 0.45, 0.45, 232, 185, 35, 220, true, false, 2, true, nil, nil, false)
                        end
                    end
                end
            end
        else
            lastKey, lastVer = nil, nil
            glowPreview, simPile = false, nil
        end
        Wait(wait)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    removeDummy()
    if adminOpen then SetNuiFocus(false, false) end
    dropBox()
    clearProps()
    hideRep()
    for _, d in ipairs(defs) do
        if d.ped and DoesEntityExist(d.ped) then DeleteEntity(d.ped) end
    end
end)

if Config.Debug then
    RegisterCommand('recyclepos', function()
        local p, h = GetEntityCoords(PlayerPedId()), GetEntityHeading(PlayerPedId())
        local s = ('vec4(%.2f, %.2f, %.2f, %.2f)'):format(p.x, p.y, p.z, h)
        print('[kv-recycle] ' .. s)
        TriggerEvent('chat:addMessage', { args = { 'kv-recycle', s } })
    end, false)
end
