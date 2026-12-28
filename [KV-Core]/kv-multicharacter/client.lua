local MODELS = { [0] = `mp_m_freemode_01`, [1] = `mp_f_freemode_01` }
local PV, CIN, LAND = Config.Preview, Config.Cinematic, Config.Landing

local state = {
    open = false, busy = false, pending = nil,
    chars = {}, ped = nil, gender = nil, cam = nil,
    heading = PV.ped.w, dist = PV.camDistance,
    base = nil, f = nil, right = nil, camPos = nil,
}

-- ---------------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------------
local function loadModel(model)
    if not IsModelInCdimage(model) then return false end
    RequestModel(model)
    local t = GetGameTimer()
    while not HasModelLoaded(model) do
        Wait(0)
        if GetGameTimer() - t > 10000 then return false end
    end
    return true
end

local function spawnRaw(x, y, z, h, model)
    local p = promise.new()
    exports.spawnmanager:spawnPlayer({ x = x, y = y, z = z, heading = h, model = model, skipFade = true }, function()
        p:resolve(true)
    end)
    Citizen.Await(p)
end

-- Looks come from kv-clothing (it also understands the old flat skin format).
local function applySkin(ped, skin, gender)
    if GetResourceState('kv-clothing') == 'started' then
        exports['kv-clothing']:ApplySkin(ped, skin, gender)
    else
        SetPedDefaultComponentVariation(ped)
    end
end

local function setAtmosphere(t)
    NetworkOverrideClockTime(t[1], t[2], 0)
    SetOverrideWeather('CLEAR')
    SetWeatherTypeNowPersist('CLEAR')
end

local function clearAtmosphere()
    ClearOverrideWeather()
    ClearWeatherTypePersist()
    NetworkClearClockTimeOverride()
end

local function hideHud(hide)
    DisplayRadar(not hide)
    DisplayHud(not hide)
    SetTextChatEnabled(not hide)
end

local function enrich(chars)
    for _, c in ipairs(chars) do
        local label
        if c.pos then label = GetLabelText(GetNameOfZone(c.pos.x, c.pos.y, c.pos.z)) end
        if not label or label == 'NULL' then label = 'Los Santos' end
        c.location = label
    end
end

-- ---------------------------------------------------------------------------------
-- Character select scene
-- ---------------------------------------------------------------------------------
local function deletePreview()
    if state.ped and DoesEntityExist(state.ped) then DeleteEntity(state.ped) end
    state.ped, state.gender = nil, nil
end

local function updateCamera()
    local b = state.base
    state.camPos = b + state.f * state.dist + vec3(0.0, 0.0, 1.0)
    local target = b + vec3(0.0, 0.0, 0.9) - state.right * 0.75   -- aim left of the passenger so they sit right of centre
    SetCamCoord(state.cam, state.camPos.x, state.camPos.y, state.camPos.z)
    PointCamAtCoord(state.cam, target.x, target.y, target.z)
end

local function setupCamera()
    local ph = math.rad(PV.ped.w)
    state.f = vec3(-math.sin(ph), math.cos(ph), 0.0)
    state.right = vec3(-math.cos(ph), -math.sin(ph), 0.0)
    if state.cam then DestroyCam(state.cam, false) end
    state.cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamFov(state.cam, 38.0)
    updateCamera()
    SetCamUseShallowDofMode(state.cam, true)
    SetCamNearDof(state.cam, 0.8)
    SetCamFarDof(state.cam, 14.0)
    SetCamDofStrength(state.cam, 0.7)
    SetCamActive(state.cam, true)
    RenderScriptCams(true, false, 0, true, true)
end

local function showPreview(gender, skin)
    if not state.base then return end
    gender = gender == 1 and 1 or 0
    if state.ped and DoesEntityExist(state.ped) and state.gender == gender then
        applySkin(state.ped, skin, gender)
        return
    end
    deletePreview()
    local model = MODELS[gender]
    if not loadModel(model) then return end
    local b = state.base
    local ped = CreatePed(4, model, b.x, b.y, b.z, state.heading, false, false)
    SetModelAsNoLongerNeeded(model)
    SetEntityHeading(ped, state.heading)
    PlaceObjectOnGroundProperly(ped)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedDefaultComponentVariation(ped)
    applySkin(ped, skin, gender)
    state.ped, state.gender = ped, gender

    SetEntityAlpha(ped, 0, false)
    CreateThread(function()
        for a = 0, 255, 51 do
            if not DoesEntityExist(ped) then return end
            SetEntityAlpha(ped, a, false)
            Wait(30)
        end
        if DoesEntityExist(ped) then ResetEntityAlpha(ped) end
    end)
