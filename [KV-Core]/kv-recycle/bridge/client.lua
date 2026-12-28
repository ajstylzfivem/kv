-- Framework bridge (client): notifications, "is the player downed", anim dicts and the E-to-interact zones.

function Bridge.Notify(text, ntype, ms)
    ntype = ntype or 'info'
    if Bridge.Framework() == 'kv' then
        exports['kv-notify']:Notify(text, ntype, ms or 4500, 'Recycling')
    else
        local map = { info = 'primary', warning = 'primary' }
        Bridge.Core().Functions.Notify(text, map[ntype] or ntype, ms or 4500)
    end
end

function Bridge.IsDown()
    if IsPedDeadOrDying(PlayerPedId(), true) then return true end
    if Bridge.Framework() == 'kv' then
        local ok, r = pcall(function() return exports['kv-ambulance']:IsDowned() end)   -- optional: kv-ambulance death screen
        return ok and r or false
    end
    local ok, r = pcall(function()
        local pd = Bridge.Core().Functions.GetPlayerData()
        local md = pd and pd.metadata
        return md and (md.isdead or md.inlaststand) or false
    end)
    return ok and r and true or false
end

function Bridge.LoadAnimDict(dict)
    if HasAnimDictLoaded(dict) then return true end
    RequestAnimDict(dict)
    local t = GetGameTimer()
    while not HasAnimDictLoaded(dict) do
        if GetGameTimer() - t > 5000 then return false end
        Wait(0)
    end
    return true
end

-- ---------------------------------------------------------------------------
-- Interaction zones. Same call shape as kv-notify's AddZone:
--   Bridge.AddZone(id, { coords = vec3, radius = n, text = '...', canShow = fn, onSelect = 'event-name' })
-- 'kv-notify'  = the kv-notify "!" + E box (only on kv).
-- 'builtin'    = no dependency: a GTA help prompt "Press E <text>" while you stand in the zone (used on QBCore).
-- Config.Interact = 'auto' | 'kv-notify' | 'builtin'
-- When the zone fires, TriggerEvent(onSelect, id) runs, exactly like kv-notify does.
-- ---------------------------------------------------------------------------
local provider
local function zoneProvider()
    if provider then return provider end
    local want = Config.Interact or 'auto'
    if want == 'auto' then want = (Bridge.Framework() == 'kv') and 'kv-notify' or 'builtin' end
    provider = want
    return provider
end

local zones = {}

function Bridge.AddZone(id, def)
    if zoneProvider() == 'kv-notify' then
        return exports['kv-notify']:AddZone(id, def)
    end
    zones[id] = def
end

function Bridge.RemoveZone(id)
    if zoneProvider() == 'kv-notify' then
        return exports['kv-notify']:RemoveZone(id)
    end
    zones[id] = nil
end

-- the resource whose restart wipes the zones (nil for builtin zones, they live in this resource)
function Bridge.ZoneResource()
    return zoneProvider() == 'kv-notify' and 'kv-notify' or nil
end

-- blocks until zones can be registered
function Bridge.WaitZones()
    if zoneProvider() == 'kv-notify' then
        while GetResourceState('kv-notify') ~= 'started' do Wait(250) end
    end
end

local KEYS = {
    space = { control = 22, input = 'INPUT_JUMP' },
    e     = { control = 38, input = 'INPUT_CONTEXT' },
}
local function interactKey() return KEYS[string.lower(tostring(Config.InteractKey or 'space'))] or KEYS.space end

local lastText
local function help(text)
    if text ~= lastText then
        lastText = text
        AddTextEntry('KV_RECYCLE_HELP', '~' .. interactKey().input .. '~ ' .. text)
    end
    BeginTextCommandDisplayHelp('KV_RECYCLE_HELP')
    EndTextCommandDisplayHelp(0, false, true, -1)
end

