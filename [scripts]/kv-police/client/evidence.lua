-- Evidence lockers on kv-inventory: the locker is shown as the inventory's side panel.
RegisterNetEvent('kvp:evidencePanel', function(panel, update)
    if GetResourceState('kv-inventory') ~= 'started' then return end
    if update then
        exports['kv-inventory']:UpdatePanel(panel)
    else
        exports['kv-inventory']:OpenWithPanel(panel)
    end
end)

RegisterNetEvent('kvp:evidenceClose', function()
    if GetResourceState('kv-inventory') == 'started' then exports['kv-inventory']:CloseInventory() end
end)

AddEventHandler('kv-inventory:client:panelClosed', function(id)
    if type(id) == 'string' and id:sub(1, 10) == 'kvp_stash_' then TriggerServerEvent('kvp:evidenceClosed') end
end)