end

local function startLights()
    CreateThread(function()
        while state.open do
            if state.ped and DoesEntityExist(state.ped) and state.camPos then
                local b = state.base
                DrawLightWithRange(state.camPos.x, state.camPos.y, state.camPos.z + 0.4, 255, 238, 220, 6.0, 1.3)
                local rim = b - state.f * 1.6 + state.right * 1.1 + vec3(0.0, 0.0, 1.8)
                DrawLightWithRange(rim.x, rim.y, rim.z, 255, 170, 80, 5.0, 1.4)
            end
            Wait(0)
        end
    end)
end

local function closeSelect()
    state.open = false
    SetNuiFocus(false, false)
    deletePreview()
end

local function openSelect(chars, opts)
    enrich(chars)
    state.chars = chars
    if state.open then
        if state.busy then
            -- a login was refused: bring the select screen back
            state.busy, state.pending = false, nil
            SendNUIMessage({
                action = 'open', chars = chars, max = opts.max,
                allowDelete = opts.allowDelete, serverName = opts.serverName,
            })
            SetNuiFocus(true, true)
            DoScreenFadeIn(500)
        else
            SendNUIMessage({ action = 'characters', chars = chars })
        end
        return
    end
    state.open, state.busy = true, false
    state.heading, state.dist = PV.ped.w, PV.camDistance

    DoScreenFadeOut(500)
    while not IsScreenFadedOut() do Wait(0) end

    hideHud(true)
    setAtmosphere(PV.time)
    spawnRaw(PV.ped.x, PV.ped.y, PV.ped.z + 1.0, PV.ped.w, MODELS[0])
    local me = PlayerPedId()
    SetEntityVisible(me, false, false)
    FreezeEntityPosition(me, true)
    SetEntityCollision(me, false, false)
    SetEntityInvincible(me, true)
    ShutdownLoadingScreen()
    ShutdownLoadingScreenNui()

    RequestCollisionAtCoord(PV.ped.x, PV.ped.y, PV.ped.z)
    NewLoadSceneStartSphere(PV.ped.x, PV.ped.y, PV.ped.z, 150.0, 0)
    local t = GetGameTimer()
    while not HasCollisionLoadedAroundEntity(me) and GetGameTimer() - t < 6000 do Wait(50) end
    Wait(600)
    local ok, gz = GetGroundZFor_3dCoord(PV.ped.x, PV.ped.y, PV.ped.z + 20.0, false)
    state.base = vec3(PV.ped.x, PV.ped.y, ok and gz or PV.ped.z - 1.0)
    NewLoadSceneStop()

    setupCamera()
    local c = chars[1]
    showPreview(c and c.gender or 0, c and c.skin or nil)
    SendNUIMessage({
        action = 'open', chars = chars, max = opts.max,
        allowDelete = opts.allowDelete, serverName = opts.serverName,
    })
    SetNuiFocus(true, true)
    startLights()
    DoScreenFadeIn(900)
end

RegisterNetEvent('kv-mc:client:open', function(chars, opts) openSelect(chars, opts) end)
RegisterNetEvent('kv-mc:client:characters', function(chars)
    enrich(chars)
    state.chars = chars
    SendNUIMessage({ action = 'characters', chars = chars })
end)
RegisterNetEvent('kv-mc:client:error', function(msg) SendNUIMessage({ action = 'error', text = msg }) end)

-- ---------------------------------------------------------------------------------
-- NUI callbacks
-- ---------------------------------------------------------------------------------
RegisterNUICallback('preview', function(d, cb)
    cb(1)
    if d.citizenid then
        for _, c in ipairs(state.chars) do
            if c.citizenid == d.citizenid then showPreview(c.gender, c.skin) break end
        end
    elseif d.draft then
        showPreview(d.gender, d.skin)
    end
end)

RegisterNUICallback('rotate', function(d, cb)
    cb(1)
    if not state.ped then return end
    state.heading = (state.heading + (d.dx or 0) * 0.6) % 360.0
    SetEntityHeading(state.ped, state.heading)
end)

RegisterNUICallback('zoom', function(d, cb)
    cb(1)
    if not state.cam then return end
    state.dist = math.max(1.6, math.min(4.2, state.dist + (d.dir or 0) * 0.15))
    updateCamera()
end)