CreateThread(function()
    while true do
        local wait = 500
        if provider == 'builtin' and next(zones) then
            local pos = GetEntityCoords(PlayerPedId())
            local best, bestId, bestDist
            for id, z in pairs(zones) do
                local d = #(pos - z.coords)
                if d < 25.0 then wait = math.min(wait, 150) end
                if d <= (z.radius or 2.0) and (not bestDist or d < bestDist) then
                    local ok, show = true, true
                    if z.canShow then ok, show = pcall(z.canShow) end
                    if ok and show then best, bestId, bestDist = z, id, d end
                end
            end
            if best then
                wait = 0
                help(best.text or 'Interact')
                local k = interactKey()
                if k.control == 22 then DisableControlAction(0, 22, true) end   -- Space must not make the ped jump while the prompt is up
                if IsControlJustReleased(0, k.control) or IsDisabledControlJustReleased(0, k.control) then
                    TriggerEvent(best.onSelect, bestId)
                end
            end
        end
        Wait(wait)
    end
end)

-- ---------------------------------------------------------------------------
-- Progress bar. Config.Progress.provider picks which one is shown while you sort a pile:
--   'builtin' = this resource's own bar (html/)         'qb'     = qb-core's progressbar resource ("progressbar")
--   'ox'      = ox_lib's progress bar                    'custom' = your own functions (Config.Progress.custom)
--   'auto'    = qb if "progressbar" is running, else ox_lib if it is running, else builtin
-- If the chosen resource is not running, the builtin bar is used instead (so the job never breaks).
-- Bridge.ProgressStart(label, ms, onDone) returns true when an external bar handles it (onDone(true) = finished, onDone(false) =
-- the player cancelled it) and false when the builtin bar was shown (the caller just waits the time itself).
-- ---------------------------------------------------------------------------
local extActive, extProvider, extId = false, nil, 0

local function progCfg() return Config.Progress or {} end

local function progProvider()
    local want = progCfg().provider or 'builtin'
    if want == 'auto' then
        local res = progCfg().resource or {}
        if GetResourceState(res.qb or 'progressbar') == 'started' then return 'qb' end
        if GetResourceState(res.ox or 'ox_lib') == 'started' then return 'ox' end
        return 'builtin'
    end
    return want
end

local function resName(prov)
    local res = progCfg().resource or {}
    if prov == 'qb' then return res.qb or 'progressbar' end
    if prov == 'ox' then return res.ox or 'ox_lib' end
end

function Bridge.ProgressStart(label, ms, onDone)
    local prov = progProvider()
    local myId = extId + 1
    extId = myId
    local function finish(ok)
        if extId ~= myId or not extActive then return end   -- stopped / replaced meanwhile
        extActive = false
        if onDone then onDone(ok and true or false) end
    end

    local started = false
    if prov == 'qb' then
        local res = resName('qb')
        if GetResourceState(res) == 'started' then
            started = pcall(function()
                exports[res]:Progress({
                    name = 'kv_recycle_sort', duration = ms, label = label, useWhileDead = false, canCancel = true,
                    controlDisables = { disableMovement = false, disableCarMovement = true, disableMouse = false, disableCombat = true },
                }, function(cancelled) finish(not cancelled) end)
            end)
        end
    elseif prov == 'ox' then
        local res = resName('ox')
        if GetResourceState(res) == 'started' then
            started = true
            CreateThread(function()   -- ox_lib's bar blocks until it is done
                local ok, r = pcall(function()
                    return exports[res]:progressBar({ duration = ms, label = label, useWhileDead = false, canCancel = true, disable = { car = true, combat = true } })
                end)
                finish(ok and r == true)
            end)
        end
    elseif prov == 'custom' then
        local c = progCfg().custom
        if c and c.start then
            started = pcall(c.start, label, ms, finish)
        end
    end

    if started then
        extActive, extProvider = true, prov
        return true
    end
    SendNUIMessage({ action = 'progress', label = label, duration = ms })
    return false
end

-- hides whatever bar is showing (safe to call any time, also after it finished)
function Bridge.ProgressStop()
    SendNUIMessage({ action = 'progressStop' })
    if not extActive then return end
    extActive = false
    extId = extId + 1
    local prov = extProvider
    pcall(function()
        if prov == 'qb' then TriggerEvent('progressbar:client:cancel')
        elseif prov == 'ox' then exports[resName('ox')]:cancelProgress()
        elseif prov == 'custom' then
            local c = progCfg().custom
            if c and c.cancel then c.cancel() end
        end
    end)
end
