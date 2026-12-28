-- handcuff prop. Every client draws it locally on anyone who is cuffed, so nothing gets left behind
local props, since = {}, {}

local function attach(ped)
    local model = joaat(Config.CuffProp.model)
    RequestModel(model)
    if not HasModelLoaded(model) then return end
    local c = GetEntityCoords(ped)
    local obj = CreateObject(model, c.x, c.y, c.z, false, false, false)
    local p = Config.CuffProp[Config.CuffStyle]
    AttachEntityToEntity(obj, ped, GetPedBoneIndex(ped, 60309), p.offset.x, p.offset.y, p.offset.z,
        p.rot.x, p.rot.y, p.rot.z, true, true, false, true, 1, true)
    return obj
end

local function clear(ped)
    if props[ped] and DoesEntityExist(props[ped]) then DeleteEntity(props[ped]) end
    props[ped], since[ped] = nil, nil
end

CreateThread(function()
    while true do
        local want = {}
        for _, p in ipairs(GetActivePlayers()) do
            if Player(GetPlayerServerId(p)).state.cuffed then want[GetPlayerPed(p)] = 2000 end -- wait for the hands to meet
        end
        if Dummy.ped and Dummy.cuffed then want[Dummy.ped] = 0 end
        for ped, delay in pairs(want) do
            since[ped] = since[ped] or GetGameTimer()
            if not (props[ped] and DoesEntityExist(props[ped])) and GetGameTimer() - since[ped] >= delay then
                props[ped] = attach(ped)
            end
        end
        for ped in pairs(since) do
            if not want[ped] then clear(ped) end
        end
        Wait(250)
    end
end)

-- admin: /cuffprop x y z rx ry rz  moves the cuffs live, then copy the numbers into config.lua
RegisterCommand('cuffprop', function(_, a)
    if not LocalPlayer.state.pdAdmin or #a ~= 6 then return end
    for i = 1, 6 do a[i] = (tonumber(a[i]) or 0.0) + 0.0 end
    local p = Config.CuffProp[Config.CuffStyle]
    p.offset, p.rot = vec3(a[1], a[2], a[3]), vec3(a[4], a[5], a[6])
    for ped in pairs(since) do clear(ped) end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for ped in pairs(since) do clear(ped) end
end)
