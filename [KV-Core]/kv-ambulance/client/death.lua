-- ---------------------------------------------------------------------------
-- Death screen (Config.Death)
-- A player who dies is brought straight back "downed": health held at Config.Death.DownedHealth, can't die again.
-- They lie on their side, then on their back, see the YOU ARE DEAD screen and can use /111 to call the ambulance crew.
-- The ambulance scripts read them as having no pulse (Config.Treat.DeadHealth), so CPR / ECG / quick revive work as normal.
-- ---------------------------------------------------------------------------
local D = Config.Death
if not (D and D.Enabled) then return end

local KV = exports['kv-core']:GetCoreObject()

local downed = false
local phase = 'side'          -- 'side' | 'back' | 'done'
local phaseEndsAt = 0         -- GetGameTimer() when the current phase ends
local phaseTotal = 0          -- ms the current phase lasts (for the bar)
local alerted = false
local lastCall = 0

KVA.isDowned = function() return downed end

-- "locked" = on their side: nothing works except chat and looking around. Other resources (kv-radio, pma-voice radio keys, ...)
-- ask this before they do anything for the player:  exports['kv-ambulance']:IsLocked()
local function isLocked()
    return downed and phase == 'side' and D.LockSide ~= false
end

-- also published as a state bag, LocalPlayer.state.kvaLocked / Player(src).state.kvaLocked (kv-inventory and kv-radial read it, server side too)
local lastLock, lastDown = nil, nil
local function syncLock()
    local v = isLocked()
    if v ~= lastLock then
        lastLock = v
        LocalPlayer.state:set('kvaLocked', v, true)
    end
    -- kvaDowned = on their side OR on their back (kv-clothing uses it to skip the clothing animations)
    if downed ~= lastDown then
        lastDown = downed
        LocalPlayer.state:set('kvaDowned', downed, true)
    end
end
exports('IsDowned', function() return downed end)
exports('IsLocked', isLocked)

local function minutes(m) return math.floor((tonumber(m) or 0) * 60 * 1000) end

local function sendUI()
    local now = GetGameTimer()
    SendNUIMessage({
        action = 'death', show = downed,
        phase = phase,
        remaining = math.max(0, (phaseEndsAt - now) / 1000),
        total = phaseTotal / 1000,
        alerted = alerted,
        command = D.Command or '111',
        canRespawn = D.AllowRespawn and phase == 'done',
        respawnKey = D.RespawnKey or 'E',
    })
end

local function currentAnim()
    return phase == 'back' and D.BackAnim or D.SideAnim
end

local function playLying(ped)
    local a = currentAnim()
    if not a or not KV.Functions.LoadAnimDict(a.dict) then return end
    TaskPlayAnim(ped, a.dict, a.clip, 4.0, -4.0, -1, 1, 0.0, false, false, false)
end

local function exitDeath(silent)
    if not downed then return end
    downed = false
    alerted = false
    local ped = PlayerPedId()
    SetEntityInvincible(ped, false)
    SetPlayerHealthRechargeMultiplier(PlayerId(), tonumber(D.RechargeMultiplier) or 1.0)   -- natural regeneration back on
    ClearPedTasks(ped)
    ClearTimecycleModifier()
    SendNUIMessage({ action = 'death', show = false })
    TriggerServerEvent('kv-ambulance:server:downedEnded')
    syncLock()
end

