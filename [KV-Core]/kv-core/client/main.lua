-- Disable spawnmanager auto spawn, KV spawns the character itself
CreateThread(function()
    exports.spawnmanager:setAutoSpawn(false)
end)

-- Tell the server we are in session so it can load the character
CreateThread(function()
    while not NetworkIsSessionStarted() do Wait(100) end
    Wait(1000)
    TriggerServerEvent('KV:Server:PlayerReady')
end)

-- Hunger / thirst
CreateThread(function()
    while true do
        Wait(Config.StatusInterval)
        local md = KV.LoggedIn and KV.PlayerData.metadata
        if md and not md.isdead then
            local hunger = math.max(0, (md.hunger or 100) - Config.Player.HungerRate)
            local thirst = math.max(0, (md.thirst or 100) - Config.Player.ThirstRate)
            TriggerServerEvent('KV:Server:UpdateStatus', hunger, thirst)
            if hunger <= 0 or thirst <= 0 then
                local ped = PlayerPedId()
                SetEntityHealth(ped, GetEntityHealth(ped) - 5)
            end
        end
    end
end)
