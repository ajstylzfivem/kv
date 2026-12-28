-- map blips made in /pdadmin
local made, last = {}, ''

local function clear()
    for _, b in ipairs(made) do RemoveBlip(b) end
    made = {}
end

CreateThread(function()
    while true do
        local list, police = GlobalState.pdBlips or {}, LocalPlayer.state.police and true or false
        local now = json.encode(list) .. tostring(police)
        if now ~= last then
            last = now
            clear()
            for _, p in ipairs(list) do
                if p.who ~= 'police' or police then
                    local b = AddBlipForCoord(p.x, p.y, p.z)
                    SetBlipSprite(b, p.sprite)
                    SetBlipColour(b, p.colour)
                    SetBlipScale(b, p.scale + 0.0)
                    SetBlipAsShortRange(b, p.short)
                    BeginTextCommandSetBlipName('STRING')
                    AddTextComponentSubstringPlayerName(p.label)
                    EndTextCommandSetBlipName(b)
                    made[#made + 1] = b
                end
            end
        end
        Wait(1000)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then clear() end
end)
