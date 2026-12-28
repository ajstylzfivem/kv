local UNARMED = joaat('WEAPON_UNARMED')
local byHash, originalShake = {}, {}
local function key(hash) return hash % 0x100000000 end

local customHeadshots = false -- worked out once per sync, not every frame

-- the ped list is shared and refreshed a few times a second
local peds, pedsAt = {}, 0
local function nearby_peds()
    local now = GetGameTimer()
    if now >= pedsAt then peds, pedsAt = GetGamePool('CPed'), now + 250 end
    return peds
end

-- only these settings need checking every frame
local function needs_frame(cfg)
    return not cfg.enabled or cfg.takedowns == false or cfg.lunge == false or cfg.semiAuto == true
        or (cfg.fireDelay or 0) > 0 or (cfg.clipSize or 0) > 0 or (cfg.recoil or 0) ~= 0 or (cfg.sideRecoil or 0) ~= 0
end

local function set_damage(hash, cfg)
    local modifier = cfg.damage or 1.0
    if cfg.metaDamage then
        SetWeaponDamageModifier(hash, 1.0)
        local loaded = GetWeaponDamage(hash, 0)
        if loaded > 0 then modifier = cfg.metaDamage / loaded end
    end
    -- with a hit count the script deals the damage, so keep the game's own hit small
    if (cfg.bodyHits or -1) >= 1 then modifier = 0.2 end
    SetWeaponDamageModifier(hash, modifier + 0.0)
end

RegisterNetEvent('kv-weapons:sync', function(weapons)
    byHash, customHeadshots = {}, false
    for name, cfg in pairs(weapons) do
        if (cfg.headshot or -1) >= 1 or (cfg.bodyHits or -1) >= 1 then customHeadshots = true end
        local hash = joaat(name)
        byHash[key(hash)] = cfg
        set_damage(hash, cfg)

        if originalShake[hash] == nil then originalShake[hash] = GetWeaponRecoilShakeAmplitude(hash) end
        local shake = cfg.shake or -1.0
        SetWeaponRecoilShakeAmplitude(hash, shake >= 0 and shake + 0.0 or originalShake[hash])
    end
end)

CreateThread(function()
    TriggerServerEvent('kv-weapons:request')
end)

local lastHash, lastPed, nextShot, triggerHeld, infinite = nil, nil, 0, false, nil

local function started(res) return GetResourceState(res) == 'started' end

-- put the weapon away through the inventory, so it does not hand it straight back
local nextDisarm = 0
local function disarm(ped)
    if GetGameTimer() < nextDisarm then return end
    nextDisarm = GetGameTimer() + 500
    if started('ox_inventory') then
        TriggerEvent('ox_inventory:disarm', true)
    else
        SetCurrentPedWeapon(ped, UNARMED, true)
        if started('qb-inventory') or started('qb-weapons') then
            RemoveAllPedWeapons(ped, true)
            TriggerEvent('qb-weapons:client:SetCurrentWeapon', nil, false)
        end
    end
end

-- ox_inventory fires this on every equip, including a second gun of the same type
AddEventHandler('ox_inventory:currentWeapon', function() lastHash = nil end)

local given = {} -- attachments this script added, so removing one in the editor takes it off
local function equip(ped, hash, cfg)
    local wanted = {}
    for _, comp in ipairs(cfg and cfg.attachments or {}) do wanted[joaat(comp)] = true end
    for comp in pairs(given[hash] or {}) do
        if not wanted[comp] then
            RemoveWeaponComponentFromPed(ped, hash, comp)
            given[hash][comp] = nil
        end
    end
    if infinite then
        SetPedInfiniteAmmo(ped, false, infinite)
        SetPedInfiniteAmmoClip(ped, false)
        infinite = nil
    end
    if not cfg then return end
    set_damage(hash, cfg)
    if cfg.infiniteAmmo then
        -- an empty gun from the inventory needs rounds before it can fire
        if GetAmmoInPedWeapon(ped, hash) < 1 then
            SetPedAmmo(ped, hash, GetMaxAmmoInClip(ped, hash, true))
        end
        SetPedInfiniteAmmo(ped, true, hash)
        SetPedInfiniteAmmoClip(ped, true)
        infinite = hash
    end
    if (cfg.tint or -1) >= 0 then SetPedWeaponTintIndex(ped, hash, cfg.tint) end
    for _, comp in ipairs(cfg.attachments or {}) do
        local id = joaat(comp)
        if not HasPedGotWeaponComponent(ped, hash, id) then
            GiveWeaponComponentToPed(ped, hash, id)
            given[hash] = given[hash] or {}
            given[hash][id] = true
        end
    end
