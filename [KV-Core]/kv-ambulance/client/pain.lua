-- ---------------------------------------------------------------------------
-- Pain and drug effects on YOU (the server decides the numbers, see Config.Pain and server/treat.lua):
--   pain      a limp as soon as you have an untreated wound, no sprinting when it is bad (no red screen, no camera flinch)
--   morphine  pain goes away, the screen goes woozy and the walk goes drunk
--   adrenaline a short rush: faster sprint, shaky hands
-- ---------------------------------------------------------------------------
local KV = exports['kv-core']:GetCoreObject()
local P = Config.Pain

local state = { pain = 0, raw = 0, relief = 0, woozy = 0, rush = 0 }
local stamp = GetGameTimer()

local fx = {
    screen = false, shake = nil, clip = nil, sprintOff = false, rushOn = false,
}
local noLimp = false   -- set by /resetwalk: no injured walk until the pain is gone (a new wound limps again)

local function setState(st)
    if type(st) ~= 'table' then return end
    state = { pain = st.pain or 0, raw = st.raw or 0, relief = st.relief or 0, woozy = st.woozy or 0, rush = st.rush or 0 }
    stamp = GetGameTimer()
end

RegisterNetEvent('kv-ambulance:client:pain', setState)

-- the server sends the state now and then; in between it fades out here
local function current()
    local el = (GetGameTimer() - stamp) / 1000.0
    local relief = math.max(0.0, state.relief - el)
    local rush = math.max(0.0, state.rush - el)
    local woozy = (state.relief > 0) and (state.woozy * (relief / state.relief)) or 0.0
    local pain = state.pain
    if state.relief > 0 and relief <= 0 then pain = state.raw end   -- morphine wore off
    return pain, woozy, rush
end

local function setShake(kind, amp)
    if fx.shake ~= kind then
        if fx.shake then StopGameplayCamShaking(true) end
        if kind then ShakeGameplayCam(kind, amp) end
        fx.shake = kind
    elseif kind then
        SetGameplayCamShakeAmplitude(amp)
    end
end

local function setClip(set)
    if fx.clip == set then return end
    fx.clip = set
    local ped = PlayerPedId()
    if set then
        RequestAnimSet(set)
        local t = GetGameTimer()
        while not HasAnimSetLoaded(set) and GetGameTimer() - t < 2000 do Wait(10) end
        SetPedMovementClipset(ped, set, 0.4)
    else
        ResetPedMovementClipset(ped, 0.4)
    end
end

local function clearAll()
    if fx.screen then ClearTimecycleModifier() fx.screen = false end
    setShake(nil)
    setClip(nil)
    fx.sprintOff = false
    if fx.rushOn then SetRunSprintMultiplierForPlayer(PlayerId(), 1.0) fx.rushOn = false end
end

CreateThread(function()
    if not P.Enabled then return end
    local wait = 150
    while true do
        Wait(wait)
        local ped = PlayerPedId()
        local pain, woozy, rush = current()
        if IsEntityDead(ped) or (KVA and KVA.isDowned and KVA.isDowned()) then pain, woozy, rush = 0, 0.0, 0.0 end

        local limpAt = P.LimpAt or 1
        if pain < limpAt then noLimp = false end   -- healed: the next wound limps as normal
        if pain < P.Threshold and pain < limpAt and woozy <= 0.03 and rush <= 0 then
            clearAll()
            wait = 400          -- nothing to show: check less often
        else
            wait = 150
            -- morphine: woozy screen, drunk walk
            if woozy > 0.03 then
                SetTimecycleModifier('drug_wobbly')
                SetTimecycleModifierStrength(math.min(1.0, woozy * P.WoozyScreen))
                fx.screen = true
            elseif fx.screen then
                ClearTimecycleModifier()
                fx.screen = false
            end

            -- pain: 0 (not felt) .. 1 (agony)
            local f = 0.0
            if pain >= P.Threshold then f = math.min(1.0, (pain - P.Threshold) / (100 - P.Threshold)) end
            -- camera: drunk > shaky hands > nothing
            if woozy > 0.03 then setShake('DRUNK_SHAKE', math.min(1.2, woozy * 1.2))
            elseif rush > 0 then setShake('HAND_SHAKE', 0.2)
            else setShake(nil) end

            -- how you move: drunk > limp > normal
            if woozy >= 0.7 then setClip('move_m@drunk@verydrunk')
            elseif woozy >= 0.3 then setClip('move_m@drunk@slightlydrunk')
            elseif pain >= limpAt and not noLimp then setClip('move_m@injured')
            else setClip(nil) end

            -- very bad pain: no sprinting (adrenaline overrides it)
            fx.sprintOff = f > 0.6 and rush <= 0

            -- adrenaline: a faster run
            if rush > 0 then
                SetRunSprintMultiplierForPlayer(PlayerId(), P.SprintBoost or 1.15)
                fx.rushOn = true
            elseif fx.rushOn then
                SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
                fx.rushOn = false
            end
        end
    end
end)

CreateThread(function()
    while true do
        if fx.sprintOff then
            SetPlayerSprint(PlayerId(), false)
            Wait(0)
        else
            Wait(300)
        end
    end
end)

-- /resetwalk: puts your walk back to normal and stops the limp until your wounds are treated (a new wound limps again).
-- Morphine's drunk walk is a drug effect, not a limp, so it still shows while it lasts.
RegisterCommand('resetwalk', function()
    local ped = PlayerPedId()
    noLimp = true
    fx.clip = nil                       -- forget what we set, so the loop re-applies only what should still be on
    ResetPedMovementClipset(ped, 0.0)
    ResetPedStrafeClipset(ped)
    ResetPedWeaponMovementClipset(ped)
end, false)

-- ask the server now and then: wounds change when you get hurt or get treated
local function refreshPain()
    local pd = KV.Functions.GetPlayerData()
    if pd and pd.citizenid and not IsScreenFadedOut() then
        KV.Functions.TriggerCallback('kv-ambulance:pain:get', function(ok, st)
            if ok then setState(st) end
        end)
    end
end

-- client/damage.lua calls this right after it reports a new wound, so the slow poll below is only a safety net
function KVA_RefreshPain()
    if P.Enabled then refreshPain() end
end

CreateThread(function()
    if not P.Enabled then return end
    while true do
        Wait(P.PollMs)
        refreshPain()
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    clearAll()
end)
