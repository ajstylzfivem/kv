local KV = exports['kv-core']:GetCoreObject()

local points, state = {}, {}
local zoneIds = {}
local doorHashes = {}      -- [hash] = true (what we registered, so it can be removed again)
local swapped = {}         -- ['loc:i'] = { { from, to, x, y, z } } active model swaps
local busy = false
local gameDone, gameResult = false, nil

local function notify(text, kind) KV.Functions.Notify(text, kind or 'info', 4500) end

local function loadDict(d)
    if HasAnimDictLoaded(d) then return true end
    RequestAnimDict(d)
    local t = GetGameTimer() + 3000
    while not HasAnimDictLoaded(d) and GetGameTimer() < t do Wait(10) end
    return HasAnimDictLoaded(d)
end
local function loadModel(m)
    if HasModelLoaded(m) then return true end
    RequestModel(m)
    local t = GetGameTimer() + 3000
    while not HasModelLoaded(m) and GetGameTimer() < t do Wait(10) end
    return HasModelLoaded(m)
end

-- ---------------------------------------------------------------------------------------------
-- Doors (locked until hacked)
-- ---------------------------------------------------------------------------------------------
-- The doors are NOT removed when this script stops (a removed door is an unlocked door). They are left registered and LOCKED, and the
-- list of their hashes is kept (resource KVP) so the next start can clear out any door that is no longer in the config before it
-- registers the current ones. So a script / server restart never leaves a door open.
local KVP_DOORS = 'doorhashes'
local function saveDoorHashes()
    local list = {}
    for hash in pairs(doorHashes) do list[#list + 1] = hash end
    SetResourceKvp(KVP_DOORS, json.encode(list))
end

local function lockAllDoors()
    for hash in pairs(doorHashes) do
        pcall(DoorSystemSetDoorState, hash, 1, false, true)
        pcall(DoorSystemSetOpenRatio, hash, 0.0, false, true)
    end
end

local function applyDoors(rebuild)
    if rebuild then
        local old = {}
        for hash in pairs(doorHashes) do old[hash] = true end
        local okk, list = pcall(json.decode, GetResourceKvpString(KVP_DOORS) or '[]')   -- doors left behind by the last run
        for _, hash in ipairs(okk and type(list) == 'table' and list or {}) do old[hash] = true end
        for hash in pairs(old) do pcall(RemoveDoorFromSystem, hash) end
        doorHashes = {}
    end
    local added = false
    for loc, p in pairs(points) do
        local s = state[loc] or {}
        for _, kind in ipairs({ 'frontDoors', 'backDoors' }) do
            local unlocked = (kind == 'frontDoors' and s.front) or (kind == 'backDoors' and s.back)
            for i, d in ipairs(p[kind] or {}) do
                local leaves = { { d, '' } }
                if d.pair then leaves[2] = { d.pair, 'p' } end      -- double door: both leaves share one lock
                for _, leaf in ipairs(leaves) do
                    local dd = leaf[1]
                    local hash = joaat(('kv_vang_%s_%s_%d%s'):format(loc, kind, i, leaf[2]))
                    if not doorHashes[hash] then AddDoorToSystem(hash, dd.model, dd.x + 0.0, dd.y + 0.0, dd.z + 0.0, false, false, false); added = true end
                    DoorSystemSetDoorState(hash, unlocked and 0 or 1, false, true)
                    if not unlocked then pcall(DoorSystemSetOpenRatio, hash, 0.0, false, true) end
                    doorHashes[hash] = true
                end
            end
        end
    end
    if added or rebuild then saveDoorHashes() end
end

-- ---------------------------------------------------------------------------------------------
-- Smashed cases: swap the intact case for its broken version
-- ---------------------------------------------------------------------------------------------
-- Break / restore the look of one case. Two things happen:
--   1. vanilla cases (Gigz stores): the intact prop is swapped for its broken version (Config.CabModels)
--   2. custom glass models (Falon store, Config.GlassModels): the glass piece next to the case is hidden
local glassHidden = {}   -- ['loc:i'] = { hides = { {x,y,z,r,hash} }, ents = { entity } }

local function breakGlass(key, g)
    if swapped[key] or glassHidden[key] then return end
    swapped[key] = {}
    for _, name in ipairs(Config.CabModels) do
        local from, to = joaat(name), joaat(name .. '_end')
        if IsModelInCdimage(to) then
            pcall(CreateModelSwap, g.x + 0.0, g.y + 0.0, g.z + 0.0, Config.CabSwapRadius, from, to, true)
            swapped[key][#swapped[key] + 1] = { from, to, g.x, g.y, g.z }
        end
    end
    local h = { hides = {}, ents = {} }
    local r = Config.GlassHideRadius or 2.5
    for _, name in ipairs(Config.GlassModels or {}) do
        local hash = joaat(name)
        if IsModelInCdimage(hash) then
            -- if the glass is a real object, hide just the closest one; otherwise hide the map piece around the case
            local e = GetClosestObjectOfType(g.x + 0.0, g.y + 0.0, g.z + 0.0, r, hash, false, false, false)
            if e and e ~= 0 and DoesEntityExist(e) then
                SetEntityVisible(e, false, false)
                SetEntityCollision(e, false, false)
                h.ents[#h.ents + 1] = e
            end
            pcall(CreateModelHide, g.x + 0.0, g.y + 0.0, g.z + 0.0, r, hash, true)
            h.hides[#h.hides + 1] = { g.x + 0.0, g.y + 0.0, g.z + 0.0, r, hash }
        end
    end
    glassHidden[key] = h
end

local function restoreGlass(key)
    if swapped[key] then
        for _, w in ipairs(swapped[key]) do pcall(RemoveModelSwap, w[3] + 0.0, w[4] + 0.0, w[5] + 0.0, Config.CabSwapRadius, w[1], w[2], true) end
        swapped[key] = nil
    end
    local h = glassHidden[key]
    if h then
        for _, e in ipairs(h.ents) do
            if DoesEntityExist(e) then SetEntityVisible(e, true, false); SetEntityCollision(e, true, true) end
        end
        for _, v in ipairs(h.hides) do pcall(RemoveModelHide, v[1], v[2], v[3], v[4], v[5], false) end
        glassHidden[key] = nil
    end
end

local function applyGlass()
    for loc, p in pairs(points) do
        local s = state[loc] or {}
        for i, g in ipairs(p.glass or {}) do
            local key = loc .. ':' .. i
            local broken = s.glass and s.glass[i] or s.glass and s.glass[tostring(i)]
            if broken then breakGlass(key, g)
            elseif not broken and not busy then restoreGlass(key) end
        end
    end
end

-- ---------------------------------------------------------------------------------------------
-- Animations + props
-- ---------------------------------------------------------------------------------------------
local prop
local function dropProp()
    if prop and DoesEntityExist(prop) then DeleteEntity(prop) end
    prop = nil
end
local function holdProp(model, bone, pos, rot)
    dropProp()
    local m = joaat(model)
    if not loadModel(m) then return end
    local ped = PlayerPedId()
    local c = GetEntityCoords(ped)
    prop = CreateObject(m, c.x, c.y, c.z + 0.2, true, true, false)
    AttachEntityToEntity(prop, ped, GetPedBoneIndex(ped, bone), pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, true, true, false, true, 1, true)
    SetModelAsNoLongerNeeded(m)
end

local function stopAnims()
    ClearPedTasks(PlayerPedId())
    dropProp()
end

-- ---------------------------------------------------------------------------------------------
-- The side-panel game (NUI)
-- ---------------------------------------------------------------------------------------------
local function runGame(msg)
    gameDone, gameResult = false, nil
    SetNuiFocus(true, true)
    SendNUIMessage(msg)
    while not gameDone do Wait(100) end
    SetNuiFocus(false, false)
    return gameResult or { success = false }
end

RegisterNUICallback('done', function(data, cb)
    gameResult = { success = data and data.success == true, broke = data and data.broke == true }
    gameDone = true
    cb('ok')
end)

local drillHeld = false
RegisterNUICallback('drill', function(data, cb)
    drillHeld = data and data.held == true
    cb('ok')
end)

-- ---------------------------------------------------------------------------------------------
-- Actions
-- ---------------------------------------------------------------------------------------------
local function begin(loc, action, index, cb)
    if busy then return end
    busy = true
    KV.Functions.TriggerCallback('kv-vangelico:begin', function(res)
        if not res or not res.ok then
            busy = false
            return notify(res and res.error or 'You cannot do that right now.', 'error')
        end
        CreateThread(function()
            local ok, err = pcall(cb, res)
            if not ok then
                print('^1[kv-vangelico] ' .. tostring(err))
                KV.Functions.TriggerCallback('kv-vangelico:finish', function() end, { success = false })
            end
            stopAnims()
            busy = false
        end)
    end, { loc = loc, action = action, index = index })
end

local function finish(success, extra)
    local done = false
    local data = { success = success }
    for k, v in pairs(extra or {}) do data[k] = v end
    KV.Functions.TriggerCallback('kv-vangelico:finish', function() done = true end, data)
    local t = GetGameTimer() + 4000
    while not done and GetGameTimer() < t do Wait(20) end
end

local function hack(loc, which)
    begin(loc, which, 1, function(res)
        local ped = PlayerPedId()
        if loadDict('amb@code_human_in_bus_passenger_idles@female@tablet@base') then
            TaskPlayAnim(ped, 'amb@code_human_in_bus_passenger_idles@female@tablet@base', 'base', 3.0, 3.0, -1, 49, 0, false, false, false)
        end
        holdProp('prop_cs_tablet', 28422, vec3(0.0, -0.03, 0.0), vec3(20.0, -90.0, 0.0))
        local r = runGame({
            action = 'hack', cfg = res.hack,
            title = which == 'front' and 'FRONT DOOR PANEL' or 'BACK DOOR CONTROL',
            sub = which == 'front' and 'Break the lock to get inside' or 'Unlock the vault corridor',
        })
        stopAnims()
        if r.success then notify('Access granted.', 'success') else notify('The hack failed.', 'error') end
        finish(r.success)
    end)
end

-- Grabbing the jewelry: looping grab animation + NUI progress bar. Returns true if it ran to the end.
local function grabAnimation(p, seconds, opts)
    opts = opts or {}
    local ped = PlayerPedId()
    ClearPedTasks(ped)

    local dict, anim = opts.dict or 'anim@heists@ornate_bank@grab_cash', opts.anim or 'grab'
    local hasAnim = loadDict(dict)
    if not hasAnim then
        dict, anim = 'oddjobs@shop_robbery@rob_till', 'loop'
        hasAnim = loadDict(dict)
    end

    local total = math.floor(seconds * 1000)
    local startAt = GetGameTimer()
    local startPos = GetEntityCoords(ped)
    local ok = true
    SendNUIMessage({ action = 'progress', show = true, ms = total, label = opts.label or (Config.Grab and Config.Grab.Label) or 'GRABBING JEWELRY', theme = opts.theme or 'glass' })

    while GetGameTimer() - startAt < total do
        ped = PlayerPedId()
        if hasAnim and not IsEntityPlayingAnim(ped, dict, anim, 3) then
            TaskPlayAnim(ped, dict, anim, 4.0, -4.0, -1, 1, 0, false, false, false)
        end
        -- keep the player at the case, no running off with the grab
        DisableControlAction(0, 21, true)   -- sprint
        DisableControlAction(0, 22, true)   -- jump
        DisableControlAction(0, 23, true)   -- enter vehicle
        DisableControlAction(0, 24, true)   -- attack
        DisableControlAction(0, 25, true)   -- aim
        DisableControlAction(0, 140, true)
        DisableControlAction(0, 141, true)
        DisableControlAction(0, 142, true)
        if IsEntityDead(ped) then ok = false; break end
        if #(GetEntityCoords(ped) - startPos) > 2.0 then
            notify('You moved away from the case.', 'error')
            ok = false; break
        end
        if IsControlJustPressed(0, 73) then   -- X to abort
            notify('You stopped grabbing.', 'info')
            ok = false; break
        end
        Wait(0)
    end

    SendNUIMessage({ action = 'progress', show = false })
    ClearPedTasks(PlayerPedId())
    dropProp()
    return ok
end

local function smash(loc, index, p, action)
    action = action or 'glass'
    local big = Config.Locations[loc] and Config.Locations[loc].big
    local ped = PlayerPedId()
    if Config.Smash.NeedWeapon and GetSelectedPedWeapon(ped) == joaat('WEAPON_UNARMED') then
        return notify('You need a weapon in your hands to smash the glass.', 'error')
    end
    begin(loc, action, index, function(res)
        local ped2 = PlayerPedId()
        TaskTurnPedToFaceCoord(ped2, p.x, p.y, p.z, 700)
        Wait(700)
        local dict = 'missheist_jewel'
        if loadDict(dict) then TaskPlayAnim(ped2, dict, 'smash_case_necklace', 8.0, -8.0, math.floor(Config.Smash.Seconds * 1000), 0, 0, false, false, false) end
        Wait(1400)
        RequestNamedPtfxAsset('scr_jewelheist')
        local t = GetGameTimer() + 1500
        while not HasNamedPtfxAssetLoaded('scr_jewelheist') and GetGameTimer() < t do Wait(10) end
        if HasNamedPtfxAssetLoaded('scr_jewelheist') then
            UseParticleFxAssetNextCall('scr_jewelheist')
            StartParticleFxNonLoopedAtCoord('scr_jewel_cab_smash', p.x, p.y, p.z + 0.1, 0.0, 0.0, 0.0, big and 1.6 or 1.0, false, false, false)
        end
        PlaySoundFromCoord(-1, 'Glass_Smash', p.x, p.y, p.z, 0, false, 0, false)
        if big and Config.Big and Config.Big.Shake then ShakeGameplayCam('SMALL_EXPLOSION_SHAKE', 0.07) end
        if action == 'glass' then breakGlass(loc .. ':' .. index, p) end   -- the glass breaks right now, not 30 seconds later
        if IsEntityDead(ped2) then return finish(false) end

        -- grabbing phase: hands in the case + progress bar
        local cfg = action == 'shelf' and Config.Shelf or Config.Grab
        local grabbed = grabAnimation(p, (cfg and cfg.Seconds) or 30, { label = cfg and cfg.Label, theme = big and 'gold' or 'glass' })
        finish(grabbed)
        if not grabbed and action == 'glass' then restoreGlass(loc .. ':' .. index) end   -- cancelled: the case is still unrobbed
    end)
end

-- Cash register: empty the till (progress bar, no weapon needed)
local function emptyTill(loc, index, p)
    begin(loc, 'till', index, function(res)
        local ped = PlayerPedId()
        TaskTurnPedToFaceCoord(ped, p.x, p.y, p.z, 600)
        Wait(600)
        local ok = grabAnimation(p, (Config.Till and Config.Till.Seconds) or 14,
            { label = Config.Till and Config.Till.Label, theme = 'cash', dict = 'oddjobs@shop_robbery@rob_till', anim = 'loop' })
        finish(ok)
    end)
end

-- Glass cutter: quiet cut with a progress bar (needs the item, checked by the server)
local function cutGlass(loc, p)
    begin(loc, 'diamond', 1, function(res)
        local ped = PlayerPedId()
        local seconds = (res.cut and res.cut.Seconds) or (Config.GlassCutter and Config.GlassCutter.Seconds) or 25
        local label = (Config.GlassCutter and Config.GlassCutter.Label) or 'CUTTING GLASS'
        TaskTurnPedToFaceCoord(ped, p.x, p.y, p.z, 600)
        Wait(600)
        local dict, anim = 'mini@repair', 'fixing_a_ped'
        local hasAnim = loadDict(dict)
        local total = math.floor(seconds * 1000)
        local startAt, startPos, ok = GetGameTimer(), GetEntityCoords(ped), true
        SendNUIMessage({ action = 'progress', show = true, ms = total, label = label })
        while GetGameTimer() - startAt < total do
            ped = PlayerPedId()
            if hasAnim and not IsEntityPlayingAnim(ped, dict, anim, 3) then
                TaskPlayAnim(ped, dict, anim, 4.0, -4.0, -1, 1, 0, false, false, false)
            end
            for _, c in ipairs({ 21, 22, 23, 24, 25, 140, 141, 142 }) do DisableControlAction(0, c, true) end
            if IsEntityDead(ped) then ok = false; break end
            if #(GetEntityCoords(ped) - startPos) > 1.5 then notify('You moved away from the glass.', 'error'); ok = false; break end
            if IsControlJustPressed(0, 73) then notify('You stopped cutting.', 'info'); ok = false; break end
            Wait(0)
        end
        SendNUIMessage({ action = 'progress', show = false })
        ClearPedTasks(PlayerPedId())
        if ok then
            RequestNamedPtfxAsset('scr_jewelheist')
            local t = GetGameTimer() + 1500
            while not HasNamedPtfxAssetLoaded('scr_jewelheist') and GetGameTimer() < t do Wait(10) end
            if HasNamedPtfxAssetLoaded('scr_jewelheist') then
                UseParticleFxAssetNextCall('scr_jewelheist')
                StartParticleFxNonLoopedAtCoord('scr_jewel_cab_smash', p.x, p.y, p.z + 0.5, 0.0, 0.0, 0.0, 0.6, false, false, false)
            end
        end
        finish(ok)
    end)
end

local function drill(loc)
    begin(loc, 'safe', 1, function(res)
        local ped = PlayerPedId()
        local dict = 'anim_heist@hs3f@ig9_vault_drill@drill@'
        local hasAnim = loadDict(dict)
        holdProp('hei_prop_heist_drill', 28422, vec3(0.0, 0.0, 0.0), vec3(0.0, 0.0, 0.0))
        drillHeld = false
        local playing = false
        local stop = false
        CreateThread(function()
            while not stop do
                if hasAnim then
                    local want = drillHeld and 'drill_straight_start' or 'drill_straight_idle'
                    if playing ~= want then
                        TaskPlayAnim(ped, dict, want, 3.0, 3.0, -1, 1, 0, false, false, false)
                        playing = want
                    end
                end
                Wait(100)
            end
        end)
        local r = runGame({ action = 'drill', cfg = res.drill, title = 'VAULT SAFE', sub = 'Hold to drill. Let go to cool the bit.' })
        stop = true
        stopAnims()
        if r.success then notify('The safe is open.', 'success') elseif r.broke then notify('The drill bit snapped.', 'error') end
        finish(r.success, { broke = r.broke })
    end)
end

-- ---------------------------------------------------------------------------------------------
-- Prompts (kv-notify zones)
-- ---------------------------------------------------------------------------------------------
local function clearZones()
    for _, id in ipairs(zoneIds) do pcall(function() exports['kv-notify']:RemoveZone(id) end) end
    zoneIds = {}
end

local function addZone(id, p, text, canShow, onSelect)
    exports['kv-notify']:AddZone(id, {
        coords = vec3(p.x, p.y, p.z), radius = Config.InteractRadius, text = text, style = 'alertmenu',
        canShow = function() return not busy and canShow() end,
        onSelect = onSelect,
    })
    zoneIds[#zoneIds + 1] = id
end

local function registerZones()
    clearZones()
    if GetResourceState('kv-notify') ~= 'started' then return end
    for loc, p in pairs(points) do
        local function S() return state[loc] or {} end
        if p.hackFront then
            addZone('kv-vang:front:' .. loc, p.hackFront, 'Hack the door panel', function() return not S().front end, function() hack(loc, 'front') end)
        end
        for i, g in ipairs(p.glass or {}) do
            addZone(('kv-vang:glass:%s:%d'):format(loc, i), g, 'Smash the glass', function()
                local s = S()
                return s.front and not s.cooldown and not (s.glass and (s.glass[i] or s.glass[tostring(i)]))
            end, function() smash(loc, i, g) end)
        end
        for i, g in ipairs(p.shelf or {}) do
            addZone(('kv-vang:shelf:%s:%d'):format(loc, i), g, 'Smash the necklace display', function()
                local s = S()
                return s.front and not s.cooldown and not (s.shelf and (s.shelf[i] or s.shelf[tostring(i)]))
            end, function() smash(loc, i, g, 'shelf') end)
        end
        for i, g in ipairs(p.till or {}) do
            addZone(('kv-vang:till:%s:%d'):format(loc, i), g, 'Empty the register', function()
                local s = S()
                return s.front and not s.cooldown and not (s.till and (s.till[i] or s.till[tostring(i)]))
            end, function() emptyTill(loc, i, g) end)
        end
        if p.hackBack then
            addZone('kv-vang:back:' .. loc, p.hackBack, 'Hack the back door panel', function() return S().front and not S().back and not S().cooldown end, function() hack(loc, 'back') end)
        end
        if p.diamond then
            addZone('kv-vang:diamond:' .. loc, p.diamond, 'Cut the glass', function() return S().front and not S().diamond and not S().cooldown end, function() cutGlass(loc, p.diamond) end)
        end
        if p.safe then
            addZone('kv-vang:safe:' .. loc, p.safe, 'Drill the safe', function() return S().back and not S().safe and not S().cooldown end, function() drill(loc) end)
        end
    end
end

local defaultCenters = {}
for loc, L in pairs(Config.Locations) do defaultCenters[loc] = L.center end

RegisterNetEvent('kv-vangelico:client:points', function(pts, st)
    points, state = pts or {}, st or {}
    for loc, L in pairs(Config.Locations) do   -- stores moved in game
        local c = points[loc] and points[loc].center
        L.center = c and vec3(c.x + 0.0, c.y + 0.0, c.z + 0.0) or defaultCenters[loc]
    end
    registerZones()
    applyDoors(true)
    applyGlass()
end)

RegisterNetEvent('kv-vangelico:client:state', function(st)
    state = st or {}
    applyDoors()
    applyGlass()
end)

AddEventHandler('onResourceStart', function(res)
    if res == 'kv-notify' then Wait(500); registerZones() end
end)

-- ---------------------------------------------------------------------------------------------
-- Alarm + police alert
-- ---------------------------------------------------------------------------------------------
RegisterNetEvent('kv-vangelico:client:alarm', function(center, seconds)
    if #(GetEntityCoords(PlayerPedId()) - vec3(center.x, center.y, center.z)) > 250.0 then return end
    local name = 'JEWEL_STORE_HEIST_ALARMS'
    local t = GetGameTimer() + 2000
    while not PrepareAlarm(name) and GetGameTimer() < t do Wait(50) end
    StartAlarm(name, true)
    Wait(seconds * 1000)
    StopAlarm(name, true)
end)

RegisterNetEvent('kv-vangelico:client:haul', function(title, items, total)
    SendNUIMessage({ action = 'haul', title = title, items = items, total = total })
end)
RegisterNetEvent('kv-vangelico:client:banner', function(top, main)
    SendNUIMessage({ action = 'banner', top = top, main = main })
end)

RegisterNetEvent('kv-vangelico:client:alert', function(center, text)
    notify(text, 'error')
    local b = AddBlipForCoord(center.x, center.y, center.z)
    SetBlipSprite(b, 161)
    SetBlipColour(b, 1)
    SetBlipScale(b, 1.2)
    SetBlipFlashes(b, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString('Jewelry store alarm')
    EndTextCommandSetBlipName(b)
    SetTimeout(60000, function() RemoveBlip(b) end)
end)

-- ---------------------------------------------------------------------------------------------
-- Setup commands (admin only, the server checks)
-- ---------------------------------------------------------------------------------------------
local function whichStore()
    local c = GetEntityCoords(PlayerPedId())
    local best, bd
    for _, loc in ipairs(Config.LocationOrder) do
        local L = Config.Locations[loc]
        local d = #(c - L.center)
        if not bd or d < bd then best, bd = loc, d end
    end
    return best, bd
end

local function lookAt()
    local cam = GetGameplayCamCoord()
    local rot = GetGameplayCamRot(2)
    local z, x = math.rad(rot.z), math.rad(rot.x)
    local dir = vec3(-math.sin(z) * math.abs(math.cos(x)), math.cos(z) * math.abs(math.cos(x)), math.sin(x))
    local to = cam + dir * 6.0
    local ray = StartShapeTestRay(cam.x, cam.y, cam.z, to.x, to.y, to.z, 16, PlayerPedId(), 7)   -- 16 = objects
    local _, hit, hitCoords, _, entity = GetShapeTestResult(ray)
    if hit == 1 and entity and entity ~= 0 and DoesEntityExist(entity) then return entity, hitCoords end
    return nil, nil
end

-- ---------------------------------------------------------------------------------------------
-- Admin setup menu (/vhmenu) + weapon registration mode
--   The menu lists every store on its own. "Register with weapon" closes the menu: aim a weapon at a door or a case and click.
-- ---------------------------------------------------------------------------------------------
local adminOpen, adminLoc = false, nil
local adminShown = false   -- the menu page confirms it rendered; if it never does, focus is released so nobody gets stuck
local setup = nil          -- { loc, kind } while the weapon registration mode is on
local outlined = {}         -- [entity] = true, everything currently outlined

local KIND_INFO = {
    frontDoor = { label = 'Front door', plural = 'Front doors', list = 'frontDoors', what = 'door', other = 'backDoors',  otherLabel = 'back door' },
    backDoor  = { label = 'Back door',  plural = 'Back doors',  list = 'backDoors',  what = 'door', other = 'frontDoors', otherLabel = 'front door' },
    glass     = { label = 'Glass case', plural = 'Glass cases', list = 'glass',      what = 'case' },
}
local PANEL_KINDS = { center = true, hackFront = true, hackBack = true, safe = true, diamond = true }

local function norm(h) return h & 0xFFFFFFFF end
local CabSet = {}
for _, n in ipairs(Config.CabModels) do CabSet[norm(joaat(n))] = true end

local function text3d(x, y, z, text, r, g, b)
    SetDrawOrigin(x, y, z, 0)
    SetTextScale(0.0, 0.32)
    SetTextFont(4)
    SetTextProportional(true)
    SetTextColour(r, g, b, 235)
    SetTextOutline()
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.0, 0.0)
    ClearDrawOrigin()
end

-- a ray from the middle of the screen (where the weapon crosshair is)
local function aimRay()
    local cam = GetFinalRenderedCamCoord()
    local rot = GetFinalRenderedCamRot(2)
    local z, x = math.rad(rot.z), math.rad(rot.x)
    local dir = vec3(-math.sin(z) * math.abs(math.cos(x)), math.cos(z) * math.abs(math.cos(x)), math.sin(x))
    local to = cam + dir * (Config.Setup and Config.Setup.Distance or 25.0)
    local ray = StartExpensiveSynchronousShapeTestLosProbe(cam.x, cam.y, cam.z, to.x, to.y, to.z, -1, PlayerPedId(), 0)
    local _, hit, coords, _, entity = GetShapeTestResult(ray)
    if hit == 1 then return entity, coords end
    return nil, nil
end

-- the ray can return handles of world geometry that GetEntityModel crashes on, so only real objects are ever asked for a model
local function safeType(ent)
    if not ent or ent == 0 then return nil end
    local ok, t = pcall(function()
        if not DoesEntityExist(ent) then return nil end
        return GetEntityType(ent)
    end)
    return ok and t or nil
end

local function safeModel(ent)
    if safeType(ent) ~= 3 then return nil end        -- 3 = object
    local ok, m = pcall(GetEntityModel, ent)
    if ok and m and m ~= 0 then return m end
    return nil
end

-- is this a door? (thin, door sized, not a whole building)
local function doorLike(ent)
    local model = safeModel(ent)
    if not model then return false end
    local mn, mx = GetModelDimensions(model)
    local sx, sy, sz = mx.x - mn.x, mx.y - mn.y, mx.z - mn.z
    local maxW = Config.Setup and Config.Setup.DoorMaxWidth or 6.0
    return math.min(sx, sy) <= 0.7 and math.max(sx, sy) <= maxW and sz >= 1.2 and sz <= 5.0
end

-- last resort for doors that are not door-shaped (thick vault / security doors, odd MLO props): any small object
local function looseDoor(ent)
    local model = safeModel(ent)
    if not model then return false end
    local mn, mx = GetModelDimensions(model)
    return math.max(mx.x - mn.x, mx.y - mn.y) <= 8.0 and (mx.z - mn.z) <= 6.0 and (mx.z - mn.z) >= 0.5
end

-- shown in the HUD when nothing usable is under the crosshair, so it is clear what was hit
local function describe(ent)
    local m = safeModel(ent)
    if not m then return 'nothing usable (the ray hit the world, not an object)' end
    local mn, mx = GetModelDimensions(m)
    return ('model %s, size %.1f x %.1f x %.1f'):format(tostring(m), mx.x - mn.x, mx.y - mn.y, mx.z - mn.z)
end

-- the door being aimed at, or the closest door next to where the ray landed (a frame or the wall can be hit first)
local function doorTarget(ent, hit)
    if doorLike(ent) then return ent end
    if not hit then return nil end
    local best, bd
    for _, o in ipairs(GetGamePool('CObject')) do
        if DoesEntityExist(o) then
            local d = #(GetEntityCoords(o) - hit)
            if d < 1.6 and (not bd or d < bd) and doorLike(o) then best, bd = o, d end
        end
    end
    return best
end

local function sameDoor(d, model, c)
    return norm(d.model) == norm(model) and math.abs(d.x - c.x) < 0.1 and math.abs(d.y - c.y) < 0.1 and math.abs(d.z - c.z) < 0.1
end

local function findDoor(list, model, c)
    for i, d in ipairs(list or {}) do
        if sameDoor(d, model, c) or (d.pair and sameDoor(d.pair, model, c)) then return i end
    end
end

-- the live door object for a saved door entry
local function entityAt(d)
    local e = GetClosestObjectOfType(d.x + 0.0, d.y + 0.0, d.z + 0.0, 1.0, d.model, false, false, false)
    return (e and e ~= 0) and e or nil
end

-- the other leaf of a double door: the closest free door-like object next to the aimed one (same model preferred)
local function partnerDoor(door, c, P)
    local model, best, bs = GetEntityModel(door), nil, nil
    for _, o in ipairs(GetGamePool('CObject')) do
        if o ~= door and DoesEntityExist(o) then
            local oc = GetEntityCoords(o)
            local d = #(oc - c)
            if d <= 4.0 and math.abs(oc.z - c.z) < 1.0 and doorLike(o) then
                local om = GetEntityModel(o)
                if not findDoor(P.frontDoors, om, oc) and not findDoor(P.backDoors, om, oc) then
                    local score = d + (norm(om) == norm(model) and 0.0 or 0.75)
                    if not bs or score < bs then best, bs = o, score end
                end
            end
        end
    end
    return best
end

local function findGlass(list, p)
    for i, g in ipairs(list or {}) do
        if math.abs(g.x - p.x) < 0.5 and math.abs(g.y - p.y) < 0.5 and math.abs(g.z - p.z) < 0.7 then return i end
    end
end

-- what the crosshair is on, and what a click would do
local function resolveTarget(loc, info, P, ent, hit, dbl, cache)
    local L, list = Config.Locations[loc], P[info.list] or {}
    local far = 'That is too far from this store.'
    if info.what == 'door' then
        local door = doorTarget(ent, hit)
        local loose = false
        if not door and looseDoor(ent) then door, loose = ent, true end
        if not door then return { state = 'idle', text = 'No door found. Aiming at: ' .. describe(ent) } end
        local c, model = GetEntityCoords(door), GetEntityModel(door)
        if Config.Setup.RestrictToStore and #(c - L.center) > L.radius + 25.0 then return { state = 'warn', ent = door, text = far } end
        local i = findDoor(list, model, c)
        if i then
            local d = list[i]
            local ents = {}
            local e1, e2 = entityAt(d), d.pair and entityAt(d.pair) or nil
            if e1 then ents[#ents + 1] = e1 end
            if e2 then ents[#ents + 1] = e2 end
            if #ents == 0 then ents[1] = door end
            return { ok = true, ent = door, ents = ents, idx = i, state = 'registered',
                text = ('%s #%d%s is locked. Click to remove it.'):format(info.label, i, d.pair and ' (double door)' or '') }
        end
        local oi = findDoor(P[info.other], model, c)
        if oi then return { state = 'warn', ent = door, text = ('That door is already %s #%d.'):format(info.otherLabel, oi) } end
        if dbl then
            if cache.door ~= door then cache.door, cache.mate = door, partnerDoor(door, c, P) end
            local mate = cache.mate
            if not mate or not DoesEntityExist(mate) then
                return { state = 'warn', ent = door, text = 'Double door: no second door found next to this one.' }
            end
            local mc = GetEntityCoords(mate)
            return { ok = true, ent = door, ents = { door, mate }, state = 'new', text = 'Click to lock BOTH doors together.',
                data = { model = model, x = c.x, y = c.y, z = c.z, pair = { model = GetEntityModel(mate), x = mc.x, y = mc.y, z = mc.z } } }
        end
        return { ok = true, ent = door, state = 'new', text = loose and 'Not shaped like a normal door. Click to lock it anyway.' or 'Click to lock this door.',
            data = { model = model, x = c.x, y = c.y, z = c.z } }
    end

    -- glass case: snap to the case prop when it is one, otherwise use the spot the ray hit
    local pt, e
    local em, et = safeModel(ent), safeType(ent)
    if em and CabSet[norm(em)] then
        e, pt = ent, GetEntityCoords(ent)
    elseif hit and et ~= 1 and et ~= 2 then
        pt = hit
    end
    if not pt then return { state = 'idle', text = 'No case in sight. Aim at the glass.' } end
    if Config.Setup.RestrictToStore and #(pt - L.center) > L.radius + 25.0 then return { state = 'warn', text = far } end
    local i = findGlass(list, pt)
    if i then return { ok = true, ent = e, idx = i, at = pt, state = 'registered', text = ('Case #%d is registered. Click to remove it.'):format(i) } end
    return { ok = true, ent = e, at = pt, state = 'new', text = 'Click to register this case.', data = { x = pt.x, y = pt.y, z = pt.z } }
end

local function drawSetupPoints(P, pc, kind)
    local function pt(p, r, g, b, label, dim, high)
        if not p then return end
        local d = #(pc - vec3(p.x, p.y, p.z))
        if d > 35.0 then return end
        local zo = high and 1.0 or 0.25
        DrawMarker(28, p.x, p.y, p.z + zo, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.14, 0.14, 0.14, r, g, b, dim and 90 or 200, false, false, 2, false, nil, nil, false)
        if d < 12.0 then text3d(p.x, p.y, p.z + zo + 0.22, label, r, g, b) end
    end
    for i, g in ipairs(P.glass or {}) do pt(g, 61, 220, 151, 'CASE ' .. i, kind ~= 'glass') end
    for i, d in ipairs(P.frontDoors or {}) do
        pt(d, 90, 170, 255, 'FRONT DOOR ' .. i .. (d.pair and ' (1/2)' or ''), kind ~= 'frontDoor', true)
        if d.pair then pt(d.pair, 90, 170, 255, 'FRONT DOOR ' .. i .. ' (2/2)', kind ~= 'frontDoor', true) end
    end
    for i, d in ipairs(P.backDoors or {}) do
        pt(d, 255, 170, 60, 'BACK DOOR ' .. i .. (d.pair and ' (1/2)' or ''), kind ~= 'backDoor', true)
        if d.pair then pt(d.pair, 255, 170, 60, 'BACK DOOR ' .. i .. ' (2/2)', kind ~= 'backDoor', true) end
    end
    pt(P.hackFront, 255, 255, 255, 'FRONT PANEL', true)
    pt(P.hackBack, 255, 255, 255, 'BACK PANEL', true)
    pt(P.safe, 255, 255, 255, 'SAFE', true)
    pt(P.diamond, 255, 150, 210, 'GLASS CUTTER', true)
    for i, g in ipairs(P.shelf or {}) do pt(g, 255, 215, 90, 'NECKLACE SHELF ' .. i, true) end
    for i, g in ipairs(P.till or {}) do pt(g, 120, 230, 140, 'REGISTER ' .. i, true) end
end

local function clearOutline()
    for e in pairs(outlined) do
        if DoesEntityExist(e) then pcall(SetEntityDrawOutline, e, false) end
    end
    outlined = {}
end

local function openMenu(loc)
    if busy then return end
    if loc then adminLoc = loc end
    TriggerServerEvent('kv-vangelico:server:menu')
end

local function closeAdmin()
    if not adminOpen then return end
    adminOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'adminClose' })
end

local function stopSetup(reopen)
    if not setup then return end
    local loc = setup.loc
    setup = nil
    clearOutline()
    SendNUIMessage({ action = 'hud', show = false })
    if reopen then openMenu(loc) end
end

local function startSetup(loc, kind, double)
    local info = KIND_INFO[kind]
    if setup or not info or not Config.Locations[loc] then return end
    setup = { loc = loc, kind = kind, double = double == true and KIND_INFO[kind].what == 'door' }
    adminLoc = loc
    local L = Config.Locations[loc]
    CreateThread(function()
        local lastSig, cool, cache = '', 0, {}
        while setup do
            Wait(0)
            local ped, pid = PlayerPedId(), PlayerId()
            -- the weapon is only a pointer here: nothing is fired and nobody is hit
            DisablePlayerFiring(pid, true)
            for _, c in ipairs({ 24, 140, 141, 142, 257 }) do DisableControlAction(0, c, true) end

            local P = points[loc] or {}
            drawSetupPoints(P, GetEntityCoords(ped), kind)

            local armed = GetSelectedPedWeapon(ped) ~= joaat('WEAPON_UNARMED')
            local aiming = armed and (IsPlayerFreeAiming(pid) or IsControlPressed(0, 25))
            local hover
            if not armed then
                hover = { state = 'warn', text = 'Take out a weapon (a pistol is fine).' }
            elseif not aiming then
                hover = { state = 'warn', text = 'Hold RIGHT MOUSE to aim.' }
            else
                local ent, hit = aimRay()
                hover = resolveTarget(loc, info, P, ent, hit, setup.double, cache)
                if hit then
                    local r, g, b = 255, 255, 255
                    if hover.state == 'new' then r, g, b = 61, 220, 151 elseif hover.state == 'registered' then r, g, b = 255, 77, 94 end
                    DrawMarker(28, hit.x, hit.y, hit.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.05, 0.05, 0.05, r, g, b, 220, false, false, 2, false, nil, nil, false)
                end
            end

            -- highlight what a click would act on: outline + a marker on every leaf (the marker works even where the outline does not)
            local want = {}
            for _, e in ipairs(hover.ents or (hover.ent and { hover.ent }) or {}) do
                if e and DoesEntityExist(e) then want[e] = true end
            end
            for e in pairs(outlined) do
                if not want[e] then
                    if DoesEntityExist(e) then pcall(SetEntityDrawOutline, e, false) end
                    outlined[e] = nil
                end
            end
            local hr, hg, hb = 61, 220, 151
            if hover.state == 'registered' then hr, hg, hb = 255, 77, 94 elseif hover.state == 'warn' then hr, hg, hb = 242, 193, 78 end
            local prev
            for e in pairs(want) do
                outlined[e] = true
                pcall(function()
                    SetEntityDrawOutline(e, true)
                    SetEntityDrawOutlineColor(hr, hg, hb, 255)
                end)
                local ec = GetEntityCoords(e)
                DrawMarker(2, ec.x, ec.y, ec.z + 1.3, 0.0, 0.0, 0.0, 180.0, 0.0, 0.0, 0.18, 0.18, 0.18, hr, hg, hb, 230, false, true, 2, false, nil, nil, false)
                if prev then DrawLine(prev.x, prev.y, prev.z + 1.0, ec.x, ec.y, ec.z + 1.0, hr, hg, hb, 220) end
                prev = ec
            end

            if hover.ok and IsDisabledControlJustPressed(0, 24) and GetGameTimer() > cool then
                cool = GetGameTimer() + 450
                PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
                if hover.idx then
                    TriggerServerEvent('kv-vangelico:server:setup', 'remove', loc, kind, hover.idx)
                else
                    TriggerServerEvent('kv-vangelico:server:setup', 'add', loc, kind, hover.data)
                end
            end

            local count = #(P[info.list] or {})
            local sig = ('%s|%s|%d|%s'):format(hover.state or '', hover.text or '', count, tostring(setup.double))
            if sig ~= lastSig then
                lastSig = sig
                SendNUIMessage({ action = 'hud', show = true, store = L.label, kind = info.plural, what = info.what, count = count, state = hover.state or 'idle', text = hover.text, double = setup.double })
            end

            -- Z switches double door mode on / off (doors only)
            if info.what == 'door' and IsControlJustPressed(0, 20) then
                setup.double = not setup.double
                cache = {}
                lastSig = ''
            end

            -- X = done. (Not Backspace: the game also maps that "cancel" control to right mouse, so aiming would close the mode.)
            if IsControlJustPressed(0, 73) then
                stopSetup(true)
                break
            end
        end
    end)
end

RegisterNetEvent('kv-vangelico:client:menu', function(data, open)
    if open then
        if setup or busy then return end
        adminOpen, adminShown = true, false
        if not adminLoc then adminLoc = (whichStore()) end
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'adminOpen', stores = data, loc = adminLoc })
        CreateThread(function()
            local timeout = GetGameTimer() + 2500
            while adminOpen and not adminShown and GetGameTimer() < timeout do Wait(50) end
            if adminOpen and not adminShown then
                closeAdmin()
                notify('The setup menu did not load. Restart kv-vangelico and check the F8 console for errors.', 'error')
                print('^1[kv-vangelico] the admin menu page did not answer. Restart the resource; if it keeps happening, press F8 and look for NUI / JavaScript errors.^7')
            end
        end)
    elseif adminOpen then
        SendNUIMessage({ action = 'adminUpdate', stores = data })
    end
end)

RegisterNetEvent('kv-vangelico:client:goto', function(x, y, z)
    local ped = PlayerPedId()
    RequestCollisionAtCoord(x + 0.0, y + 0.0, z + 0.0)
    SetEntityCoords(ped, x + 0.0, y + 0.0, z + 0.5, false, false, false, false)
end)

RegisterNUICallback('admin', function(d, cb)
    cb('ok')
    if type(d) ~= 'table' then return end
    local op, loc, kind = d.op, d.loc, d.kind
    if op == 'shown' then adminShown = true return end
    if op == 'error' then
        print('^1[kv-vangelico] admin menu error: ' .. tostring(d.msg) .. '^7')
        notify('Setup menu error (see F8 console).', 'error')
        return closeAdmin()
    end
    if op == 'close' then return closeAdmin() end
    if loc and Config.Locations[loc] then adminLoc = loc end
    if not loc or not Config.Locations[loc] then return end

    if op == 'set' and PANEL_KINDS[kind] then
        local ped = PlayerPedId()
        local c, h = GetEntityCoords(ped), GetEntityHeading(ped)
        TriggerServerEvent('kv-vangelico:server:setup', 'add', loc, kind, { x = c.x, y = c.y, z = c.z - 0.9, h = h })
    elseif op == 'addhere' and (kind == 'shelf' or kind == 'till') then
        local ped = PlayerPedId()
        local c, h = GetEntityCoords(ped), GetEntityHeading(ped)
        TriggerServerEvent('kv-vangelico:server:setup', 'add', loc, kind, { x = c.x, y = c.y, z = c.z - 0.9, h = h })
    elseif op == 'remove' then
        TriggerServerEvent('kv-vangelico:server:setup', 'remove', loc, kind, d.index)
    elseif op == 'clear' then
        TriggerServerEvent('kv-vangelico:server:setup', 'clear', loc, kind)
    elseif op == 'restore' then
        TriggerServerEvent('kv-vangelico:server:setup', 'restore', loc, 'glass')
    elseif op == 'register' and KIND_INFO[kind] then
        closeAdmin()
        startSetup(loc, kind, d.double == true)
    elseif op == 'goto' then
        TriggerServerEvent('kv-vangelico:server:goto', loc, kind, d.index)
    elseif op == 'teleport' then
        TriggerServerEvent('kv-vangelico:server:goto', loc, 'center')
    elseif op == 'reset' then
        TriggerServerEvent('kv-vangelico:server:reset', loc)
    end
end)

RegisterCommand('vhmenu', function() openMenu() end, false)
RegisterCommand('vhsetup', function() openMenu() end, false)

RegisterCommand('vhadd', function(_, args)
    local loc, kind = args[1], args[2]
    if not loc or not kind then return notify('Usage: /vhadd <store> <point>   (see /vhsetup)', 'info') end
    local ped = PlayerPedId()
    local c, h = GetEntityCoords(ped), GetEntityHeading(ped)
    local data = { x = c.x, y = c.y, z = c.z - 0.9, h = h }
    if kind == 'glass' then
        local _, hit = lookAt()
        if hit then data = { x = hit.x, y = hit.y, z = hit.z } else
            local f = GetOffsetFromEntityInWorldCoords(ped, 0.0, 0.7, 0.0)
            data = { x = f.x, y = f.y, z = f.z }
        end
    elseif kind == 'center' or kind == 'hackFront' or kind == 'hackBack' or kind == 'safe' or kind == 'diamond' then
        data = { x = c.x, y = c.y, z = c.z - 0.9, h = h }
    elseif kind == 'frontDoor' or kind == 'backDoor' then
        local ent = lookAt()
        if not ent then return notify('Look straight at the door (closer than 6m) and try again.', 'error') end
        local ec = GetEntityCoords(ent)
        local mdl = safeModel(ent)
        if not mdl then return notify('That is not a door object. Use /vhmenu and register it with a weapon.', 'error') end
        data = { model = mdl, x = ec.x, y = ec.y, z = ec.z }
    end
    TriggerServerEvent('kv-vangelico:server:setup', 'add', loc, kind, data)
end, false)

RegisterCommand('vhclear', function(_, args)
    if not args[1] or not args[2] then return notify('Usage: /vhclear <store> <point>', 'info') end
    TriggerServerEvent('kv-vangelico:server:setup', 'clear', args[1], args[2])
end, false)

RegisterCommand('vhreset', function(_, args)
    if not args[1] then return notify('Usage: /vhreset <store>', 'info') end
    TriggerServerEvent('kv-vangelico:server:reset', args[1])
end, false)

RegisterCommand('vhstatus', function() TriggerServerEvent('kv-vangelico:server:status') end, false)

-- ---------------------------------------------------------------------------------------------
-- Start / stop
-- ---------------------------------------------------------------------------------------------
AddEventHandler('KV:Client:OnPlayerSpawned', function() TriggerServerEvent('kv-vangelico:server:ready') end)
CreateThread(function()
    Wait(3000)
    TriggerServerEvent('kv-vangelico:server:ready')
end)

-- doors lose their state sometimes (streaming), so it is re-applied now and then
CreateThread(function()
    while true do
        Wait(10000)
        if next(points) then applyDoors() end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    clearZones()
    lockAllDoors()   -- stay registered and locked: the next start (or the server's fresh state) takes over from here
    for _, list in pairs(swapped) do
        for _, w in ipairs(list) do pcall(RemoveModelSwap, w[3] + 0.0, w[4] + 0.0, w[5] + 0.0, Config.CabSwapRadius, w[1], w[2], true) end
    end
    stopAnims()
    stopSetup(false)
    closeAdmin()
    SetNuiFocus(false, false)
end)
