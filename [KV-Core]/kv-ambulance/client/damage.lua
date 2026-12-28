-- ---------------------------------------------------------------------------
-- Injury detection: works out WHERE (bone -> body region) and HOW (cause) a hit landed
-- and tells the server, which stores it for the CT / MRI scans to read.
-- ---------------------------------------------------------------------------
local KV = exports['kv-core']:GetCoreObject()

-- GTA bone tag -> body region
local BONE_REGION = {
    [31086] = 'head', [12844] = 'head', [65068] = 'head',
    [39317] = 'neck',
    [24816] = 'chest', [24817] = 'chest', [24818] = 'chest',
    [57597] = 'abdomen', [23553] = 'abdomen',
    [11816] = 'pelvis',
    [64729] = 'left_arm', [45509] = 'left_arm', [61163] = 'left_arm', [18905] = 'left_arm',
    [10706] = 'right_arm', [40269] = 'right_arm', [28252] = 'right_arm', [57005] = 'right_arm',
    [58271] = 'left_leg', [63931] = 'left_leg', [14201] = 'left_leg', [2108] = 'left_leg',
    [51826] = 'right_leg', [36864] = 'right_leg', [52301] = 'right_leg', [20781] = 'right_leg',
}

-- when a hit has no usable bone (falls, crashes, blasts, fire) pick a plausible area
local RANDOM_REGIONS = {
    fall      = { 'left_leg', 'right_leg', 'left_leg', 'right_leg', 'pelvis', 'left_arm', 'right_arm' },
    vehicle   = { 'left_leg', 'right_leg', 'pelvis', 'chest', 'abdomen', 'left_arm', 'right_arm' },
    explosion = { 'chest', 'abdomen', 'left_arm', 'right_arm', 'left_leg', 'right_leg', 'head' },
    fire      = { 'chest', 'left_arm', 'right_arm', 'abdomen', 'left_leg', 'right_leg' },
    fallback  = { 'chest', 'abdomen' },
}

local function pick(list) return list[math.random(1, #list)] end

local function clearDamageFlags(ped)
    ClearEntityLastDamageEntity(ped)
    ClearEntityLastWeaponDamage(ped)
    ClearPedLastWeaponDamage(ped)
    ClearPedLastDamageBone(ped)
end

local function classify(ped)
    local c = GetEntityCoords(ped)
    if IsExplosionInSphere(-1, c.x, c.y, c.z, 8.0) then return 'explosion' end
    if HasEntityBeenDamagedByWeapon(ped, 0, 2) then return 'gunshot' end
    if HasEntityBeenDamagedByAnyVehicle(ped) then return 'vehicle' end
    if HasEntityBeenDamagedByWeapon(ped, 0, 1) then return 'melee' end
    if IsEntityOnFire(ped) then return 'fire' end
    return nil
end

CreateThread(function()
    local lastHealth, lastArmour = nil, nil
    local lastFall = -10000

    while true do
        Wait(100)
        local ped = PlayerPedId()
        local health, armour = GetEntityHealth(ped), GetPedArmour(ped)

        if IsPedFalling(ped) or IsPedRagdoll(ped) then lastFall = GetGameTimer() end

        local hurt = lastHealth and (health < lastHealth or armour < lastArmour)
        local inGame = false
        if hurt then
            local pd = KV.Functions.GetPlayerData()
            inGame = pd and pd.citizenid and not IsEntityDead(ped) and not IsScreenFadedOut()
        end

        if inGame and hurt then
            local damage = math.max(0, lastHealth - health) + math.max(0, lastArmour - armour) * 0.5

            if damage >= Config.Injuries.MinDamage then
                local cause = classify(ped)
                if not cause and GetGameTimer() - lastFall < 1500 and damage >= 8 then cause = 'fall' end

                if cause then
                    local ok, bone = GetPedLastDamageBone(ped)
                    local region = ok and BONE_REGION[bone]
                    if not region then
                        region = pick(RANDOM_REGIONS[cause] or RANDOM_REGIONS.fallback)
                    end
                    TriggerServerEvent('kv-ambulance:server:addInjury', region, cause, damage)
                    if KVA_RefreshPain then
                        SetTimeout(700, KVA_RefreshPain)     -- the server has saved the wound by then: pick up the new pain state
                    end
                end
                -- no cause = hunger/thirst or something that is not an injury: ignored
            end
            clearDamageFlags(ped)
        end

        lastHealth, lastArmour = health, armour
    end
end)
