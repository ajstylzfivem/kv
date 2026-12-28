-- Shares the counter door state with every player
GlobalState.kvCounterDoor = false
local doorway = vector3(-3849.7, 5.00, 31.0)

RegisterNetEvent('kv_policehq:toggleCounterDoor', function()
    local ped = GetPlayerPed(source)
    if ped == 0 or #(GetEntityCoords(ped) - doorway) > 3.0 then return end
    GlobalState.kvCounterDoor = not GlobalState.kvCounterDoor
end)