RegisterNUICallback('play', function(d, cb)
    cb(1)
    if state.busy or type(d.citizenid) ~= 'string' then return end
    TriggerServerEvent('kv-mc:server:select', d.citizenid)
end)

RegisterNUICallback('create', function(d, cb)
    cb(1)
    if state.busy then return end
    TriggerServerEvent('kv-mc:server:create', d)
end)

RegisterNUICallback('delete', function(d, cb)
    cb(1)
    if state.busy or type(d.citizenid) ~= 'string' then return end
    TriggerServerEvent('kv-mc:server:delete', d.citizenid)
end)

-- Server accepted the select / create request: start leaving the scene
RegisterNetEvent('kv-mc:client:accepted', function(mode)
    state.busy, state.pending = true, mode
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'cinematic' })
    DoScreenFadeOut(500)
    CreateThread(function()
        while state.busy do
            DisableAllControlActions(0)
            Wait(0)
        end
    end)
end)

-- ---------------------------------------------------------------------------------
-- Entering the world
-- ---------------------------------------------------------------------------------
local function prepareFinalPed(data, dest)
    local skin = data.metadata and data.metadata.skin or {}
    local gender = (data.charinfo and data.charinfo.gender == 1) and 1 or 0
    local model = MODELS[gender]
    loadModel(model)
    SetPlayerModel(PlayerId(), model)
    SetModelAsNoLongerNeeded(model)
    local ped = PlayerPedId()
    SetPedDefaultComponentVariation(ped)
    applySkin(ped, skin, gender)
    SetEntityCoordsNoOffset(ped, dest.x, dest.y, dest.z, false, false, false)
    SetEntityHeading(ped, dest.w)
    FreezeEntityPosition(ped, true)
    SetEntityVisible(ped, false, false)
    SetEntityInvincible(ped, true)
    SetEntityCollision(ped, false, false)
    return ped
end

local function flightPhase()
    local from, to = LAND.from, LAND.to
    local dx, dy = to.x - from.x, to.y - from.y
    local heading = GetHeadingFromVector_2d(dx, dy)
    local pitch = -math.deg(math.atan(from.z - to.z, math.sqrt(dx * dx + dy * dy)))
    local hr = math.rad(heading)
    local f = vec3(-math.sin(hr), math.cos(hr), 0.0)
    local r = vec3(math.cos(hr), math.sin(hr), 0.0)

    local plane
    local jet = `jet`
    if loadModel(jet) then
        plane = CreateVehicle(jet, from.x, from.y, from.z, heading, false, false)
        SetEntityCollision(plane, false, false)
        FreezeEntityPosition(plane, true)
        SetModelAsNoLongerNeeded(jet)
    end

    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamFov(cam, 48.0)
    SetCamCoord(cam, from.x, from.y, from.z)
    SetCamRot(cam, -12.0, 0.0, heading + 82.0, 2)
    SetCamActive(cam, true)
    RenderScriptCams(true, false, 0, true, true)
    SetFocusPosAndVel(from.x, from.y, from.z, 0.0, 0.0, 0.0)

    SendNUIMessage({ action = 'flight', duration = LAND.duration })
    DoScreenFadeIn(600)

    local started = GetGameTimer()
    while true do
        local t = (GetGameTimer() - started) / LAND.duration
        if t >= 1.0 then break end
        local s = 1.0 - (1.0 - t) ^ 1.35
        local pos = vec3(from.x + dx * s, from.y + dy * s, from.z + (to.z - from.z) * s)
        local roll = 4.0 * math.sin(t * 7.0) * (1.0 - t)
        if plane then
            SetEntityCoordsNoOffset(plane, pos.x, pos.y, pos.z, false, false, false)
            SetEntityRotation(plane, pitch, roll, heading, 2, true)
        end
        local cp = pos - r * 2.4 + f * 3.0 + vec3(0.0, 0.0, 0.6)
        SetCamCoord(cam, cp.x, cp.y, cp.z)
        SetCamRot(cam, -12.0 + t * 6.0, roll, heading + 82.0, 2)
        SetFocusPosAndVel(pos.x, pos.y, pos.z, 0.0, 0.0, 0.0)
        Wait(0)
    end

    -- touchdown: shake, white flash, cut away
    ShakeCam(cam, 'ROAD_VIBRATION_SHAKE', 1.2)
    SendNUIMessage({ action = 'flash' })
    Wait(450)
    if plane and DoesEntityExist(plane) then DeleteEntity(plane) end
    StopCamShaking(cam, true)
    DestroyCam(cam, false)
