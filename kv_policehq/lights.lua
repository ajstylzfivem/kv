-- Ceiling lights for every room. Set LIGHTING to false to switch them off.
local LIGHTING = false
local BRIGHTNESS, RANGE = 1.0, 7.0
local origin = vector3(-3900.0, 0.0, 30.0)
local LIGHTS = {
    vector3(23.92, 4.06, 3.60),
    vector3(29.37, 4.06, 3.60),
    vector3(35.19, 4.06, 3.60),
    vector3(56.52, 4.06, 3.60),
    vector3(63.09, 4.06, 3.60),
    vector3(69.12, 4.06, 3.60),
    vector3(23.92, 14.75, 3.60),
    vector3(23.92, 20.62, 3.60),
    vector3(29.37, 14.75, 3.60),
    vector3(29.37, 20.62, 3.60),
    vector3(34.26, 14.75, 3.60),
    vector3(34.26, 20.62, 3.60),
    vector3(40.50, 14.75, 3.60),
    vector3(40.50, 20.62, 3.60),
    vector3(51.75, 14.81, 3.60),
    vector3(58.19, 14.81, 3.60),
    vector3(51.75, 20.75, 3.60),
    vector3(58.19, 20.75, 3.60),
    vector3(63.55, 14.75, 3.60),
    vector3(63.55, 20.62, 3.60),
    vector3(69.28, 14.75, 3.60),
    vector3(69.28, 20.62, 3.60),
    vector3(24.54, 30.42, 3.60),
    vector3(24.54, 36.90, 3.60),
    vector3(24.54, 43.50, 3.60),
    vector3(31.31, 30.42, 3.60),
    vector3(31.31, 36.90, 3.60),
    vector3(31.31, 43.50, 3.60),
    vector3(39.00, 30.26, 3.60),
    vector3(39.00, 36.27, 3.60),
    vector3(53.00, 30.78, 3.60),
    vector3(60.64, 30.78, 3.60),
    vector3(67.91, 30.78, 3.60),
    vector3(53.50, 37.80, 3.60),
    vector3(53.50, 43.72, 3.60),
    vector3(61.14, 37.80, 3.60),
    vector3(61.14, 43.72, 3.60),
    vector3(68.41, 37.80, 3.60),
    vector3(68.41, 43.72, 3.60),
    vector3(24.54, 4.06, 7.40),
    vector3(31.31, 4.06, 7.40),
    vector3(38.50, 4.06, 7.40),
    vector3(47.50, 4.06, 7.40),
    vector3(55.00, 4.06, 7.40),
    vector3(59.64, 4.06, 7.40),
    vector3(64.02, 4.06, 7.40),
    vector3(69.43, 4.06, 7.40),
    vector3(23.92, 14.75, 7.40),
    vector3(23.92, 20.62, 7.40),
    vector3(29.37, 14.75, 7.40),
    vector3(29.37, 20.62, 7.40),
    vector3(34.26, 14.75, 7.40),
    vector3(34.26, 20.62, 7.40),
    vector3(40.50, 14.75, 7.40),
    vector3(40.50, 20.62, 7.40),
    vector3(52.50, 14.75, 7.40),
    vector3(52.50, 20.62, 7.40),
    vector3(60.14, 14.75, 7.40),
    vector3(60.14, 20.62, 7.40),
    vector3(67.91, 14.75, 7.40),
    vector3(67.91, 20.62, 7.40),
    vector3(23.92, 30.42, 7.40),
    vector3(23.92, 36.90, 7.40),
    vector3(23.92, 43.50, 7.40),
    vector3(29.37, 30.42, 7.40),
    vector3(29.37, 36.90, 7.40),
    vector3(29.37, 43.50, 7.40),
    vector3(34.26, 30.36, 7.40),
    vector3(34.26, 36.68, 7.40),
    vector3(40.50, 30.36, 7.40),
    vector3(40.50, 36.68, 7.40),
    vector3(51.00, 30.78, 7.40),
    vector3(56.52, 30.78, 7.40),
    vector3(62.16, 30.78, 7.40),
    vector3(68.81, 30.78, 7.40),
    vector3(53.50, 37.80, 7.40),
    vector3(53.50, 43.72, 7.40),
    vector3(61.14, 37.80, 7.40),
    vector3(61.14, 43.72, 7.40),
    vector3(68.41, 37.80, 7.40),
    vector3(68.41, 43.72, 7.40),
    vector3(24.23, 9.97, 3.60),
    vector3(30.30, 9.97, 3.60),
    vector3(36.00, 9.97, 3.60),
    vector3(44.00, 9.97, 3.60),
    vector3(52.00, 9.97, 3.60),
    vector3(58.93, 9.97, 3.60),
    vector3(64.91, 9.97, 3.60),
    vector3(24.23, 25.40, 3.60),
    vector3(30.30, 25.40, 3.60),
    vector3(36.00, 25.40, 3.60),
    vector3(44.00, 25.40, 3.60),
    vector3(52.00, 25.40, 3.60),
    vector3(58.93, 25.40, 3.60),
    vector3(64.91, 25.40, 3.60),
    vector3(46.00, 14.27, 3.60),
    vector3(46.00, 20.03, 3.60),
    vector3(46.00, 26.65, 3.60),
    vector3(46.00, 32.58, 3.60),
    vector3(46.00, 38.75, 3.60),
    vector3(24.23, 9.97, 7.40),
    vector3(30.30, 9.97, 7.40),
    vector3(36.00, 9.97, 7.40),
    vector3(44.00, 9.97, 7.40),
    vector3(52.00, 9.97, 7.40),
    vector3(58.93, 9.97, 7.40),
    vector3(64.91, 9.97, 7.40),
    vector3(24.23, 25.40, 7.40),
    vector3(30.30, 25.40, 7.40),
    vector3(36.00, 25.40, 7.40),
    vector3(44.00, 25.40, 7.40),
    vector3(52.00, 25.40, 7.40),
    vector3(58.93, 25.40, 7.40),
    vector3(64.91, 25.40, 7.40),
    vector3(46.00, 14.27, 7.40),
    vector3(46.00, 20.03, 7.40),
    vector3(46.00, 26.65, 7.40),
    vector3(46.00, 32.58, 7.40),
    vector3(46.00, 38.75, 7.40),
}

CreateThread(function()
    local near = {}
    local nextScan = 0
    while LIGHTING do
        local pos = GetEntityCoords(PlayerPedId()) - origin
        if pos.x > 0.0 and pos.x < 92.0 and pos.y > -10.0 and pos.y < 70.0 and pos.z > -2.0 and pos.z < 9.0 then
            -- only draw lights close to the player and on the same floor
            if GetGameTimer() > nextScan then
                near, nextScan = {}, GetGameTimer() + 500
                local upper = pos.z > 4.0
                for _, l in ipairs(LIGHTS) do
                    if (l.z > 4.0) == upper and #(l.xy - pos.xy) < 20.0 then near[#near + 1] = origin + l end
                end
            end
            for _, p in ipairs(near) do
                DrawLightWithRange(p.x, p.y, p.z, 255, 244, 225, RANGE, BRIGHTNESS)
            end
            Wait(0)
        else
            Wait(500)
        end
    end
end)
