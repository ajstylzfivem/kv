-- ---------------------------------------------------------------------------
-- Clock on / off duty for ANY job (radial menu -> Clock on / Clock off).
-- The server flips the on-duty flag of the player's current job through kv-core.
-- ---------------------------------------------------------------------------
local KV = exports['kv-core']:GetCoreObject()

local lastToggle = {}   -- [src] = GetGameTimer(), stops spamming

RegisterNetEvent('kv-ambulance:server:toggleDuty', function()
    local src = source
    local D = Config.Duty
    if not (D and D.Enabled) then return end

    local now = GetGameTimer()
    if lastToggle[src] and now - lastToggle[src] < 1500 then return end
    lastToggle[src] = now

    local Player = KV.Functions.GetPlayer(src)
    local job = Player and Player.PlayerData and Player.PlayerData.job
    if not job then return end
    job.name = job.name or 'unknown'
    for _, name in ipairs(D.IgnoreJobs or {}) do
        if job.name == name then return KV.Functions.Notify(src, 'Your job has no duty.', 'error') end
    end

    local want = not job.onduty

    -- the normal way: kv-core's own setter (keeps the player data, the client and other resources in sync)
    local F = Player.Functions
    if F and F.SetJobDuty then
        local ok, err = pcall(F.SetJobDuty, want)
        if not ok then print(('^1[kv-ambulance] SetJobDuty failed: %s^7'):format(tostring(err))) end
    end

    -- fallback if kv-core has no setter (or it did not change anything): write the flag and push the player data
    local fresh = Player.PlayerData and Player.PlayerData.job
    if fresh and fresh.onduty ~= want then
        fresh.onduty = want
        if F and F.UpdatePlayerData then pcall(F.UpdatePlayerData) end
    end

    local on = (Player.PlayerData.job and Player.PlayerData.job.onduty) and true or false
    TriggerClientEvent('kv-ambulance:client:dutyChanged', src, on)
    TriggerEvent('kv-ambulance:dutyChanged', src, job.name, on)   -- for other server scripts
    KV.Functions.Notify(src, on and 'You are now on duty.' or 'You are now off duty.', on and 'success' or 'info')
end)

AddEventHandler('playerDropped', function() lastToggle[source] = nil end)
