local function open()
    TriggerServerEvent('kv-laptop:open')
end
exports('openLaptop', open)
if Config.Command then RegisterCommand(Config.Command, open, false) end

-- laptop prop and animation while the laptop is on screen
local prop, using

local function stopLaptop()
    if not using then return end
    using = nil
    if prop and DoesEntityExist(prop) then DeleteEntity(prop) end
    prop = nil
    StopAnimTask(PlayerPedId(), Config.Prop.Dict, Config.Prop.Anim, 2.0)
end

local function startLaptop()
    if using or not Config.Prop.Enabled then return end
    local token, c = {}, Config.Prop
    using = token
    CreateThread(function()
        local model = joaat(c.Model)
        RequestModel(model)
        RequestAnimDict(c.Dict)
        local timeout = GetGameTimer() + 5000
        while not (HasModelLoaded(model) and HasAnimDictLoaded(c.Dict)) do
            if GetGameTimer() > timeout then
                if using == token then using = nil end
                return print('[kv-laptop] could not load the laptop prop or animation, check Config.Prop')
            end
            Wait(0)
        end
        if using ~= token then return end -- closed while loading

        local ped = PlayerPedId()
        local pos = GetEntityCoords(ped)
        local seat = IsPedInAnyVehicle(ped, false) and c.Vehicle or c
        SetCurrentPedWeapon(ped, joaat('WEAPON_UNARMED'), true)
        prop = CreateObject(model, pos.x, pos.y, pos.z, true, true, false)
        local function attach(at)
            AttachEntityToEntity(prop, ped, 0, at.x, at.y, at.z,
                seat.Rotation.x, seat.Rotation.y, seat.Rotation.z, false, false, false, false, 2, true)
        end
        local follow = seat == c and c.FollowHands
        -- where the left hand is right now, relative to the player
        local function onLeftHand()
            local l = GetPedBoneCoords(ped, 60309, 0.0, 0.0, 0.0)
            return GetOffsetFromEntityGivenWorldCoords(ped, l.x, l.y, l.z) + c.HandOffset
        end
        TaskPlayAnim(ped, c.Dict, c.Anim, 8.0, 3.0, -1, 49, 0.0, false, false, false)
        if follow then
            -- raise the arm first so the laptop doesn't appear by your leg
            SetEntityVisible(prop, false, false)
            Wait(600)
            if using ~= token then return end -- closed while the arm was coming up
            attach(onLeftHand())
            SetEntityVisible(prop, true, false)
        else
            attach(seat.Offset)
        end
        SetModelAsNoLongerNeeded(model)

        local nextCheck = 0
        while using == token do
            ped = PlayerPedId()
            if GetGameTimer() > nextCheck then
                nextCheck = GetGameTimer() + 500
                if not IsEntityPlayingAnim(ped, c.Dict, c.Anim, 3) then
                    TaskPlayAnim(ped, c.Dict, c.Anim, 3.0, 3.0, -1, 49, 0.0, false, false, false)
                end
            end
            if follow then
                attach(onLeftHand()) -- every frame, so it stays on the hand
                if c.Typing then
                    -- move the right hand (arm IK 4) over the keys
                    local t = GetGameTimer() / 1000.0
                    -- aim relative to the player, not the laptop, so nothing breaks when the laptop is deleted
                    local w = GetOffsetFromEntityInWorldCoords(prop,
                        c.Typing.x + math.sin(t * 3.0) * 0.03,
                        c.Typing.y,
                        c.Typing.z + math.abs(math.sin(t * 11.0)) * 0.02)
                    local p = GetOffsetFromEntityGivenWorldCoords(ped, w.x, w.y, w.z)
                    SetIkTarget(ped, 4, ped, 0, p.x, p.y, p.z, 0, 200, 400)
                end
                Wait(0)
            else
                Wait(500)
            end
        end
        RemoveAnimDict(c.Dict)
    end)
end

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then stopLaptop() end
end)

RegisterNetEvent('kv-laptop:show', function(data)
    SetNuiFocus(true, true)
    SendNUIMessage(data)
    startLaptop()
end)

RegisterNUICallback('pay', function(data, cb)
    TriggerServerEvent('kv-laptop:pay', data)
    cb(1)
end)

RegisterNetEvent('kv-laptop:joined', function()
    SendNUIMessage({ type = 'joined' })
end)

