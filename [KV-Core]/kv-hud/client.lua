local KV = exports['kv-core']:GetCoreObject()

local KVP_KEY = 'kv_hud_settings'
local loaded, editing, hudHidden = false, false, false
local cfg = {}   -- the player's saved settings (only the map mode is needed on this side)

local function loadSettings()
    local raw = GetResourceKvpString(KVP_KEY)
    if not raw then return nil end
    local ok, data = pcall(json.decode, raw)
    return ok and data or nil
end

local function sendInit()
    local saved = loadSettings()
    cfg = saved or {}
    SendNUIMessage({ action = 'init', settings = saved, defaults = Config.Defaults })
end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- Values ------------------------------------------------------------------------------
-- Which Config.VoiceLevels entry is active. pma-voice puts { index, distance, mode } in LocalPlayer.state.proximity.
-- Tried in this order: the mode name (Whisper / Normal / Shouting), the mode number, then the distance.
local function currentLevel()
    local levels = Config.VoiceLevels
    local ok, prox = pcall(function() return LocalPlayer.state.proximity end)
    if ok and type(prox) == 'table' then
        local name = type(prox.mode) == 'string' and prox.mode:lower() or ''
        if name:find('whisper', 1, true) or name:find('quiet', 1, true) then return levels[1] end
        if name:find('shout', 1, true) or name:find('yell', 1, true) then return levels[#levels] end
        if name:find('normal', 1, true) then return levels[math.ceil(#levels / 2)] end

        local idx = tonumber(prox.index)
        if idx and levels[idx] then return levels[idx] end

        local distance = tonumber(prox.distance)
        if distance then
            for _, lv in ipairs(levels) do
                if distance <= lv.max then return lv end
            end
            return levels[#levels]
        end
    end
    -- pma-voice is not running or has not set a mode yet
    for _, lv in ipairs(levels) do
        if Config.DefaultVoiceDistance <= lv.max then return lv end
    end
    return levels[#levels]
end

local function voiceInfo()
    local level = currentLevel()
    local talking = NetworkIsPlayerTalking(PlayerId()) and true or false
    return clamp(level.fill or 100, 0, 100), level.label, talking
end

-- /hudvoice prints what pma-voice reports, in case the level on the HUD looks wrong
RegisterCommand('hudvoice', function()
    local ok, prox = pcall(function() return LocalPlayer.state.proximity end)
    local msg = ('[kv-hud] proximity = %s -> %s'):format(ok and json.encode(prox) or 'error', currentLevel().label)
    print(msg)
    TriggerEvent('chat:addMessage', { args = { 'kv-hud', msg } })
end, false)

local function isVisible()
    return loaded and not hudHidden and not IsPauseMenuActive()
end

CreateThread(function()
    local lastSig
    while true do
        Wait(Config.UpdateInterval)
        local pd = KV.Functions.GetPlayerData()
        loaded = pd and pd.citizenid ~= nil or false

        local ped = PlayerPedId()
        local maxHealth = math.max(1, GetEntityMaxHealth(ped) - 100)
        local health = IsEntityDead(ped) and 0 or clamp(math.floor((GetEntityHealth(ped) - 100) / maxHealth * 100), 0, 100)
        local armor = clamp(GetPedArmour(ped), 0, 100)
        local md = pd and pd.metadata or {}
        local hunger = clamp(math.floor(md.hunger or 0), 0, 100)
        local thirst = clamp(math.floor(md.thirst or 0), 0, 100)
        local voice, voiceLabel, talking = voiceInfo()
        local visible = isVisible()

        local sig = table.concat({ tostring(visible), health, armor, hunger, thirst, voice, voiceLabel, tostring(talking) }, '|')
        if sig ~= lastSig then
            lastSig = sig
            SendNUIMessage({
                action = 'update', visible = visible,
                v = { health = health, armor = armor, hunger = hunger, thirst = thirst,
                      voice = voice, voiceLabel = voiceLabel, talking = talking },
            })
        end
    end
end)

-- Seatbelt ------------------------------------------------------------------------------
local belted = false
local lastWarn = 0

local function beltAllowed(veh)
    if veh == 0 then return false end
    local class = GetVehicleClass(veh)
    for _, c in ipairs(Config.Seatbelt.DisabledClasses) do
        if c == class then return false end
    end
    return true
end

local function playSound(name)
    SendNUIMessage({ action = 'sound', name = name, volume = Config.Seatbelt.Volume })
end

local function setBelt(on)
    belted = on
    SetPedConfigFlag(PlayerPedId(), 32, not on)   -- 32 = can fly through the windscreen
end

RegisterCommand('_kv_seatbelt', function()
    if IsPauseMenuActive() then return end
    if not beltAllowed(GetVehiclePedIsIn(PlayerPedId(), false)) then return end
    setBelt(not belted)
    lastWarn = GetGameTimer()
    playSound(belted and 'clip' or 'warn')        -- clip when buckled, warning chime when unbuckled
end, false)
RegisterKeyMapping('_kv_seatbelt', 'Toggle seatbelt', 'keyboard', Config.Seatbelt.Key)

exports('IsSeatbeltOn', function() return belted end)

CreateThread(function()
    local lastVeh = 0
    while true do
        Wait(0)
        local ped = PlayerPedId()
        local veh = GetVehiclePedIsIn(ped, false)

        -- always start unbuckled in a new vehicle, and drop the belt on leaving / dying
        if veh ~= lastVeh then
            if belted then setBelt(false) end
            lastVeh = veh
        elseif belted and IsEntityDead(ped) then
            setBelt(false)
        end

        if veh ~= 0 then
            if belted and Config.Seatbelt.BlockExit then
                DisableControlAction(0, 75, true)   -- vehicle exit
                if IsDisabledControlJustPressed(0, 75) then
                    KV.Functions.Notify('Take your seatbelt off first.', 'warning', 2000)
                end
            end

            if not belted and Config.Seatbelt.Warning and beltAllowed(veh) then
                local now = GetGameTimer()
                if GetEntitySpeed(veh) > Config.Seatbelt.WarnSpeedMph / 2.236936
                    and now - lastWarn >= Config.Seatbelt.WarnInterval then
                    lastWarn = now
                    playSound('warn')
                end
            end
        end
    end
end)

-- Speedometer + compass --------------------------------------------------------------
CreateThread(function()
    local lastSig
    local street, cross, zone, lastStreet = '', '', '', 0
    while true do
        Wait(Config.DriveInterval)
        local ped = PlayerPedId()
        local veh = GetVehiclePedIsIn(ped, false)
        local inVeh = veh ~= 0

        local speed = 0.0
        if inVeh then speed = GetEntitySpeed(veh) end -- m/s, converted to mph / km/h in the UI
        speed = math.floor(speed * 10 + 0.5) / 10

        -- compass follows where the camera is looking
        local heading = (-GetGameplayCamRot(0).z) % 360.0
        heading = math.floor(heading * 2 + 0.5) / 2 % 360.0

        -- street / area name (changes rarely, so looked up less often)
        local now = GetGameTimer()
        if now - lastStreet >= Config.StreetInterval then
            lastStreet = now
            local c = GetEntityCoords(ped)
            local h1, h2 = GetStreetNameAtCoord(c.x, c.y, c.z)
            street = h1 ~= 0 and GetStreetNameFromHashKey(h1) or ''
            cross = h2 ~= 0 and GetStreetNameFromHashKey(h2) or ''
            zone = GetLabelText(GetNameOfZone(c.x, c.y, c.z))
            if zone == 'NULL' then zone = '' end
        end

        local sig = table.concat({ tostring(inVeh), speed, tostring(belted), heading, street, cross, zone }, '|')
        if sig ~= lastSig then
            lastSig = sig
            SendNUIMessage({ action = 'drive', inVeh = inVeh, speed = speed, belt = belted, heading = heading,
                                       street = street, cross = cross, zone = zone })
        end
    end
end)

-- Minimap ---------------------------------------------------------------------------------
-- Screen rectangle (0-1) of GTA's default minimap, used to place the circle / rounded mask.
local function minimapRect()
    local safezone = GetSafeZoneSize()
    local aspect = GetAspectRatio(false)
    local resX, resY = GetActiveScreenResolution()
    local xs, ys = 1.0 / resX, 1.0 / resY
    local width = xs * (resX / (4 * aspect))
    local height = ys * (resY / 5.674)
    local left = xs * (resX * ((1.0 / 20.0) * (math.abs(safezone - 1.0) * 10)))
    local bottom = 1.0 - ys * (resY * ((1.0 / 20.0) * (math.abs(safezone - 1.0) * 10)))
    return { x = left, y = bottom - height, w = width, h = height }
end

-- A minimap that is shown without being "woken up" can render as a flat grey square.
-- Toggling the big map on and off once forces GTA to load and draw it properly.
local function refreshMinimap()
    SetRadarBigmapEnabled(true, false)
    Wait(0)
    SetRadarBigmapEnabled(false, false)
end

CreateThread(function()
    local lastSig, lastShow
    while true do
        Wait(500)
        local mode = cfg.mapMode or Config.Defaults.mapMode or 'always'
        local inVehicle = IsPedInAnyVehicle(PlayerPedId(), false)
        local show = loaded and not hudHidden and (mode == 'always' or (mode == 'vehicle' and inVehicle))
        DisplayRadar(show)
        if show and not lastShow then refreshMinimap() end
        lastShow = show

        local r = minimapRect()
        local sig = ('%s|%.4f|%.4f|%.4f|%.4f'):format(tostring(show), r.x, r.y, r.w, r.h)
        if sig ~= lastSig then
            lastSig = sig
            SendNUIMessage({ action = 'map', show = show, rect = r })
        end
    end
end)

-- Remove GTA's default health + armour bars (they belong to the minimap scaleform)
CreateThread(function()
    if not Config.HideDefaultBars then return end
    local mm = RequestScaleformMovie('minimap')
    while not HasScaleformMovieLoaded(mm) do Wait(0) end
    refreshMinimap()
    while true do
        BeginScaleformMovieMethod(mm, 'SETUP_HEALTH_ARMOUR')
        ScaleformMovieMethodAddParamInt(3)
        EndScaleformMovieMethod()
        Wait(1000)
    end
end)

-- Editor + commands -------------------------------------------------------------------
local function openEditor()
    if editing then return end
    editing = true
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'edit', on = true })
end

RegisterCommand(Config.Command, openEditor, false)

RegisterCommand(Config.ToggleCommand, function()
    hudHidden = not hudHidden
    KV.Functions.Notify(hudHidden and 'HUD hidden.' or 'HUD shown.', 'info', 2500)
end, false)

exports('SetHudVisible', function(state) hudHidden = not state end)
exports('OpenEditor', openEditor)

RegisterNUICallback('ready', function(_, cb)
    sendInit()
    cb({})
end)

RegisterNUICallback('save', function(d, cb)
    if type(d) == 'table' then
        SetResourceKvp(KVP_KEY, json.encode(d))
        cfg = d
    end
    cb({})
end)

RegisterNUICallback('close', function(_, cb)
    editing = false
    SetNuiFocus(false, false)
    cb({})
end)

CreateThread(function()
    Wait(1500)
    sendInit()
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if editing then SetNuiFocus(false, false) end
    DisplayRadar(true)
end)