end

local function run_weapons()
    while true do
        local ped = PlayerPedId()
        local hash = GetSelectedPedWeapon(ped)
        local cfg = byHash[key(hash)]

        if cfg ~= lastHash or ped ~= lastPed then
            lastHash, lastPed, triggerHeld, nextShot = cfg, ped, false, 0
            equip(ped, hash, cfg)
        end

        if not cfg or not needs_frame(cfg) then
            Wait(200)
        else
            Wait(0)
            if key(hash) ~= key(UNARMED) and not cfg.enabled then
                DisablePlayerFiring(PlayerId(), true)
                disarm(ped)
            else
                if cfg.takedowns == false then
                    -- these flags only last one frame, so they are set again every loop
                    SetPedResetFlag(ped, 155, true) -- no lethal melee actions
                    SetPedResetFlag(ped, 438, true) -- no takedowns
                    local from = GetEntityCoords(ped)
                    for _, other in ipairs(nearby_peds()) do
                        if other ~= ped and DoesEntityExist(other) and #(GetEntityCoords(other) - from) < 5.0 then
                            SetPedResetFlag(other, 187, true) -- cannot be taken down
                            SetPedResetFlag(other, 457, true) -- cannot be stealth killed
                        end
                    end
                end
                if cfg.lunge == false then
                    local blocked = GetEntitySpeed(ped) > 2.0
                    if not blocked then
                        -- the closest person decides: in reach can be hit, a few steps away would be lunged at
                        local from, nearest = GetEntityCoords(ped), 6.0
                        for _, other in ipairs(nearby_peds()) do
                            if other ~= ped and DoesEntityExist(other) and not IsPedDeadOrDying(other, true) then
                                nearest = math.min(nearest, #(GetEntityCoords(other) - from))
                            end
                        end
                        blocked = nearest > 1.6 and nearest < 6.0
                    end
                    if blocked then
                        for _, control in ipairs({ 24, 140, 141, 142 }) do DisableControlAction(0, control, true) end
                    end
                end
                local size = cfg.clipSize or 0
                if size > 0 then
                    local ok, inClip = GetAmmoInClip(ped, hash)
                    if ok and inClip > size then SetAmmoInClip(ped, hash, size) end
                end

                if triggerHeld and not IsControlPressed(0, 24) and not IsDisabledControlPressed(0, 24) then
                    triggerHeld = false
                end
                if triggerHeld or GetGameTimer() < nextShot then
                    DisablePlayerFiring(PlayerId(), true)
                end

                if IsPedShooting(ped) then
                    nextShot = GetGameTimer() + (cfg.fireDelay or 0)
                    triggerHeld = cfg.semiAuto == true

                    local up, side = cfg.recoil or 0.0, cfg.sideRecoil or 0.0
                    if up ~= 0 then
                        SetGameplayCamRelativePitch(GetGameplayCamRelativePitch() + up, 1.0)
                    end
                    if side ~= 0 then
                        SetGameplayCamRelativeHeading(GetGameplayCamRelativeHeading() + (math.random() * 2 - 1) * side)
                    end
                end
            end
        end
    end
end

-- if something errors, say so and carry on instead of switching every setting off
CreateThread(function()
    while true do
        local ok, err = pcall(run_weapons)
        if not ok then print('^1[kv-weapons] ' .. tostring(err) .. '^7') end
        Wait(2000)
    end
end)

-- type /weaponcheck while holding a gun, then look in F8
RegisterCommand('weaponcheck', function()
    local count = 0
    for _ in pairs(byHash) do count = count + 1 end
    local cfg = byHash[key(GetSelectedPedWeapon(PlayerPedId()))]
    print(('[kv-weapons] weapons received: %d | ox_inventory: %s'):format(count, GetResourceState('ox_inventory')))
    if not cfg then return print('[kv-weapons] no settings for the weapon in your hands') end
    print(('[kv-weapons] allowed=%s damage=%s delay=%s magazine=%s recoil=%s'):format(tostring(cfg.enabled), tostring(cfg.damage), tostring(cfg.fireDelay), tostring(cfg.clipSize), tostring(cfg.recoil)))
end, false)

---------------- in-game editor ----------------
RegisterNetEvent('kv-weapons:open', function(data)
    local held = GetSelectedPedWeapon(PlayerPedId())
    for name in pairs(data.weapons) do
        if key(joaat(name)) == key(held) then data.held = name end
    end
    data.action = 'open'
    SetNuiFocus(true, true)
    SendNUIMessage(data)
end)

RegisterNetEvent('kv-weapons:saved', function(ok, name, cfg, note)
    SendNUIMessage({ action = 'saved', ok = ok, name = name, cfg = cfg, note = note })
end)

RegisterNUICallback('close', function(_, cb)
    SetNuiFocus(false, false)
    cb('ok')
end)

RegisterNUICallback('save', function(data, cb)
    TriggerServerEvent('kv-weapons:save', data.name, data.cfg)
    cb('ok')
end)

RegisterNetEvent('kv-weapons:meta', function(data)
    data.action = 'meta'
    SendNUIMessage(data)
end)

RegisterNUICallback('metaOpen', function(data, cb)
    TriggerServerEvent('kv-weapons:metaOpen', data.name)
    cb('ok')
end)

RegisterNUICallback('metaSave', function(data, cb)
    TriggerLatentServerEvent('kv-weapons:metaSave', 500000, data.name, data.text)
    cb('ok')
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then SetNuiFocus(false, false) end
end)

-- attachment bench: a local copy of the gun, shown high above the player where nothing is in the way
local bench

local COMMON = { 'AT_PI_FLSH', 'AT_AR_FLSH', 'AT_PI_SUPP', 'AT_PI_SUPP_02', 'AT_AR_SUPP', 'AT_AR_SUPP_02', 'AT_SR_SUPP',
    'AT_PI_COMP', 'AT_PI_RAIL', 'AT_AR_AFGRIP', 'AT_SIGHTS', 'AT_SCOPE_MACRO', 'AT_SCOPE_MACRO_02', 'AT_SCOPE_SMALL',
    'AT_SCOPE_SMALL_02', 'AT_SCOPE_MEDIUM', 'AT_SCOPE_LARGE', 'AT_SCOPE_MAX' }
local OWN = { 'CLIP_01', 'CLIP_02', 'CLIP_03', 'CLIP_DRUM', 'CLIP_BOX', 'VARMOD_LUXE', 'VARMOD_LOWRIDER', 'SCOPE', 'BARREL_01', 'BARREL_02' }

local function load_model(model)
    if model == 0 or HasModelLoaded(model) then return end
    RequestModel(model)
    local limit = GetGameTimer() + 1000
    while not HasModelLoaded(model) and GetGameTimer() < limit do Wait(0) end
end

local function remove_object()
    if bench.object and DoesEntityExist(bench.object) then DeleteEntity(bench.object) end
    bench.object = nil
end

local function build(list, tint)
    local b = bench
    local object = CreateWeaponObject(b.hash, 0, b.origin.x, b.origin.y, b.origin.z, true, 1.0, 0)
    for _, name in ipairs(list or {}) do
        local comp = joaat(name)
        if DoesWeaponTakeWeaponComponent(b.hash, comp) then
            load_model(GetWeaponComponentTypeModel(comp))
            GiveWeaponComponentToWeaponObject(object, comp)
        end
    end
    -- the bench may have been closed while models were loading
    if bench ~= b then return DeleteEntity(object) end
    remove_object()
    if (tint or -1) >= 0 then SetWeaponObjectTintIndex(object, tint) end
    SetEntityCollision(object, false, false)
    FreezeEntityPosition(object, true)
    SetEntityCoordsNoOffset(object, b.origin.x, b.origin.y, b.origin.z, false, false, false)
    SetEntityRotation(object, b.pitch, 0.0, b.heading, 2, true)
    b.object = object
end

local function close_bench()
    if not bench then return end
    remove_object()
    RenderScriptCams(false, false, 0, true, true)
    DestroyCam(bench.cam, false)
    bench = nil
end

local function open_bench(data)
    close_bench()
    local hash = joaat(data.name)
    if not IsWeaponValid(hash) then return false end
    RequestWeaponAsset(hash, 31, 0)
    local limit = GetGameTimer() + 3000
    while not HasWeaponAssetLoaded(hash) do
        if GetGameTimer() > limit then return false end
        Wait(0)
    end

    local model = GetWeapontypeModel(hash)
    load_model(model)
    local low, high = GetModelDimensions(model)
    local distance = math.max(0.55, (high.x - low.x) * 1.6)
    local origin = GetEntityCoords(PlayerPedId()) + vector3(0.0, 0.0, 60.0)

    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(cam, origin.x, origin.y - distance, origin.z)
    SetCamRot(cam, 0.0, 0.0, 0.0, 2)
    SetCamFov(cam, 40.0)
    RenderScriptCams(true, false, 0, true, true)
    bench = { hash = hash, origin = origin, cam = cam, heading = 0.0, pitch = 0.0 }
    build(data.list, data.tint)

    CreateThread(function()
        local mine = bench
        while bench == mine do
            HideHudAndRadarThisFrame()
            DrawLightWithRange(origin.x - 0.6, origin.y - 0.8, origin.z + 0.5, 255, 255, 255, 3.0, 4.0)
            DrawLightWithRange(origin.x + 0.8, origin.y - 0.5, origin.z - 0.3, 224, 179, 82, 3.0, 2.0)
            Wait(0)
        end
    end)
    return true
end

RegisterNUICallback('attachOpen', function(data, cb)
    local good, opened = pcall(open_bench, data)
    if not good or not opened then
        print('^1[kv-weapons] attachment screen: ' .. tostring(good and 'weapon model did not load' or opened) .. '^7')
        close_bench()
        return cb({ ok = false, available = {} })
    end
    local names, seen, available = {}, {}, {}
    local short = data.name:gsub('^WEAPON_', '')
    for _, c in ipairs(data.components or {}) do names[#names + 1] = c end
    for _, s in ipairs(OWN) do names[#names + 1] = { name = ('COMPONENT_%s_%s'):format(short, s) } end
    for _, s in ipairs(COMMON) do names[#names + 1] = { name = 'COMPONENT_' .. s } end
    for _, c in ipairs(names) do
        if not seen[c.name] and DoesWeaponTakeWeaponComponent(bench.hash, joaat(c.name)) then
            seen[c.name] = true
            available[#available + 1] = c
        end
    end
    cb({ ok = true, available = available })
end)

RegisterNUICallback('attachSet', function(data, cb)
    if bench then build(data.list, data.tint) end
    cb('ok')
end)

RegisterNUICallback('attachTurn', function(data, cb)
    if bench and bench.object then
        bench.heading = bench.heading + (data.x or 0) * 0.4
        bench.pitch = math.max(-45.0, math.min(45.0, bench.pitch + (data.y or 0) * 0.2))
        SetEntityRotation(bench.object, bench.pitch, 0.0, bench.heading, 2, true)
    end
    cb('ok')
end)

RegisterNUICallback('attachClose', function(_, cb)
    close_bench()
    cb('ok')
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and bench then close_bench() end
end)

---------------- headshot and limb damage ----------------
-- worked out on the person being hit, so it covers every gun without needing a meta
local HEAD = { [31086] = true, [39317] = true }
local LIMB = {}
for _, bone in ipairs({ 45509, 61163, 18905, 40269, 28252, 57005, 58271, 63931, 14201, 51826, 36864, 52301, 2108, 20781, 65245, 35502 }) do LIMB[bone] = true end

local function custom_headshots() return customHeadshots end

-- damage is what the game has just taken off; this adds or gives back the difference
local headOwed = {} -- part of a health point still to take, per ped
local bodyOwed = {} -- per ped: fraction still to take, and health + armour left
local function take_hit(ped, hits, mult, before, beforeArmour)
    if IsPedDeadOrDying(ped, true) then return end
    local last = bodyOwed[ped]
    local carry = (last and before + beforeArmour <= last.total) and last.carry or 0
    local owed = carry + (GetEntityMaxHealth(ped) - 100) / hits * mult
    local take = math.floor(owed + 0.0001)
    local soaked = math.min(beforeArmour, take)
    local health = before - (take - soaked)
    bodyOwed[ped] = { carry = owed - take, total = health + beforeArmour - soaked }
    SetPedArmour(ped, beforeArmour - soaked)
    SetEntityHealth(ped, health > 100 and health or 0)
end

local function adjust(ped, cfg, damage, before, beforeArmour)
    local _, bone = GetPedLastDamageBone(ped)
    local mult = 1.0
    if HEAD[bone] then
        local hits = math.floor(cfg.headshot or -1)
        if hits < 1 then
            -- left at game default: keep the one-shot kill while game criticals are off
            if custom_headshots() then SetEntityHealth(ped, 0) end
            return
        end
        if IsPedDeadOrDying(ped, true) then return end
        -- take an equal share of full health per head hit, whatever the gun did (dead at 100)
        -- health is a whole number, so carry the remainder over to the next hit
        local full = GetEntityMaxHealth(ped)
        if before >= full then headOwed[ped] = 0 end
        local owed = (headOwed[ped] or 0) + (full - 100) / hits
        local take = math.floor(owed + 0.0001)
        headOwed[ped] = owed - take
        local health = before - take
        SetPedArmour(ped, beforeArmour)
        SetEntityHealth(ped, health > 100 and health or 0)
        return
    elseif LIMB[bone] then
        mult = cfg.limbs or 1.0
    end

    if (cfg.bodyHits or -1) >= 1 then
        take_hit(ped, cfg.bodyHits, mult, before, beforeArmour)
        return
    end

    local extra = math.floor(damage * (mult - 1.0) + 0.5)
    if extra == 0 or IsPedDeadOrDying(ped, true) then return end
    local armour, health = GetPedArmour(ped), GetEntityHealth(ped)
    if extra > 0 then
        local soaked = math.min(armour, extra)
        SetPedArmour(ped, armour - soaked)
        SetEntityHealth(ped, math.max(0, health - (extra - soaked)))
    else
        SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped), health - extra))
    end
end

local lastHealth, lastArmour, prevHealth, prevArmour = 0, 0, 0, 0
CreateThread(function()
    while true do
        local ped = PlayerPedId()
        prevHealth, prevArmour = lastHealth, lastArmour
        lastHealth, lastArmour = GetEntityHealth(ped), GetPedArmour(ped)
        Wait(0)
    end
end)

local npcHealth = {}

-- set on every ped, so the shooter's game does not one-shot a head before the script counts it
CreateThread(function()
    local nextClean = 0
    while true do
        local criticals = not custom_headshots()
        for _, other in ipairs(nearby_peds()) do
            if DoesEntityExist(other) then SetPedSuffersCriticalHits(other, criticals) end
        end
        -- forget peds that have gone, so these lists do not grow all session
        if GetGameTimer() > nextClean then
            nextClean = GetGameTimer() + 30000
            for _, list in ipairs({ npcHealth, headOwed, bodyOwed }) do
                for other in pairs(list) do
                    if not DoesEntityExist(other) then list[other] = nil end
                end
            end
        end
        Wait(250)
    end
end)
AddEventHandler('gameEventTriggered', function(name, args)
    if name ~= 'CEventNetworkEntityDamage' then return end
    local ped, victim = PlayerPedId(), args[1]
    if args[2] == victim then return end
    local cfg = args[7] and byHash[key(args[7])]
    if not cfg then return end

    if victim == ped then
        -- the frame sample may already include this hit, so fall back to the one before
        local before, armour = lastHealth, lastArmour
        if GetEntityHealth(ped) + GetPedArmour(ped) >= before + armour then before, armour = prevHealth, prevArmour end
        local damage = math.max(0, before - GetEntityHealth(ped)) + math.max(0, armour - GetPedArmour(ped))
        if damage > 0 then adjust(ped, cfg, damage, before, armour) end
        lastHealth, lastArmour = GetEntityHealth(ped), GetPedArmour(ped)
        prevHealth, prevArmour = lastHealth, lastArmour
    elseif args[2] == ped and DoesEntityExist(victim) and IsEntityAPed(victim) and not IsPedAPlayer(victim)
        and NetworkGetEntityIsNetworked(victim) and NetworkHasControlOfEntity(victim) then
        -- NPCs have no script of their own, so the attacker works their hit out
        local health = GetEntityHealth(victim)
        local before = npcHealth[victim] or GetEntityMaxHealth(victim)
        if before <= health then before = GetEntityMaxHealth(victim) end
        if before > health then adjust(victim, cfg, before - health, before, GetPedArmour(victim)) end
        npcHealth[victim] = GetEntityHealth(victim)
    end
end)

---------------- test dummy ----------------
-- a local player-model ped with player health. Only you can see it
local dummy

local function draw(text, x, y)
    SetTextFont(4)
    SetTextScale(0.4, 0.4)
    SetTextCentre(true)
    SetTextOutline()
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(x, y)
end

local function remove_dummy()
    if dummy and dummy.ped and DoesEntityExist(dummy.ped) then DeleteEntity(dummy.ped) end
    dummy = nil
end

local function spawn_dummy(d)
    if d.ped and DoesEntityExist(d.ped) then DeleteEntity(d.ped) end
    local model = joaat('mp_m_freemode_01')
    RequestModel(model)
    local limit = GetGameTimer() + 3000
    while not HasModelLoaded(model) and GetGameTimer() < limit do Wait(0) end
    local ped = CreatePed(4, model, d.spot.x, d.spot.y, d.spot.z - 1.0, d.heading, false, false)
    SetPedDefaultComponentVariation(ped)
    SetPedSuffersCriticalHits(ped, not custom_headshots())
    SetEntityMaxHealth(ped, 200)
    SetEntityHealth(ped, 200)
    SetPedArmour(ped, d.armour and 100 or 0)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedCanRagdollFromPlayerImpact(ped, false)
    d.ped, d.health, d.armourLeft = ped, 200, d.armour and 100 or 0
    d.hits, d.total, d.deadAt, d.turn = 0, 0, nil, 0
end

RegisterNUICallback('dummy', function(_, cb)
    cb('ok')
    remove_dummy()
    local me = PlayerPedId()
    local d = { spot = GetOffsetFromEntityInWorldCoords(me, 0.0, 10.0, 0.0), heading = GetEntityHeading(me) + 180.0, armour = false, moving = false, last = 'Shoot the dummy' }
    d.side = GetOffsetFromEntityInWorldCoords(me, 4.0, 10.0, 0.0) - d.spot
    dummy = d
    spawn_dummy(d)

    CreateThread(function()
        while dummy == d do
            Wait(0)
            local ped, player = d.ped, PlayerPedId()
            local health, armour = GetEntityHealth(ped), GetPedArmour(ped)

            if not d.deadAt and HasEntityBeenDamagedByEntity(ped, player, true) then
                local amount = math.max(0, d.health - health) + math.max(0, d.armourLeft - armour)
                local distance = #(GetEntityCoords(player) - GetEntityCoords(ped))
                local cfg = byHash[key(GetSelectedPedWeapon(player))]
                if cfg and (cfg.maxRange or 0) > 0 and distance > cfg.maxRange then
                    -- the server check does not see a local ped, so undo the hit here
                    SetEntityHealth(ped, d.health)
                    SetPedArmour(ped, d.armourLeft)
                    health, armour = d.health, d.armourLeft
                    d.last = ('Out of range at %.0f m'):format(distance)
                else
                    if cfg then
                        SetPedSuffersCriticalHits(ped, not custom_headshots())
                        adjust(ped, cfg, amount, d.health, d.armourLeft)
                        local now, left = GetEntityHealth(ped), GetPedArmour(ped)
                        amount = math.max(0, d.health - now) + math.max(0, d.armourLeft - left)
                        health, armour = now, left
                    end
                    d.hits, d.total = d.hits + 1, d.total + amount
                    d.last = ('Hit for %d at %.0f m'):format(amount, distance)
                end
                ClearEntityLastDamageEntity(ped)
            end
            d.health, d.armourLeft = health, armour

            if not d.deadAt and IsPedDeadOrDying(ped, true) then
                d.deadAt = GetGameTimer()
                d.last = ('Down in %d hits'):format(d.hits)
            end
            if d.deadAt and GetGameTimer() > d.deadAt + 3000 then spawn_dummy(d) end

            -- strafe left and right like someone in a fight
            if d.moving and not d.deadAt and GetGameTimer() > d.turn then
                d.turn = GetGameTimer() + 2000
                d.dir = -(d.dir or -1)
                local to = d.spot + d.side * (d.dir + 0.0)
                TaskGoStraightToCoord(ped, to.x, to.y, to.z, 2.0, 2000, d.heading, 0.1)
            end

            local head = GetEntityCoords(d.ped)
            local seen, x, y = GetScreenCoordFromWorldCoord(head.x, head.y, head.z + 1.1)
            if seen then
                draw(('%s~n~Health %d  Armour %d  Total %d'):format(d.last, math.max(0, health - 100), armour, d.total), x, y)
            end
            draw('E: move / stand    G: armour on / off    Backspace: remove dummy', 0.5, 0.93)

            if IsControlJustPressed(0, 38) then
                d.moving = not d.moving
                if not d.moving then ClearPedTasks(d.ped) end
            end
            if IsControlJustPressed(0, 47) then
                d.armour = not d.armour
                spawn_dummy(d)
            end
            if IsControlJustPressed(0, 194) then remove_dummy() end
        end
    end)
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then remove_dummy() end
end)
