-- Connecting (ban check) ----------------------------------------------------
AddEventHandler('playerConnecting', function(name, setKickReason, deferrals)
    local src = source
    deferrals.defer()
    Wait(0)
    deferrals.update(('Hello %s, checking your account...'):format(name))

    if not KV.Functions.GetIdentifier(src, 'license') then
        return KV.Functions.Kick(src, 'Could not find your Rockstar license.', setKickReason, deferrals)
    end

    local banned, reason = KV.Functions.IsPlayerBanned(src)
    if banned then return KV.Functions.Kick(src, reason, setKickReason, deferrals) end

    deferrals.done()
end)

-- Drop -----------------------------------------------------------------------
AddEventHandler('playerDropped', function(reason)
    local src = source
    local Player = KV.Players[src]
    if not Player then return end
    TriggerEvent('KV:Server:PlayerDropped', Player, reason)
    KV.Player.Save(src)
    KV.Players[src] = nil
end)

-- Client says it is in session -----------------------------------------------
RegisterNetEvent('KV:Server:PlayerReady', function()
    local src = source
    if KV.Players[src] then return end

    local license = KV.Functions.GetIdentifier(src, 'license')
    if not license then return KV.Functions.Kick(src, 'Could not find your Rockstar license.') end

    if not Config.AutoCreateCharacter then
        -- hand over to your multicharacter resource
        TriggerEvent('KV:Server:RequestCharacterSelect', src)
        return
    end

    local row = MySQL.single.await('SELECT citizenid FROM players WHERE license = ? ORDER BY cid ASC LIMIT 1', { license })
    if row then
        KV.Player.Login(src, row.citizenid)
    else
        KV.Player.Login(src, false, { charinfo = { firstname = GetPlayerName(src), lastname = 'Citizen' } })
    end
end)

-- Status sync (hunger / thirst) ------------------------------------------------
RegisterNetEvent('KV:Server:UpdateStatus', function(hunger, thirst)
    local Player = KV.Functions.GetPlayer(source)
    if not Player then return end
    hunger, thirst = tonumber(hunger), tonumber(thirst)
    if hunger then Player.PlayerData.metadata.hunger = math.max(0, math.min(100, hunger)) end
    if thirst then Player.PlayerData.metadata.thirst = math.max(0, math.min(100, thirst)) end
    Player.Functions.UpdatePlayerData()
end)

-- Paychecks --------------------------------------------------------------------
-- Pay is NOT paid into the bank automatically any more. Every PayCheckTimeOut minutes it is added to the
-- player's unpaid paycheck (metadata.paycheck) and they collect it by opening a bank branch (kv-bank).
CreateThread(function()
    while true do
        Wait(Config.Money.PayCheckTimeOut * 60000)
        for src, Player in pairs(KV.Players) do
            local job = Player.PlayerData.job
            local def = KV.Shared.Jobs[job.name]
            if def and job.payment and job.payment > 0 and (job.onduty or def.offDutyPay) then
                local waiting = (tonumber(Player.PlayerData.metadata.paycheck) or 0) + job.payment
                Player.Functions.SetMetaData('paycheck', waiting)
                if Config.PaycheckNotify then KV.Functions.Notify(src, ('Your paycheck is ready. Go to the bank to collect it ($%s waiting).'):format(KV.Shared.CommaValue(waiting)), 'info') end
            end
        end
    end
end)

-- Auto save ---------------------------------------------------------------------
CreateThread(function()
    while true do
        Wait(Config.AutoSaveInterval * 60000)
        for src in pairs(KV.Players) do KV.Player.Save(src) end
    end
end)

AddEventHandler('onResourceStart', function(res)
    if res == GetCurrentResourceName() then
        print(('^2[kv-core]^7 started - %s'):format(Config.ServerName))
    end
end)

-- Client finished spawning: from now on its ped position is the real "last location"
RegisterNetEvent('KV:Server:PlayerSpawned', function()
    local Player = KV.Players[source]
    if Player then Player.InWorld = true end
end)

-- Cache the position every 15s so a disconnect (ped already gone) still saves a recent spot
CreateThread(function()
    while true do
        Wait(15000)
        for src, Player in pairs(KV.Players) do
            if Player.InWorld then
                local ped = GetPlayerPed(src)
                if ped and ped ~= 0 then
                    local c = GetEntityCoords(ped)
                    if c.x ~= 0.0 or c.y ~= 0.0 then
                        Player.PlayerData.position = { x = c.x, y = c.y, z = c.z, w = GetEntityHeading(ped) }
                    end
                end
            end
        end
    end
end)
