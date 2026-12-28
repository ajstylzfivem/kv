-- ---------------------------------------------------------------------------
-- GPS tracker (client): draws the dots the server sends. Nothing here decides who is shown.
-- ---------------------------------------------------------------------------
local blips = {}     -- [serverId] = { blip = handle, color = n }

local function clearBlips()
    for id, b in pairs(blips) do
        if b.blip and DoesBlipExist(b.blip) then RemoveBlip(b.blip) end
        blips[id] = nil
    end
end

local myId = GetPlayerServerId(PlayerId())
local myPed = nil

local function makeBlip(u)
    local B = Config.Blip
    local blip
    if u.id == myId then
        -- your own dot is stuck to you (no lag), the coordinates the server sent are only used for everybody else
        myPed = PlayerPedId()
        blip = AddBlipForEntity(myPed)
    else
        blip = AddBlipForCoord(u.x, u.y, u.z)
    end
    SetBlipSprite(blip, B.sprite)
    SetBlipScale(blip, B.scale)
    SetBlipColour(blip, u.c)
    SetBlipAsShortRange(blip, B.shortRange and true or false)
    SetBlipDisplay(blip, 2)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString(u.l or 'Unit')
    EndTextCommandSetBlipName(blip)
    return blip
end

RegisterNetEvent('kv-gps:client:positions', function(list)
    local seen = {}
    for _, u in ipairs(list or {}) do
        seen[u.id] = true
        local b = blips[u.id]
        if u.id == myId and b and myPed ~= PlayerPedId() then
            -- you respawned / changed ped: the old blip points at a deleted ped
            if b.blip and DoesBlipExist(b.blip) then RemoveBlip(b.blip) end
            b = nil
            blips[u.id] = nil
        end
        if b and b.blip and DoesBlipExist(b.blip) then
            if u.id ~= myId then SetBlipCoords(b.blip, u.x, u.y, u.z) end
            if b.color ~= u.c then
                SetBlipColour(b.blip, u.c)
                b.color = u.c
            end
            if b.label ~= u.l then
                BeginTextCommandSetBlipName('STRING')
                AddTextComponentString(u.l or 'Unit')
                EndTextCommandSetBlipName(b.blip)
                b.label = u.l
            end
        else
            blips[u.id] = { blip = makeBlip(u), color = u.c, label = u.l }
        end
    end
    for id, b in pairs(blips) do
        if not seen[id] then
            if b.blip and DoesBlipExist(b.blip) then RemoveBlip(b.blip) end
            blips[id] = nil
        end
    end
end)

RegisterNetEvent('kv-gps:client:state', function(on)
    if not on then clearBlips() end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then clearBlips() end
end)
