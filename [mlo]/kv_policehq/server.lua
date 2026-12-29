-- Shares the counter door state with every player
GlobalState.kvCounterDoor = false
local doorway = vector3(-3850.72, 13.34, 31.0)

RegisterNetEvent('kv_policehq:toggleCounterDoor', function()
    local ped = GetPlayerPed(source)
    if ped == 0 or #(GetEntityCoords(ped) - doorway) > 3.0 then return end
    GlobalState.kvCounterDoor = not GlobalState.kvCounterDoor
end)

GlobalState.kvSideDoor = false
local sideDoorway = vector3(-3831.44, 30.00, 31.0)

RegisterNetEvent('kv_policehq:toggleSideDoor', function()
    local ped = GetPlayerPed(source)
    if ped == 0 or #(GetEntityCoords(ped) - sideDoorway) > 3.0 then return end
    GlobalState.kvSideDoor = not GlobalState.kvSideDoor
end)

GlobalState.kvRoofDoor = false
local roofDoorway = vector3(-3853.35, 50.65, 39.47)

RegisterNetEvent('kv_policehq:toggleRoofDoor', function()
    local ped = GetPlayerPed(source)
    if ped == 0 or #(GetEntityCoords(ped) - roofDoorway) > 3.0 then return end
    GlobalState.kvRoofDoor = not GlobalState.kvRoofDoor
end)
