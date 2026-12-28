-- Front counter: staff door and glass screen
local origin = vector3(-3900.0, 0.0, 30.0)
local function at(x, y, z) return origin + vector3(x, y, z) end

local DOOR = { model = `kv_hq_firedoor`, pos = at(50.95, 5.00, 1.02), heading = 0.0 }
local CENTRE = at(50.30, 5.00, 1.0)
local OPEN_HEADING = 270.0 -- swings into the staff side

local door
local near = false

local function spawn()
    RequestModel(DOOR.model)
    local timeout = GetGameTimer() + 5000
    while not HasModelLoaded(DOOR.model) do
        if GetGameTimer() > timeout then
            print('[kv_policehq] could not load the counter door model')
            return nil
        end
        Wait(0)
    end
    local p = DOOR.pos
    local obj = CreateObjectNoOffset(DOOR.model, p.x, p.y, p.z, false, false, false)
    SetEntityHeading(obj, GlobalState.kvCounterDoor and OPEN_HEADING or DOOR.heading)
    FreezeEntityPosition(obj, true) -- only this script can move it, so it cannot be pushed through walls
    SetModelAsNoLongerNeeded(DOOR.model)
    print('[kv_policehq] counter door created')
    return obj
end

-- give up after 3 tries if the door keeps vanishing, until you leave the area and come back
local tries = 0

CreateThread(function()
    while true do
        near = #(GetEntityCoords(PlayerPedId()) - DOOR.pos) < 80.0
        if not near then tries = 0 end
        if near and tries < 3 and (not door or not DoesEntityExist(door)) then
            tries = tries + 1
            door = spawn()
            if tries == 3 then print('[kv_policehq] counter door needed 3 tries, not trying again for now') end
        end
        Wait(1000)
    end
end)

-- Press E by the doorway to open or close
CreateThread(function()
    while true do
        if door and #(GetEntityCoords(PlayerPedId()) - CENTRE) < 1.8 then
            BeginTextCommandDisplayHelp('STRING')
            AddTextComponentSubstringPlayerName(GlobalState.kvCounterDoor and '~INPUT_CONTEXT~ Close door' or '~INPUT_CONTEXT~ Open door')
            EndTextCommandDisplayHelp(0, false, false, -1)
            if IsControlJustReleased(0, 38) then TriggerServerEvent('kv_policehq:toggleCounterDoor') end
            Wait(0)
        else
            Wait(300)
        end
    end
end)

-- Smooth swing, limited to 0-90 degrees
CreateThread(function()
    local angle = 0.0
    while true do
        local target = GlobalState.kvCounterDoor and 90.0 or 0.0
        if door and DoesEntityExist(door) and angle ~= target then
            local step = 180.0 * GetFrameTime()
            angle = angle < target and math.min(angle + step, target) or math.max(angle - step, target)
            SetEntityHeading(door, (DOOR.heading - angle) % 360.0)
            Wait(0)
        else
            Wait(100)
        end
    end
end)

-- Glass above the counter
CreateThread(function()
    local a, b, c, d = at(43.10, 5.00, 1.2), at(48.90, 5.00, 1.2), at(48.90, 5.00, 2.34), at(43.10, 5.00, 2.34)
    local function tri(p, q, r)
        DrawPoly(p.x, p.y, p.z, q.x, q.y, q.z, r.x, r.y, r.z, 170, 210, 235, 40)
    end
    while true do
        if near then
            tri(a, b, c) tri(a, c, d) -- public side
            tri(c, b, a) tri(d, c, a) -- staff side
            Wait(0)
        else
            Wait(500)
        end
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    if door and DoesEntityExist(door) then DeleteEntity(door) end
end)

-- No weather indoors: the game treats the building as outdoors, so show clear weather while inside
local FOOTPRINT = { -- four corners of the building
    { 21.5, -0.25 }, { 71.54, -0.25 }, { 71.54, 46.92 }, { 21.5, 46.92 },
}

local function insideBuilding(pos)
    local p = pos - origin
    if p.z < 0.0 and p.z > -5.0 and p.x > 47.0 and p.x < 83.5 and p.y > 20.0 and p.y < 40.0 then return true end -- custody level
    if p.z < 0.0 and p.z > -5.0 and p.x > 35.5 and p.x < 47.5 and p.y > 37.0 and p.y < 45.0 then return true end -- basement stairs
    if p.z < -1.0 or p.z > 8.4 then return false end
    for i, a in ipairs(FOOTPRINT) do
        local b = FOOTPRINT[i % #FOOTPRINT + 1]
        if (b[1] - a[1]) * (p.y - a[2]) - (b[2] - a[2]) * (p.x - a[1]) < 0 then return false end
    end
    return true
end

local rainOff = false

CreateThread(function()
    while true do
        if insideBuilding(GetEntityCoords(PlayerPedId())) then
            -- repeated in case a weather script changes it; only affects this player
            SetOverrideWeather('EXTRASUNNY') -- stops snow, thunder, lightning and fog
            SetRainLevel(0.0)
            rainOff = true
        elseif rainOff then
            ClearOverrideWeather() -- back to the normal weather
            SetRainLevel(-1.0)
            rainOff = false
        end
        Wait(250)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() and rainOff then
        ClearOverrideWeather()
        SetRainLevel(-1.0)
    end
end)

-- Exterior lighting at night (19:00 to 06:00)
local LIGHTS = {}
local function add(x, y, z, r, g, b, range, power)
    LIGHTS[#LIGHTS + 1] = { at(x, y, z), r, g, b, range, power }
end
for _, x in ipairs({ 23.0, 27.3, 31.8, 60.6, 64.9, 70.1 }) do add(x, -1.3, 3.6, 255, 225, 180, 4.5, 2.0) end
for _, x in ipairs({ 36.0, 46.0, 55.9 }) do add(x, -2.6, 3.2, 255, 225, 180, 5.5, 2.5) end
for _, x in ipairs({ 34.6, 40.0, 46.0, 52.0, 57.1 }) do add(x, -2.6, 6.0, 40, 90, 255, 4.0, 2.0) end
add(46.0, 23.3, 12.0, 255, 30, 30, 3.0, 3.0)   -- mast beacon

CreateThread(function()
    local centre = at(46.00, 23.65, 4.0)
    while true do
        local hour = GetClockHours()
        if (hour >= 19 or hour < 6) and #(GetEntityCoords(PlayerPedId()) - centre) < 120.0 then
            for i = 1, #LIGHTS do
                local l = LIGHTS[i]
                DrawLightWithRange(l[1].x, l[1].y, l[1].z, l[2], l[3], l[4], l[5], l[6])
            end
            Wait(0)
        else
            Wait(1000)
        end
    end
end)