end

local function birdPhase(mode, dest, ped, pose, snap)
    local sx, sy, altA, rz0, hold
    if pose then
        -- continue from the camera kv-spawn was using
        sx, sy, altA, rz0, hold = pose.x, pose.y, pose.z, pose.rz or 0.0, CIN.holdAfterSelect
    elseif mode == 'new' then
        sx, sy, altA, rz0, hold = CIN.cityCenter.x, CIN.cityCenter.y, CIN.cityAlt, 0.0, CIN.hold
    else
        sx, sy, altA, rz0, hold = dest.x, dest.y, CIN.lastAlt, 0.0, CIN.hold
    end

    local camA = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(camA, sx, sy, altA)
    SetCamRot(camA, -89.0, 0.0, rz0, 2)
    SetCamFov(camA, 55.0)
    SetCamActive(camA, true)
    RenderScriptCams(true, false, 0, true, true)
    SetFocusPosAndVel(sx, sy, altA, 0.0, 0.0, 0.0)

    SendNUIMessage({ action = 'bars', on = true })
    SendNUIMessage({ action = 'loading', pct = 0 })
    SendNUIMessage({ action = 'flashOut' })
    if IsScreenFadedOut() then DoScreenFadeIn(700) end

    -- 1) spinning satellite view
    local lastSend, t0 = 0, GetGameTimer()
    while GetGameTimer() - t0 < hold do
        local k = (GetGameTimer() - t0) / hold
        SetCamRot(camA, -89.0, 0.0, rz0 + k * 40.0, 2)
        SetCamCoord(camA, sx, sy, altA - k * 150.0)
        if GetGameTimer() - lastSend > 100 then
            lastSend = GetGameTimer()
            SendNUIMessage({ action = 'loading', pct = math.floor(k * 80) })
        end
        Wait(0)
    end

    -- 2) fly towards the spawn point while the destination streams in
    local camB = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(camB, dest.x, dest.y, dest.z + CIN.finalAlt)
    SetCamRot(camB, -89.0, 0.0, dest.w, 2)
    SetCamFov(camB, 55.0)
    SetCamActiveWithInterp(camB, camA, CIN.swoop, 1, 1)

    SetFocusPosAndVel(dest.x, dest.y, dest.z, 0.0, 0.0, 0.0)
    RequestCollisionAtCoord(dest.x, dest.y, dest.z)
    NewLoadSceneStartSphere(dest.x, dest.y, dest.z, 250.0, 0)

    local t1 = GetGameTimer()
    while GetGameTimer() - t1 < CIN.swoop or (not IsNewLoadSceneLoaded() and GetGameTimer() - t1 < 9000) do
        local k = math.min(1.0, (GetGameTimer() - t1) / CIN.swoop)
        if GetGameTimer() - lastSend > 100 then
            lastSend = GetGameTimer()
            SendNUIMessage({ action = 'loading', pct = 80 + math.floor(k * 19) })
        end
        Wait(0)
    end
    SendNUIMessage({ action = 'loading', pct = 100 })

    -- 3) drop in behind the character
    if snap then
        local ok, gz = GetGroundZFor_3dCoord(dest.x, dest.y, dest.z + 3.0, false)
        if ok then
            dest = vec4(dest.x, dest.y, gz + 1.0, dest.w)
            SetEntityCoordsNoOffset(ped, dest.x, dest.y, dest.z, false, false, false)
        end
    end
    local hr = math.rad(dest.w)
    local f = vec3(-math.sin(hr), math.cos(hr), 0.0)
    local cp = vec3(dest.x, dest.y, dest.z) - f * 3.4 + vec3(0.0, 0.0, 1.0)
    local camC = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(camC, cp.x, cp.y, cp.z)
    PointCamAtCoord(camC, dest.x, dest.y, dest.z + 0.5)
    SetCamFov(camC, 45.0)
    SetEntityVisible(ped, true, false)
    SetCamActiveWithInterp(camC, camB, 2800, 1, 1)
    Wait(2800)
end

local function release()
    RenderScriptCams(false, false, 0, true, true)
    DestroyAllCams(true)
    ClearFocus()
    NewLoadSceneStop()
    local ped = PlayerPedId()
    SetEntityCollision(ped, true, true)
    FreezeEntityPosition(ped, false)
    SetEntityVisible(ped, true, false)
    SetEntityInvincible(ped, false)
    hideHud(false)
    clearAtmosphere()
    if IsScreenFadedOut() then DoScreenFadeIn(500) end
    SendNUIMessage({ action = 'reset' })
    state.busy, state.cam = false, nil
