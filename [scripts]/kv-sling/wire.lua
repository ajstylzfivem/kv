-- Pistol lanyard: a coiled cord from the thigh holster to the grip while a weapon with wire = true is drawn.
-- Each player publishes their colour in a state bag; every client draws the cords it can see.
local KV = exports['kv-core']:GetCoreObject()
local W = Config.Wire
if not W.Enabled then return end

local STATE, KVP = 'kvSlingWire', 'kv-sling:wire'
local PER_TURN = 5                      -- points per coil
local FAR_STEPS = 10                    -- segments for a distant (uncoiled) cord

-- only weapons with wire = true in Config.Weapons get a cord
local wired = {}
for _, e in ipairs(Config.Weapons) do
    if e.wire == true then wired[joaat(e.item) & 0xFFFFFFFF] = true end
end

-- the coil angles never change, so work them out once
local COS, SIN = {}, {}
for i = 0, PER_TURN - 1 do
    local angle = i / PER_TURN * 2.0 * math.pi
    COS[i], SIN[i] = math.cos(angle) * W.CoilRadius, math.sin(angle) * W.CoilRadius
end

local function hasWire(weapon)
    return wired[weapon & 0xFFFFFFFF] == true
end

local choice = GetResourceKvpString(KVP) or W.Default
if choice ~= 'off' and not W.Colours[choice] then choice = W.Default end

local function allowed()
    local pd = KV.Functions.GetPlayerData()
    if not pd or not pd.citizenid then return false end
    if W.AllJobs then return true end
    local job = pd.job
    if not job or not (W.Jobs[job.name] or W.JobTypes[job.type]) then return false end
    return not W.RequireOnDuty or job.onduty == true
end

RegisterCommand(W.Command, function(_, args)
    local c = args[1] and args[1]:lower()
    if c ~= 'off' and not W.Colours[c] then
        return KV.Functions.Notify('Usage: /' .. W.Command .. ' black | yellow | off', 'error')
    end
    choice = c
    SetResourceKvp(KVP, c)
    if c == 'off' then return KV.Functions.Notify('Pistol lanyard off.', 'info') end
    if not allowed() then
        return KV.Functions.Notify('Saved, but your current job does not get a lanyard.', 'error')
    end
    KV.Functions.Notify('Pistol lanyard: ' .. c .. '.', 'info')
end, false)

-- ---------------------------------------------------------------------------
-- Scan (a few times a second): work out who needs a cord
-- ---------------------------------------------------------------------------
local cords = {}

local function cord(ped, weapon, colour)
    local bone, x, y, z = HolsterOffset(weapon)
    return { ped = ped, weapon = weapon, colour = colour, bone = bone, x = x, y = y, z = z }
end

