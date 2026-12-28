local KV = exports['kv-core']:GetCoreObject()
local isOpen, tablet = false, nil

local function request(action, args, cb) KV.Functions.TriggerCallback('kv-mdt:req', cb, action, args) end

local function close()
    if not isOpen then return end
    isOpen = false
    SetNuiFocus(false, false)
    ClearPedTasks(PlayerPedId())
    if tablet then DeleteEntity(tablet); tablet = nil end
    SendNUIMessage({ action = 'close' })
end

local function open()
    if isOpen or LocalPlayer.state.kvWatching then return end
    request('home', {}, function(res)
        if not res or res.error then
            return exports['kv-notify']:Notify(res and res.error or 'MDT unavailable', 'error')
        end
        isOpen = true
        local ped = PlayerPedId()
        if not IsPedInAnyVehicle(ped, false) then
            local dict, model = 'amb@code_human_in_bus_passenger_idles@female@tablet@base', `prop_cs_tablet`
            RequestAnimDict(dict)
            RequestModel(model)
            local t = GetGameTimer() + 2000
            while (not HasAnimDictLoaded(dict) or not HasModelLoaded(model)) and GetGameTimer() < t do Wait(10) end
            tablet = CreateObject(model, 0.0, 0.0, 0.0, true, true, false)
            AttachEntityToEntity(tablet, ped, GetPedBoneIndex(ped, 60309), 0.03, 0.002, -0.0, 10.0, 160.0, 0.0, true, true, false, true, 1, true)
            TaskPlayAnim(ped, dict, 'base', 3.0, 3.0, -1, 49, 0.0, false, false, false)
        end
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'open', home = res })
    end)
end

RegisterCommand('mdt', open, false)
RegisterKeyMapping('mdt', 'Open MDT', 'keyboard', Config.Key)
RegisterNUICallback('close', function(_, cb) close(); cb('ok') end)
RegisterNUICallback('watch', function(d, cb) close(); TriggerEvent('kv-mdt:watch', d.id); cb('ok') end)
RegisterNUICallback('req', function(d, cb) request(d.action, d.args, function(res) cb(res or {}) end) end)

CreateThread(function()
    while GetResourceState('kv-radial') ~= 'started' do Wait(1000) end
    exports['kv-radial']:AddItem('kv_mdt', {
        label = 'MDT', icon = 'gear', order = 9,
        canShow = function()
            local pd = exports['kv-core']:GetCoreObject().Functions.GetPlayerData()
            local job = pd and pd.job
            -- police get the MDT inside their Police menu (kv-police), other departments keep it here
            return job and job.name ~= 'police' and Config.Departments[job.name] and true or false
        end,
        onSelect = function()
            exports['kv-radial']:Close()
            open()
        end,
    })
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then close() end
end)

-- ---------------------------------------------------------------------------
-- bodycams
-- ---------------------------------------------------------------------------
do
local KV = exports['kv-core']:GetCoreObject()
local wearing, view = false, nil

local function request(action, args, cb) KV.Functions.TriggerCallback('kv-mdt:req', cb, action, args or {}) end
local function notify(text, kind) exports['kv-notify']:Notify(text, kind or 'error') end

-- your own camera -----------------------------------------------------------
local function toggle()
    request('bodycamToggle', {}, function(res)
        if not res or res.error then notify(res and res.error or 'Bodycam unavailable') end
    end)
end
RegisterCommand(Config.Bodycam.Command, toggle, false)
RegisterKeyMapping(Config.Bodycam.Command, 'Toggle bodycam', 'keyboard', Config.Bodycam.Key)

RegisterNetEvent('kv-mdt:bodycamState', function(on, info)
    wearing = on
    SendNUIMessage({ action = 'bcRec', on = on, info = info })
    PlaySoundFrontend(-1, on and 'CONFIRM_BEEP' or 'CANCEL', 'HUD_MINI_GAME_SOUNDSET', true)
end)
RegisterNetEvent('kv-mdt:bodycamViewers', function(n) SendNUIMessage({ action = 'bcViewers', n = n }) end)

-- watching someone else's ---------------------------------------------------
local function putBack(pos, heading)
    local me = PlayerPedId()
    SetEntityCoordsNoOffset(me, pos.x, pos.y, pos.z, false, false, false)
    SetEntityHeading(me, heading or 0.0)
    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    local t = GetGameTimer() + 3000
    while not HasCollisionLoadedAroundEntity(me) and GetGameTimer() < t do Wait(50) end
    FreezeEntityPosition(me, false)
    SetEntityCollision(me, true, true)
    SetEntityVisible(me, true, false)
    SetEntityInvincible(me, false)
    DeleteResourceKvp('bodycam_return')
end

local function stop(reason)
    local v = view
    if not v then return end
    view = nil
    DoScreenFadeOut(150); Wait(200)
    RenderScriptCams(false, false, 0, true, true)
    DestroyCam(v.cam, false)
    if not v.self then
        ClearFocus()
        TriggerServerEvent('kv-mdt:bodycamStop')
        putBack(v.origin, v.heading)
    end
    LocalPlayer.state:set('kvWatching', false, false)
    SendNUIMessage({ action = 'bcView', on = false })
    DoScreenFadeIn(250)
    if reason then notify(reason) end
end

