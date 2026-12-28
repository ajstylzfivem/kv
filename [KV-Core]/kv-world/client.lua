local blockedVeh, blockedPed = {}, {}

for _, n in ipairs(Config.BlockedVehicles) do blockedVeh[joaat(n)] = true end
for _, n in ipairs(Config.BlockedPeds) do blockedPed[joaat(n)] = true end

-- One-off setup ---------------------------------------------------------------------------
local function applyWorldRules()
    if Config.NoAmbientEmergency then
        SetCreateRandomCops(false)
        SetCreateRandomCopsNotOnScenarios(false)
        SetCreateRandomCopsOnScenarios(false)
        for _, name in ipairs(Config.BlockedScenarios) do SetScenarioTypeEnabled(name, false) end
    end
    for _, service in ipairs(Config.DisabledDispatch) do EnableDispatchService(service, false) end
    if Config.NoWantedLevel then
        SetMaxWantedLevel(0)
        SetWantedLevelMultiplier(0.0)
    end
end

CreateThread(function()
    applyWorldRules()
    while true do                       -- re-apply now and then in case another script resets it
        Wait(10000)
        applyWorldRules()
    end
end)

-- Wanted level + PvP -------------------------------------------------------------------------
CreateThread(function()
    while true do
        local pid = PlayerId()
        local ped = PlayerPedId()

        if Config.NoWantedLevel then
            if GetPlayerWantedLevel(pid) > 0 then
                SetPlayerWantedLevel(pid, 0, false)
                SetPlayerWantedLevelNow(pid, false)
            end
            SetPoliceIgnorePlayer(pid, true)
            SetPlayerCanBeHassledByGangs(pid, false)
        end

        if Config.PvPAlwaysOn then
            NetworkSetFriendlyFireOption(true)
            SetCanAttackFriendly(ped, true, false)   -- re-applied often: it resets whenever the ped model changes
        end

        Wait(500)
    end
end)

-- Idle camera ------------------------------------------------------------------------------------
-- The game starts its idle camera after ~30s without input. Resetting the idle timer more often
-- than that means it never kicks in (on foot or in a vehicle).
if Config.NoIdleCam then
    CreateThread(function()
        while true do
            InvalidateIdleCam()
            InvalidateVehicleIdleCam()
            Wait(10000)
        end
    end)
end

-- Default GTA HUD bits: hiding only lasts one frame, so this has to run every frame ------------------------------
if Config.HideAreaName or Config.HideAmmo or Config.NoWantedLevel then
    CreateThread(function()
        while true do
            if Config.NoWantedLevel then HideHudComponentThisFrame(1) end   -- wanted stars
            if Config.HideAmmo then
                HideHudComponentThisFrame(2)    -- weapon icon
                DisplayAmmoThisFrame(false)     -- ammo counter
            end
            if Config.HideAreaName then HideHudComponentThisFrame(7) end    -- district name ("Legion Square")
            Wait(0)
        end
    end)
end

-- Suppressed models -------------------------------------
CreateThread(function()
    while true do
        if Config.NoAmbientEmergency then
            for hash in pairs(blockedVeh) do SetVehicleModelIsSuppressed(hash, true) end
            for hash in pairs(blockedPed) do SetPedModelIsSuppressed(hash, true) end
        end
        Wait(1000)
    end
end)

-- Clean up what is already in the world ---------------------------------------------------------
local function hasPlayerInside(veh)
    for seat = -1, GetVehicleModelNumberOfSeats(GetEntityModel(veh)) - 2 do
        local p = GetPedInVehicleSeat(veh, seat)
        if p ~= 0 and IsPedAPlayer(p) then return true end
    end
    return false
end

local function remove(entity)
    if not DoesEntityExist(entity) then return end
    if NetworkGetEntityIsNetworked(entity) and not NetworkHasControlOfEntity(entity) then
        NetworkRequestControlOfEntity(entity)   -- the owner client (or the next sweep) will finish it
        return
    end
    SetEntityAsMissionEntity(entity, true, true)
    DeleteEntity(entity)
end

if Config.Clean and Config.Clean.Enabled then
    CreateThread(function()
        while true do
            Wait(Config.Clean.Interval or 2000)

            for _, veh in ipairs(GetGamePool('CVehicle')) do
                if blockedVeh[GetEntityModel(veh)] and not hasPlayerInside(veh) then
                    for seat = -1, GetVehicleModelNumberOfSeats(GetEntityModel(veh)) - 2 do
                        local p = GetPedInVehicleSeat(veh, seat)
                        if p ~= 0 and not IsPedAPlayer(p) then remove(p) end
                    end
                    remove(veh)
                end
            end

            for _, ped in ipairs(GetGamePool('CPed')) do
                if blockedPed[GetEntityModel(ped)] and not IsPedAPlayer(ped) then remove(ped) end
            end
        end
    end)
end