local function enterDeath()
    if downed then return end
    local ped = PlayerPedId()
    local c, h = GetEntityCoords(ped), GetEntityHeading(ped)

    downed = true
    alerted = false
    phase = 'side'
    phaseTotal = minutes(D.SideMinutes)
    phaseEndsAt = GetGameTimer() + phaseTotal

    -- bring the ped back right where it fell (a dead ped cannot play animations)
    NetworkResurrectLocalPlayer(c.x, c.y, c.z, h, true, false)
    ped = PlayerPedId()
    ClearPedTasksImmediately(ped)
    ClearPedBloodDamage(ped)
    SetEntityInvincible(ped, true)
    SetEntityHealth(ped, D.DownedHealth)
    SetPedCanRagdoll(ped, false)
    SetPlayerHealthRechargeMultiplier(PlayerId(), 0.0)
    if GetResourceState('kv-notify') == 'started' then pcall(function() exports['kv-notify']:HideAlert() end) end

    SetTimecycleModifier('REDMIST_blend')
    SetTimecycleModifierStrength(0.45)
    playLying(ped)
    sendUI()
    syncLock()

    -- keep them down: controls off (looking around and the voice key stay on), health pinned, anims kept playing
    CreateThread(function()
        while downed do
            DisableAllControlActions(0)
            if not IsNuiFocused() then           -- look around, except while a menu (the radial menu) has the mouse: then the camera stays put
                EnableControlAction(0, 1, true)
                EnableControlAction(0, 2, true)
            end
            EnableControlAction(0, 249, true)    -- push to talk
            Wait(0)
        end
    end)

    CreateThread(function()
        local lastUi = 0
        while downed do
            Wait(250)
            local p = PlayerPedId()
            local hp = GetEntityHealth(p)

            syncLock()
            -- on their side: shut the handheld radio's channel entry if it is open (the radial menu stays usable, kv-radial filters it itself)
            if isLocked() and IsNuiFocused() then
                pcall(function() exports['kv-radio']:CloseEntry() end)
            end

            -- natural health regeneration is what was bringing people back by itself: switch it off while downed
            SetPlayerHealthRechargeMultiplier(PlayerId(), 0.0)

            -- a big jump (txAdmin heal, a full heal from another script) = they were healed on purpose: stand up.
            -- Small changes (regeneration, a stray bandage / heal event) are undone and the health is held at DownedHealth.
            if hp >= D.DownedHealth + 40 then
                SetPedCanRagdoll(p, true)
                exitDeath()
                break
            end
            if hp ~= D.DownedHealth then SetEntityHealth(p, D.DownedHealth) end
            if IsEntityDead(p) then
                -- something killed the ped anyway: bring it back down in place
                local pc, ph = GetEntityCoords(p), GetEntityHeading(p)
                NetworkResurrectLocalPlayer(pc.x, pc.y, pc.z, ph, true, false)
                p = PlayerPedId()
                ClearPedTasksImmediately(p)
                SetEntityInvincible(p, true)
                SetEntityHealth(p, D.DownedHealth)
            end

            -- side -> back -> done
            local now = GetGameTimer()
            if phase ~= 'done' and now >= phaseEndsAt then
                if phase == 'side' then
                    phase = 'back'
                    phaseTotal = minutes(D.BackMinutes)
                    phaseEndsAt = now + phaseTotal
                    ClearPedTasks(p)
                    playLying(p)
                else
                    phase = 'done'
                    phaseTotal, phaseEndsAt = 0, now
                end
                sendUI()
            end

            -- keep the lying animation going (a ragdoll, a vehicle or another script can interrupt it)
            local a = currentAnim()
            if a and not IsEntityPlayingAnim(p, a.dict, a.clip, 3) then playLying(p) end

            if now - lastUi >= 1000 then lastUi = now sendUI() end
        end
    end)
end

-- ---------------------------------------------------------------------------
-- Detecting death
-- ---------------------------------------------------------------------------
CreateThread(function()
    while true do
        Wait(100)
        if not downed then
            local ped = PlayerPedId()
            if IsEntityDead(ped) then
                local pd = KV.Functions.GetPlayerData()
                if pd and pd.citizenid and not IsScreenFadedOut() then enterDeath() end
            end
        end
    end
end)

-- the crew brought us back (kv-ambulance:server reviveTarget -> Config.Revive.Event)
RegisterNetEvent('kv-ambulance:client:revived', function()
    if downed then
        SetPedCanRagdoll(PlayerPedId(), true)
        exitDeath()
    end
end)

RegisterNetEvent('KV:Client:OnPlayerUnload', function()
    if downed then SetPedCanRagdoll(PlayerPedId(), true) exitDeath() end
end)

-- ---------------------------------------------------------------------------
-- Natural health regeneration speed (Config.Death.RechargeMultiplier). Re-applied every couple of seconds in case another script resets it.
CreateThread(function()
    while true do
        Wait(2000)
        if not downed then
            SetPlayerHealthRechargeMultiplier(PlayerId(), tonumber(D.RechargeMultiplier) or 1.0)
        end
    end
end)