local function show(info)
    view.id, view.pos = info.id, vector3(info.x, info.y, info.z)
    SendNUIMessage({ action = 'bcView', on = true, info = info })
end

local function follow()
    local v = view
    CreateThread(function() -- position and permission check
        while view == v do
            if v.self then
                v.pos = GetEntityCoords(PlayerPedId())
                if not wearing then CreateThread(function() stop('Your bodycam was switched off') end) break end
            else request('bodycamPoll', {}, function(res)
                if view ~= v then return end
                if not res or res.error then return stop(res and res.error or 'Bodycam feed ended') end
                v.pos = vector3(res.x, res.y, res.z)
            end) end
            local c = GetEntityCoords(PlayerPedId())
            local s = GetStreetNameFromHashKey(GetStreetNameAtCoord(v.pos.x, v.pos.y, v.pos.z))
            if v.self or #(c - v.pos) > 1.0 then SendNUIMessage({ action = 'bcStreet', street = s }) end
            Wait(1000)
        end
    end)
    CreateThread(function() -- camera
        while view == v do
            local me = PlayerPedId()
            local player = GetPlayerFromServerId(v.id)
            local ped = v.self and me or player ~= -1 and GetPlayerPed(player) or 0
            local at = ped ~= 0 and GetEntityCoords(ped) or v.pos
            if not v.self then
                SetEntityCoordsNoOffset(me, at.x, at.y, at.z - 40.0, false, false, false)
                SetFocusPosAndVel(at.x, at.y, at.z, 0.0, 0.0, 0.0)
                DisableAllControlActions(0)
                EnableControlAction(0, 249, true) -- push to talk
            end
            if ped ~= 0 then
                local chest, fwd = GetPedBoneCoords(ped, 24818, 0.0, 0.0, 0.0), GetEntityForwardVector(ped)
                SetCamCoord(v.cam, chest.x + fwd.x * 0.25, chest.y + fwd.y * 0.25, chest.z + 0.12)
                SetCamRot(v.cam, GetEntityPitch(ped) - 5.0, 0.0, GetEntityHeading(ped), 2)
            else -- still streaming in
                SetCamCoord(v.cam, at.x, at.y, at.z + 1.0)
            end
            HideHudAndRadarThisFrame()
            if IsEntityDead(me) then CreateThread(function() stop() end) break end
            if IsDisabledControlJustPressed(0, 177) or IsControlJustPressed(0, 177) then CreateThread(function() stop() end) end
            local step = IsDisabledControlJustPressed(0, 174) and -1 or IsDisabledControlJustPressed(0, 175) and 1
            if step and not v.self and not v.busy then
                v.busy = true
                request('bodycams', {}, function(res)
                    local list = res and res.list or {}
                    local at_ = 1
                    for i, o in ipairs(list) do if o.id == v.id then at_ = i end end
                    local nxt = list[(at_ - 1 + step) % math.max(#list, 1) + 1]
                    if view ~= v or not nxt or nxt.id == v.id then v.busy = false return end
                    request('bodycamStart', { id = nxt.id }, function(info)
                        if view == v and info and not info.error then show(info) end
                        v.busy = false
                    end)
                end)
            end
            Wait(0)
        end
    end)
end

AddEventHandler('kv-mdt:watch', function(id)
    local me = PlayerPedId()
    if view then return end
    local own = id == GetPlayerServerId(PlayerId())
    if not own and (IsEntityDead(me) or IsPedInAnyVehicle(me, false) or IsPedCuffed(me)) then
        return notify('You need to be on foot and free to view a bodycam')
    end
    local origin, heading = GetEntityCoords(me), GetEntityHeading(me)
    request('bodycamStart', { id = id }, function(info)
        if not info or info.error then return notify(info and info.error or 'Bodycam unavailable') end
        if view then return end
        if not own then ClearPedTasksImmediately(me) end
        DoScreenFadeOut(150); Wait(200)
        if not own then
        -- remembered in case of a crash while hidden under the map
        SetResourceKvp('bodycam_return', json.encode({ x = origin.x, y = origin.y, z = origin.z, h = heading, cid = KV.Functions.GetPlayerData().citizenid }))
        SetEntityVisible(me, false, false)
        SetEntityCollision(me, false, false)
        FreezeEntityPosition(me, true)
        SetEntityInvincible(me, true)
        end
        local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
        SetCamFov(cam, 80.0)
        SetCamNearClip(cam, 0.05)
        view = { cam = cam, origin = origin, heading = heading, self = own }
        LocalPlayer.state:set('kvWatching', true, false)
        show(info)
        RenderScriptCams(true, false, 0, true, true)
        follow()
        DoScreenFadeIn(300)
    end)
end)

-- crashed or disconnected mid-view: go back to where you were
CreateThread(function()
    local raw = GetResourceKvpString('bodycam_return')
    if not raw then return end
    local d = json.decode(raw)
    while true do
        local pd = KV.Functions.GetPlayerData()
        if pd and pd.citizenid then
            if pd.citizenid == d.cid then Wait(5000); putBack(d, d.h) end
            return
        end
        Wait(1000)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() or not view then return end
    RenderScriptCams(false, false, 0, true, true)
    if not view.self then ClearFocus(); putBack(view.origin, view.heading) end
    DoScreenFadeIn(0)
end)
end
