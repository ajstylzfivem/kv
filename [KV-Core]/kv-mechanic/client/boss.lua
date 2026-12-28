local KV = exports['kv-core']:GetCoreObject()
local open = false

local function ask(data, cb)
    KV.Functions.TriggerCallback('kv-mechanic:boss', function(res) cb(res or { ok = false, error = 'No answer.' }) end, data)
end

local function openBoss()
    if open then return end
    ask({ act = 'open' }, function(res)
        if not res.ok then return KV.Functions.Notify(res.error, 'error') end
        open = true
        SetNuiFocus(true, true)
        res.action = 'boss:open'
        SendNUIMessage(res)
    end)
end
RegisterCommand(Config.Boss.Command, openBoss, false)     -- admins: anywhere. Bosses: only at their boss spot
AddEventHandler('kv-mechanic:boss:open', openBoss)

RegisterNUICallback('bossDo', function(data, cb)
    if not open then return cb({ ok = false }) end
    ask(data, cb)
end)
RegisterNUICallback('bossClose', function(_, cb) open = false SetNuiFocus(false, false) cb({}) end)