-- /111
-- ---------------------------------------------------------------------------
RegisterCommand(D.Command or '111', function()
    if not downed and not D.CallWhenAlive then
        return KVA.notify('You can only call 111 when you are dead.', 'error', 4000)
    end
    local now = GetGameTimer()
    local cd = (tonumber(D.AlertCooldown) or 60) * 1000
    if lastCall > 0 and now - lastCall < cd then
        return KVA.notify(('You already called. Try again in %d seconds.'):format(math.ceil((cd - (now - lastCall)) / 1000)), 'info', 4000)
    end
    lastCall = now
    TriggerServerEvent('kv-ambulance:server:call111')
end, false)

RegisterNetEvent('kv-ambulance:client:call111Result', function(sent)
    if sent and downed then alerted = true sendUI() end
end)

-- ---------------------------------------------------------------------------
-- Respawn at the hospital once both timers are over
-- ---------------------------------------------------------------------------
RegisterCommand('kva_respawn', function()
    if not (downed and D.AllowRespawn and phase == 'done') then return end
    local ped = PlayerPedId()
    local spot = D.RespawnCoords or Config.Blip.coords
    local x, y, z, hd = spot.x, spot.y, spot.z, spot.w or 0.0

    DoScreenFadeOut(500)
    while not IsScreenFadedOut() do Wait(0) end

    -- the server refills food + water (it checks that we are really downed, so this has to go out before we get up)
    TriggerServerEvent('kv-ambulance:server:respawnNeeds')

    SetPedCanRagdoll(ped, true)
    exitDeath()
    ped = PlayerPedId()
    ClearPedTasksImmediately(ped)
    RequestCollisionAtCoord(x, y, z)
    SetEntityCoords(ped, x, y, z, false, false, false, false)
    SetEntityHeading(ped, hd)
    SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped), D.RespawnHealth or 150))
    Wait(400)
    DoScreenFadeIn(700)
    if Config.Revive and Config.Revive.Event then TriggerEvent(Config.Revive.Event) end
end, false)
RegisterKeyMapping('kva_respawn', 'Respawn at the hospital (when dead)', 'keyboard', D.RespawnKey or 'E')

-- ---------------------------------------------------------------------------
-- 111 call blip for the ambulance crew
-- ---------------------------------------------------------------------------
local callBlips = {}   -- [patient server id] = blip

local function clearBlip(id)
    local b = callBlips[id]
    if b then
        if DoesBlipExist(b) then RemoveBlip(b) end
        callBlips[id] = nil
    end
end

RegisterNetEvent('kv-ambulance:client:call111Blip', function(patient, coords, name)
    clearBlip(patient)
    local B = D.Blip or {}
    local blip = AddBlipForCoord(coords.x, coords.y, coords.z)
    SetBlipSprite(blip, B.sprite or 61)
    SetBlipColour(blip, B.colour or 1)
    SetBlipScale(blip, B.scale or 1.0)
    SetBlipAsShortRange(blip, false)
    SetBlipFlashes(blip, true)
    SetBlipRoute(blip, true)
    SetBlipRouteColour(blip, B.colour or 1)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString(('%s: %s'):format(B.label or '111 call', name or 'Patient'))
    EndTextCommandSetBlipName(blip)
    callBlips[patient] = blip
    PlaySoundFrontend(-1, 'Menu_Accept', 'Phone_SoundSet_Default', true)

    SetTimeout((D.BlipSeconds or 180) * 1000, function()
        if callBlips[patient] == blip then clearBlip(patient) end
    end)
end)

RegisterNetEvent('kv-ambulance:client:call111Clear', function(patient)
    clearBlip(patient)
end)

-- txAdmin "Heal Yourself" / heal player
RegisterNetEvent('txAdmin:events:healedPlayer', function()
    if downed then
        SetPedCanRagdoll(PlayerPedId(), true)
        exitDeath()
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for id in pairs(callBlips) do clearBlip(id) end
    if downed then
        local ped = PlayerPedId()
        SetEntityInvincible(ped, false)
        SetPedCanRagdoll(ped, true)
        SetPlayerHealthRechargeMultiplier(PlayerId(), tonumber(D.RechargeMultiplier) or 1.0)
        ClearTimecycleModifier()
        SendNUIMessage({ action = 'death', show = false })
    end
    LocalPlayer.state:set('kvaLocked', false, true)
    LocalPlayer.state:set('kvaDowned', false, true)
end)

-- admin test: type /kvdie to die (needs the 'command' ace, i.e. group.admin)
RegisterCommand('kvdie', function()
    SetEntityHealth(PlayerPedId(), 0)
end, true)