end

-- Ask kv-spawn where the player wants to land; resolves with { x, y, z, w, snap, cam }
local function chooseSpawn(data, dest)
    local p = promise.new()
    local handler
    handler = AddEventHandler('kv-spawn:client:chosen', function(result)
        RemoveEventHandler(handler)
        p:resolve(result)
    end)
    TriggerEvent('kv-spawn:client:choose', {
        data = data,
        last = { x = dest.x, y = dest.y, z = dest.z, w = dest.w },
    })
    return Citizen.Await(p)
end

local function runSequence(data, mode)
    local pos = data.position
    local dest
    -- a saved position inside the select scene is leftover data from an old bug: ignore it
    local inScene = pos and #(vec3(pos.x, pos.y, pos.z) - vec3(PV.ped.x, PV.ped.y, PV.ped.z)) < 60.0
    if mode == 'new' or not pos or (pos.x == 0 and pos.y == 0) or inScene then
        local a = Config.Airport.spawn
        dest = vec4(a.x, a.y, a.z, a.w)
    else
        dest = vec4(pos.x, pos.y, pos.z, pos.w or 0.0)
    end

    while not IsScreenFadedOut() do Wait(0) end
    closeSelect()
    if state.cam then DestroyCam(state.cam, false); state.cam = nil end
    setAtmosphere(CIN.time)

    local ped = prepareFinalPed(data, dest)
    local pose, snap = nil, (mode == 'new' or inScene)
    if mode ~= 'new' and Config.UseSpawnSelector and GetResourceState('kv-spawn') == 'started' then
        local chosen = chooseSpawn(data, dest)
        dest = vec4(chosen.x, chosen.y, chosen.z, chosen.w)
        pose, snap = chosen.cam, chosen.snap
        SetEntityCoordsNoOffset(ped, dest.x, dest.y, dest.z, false, false, false)
        SetEntityHeading(ped, dest.w)
    end
    if mode == 'new' then flightPhase() end
    birdPhase(mode, dest, ped, pose, snap)

    -- hand control back to the normal game camera
    RenderScriptCams(false, true, 1800, true, true)
    Wait(300)
    SetEntityCollision(ped, true, true)
    local t = GetGameTimer()
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() - t < 3000 do Wait(50) end
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    Wait(1500)

    DestroyAllCams(true)
    ClearFocus()
    NewLoadSceneStop()
    hideHud(false)
    clearAtmosphere()
    SendNUIMessage({
        action = 'finish', mode = mode,
        name = data.charinfo and data.charinfo.firstname or '',
    })
    state.busy = false
    TriggerEvent('KV:Client:OnPlayerSpawned')
    TriggerServerEvent('kv-mc:server:finished')

    -- New characters (and old ones that never used the clothing menu) pick their look now
    local sk = data.metadata and data.metadata.skin
    if mode == 'new' or type(sk) ~= 'table' or sk.version ~= 2 then
        if GetResourceState('kv-clothing') == 'started' then
            Wait(2500)   -- let the welcome text show first
            exports['kv-clothing']:OpenCreator()
        else
            print('^3[kv-multicharacter] kv-clothing is not running, so the character creator was skipped. Add "ensure kv-clothing" to server.cfg.^7')
        end
    end
end

RegisterNetEvent('KV:Client:OnPlayerLoaded', function(data)
    if not state.pending then return end
    local mode = state.pending
    state.pending = nil
    CreateThread(function()
        local ok, err = pcall(runSequence, data, mode)
        if not ok then
            print(('^1[kv-multicharacter] sequence error: %s^7'):format(tostring(err)))
            release()
            TriggerEvent('KV:Client:OnPlayerSpawned')
        end
    end)
end)

-- ---------------------------------------------------------------------------------
-- Tools / cleanup
-- ---------------------------------------------------------------------------------
RegisterCommand('mcpos', function()
    local ped = PlayerPedId()
    local c, h = GetEntityCoords(ped), GetEntityHeading(ped)
    local s = ('vec4(%.1f, %.1f, %.1f, %.1f)'):format(c.x, c.y, c.z, h)
    print('[kv-multicharacter] ' .. s)
    TriggerEvent('chat:addMessage', { args = { 'kv-multicharacter', s } })
end, false)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    SetNuiFocus(false, false)
    deletePreview()
    DestroyAllCams(true)
    ClearFocus()
    hideHud(false)
    clearAtmosphere()
end)