-- gang invite prompt: Y / N without taking the mouse or stopping movement
local inviteUntil = 0
RegisterNetEvent('kv-laptop:invite', function(data)
    data.type = 'invite'
    inviteUntil = GetGameTimer() + data.seconds * 1000
    SendNUIMessage(data)
end)
RegisterNetEvent('kv-laptop:inviteClose', function()
    inviteUntil = 0
    SendNUIMessage({ type = 'inviteClose' })
end)
local function answerInvite(yes)
    if GetGameTimer() > inviteUntil then return end
    inviteUntil = 0
    SendNUIMessage({ type = 'inviteClose' })
    TriggerServerEvent('kv-laptop:inviteAnswer', yes)
end
RegisterCommand('kv_invite_yes', function() answerInvite(true) end, false)
RegisterCommand('kv_invite_no', function() answerInvite(false) end, false)
RegisterKeyMapping('kv_invite_yes', 'Accept gang invite', 'keyboard', 'Y')
RegisterKeyMapping('kv_invite_no', 'Decline gang invite', 'keyboard', 'N')
RegisterNUICallback('inviteAnswer', function(data, cb)
    cb(1)
    answerInvite(data.yes == true)
end)

-- MDT app: close the laptop, then open the MDT (it does its own permission and duty checks)
RegisterNUICallback('mdt', function(_, cb)
    cb(1)
    if GetResourceState(Config.MdtResource) ~= 'started' then
        BeginTextCommandThefeedPost('STRING')
        AddTextComponentSubstringPlayerName('The MDT is not available right now.')
        EndTextCommandThefeedPostTicker(false, false)
        return
    end
    Wait(300) -- let the laptop close first
    ExecuteCommand('mdt')
end)

-- Heist app: hand over to the STG Robbery Pack's hub
RegisterNUICallback('heist', function(_, cb)
    cb(1)
    if GetResourceState(Config.HeistResource) ~= 'started' then
        BeginTextCommandThefeedPost('STRING')
        AddTextComponentSubstringPlayerName('Heists are not available right now.')
        EndTextCommandThefeedPostTicker(false, false)
        return
    end
    Wait(200) -- let the laptop close first
    exports[Config.HeistResource]:OpenHeistHub()
end)

RegisterNUICallback('close', function(_, cb)
    stopLaptop()
    TriggerServerEvent('kv-laptop:closed')
    SetNuiFocus(false, false)
    cb(1)
end)

for _, name in ipairs({ 'mailSend', 'mailRead', 'mailDelete', 'adminCalibrate', 'adminHex', 'adminClear', 'adminSpawn', 'adminUpkeep', 'adminDecay', 'adminSale', 'adminHere', 'adminCreateGang', 'adminColour', 'adminAssign', 'adminTestInvite', 'adminDeleteGang',
    'gangHire', 'gangRank', 'gangKick', 'gangLeave', 'gangDeposit', 'gangWithdraw', 'gangNotice', 'payBank',
    'chatLoad', 'chatCreate', 'chatAdd', 'chatSend', 'chatLeave' }) do
    RegisterNUICallback(name, function(data, cb)
        TriggerServerEvent('kv-laptop:' .. name, data)
        cb(1)
    end)
end

RegisterNetEvent('kv-laptop:mail', function(mail)
    SendNUIMessage({ type = 'mail', mail = mail })
end)

RegisterNetEvent('kv-laptop:chat', function(data)
    data.type = 'chat'
    SendNUIMessage(data)
end)

RegisterNetEvent('kv-laptop:vpn', function()
    stopLaptop()
    SendNUIMessage({ type = 'vpn' })
    Wait(400) -- the inventory takes focus away as it closes, so grab it afterwards
    SetNuiFocus(true, true)
    SendNUIMessage({ type = 'vpnfocus' })
end)

RegisterNUICallback('vpn', function(data, cb)
    SetNuiFocus(false, false)
    TriggerServerEvent('kv-laptop:vpnName', data.name)
    cb(1)
end)

RegisterNUICallback('refresh', function(_, cb)
    TriggerServerEvent('kv-laptop:refresh')
    cb(1)
end)

-- updates the open laptop without taking focus again
RegisterNetEvent('kv-laptop:live', function(data)
    data.type = 'live'
    SendNUIMessage(data)
end)