CreateThread(function()
    local sent = false
    while true do
        Wait(300)
        local list = {}
        local ped = PlayerPedId()
        local weapon = GetSelectedPedWeapon(ped)

        local want = false
        if choice ~= 'off' and hasWire(weapon) and not IsEntityDead(ped) and allowed() then
            want = choice
            list[1] = cord(ped, weapon, W.Colours[choice])
        end
        if want ~= sent then
            sent = want
            LocalPlayer.state:set(STATE, want, true)
        end

        local me = GetEntityCoords(ped)
        for _, pid in ipairs(GetActivePlayers()) do
            local other = GetPlayerPed(pid)
            if other ~= ped and #(GetEntityCoords(other) - me) < W.DrawDistance then
                local colour = W.Colours[Player(GetPlayerServerId(pid)).state[STATE] or '']
                if colour and IsEntityVisible(other) then
                    local held = GetSelectedPedWeapon(other)
                    if hasWire(held) then list[#list + 1] = cord(other, held, colour) end
                end
            end
        end
        cords = list
    end
end)

-- ---------------------------------------------------------------------------
-- Draw (every frame, only while there is a cord to draw)
-- ---------------------------------------------------------------------------
local Poly = DrawPoly

-- a flat strip turned towards the camera, so the cord has real width at any angle
local function segment(p, q, cam, r, g, b)
    local d, v = q - p, cam - p
    local sx, sy, sz = d.y * v.z - d.z * v.y, d.z * v.x - d.x * v.z, d.x * v.y - d.y * v.x
    local n = math.sqrt(sx * sx + sy * sy + sz * sz)
    if n < 0.000001 then return end
    n = W.Width * 0.5 / n
    sx, sy, sz = sx * n, sy * n, sz * n

    local ax, ay, az, bx, by, bz = p.x + sx, p.y + sy, p.z + sz, p.x - sx, p.y - sy, p.z - sz
    local ex, ey, ez, fx, fy, fz = q.x + sx, q.y + sy, q.z + sz, q.x - sx, q.y - sy, q.z - sz
    -- both windings, so it is never culled
    Poly(ax, ay, az, bx, by, bz, ex, ey, ez, r, g, b, 255)
    Poly(bx, by, bz, fx, fy, fz, ex, ey, ez, r, g, b, 255)
    Poly(ex, ey, ez, bx, by, bz, ax, ay, az, r, g, b, 255)
    Poly(ex, ey, ez, fx, fy, fz, bx, by, bz, r, g, b, 255)
end

local function drawCord(c, cam)
    local ped = c.ped
    -- holstered or swapped since the last scan: nothing to draw
    if not DoesEntityExist(ped) or GetSelectedPedWeapon(ped) ~= c.weapon then return end

    local forward, right, up = GetEntityMatrix(ped)
    local holster = GetPedBoneCoords(ped, c.bone, c.x, c.y, c.z)
        + right * W.Holster.x + forward * W.Holster.y + up * W.Holster.z

    local gun = GetCurrentPedWeaponEntityIndex(ped)
    local grip
    if gun ~= 0 then
        grip = GetOffsetFromEntityInWorldCoords(gun, W.Grip.x, W.Grip.y, W.Grip.z)
    else
        grip = GetPedBoneCoords(ped, 57005, 0.08, 0.0, 0.0)   -- right hand
    end

    local span = grip - holster
    local len = #span
    if len < 0.01 or len > 2.0 then return end

    -- coils are only visible up close; further away a plain curve looks the same
    local coiled = #(cam - holster) < W.CoilDistance
    local steps = coiled and W.Turns * PER_TURN or FAR_STEPS

    local a, b
    if coiled then
        -- two directions at right angles to the cord, to wind the coil around
        local dir = span / len
        local ref = math.abs(dir.z) > 0.9 and vec3(1.0, 0.0, 0.0) or vec3(0.0, 0.0, 1.0)
        a = vec3(dir.y * ref.z - dir.z * ref.y, dir.z * ref.x - dir.x * ref.z, dir.x * ref.y - dir.y * ref.x)
        a = a / #a
        b = vec3(dir.y * a.z - dir.z * a.y, dir.z * a.x - dir.x * a.z, dir.x * a.y - dir.y * a.x)
    end

    -- the slacker the cord, the more it sags
    local sag = math.max(0.02, (W.Length - len) * 0.5)
    local bow = right * W.Bulge - vec3(0.0, 0.0, sag)
    local r, g, bl = table.unpack(c.colour)
    local last = holster

    for i = 1, steps do
        local t = i / steps
        local point = holster + span * t + bow * (4.0 * t * (1.0 - t))
        if coiled and i < steps then
            local k = i % PER_TURN
            point = point + a * COS[k] + b * SIN[k]
        end
        segment(last, point, cam, r, g, bl)
        last = point
    end
end

CreateThread(function()
    while true do
        if #cords == 0 then
            Wait(200)
        else
            Wait(0)
            local cam = GetFinalRenderedCamCoord()
            for i = 1, #cords do drawCord(cords[i], cam) end
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then LocalPlayer.state:set(STATE, false, true) end
end)
