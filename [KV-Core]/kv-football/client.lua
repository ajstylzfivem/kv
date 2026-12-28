local team, myPos, mySlot = nil, nil, nil

local function notify(msg)
    BeginTextCommandThefeedPost('STRING')
    AddTextComponentSubstringPlayerName(msg)
    EndTextCommandThefeedPostTicker(false, false)
end

local function help(msg)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(msg)
    EndTextCommandDisplayHelp(0, false, false, -1)
end

local function ballEntity()
    local s = GlobalState.kvFootball
    if not s or s.ball == 0 or not NetworkDoesNetworkIdExist(s.ball) then return nil end
    return NetworkGetEntityFromNetworkId(s.ball)
end

-- draw the ball from much further away than a small prop normally would be
CreateThread(function()
    while true do
        local b = ballEntity()
        if b then SetEntityLodDist(b, 1000) end
        Wait(500)
    end
end)

local function nearBall(range)
    local b = ballEntity()
    return b and #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(b)) < range
end

local menuOpen, charging = false, nil

local function canKick()
    return team and nearBall(1.8) and not IsPedInAnyVehicle(PlayerPedId(), false)
end

local function setMenu(open)
    local already = menuOpen
    menuOpen = open
    SetNuiFocus(open, open)
    SendNUIMessage({ menu = open, positions = Config.Positions })
    if not open or already then return end
    CreateThread(function()
        local asked = 0
        while menuOpen do
            if team and GetGameTimer() - asked > 2000 then
                asked = GetGameTimer()
                TriggerServerEvent('kv-football:players')
            end
            SendNUIMessage({ lobby = GlobalState.kvFootball, team = team or false, me = GetPlayerServerId(PlayerId()) })
            Wait(250)
        end
    end)
end

local function atJoin() return #(GetEntityCoords(PlayerPedId()) - Config.Join) < 2.0 end

RegisterNUICallback('act', function(d, cb)
    cb('ok')
    if not ({ join = 1, rename = 1, cancel = 1, club = 1, setup = 1, invite = 1 })[d.a] then setMenu(false) end
    if d.a == 'join' then TriggerServerEvent('kv-football:join', d.v)
    elseif d.a ~= 'close' then TriggerServerEvent('kv-football:' .. d.a, d.v) end
end)

RegisterNetEvent('kv-football:playerlist', function(list) SendNUIMessage({ players = list }) end)

local inviteUntil = 0
RegisterNetEvent('kv-football:invited', function(inv)
    inviteUntil = GetGameTimer() + inv.ms
    SendNUIMessage({ invite = inv })
    notify(('%s invited you to football.'):format(inv.from))
end)
local function answer(choice)
    if GetGameTimer() > inviteUntil then return end
    inviteUntil = 0
    SendNUIMessage({ invite = false })
    TriggerServerEvent('kv-football:answer', choice)
end
RegisterCommand('fbaccept', function() answer('accept') end, false)
RegisterCommand('fbother', function() answer('other') end, false)
RegisterCommand('fbdecline', function() answer('decline') end, false)
RegisterKeyMapping('fbaccept', 'Football: accept invite', 'keyboard', 'Y')
RegisterKeyMapping('fbother', 'Football: join the other team', 'keyboard', 'U')
RegisterKeyMapping('fbdecline', 'Football: decline invite', 'keyboard', 'N')

RegisterNetEvent('kv-football:clubdata', function(data) SendNUIMessage({ club = data }) end)

RegisterCommand('football', function() if team or atJoin() then setMenu(true) end end, false)

-- where the camera is looking on the other team's goal: across the goal and height, or nil if not aiming at it
local function shotAim()
    if not team then return nil end
    local goal = team == 'red' and Config.BlueGoal or Config.RedGoal
    local f = Config.Centre - goal
    f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
    local cam, rot = GetFinalRenderedCamCoord(), GetFinalRenderedCamRot(2)
    local x, z = math.rad(rot.x), math.rad(rot.z)
    local d = vector3(-math.sin(z) * math.cos(x), math.cos(z) * math.cos(x), math.sin(x))
    local into = -(d.x * f.x + d.y * f.y)
    if into < 0.2 then return nil end
    local t = ((cam.x - goal.x) * f.x + (cam.y - goal.y) * f.y) / into
    local hit = cam + d * t
    local across = (hit.x - goal.x) * -f.y + (hit.y - goal.y) * f.x
    if math.abs(across) > Config.GoalWidth / 2 + 2.0 then return nil end
    across = math.min(math.max(across, -Config.GoalWidth / 2 + 0.3), Config.GoalWidth / 2 - 0.3)
    local height = math.min(math.max(hit.z - goal.z, 0.2), Config.GoalHeight - 0.35)
    return across, height, vector3(goal.x - f.y * across, goal.y + f.x * across, goal.z + height)
end

-- flat direction the camera is facing; also turns you that way so the kick looks right
local function faceAim()
    local h = math.rad(GetGameplayCamRot(2).z)
    local x, y = -math.sin(h), math.cos(h)
    SetEntityHeading(PlayerPedId(), GetHeadingFromVector_2d(x, y))
    return x, y
end

-- kick now, or as soon as the ball reaches you (first time shots and passes)
local function whenInReach(kick)
    CreateThread(function()
        local until_ = GetGameTimer() + (Config.KickBufferMs or 350)
        repeat
            if canKick() then return kick() end
            Wait(0)
        until GetGameTimer() > until_
    end)
end

-- the teammate closest to where the camera points: direction to pass and how far away he is
local function passTarget(x, y)
    local me, st = PlayerPedId(), GlobalState.kvFootball
    local mates = {}
    for _, id in ipairs(GetActivePlayers()) do
        local ped = GetPlayerPed(id)
        if ped ~= me and st and st.teams and st.teams[tostring(GetPlayerServerId(id))] == team then mates[#mates + 1] = ped end
    end
    if st and st.ai and team == 'red' then
        local model = joaat(Config.MateModel)
        for _, ped in ipairs(GetGamePool('CPed')) do
            if not IsPedAPlayer(ped) and GetEntityModel(ped) == model then mates[#mates + 1] = ped end
        end
    end
    local from, best = GetEntityCoords(me), math.cos(math.rad(Config.PassAssistAngle or 35.0))
    local bx, by, far = x, y, 0.0
    for _, ped in ipairs(mates) do
        local to = GetEntityCoords(ped) + GetEntityVelocity(ped) * 0.4 - from   -- lead a running player
        local d = math.sqrt(to.x * to.x + to.y * to.y)
        if d > 2.0 and d < 40.0 then
            local dot = (to.x * x + to.y * y) / d
            if dot > best then best, bx, by, far = dot, to.x / d, to.y / d, d end
        end
    end
    return bx, by, far
end

local function holdingBall()
    local s = GlobalState.kvFootball
    return s and s.caught and s.holder == GetPlayerServerId(PlayerId())
end

local function throwAnim(ped)
    local a = Config.ThrowAnim
    RequestAnimDict(a.dict)
    local tries = 0
    while not HasAnimDictLoaded(a.dict) and tries < 50 do Wait(10) tries = tries + 1 end
    if HasAnimDictLoaded(a.dict) then TaskPlayAnim(ped, a.dict, a.name, 8.0, -8.0, a.ms, 48, 0.0, false, false, false) end
end

local throwing = false
local function throwBall(power)
    if throwing or IsEntityAttached(PlayerPedId()) then return end   -- get up from the dive first
    throwing = true
    CreateThread(function()
        faceAim()
        throwAnim(PlayerPedId())
        Wait(Config.ThrowAnim.releaseMs)   -- wind up, then let go
        if holdingBall() then
            local x, y = passTarget(faceAim())
            TriggerServerEvent('kv-football:kick', 'throw', power, false, false, x, y)
        end
        Wait(500)
        throwing = false
    end)
end

-- names of the keys each player has bound, for the on-screen hints
local SPECIAL = {
    b_100 = 'LMB', b_101 = 'RMB', b_102 = 'MMB', b_2000 = 'Space', b_1000 = 'Shift', b_1013 = 'Ctrl', b_1015 = 'Alt',
    b_1002 = 'Tab', b_1003 = 'Enter', b_1004 = 'Backspace', b_200 = 'Insert', b_211 = 'Insert', b_198 = 'Delete', b_210 = 'Delete',
    b_212 = 'End', b_1008 = 'Home', b_1009 = 'Page Up', b_1010 = 'Page Down',
    b_194 = 'Up', b_195 = 'Down', b_196 = 'Left', b_197 = 'Right',
}
for i = 1, 12 do SPECIAL['b_' .. (169 + i)] = 'F' .. i end

local function bindId(cmd) return (joaat(cmd) | 0x80000000) & 0xFFFFFFFF end
local function keyName(cmd)
    local b = GetControlInstructionalButton(0, bindId(cmd), true) or ''
    if b:sub(1, 2) == 't_' then return b:sub(3) end
    return SPECIAL[b] or 'your key'
end
local function helpKey(cmd) return ('~INPUT_%08X~'):format(bindId(cmd)) end

local function sendKeys()
    SendNUIMessage({ binds = {
        use = keyName('+fbuse'), pass = keyName('fbpass'), tackle = keyName('fbtackle'), save = keyName('+fbsave'),
        board = keyName('fbboard'), ['end'] = keyName('fbendmatch'),
        accept = keyName('fbaccept'), other = keyName('fbother'), decline = keyName('fbdecline'),
    } })
end
CreateThread(function()
    while true do
        sendKeys()   -- picks up changes made in the settings menu
        Wait(2000)
    end
end)

local saveDown, savePressed = false, false
RegisterCommand('+fbsave', function() saveDown, savePressed = true, true end, false)
RegisterCommand('-fbsave', function() saveDown = false end, false)
RegisterKeyMapping('+fbsave', 'Football: goalkeeper save (hold)', 'mouse_button', 'MOUSE_LEFT')
RegisterKeyMapping('football', 'Football: open menu', 'keyboard', '')

RegisterCommand('+fbuse', function()
    if atJoin() then return setMenu(true) end
    if not team or charging then return end
    local began = GetGameTimer()
    charging = began
    CreateThread(function()   -- marker on the goal showing where the shot will go
        while charging == began do
            local at
            if not holdingBall() then at = select(3, shotAim()) end
            if at then DrawMarker(28, at.x, at.y, at.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.18, 0.18, 0.18, 200, 255, 61, 200, false, false, 2, false, nil, nil, false) end
            Wait(0)
        end
    end)
    CreateThread(function()
        while charging == began do
            SendNUIMessage({ charge = math.min((GetGameTimer() - began) / Config.ChargeMs, 1.0) })
            Wait(30)
        end
        SendNUIMessage({ charge = -1 })
    end)
end, false)

RegisterCommand('-fbuse', function()
    if not charging then return end
    local c = math.min((GetGameTimer() - charging) / Config.ChargeMs, 1.0)
    charging = nil
    if holdingBall() then return throwBall(c) end
    whenInReach(function()
        local across, height = shotAim()
        local x, y = faceAim()
        TriggerServerEvent('kv-football:kick', 'shoot', c, across or false, height or false, x, y)
    end)
end, false)

RegisterCommand('fbpass', function()
    if not team then return end
    if holdingBall() then return throwBall(0.1) end   -- quick roll out
    whenInReach(function()
        local x, y, far = passTarget(faceAim())
        TriggerServerEvent('kv-football:kick', 'pass', far, false, false, x, y)
    end)
end, false)
RegisterKeyMapping('+fbuse', 'Football: menu / shoot', 'keyboard', 'E')
RegisterKeyMapping('fbpass', 'Football: pass', 'keyboard', 'Q')

local nextMove = 0

local aiming, diveDir, divePower = false, 'up', 0.3

-- left/right/back are relative to the camera, so they match what the keeper sees
local function diveAxes(dir)
    local h = math.rad(GetGameplayCamRot(2).z)
    local right = vector3(math.cos(h), math.sin(h), 0.0)
    local fwd = vector3(-math.sin(h), math.cos(h), 0.0)
    if dir == 'left' or dir == 'topleft' then return right * -1.0, fwd end
    if dir == 'right' or dir == 'topright' then return right, fwd end
    if dir == 'back' then return fwd * -1.0, right end
    return vector3(0.0, 0.0, 1.0), right   -- up
end

local function inKeeperRange()
    local goal = team == 'red' and Config.RedGoal or Config.BlueGoal
    return #(GetEntityCoords(PlayerPedId()) - goal) <= Config.KeeperRange
end

local function tri(a, b, c, r, g, bl, al)
    DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, r, g, bl, al)
    DrawPoly(c.x, c.y, c.z, b.x, b.y, b.z, a.x, a.y, a.z, r, g, bl, al)   -- visible from both sides
end

-- flat 3D arrow: base, direction d, width axis w, length len
local function arrow3d(base, d, w, len, r, g, b, a)
    local sw, hw, head = 0.1, 0.28, math.min(0.6, len * 0.45)
    local neck, tip = base + d * (len - head), base + d * len
    tri(base + w * sw, base - w * sw, neck + w * sw, r, g, b, a)
    tri(base - w * sw, neck - w * sw, neck + w * sw, r, g, b, a)
    tri(neck + w * hw, neck - w * hw, tip, r, g, b, a)
end

local ARROW_MIN, ARROW_MAX = 0.8, 3.0

-- the arrow beside the keeper: faint full-length outline, solid part grows with dive power.
-- It eases towards the chosen direction and power instead of jumping there.
local ARROW_ANGLE = { right = 0.0, topright = 45.0, up = 90.0, topleft = 135.0, left = 180.0 }
local arrow = { angle = 90.0, back = 0.0, len = ARROW_MIN, seen = 0 }

local function drawArrow(dir, power)
    local now = GetGameTimer()
    local target = ARROW_ANGLE[dir]
    local backTarget = dir == 'back' and 1.0 or 0.0
    if now - arrow.seen > 200 then   -- newly shown: start on the right direction and grow out
        arrow.angle, arrow.back, arrow.len = target or 90.0, backTarget, ARROW_MIN
    end
    arrow.seen = now
    local ease = 1.0 - math.exp(-GetFrameTime() * 10.0)   -- lower number = smoother and slower
    if target then arrow.angle = arrow.angle + (target - arrow.angle) * ease end
    arrow.back = arrow.back + (backTarget - arrow.back) * ease
    arrow.len = arrow.len + (ARROW_MIN + (ARROW_MAX - ARROW_MIN) * power - arrow.len) * ease

    local _, right = diveAxes('up')
    local toCam = diveAxes('back')
    local upward = vector3(0.0, 0.0, 1.0)
    local rad = math.rad(arrow.angle)
    local d = right * math.cos(rad) + upward * math.sin(rad)
    local w = upward * math.cos(rad) - right * math.sin(rad)
    local k = arrow.back
    local flat = (w.x * right.x + w.y * right.y) < 0.0 and right * -1.0 or right
    d, w = d * (1.0 - k) + toCam * k, w * (1.0 - k) + flat * k
    d, w = d / #d, w / #w

    local p = GetEntityCoords(PlayerPedId())
    local beside = math.max(0.0, math.sin(rad)) ^ 8 * (1.0 - k)   -- the jump arrow sits beside the body
    local base = vector3(p.x, p.y, p.z - 0.4 - 0.55 * beside) + d * (0.5 * (1.0 - beside)) + right * (0.75 * beside)
    local r, g, b = 255, 40, 40
    if team ~= 'red' then r, g, b = 40, 120, 255 end
    arrow3d(base, d, w, ARROW_MAX, 255, 255, 255, 60)
    arrow3d(base + vector3(0.0, 0.0, 0.01), d, w, arrow.len, r, g, b, 210)
end

local protectUntil = 0

-- no damage from hitting the floor: covers the dive, the time on the ground and getting up
local function protectDive(ms)
    local running = GetGameTimer() < protectUntil
    protectUntil = GetGameTimer() + ms
    if running then return end
    local health = GetEntityHealth(PlayerPedId())
    CreateThread(function()
        while GetGameTimer() < protectUntil do
            local ped = PlayerPedId()
            SetEntityProofs(ped, false, false, false, true, false, false, false, false)   -- collision proof
            if not IsEntityDead(ped) and GetEntityHealth(ped) < health then SetEntityHealth(ped, health) end
            Wait(0)
        end
        SetEntityProofs(PlayerPedId(), false, false, false, false, false, false, false, false)
    end)
end

local DIVE_DICT, DIVE_ANIM = 'missminuteman_1ig_2', 'handsup_base'   -- arms stretched over the head
local diveRig

local function endDiveRig()
    if not diveRig then return end
    local ped = PlayerPedId()
    DetachEntity(ped, true, false)
    SetEntityCollision(ped, true, true)
    StopAnimTask(ped, DIVE_DICT, DIVE_ANIM, 4.0)
    DeleteEntity(diveRig)
    diveRig = nil
end
AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then endDiveRig() end end)

-- the keeper is attached to an invisible prop, which lets the whole body tip onto its side
local function sideDive(dir, power)
    local d, ped = Config.Dive, PlayerPedId()
    local up = dir == 'up'
    local v = up and vector3(0.0, 0.0, 0.0) or diveAxes(dir)
    local heading = up and GetEntityHeading(ped) or GetGameplayCamRot(2).z
    local start = GetEntityCoords(ped)
    local model = joaat(Config.BallModel)
    RequestModel(model)
    RequestAnimDict(DIVE_DICT)
    local tries = 0
    while (not HasModelLoaded(model) or not HasAnimDictLoaded(DIVE_DICT)) and tries < 50 do Wait(10) tries = tries + 1 end
    if not HasModelLoaded(model) or not HasAnimDictLoaded(DIVE_DICT) then return end

    endDiveRig()
    local rig = CreateObjectNoOffset(model, start.x, start.y, start.z, true, true, false)
    diveRig = rig
    SetEntityVisible(rig, false, false)
    SetEntityCollision(rig, false, false)
    FreezeEntityPosition(rig, true)
    SetEntityHeading(rig, heading)
    SetEntityHeading(ped, heading)
    TaskPlayAnim(ped, DIVE_DICT, DIVE_ANIM, 8.0, -8.0, -1, 1, 0.0, false, false, false)

    local dist = d.speed * (0.4 + 0.6 * power) * 0.7 * d.ms / 1000.0
    local high = dir == 'topleft' or dir == 'topright'
    local height = high and (1.2 + 0.7 * power) or (0.3 + 0.5 * power)
    -- tip: 0 = upright, 1 = flat. z is relative to standing height.
    local lie = d.floorHeight or 0.5
    local rest = lie - 1.0   -- a standing ped's centre is about 1m above the ground
    local function pose(along, z, tip)
        local x, y = start.x + v.x * along, start.y + v.y * along
        local wz = start.z + z
        local found, ground = GetGroundZFor_3dCoord(x, y, start.z + 0.5, false)
        if found then wz = math.max(wz, ground + 1.0 + (lie - 1.0) * tip) end   -- never below the pitch
        SetEntityCoordsNoOffset(rig, x, y, wz, false, false, false)
        local pitch, roll = 0.0, 0.0
        if dir == 'left' or dir == 'topleft' then roll = -90.0 * tip
        elseif dir == 'right' or dir == 'topright' then roll = 90.0 * tip
        else pitch = 80.0 * tip end
        AttachEntityToEntity(ped, rig, 0, 0.0, 0.0, 0.0, pitch, roll, 0.0, false, false, false, true, 2, true)
    end
    local function phase(ms, step)
        local began = GetGameTimer()
        while diveRig == rig and not IsEntityDead(ped) do
            local p = math.min(1.0, (GetGameTimer() - began) / ms)
            step(p)
            if p >= 1.0 then break end
            Wait(0)
        end
    end

    local hit = false
    if up then   -- jump save: straight up and back down on the same spot
        local rise = (d.jumpHeight or 1.2) * (0.5 + 0.5 * power)
        phase(d.ms + 150, function(p)
            pose(0.0, rise * 4.0 * p * (1.0 - p), 0.0)
            if not hit and nearBall(d.reach) then
                hit = true
                TriggerServerEvent('kv-football:kick', 'save', power, 0.0, 0.0)
            end
        end)
        if diveRig == rig then endDiveRig() end
        return
    end
    phase(d.ms, function(p)   -- push off, fly, land on the side
        pose(dist * p * (1.4 - 0.4 * p), height * 4.0 * p * (1.0 - p) + rest * p * p, high and (p < 0.6 and math.min(0.6, p * 1.4) or 0.6 + (p - 0.6)) or math.min(1.0, p * 1.6))
        if not hit and nearBall(d.reach) then
            hit = true
            TriggerServerEvent('kv-football:kick', 'save', power, v.x, v.y)
        end
    end)
    if d.floorMs then
        phase(d.floorMs, function() pose(dist, rest, 1.0) end)
    end
    phase(450, function(p) pose(dist, rest * (1.0 - p), 1.0 - p) end)   -- get up
    if diveRig == rig then endDiveRig() end
end

local function dive(dir, power, force)
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then return end
    if not force and (not team or GetGameTimer() < nextMove or not inKeeperRange()) then return end
    local d = Config.Dive
    nextMove = GetGameTimer() + d.ms + (d.floorMs or 0) + 600
    protectDive(d.ms + (d.floorMs or 0) + 2000)
    sideDive(dir, power)
end

-- hold left click to aim, move the mouse the way you want to dive, let go to save.
-- Further mouse movement = more power. Punching and firing are off while you are on a team.
local NO_ATTACK = { 24, 25, 47, 58, 140, 141, 142, 143, 257, 263, 264 }

CreateThread(function()
    local mx, my = 0.0, 0.0
    while true do
        if not team then
            aiming = false
            Wait(300)
        else
            for _, ctl in ipairs(NO_ATTACK) do DisableControlAction(0, ctl, true) end
            DisablePlayerFiring(PlayerId(), true)
            if not aiming then
                if myPos == 'GK' and savePressed and inKeeperRange()
                    and not (GlobalState.kvFootball or {}).caught then
                    aiming, mx, my = true, 0.0, 0.0
                end
            else
                DisableControlAction(0, 1, true)   -- hold the camera still while aiming
                DisableControlAction(0, 2, true)
                mx, my = mx + GetDisabledControlNormal(0, 1), my + GetDisabledControlNormal(0, 2)
                local moved = math.sqrt(mx * mx + my * my)
                local minP = Config.Dive.minPower
                if my < 0 and -my > math.abs(mx) * 0.41 and math.abs(mx) > -my * 0.41 then
                    diveDir = mx < 0 and 'topleft' or 'topright'
                elseif math.abs(mx) > math.abs(my) then diveDir = mx < 0 and 'left' or 'right'
                else diveDir = my < 0 and 'up' or 'back' end
                divePower = minP + (1.0 - minP) * math.min(1.0, moved / (Config.Dive.mouseFull or 3.0))
                if moved > 0.3 then drawArrow(diveDir, divePower) end
                if not saveDown then
                    aiming = false
                    local dir, power = diveDir, divePower
                    if moved > 0.3 then CreateThread(function() dive(dir, power) end) end   -- a plain click does nothing
                end
            end
            savePressed = false
            Wait(0)
        end
    end
end)

local function slide()
    local ped, a = PlayerPedId(), Config.Slide
    local s = GlobalState.kvFootball
    if not team or (s and (s.kickoff or (s.caught and s.holder == GetPlayerServerId(PlayerId())))) or GetGameTimer() < nextMove or IsPedInAnyVehicle(ped, false) then return end
    nextMove = GetGameTimer() + 2000
    RequestAnimDict(a.dict)
    local tries = 0
    while not HasAnimDictLoaded(a.dict) and tries < 50 do Wait(10) tries = tries + 1 end
    if not HasAnimDictLoaded(a.dict) then return end
    TaskPlayAnim(ped, a.dict, a.name, 8.0, -4.0, a.ms, 0, 0.0, false, false, false)
    local began, touched, run = GetGameTimer(), false, GetEntitySpeed(ped) + 1.5   -- a sprinting slide goes further
    while GetGameTimer() - began < a.ms do
        -- carry the player forward, easing off as the slide ends
        local speed = math.max(a.speed, run) * (1.0 - (GetGameTimer() - began) / a.ms)
        local f, v = GetEntityForwardVector(ped), GetEntityVelocity(ped)
        SetEntityVelocity(ped, f.x * speed, f.y * speed, v.z)
        local ball = ballEntity()
        local to = ball and GetEntityCoords(ball) - GetEntityCoords(ped)
        -- only the ball in front of you (or right at your feet) counts
        if not touched and to and #to < 2.0 and (#to < 0.9 or (to.x * f.x + to.y * f.y) / #to > 0.3) then
            touched = true
            TriggerServerEvent('kv-football:kick', 'tackle')
        end
        Wait(0)
    end
    StopAnimTask(ped, a.dict, a.name, 4.0)
    nextMove = GetGameTimer() + (touched and 800 or 1800)   -- missing leaves you out of the game for longer
end

RegisterCommand('fbtackle', slide, false)
RegisterKeyMapping('fbtackle', 'Football: tackle', 'keyboard', 'F')

-- scoreboard: INSERT opens and closes it (hidden until you press it) (you can keep playing), Backspace ends the match while it is open
local boardOpen = false

local function closeBoard()
    boardOpen = false
    SendNUIMessage({ scoreboard = false })
end

local function openBoard()
    if boardOpen or not team or menuOpen then return end
    boardOpen = true
    CreateThread(function()
        while boardOpen and team and not menuOpen do
            SendNUIMessage({ scoreboard = GlobalState.kvFootball })
            Wait(250)
        end
        closeBoard()
    end)
end

RegisterCommand('fbboard', function()
    if boardOpen then return closeBoard() end
    openBoard()
end, false)

-- Backspace with the scoreboard open: ends quick play, AI games and practice (not tournaments; the server decides)
RegisterCommand('fbendmatch', function()
    local s = GlobalState.kvFootball
    if not boardOpen or menuOpen or not s or not s.endable then return end
    TriggerServerEvent('kv-football:stop')
    closeBoard()
end, false)

RegisterKeyMapping('fbboard', 'Football: scoreboard', 'keyboard', 'INSERT')
RegisterKeyMapping('fbendmatch', 'Football: end match (scoreboard open)', 'keyboard', 'BACK')

local oldClothes, oldModel = nil, nil

local function restoreKit()
    local ped = PlayerPedId()
    if oldClothes and GetEntityModel(ped) == oldModel then
        for slot, c in pairs(oldClothes) do SetPedComponentVariation(ped, slot, c[1], c[2], c[3]) end
    end
    oldClothes, oldModel = nil, nil
end

local saved = GetResourceKvpString('kits')
local kits = saved and json.decode(saved)
local function defaultKits()
    local out = {}
    for g, teamsKit in pairs(Config.Kits) do
        out[g] = {}
        for t, parts in pairs(teamsKit) do
            out[g][t] = {}
            for slot, c in pairs(parts) do out[g][t][tostring(slot)] = { c[1], c[2] } end
        end
    end
    return out
end
kits = kits or defaultKits()

local function gender()
    local m = GetEntityModel(PlayerPedId())
    if m == joaat('mp_m_freemode_01') then return 'male' end
    if m == joaat('mp_f_freemode_01') then return 'female' end
end

local function wearKit(t)
    local ped = PlayerPedId()
    local model = GetEntityModel(ped)
    local g = gender()
    if not g then return end
    local save = not oldClothes
    if save then oldClothes, oldModel = {}, model end
    for key, c in pairs(kits[g][t]) do
        local slot = tonumber(key)
        if save then
            oldClothes[slot] = { GetPedDrawableVariation(ped, slot), GetPedTextureVariation(ped, slot), GetPedPaletteVariation(ped, slot) }
        end
        SetPedComponentVariation(ped, slot, c[1], c[2], 0)
    end
end

AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then restoreKit() end end)

local cam, lockerTeam = nil, 'red'

-- distance, height, side shift (keeps the player left of the panel)
local VIEWS = { full = { 3.0, 0.0, -0.8 }, shirt = { 1.6, 0.3, -0.45 }, boots = { 1.6, -0.7, -0.45 } }
local baseHeading, basePos, baseFwd, baseRight = 0.0, nil, nil, nil

local function setView(name)
    local v = VIEWS[name]
    if not cam or not v then return end
    local at = basePos + baseRight * v[3] + vector3(0.0, 0.0, v[2])
    local from = at + baseFwd * v[1]
    SetCamCoord(cam, from.x, from.y, from.z + 0.1)
    PointCamAtCoord(cam, at.x, at.y, at.z)
end

local function endLocker()
    if not cam then return end
    RenderScriptCams(false, true, 500, true, true)
    DestroyCam(cam, false)
    cam = nil
    SetEntityHeading(PlayerPedId(), baseHeading)
    FreezeEntityPosition(PlayerPedId(), false)
    if team then wearKit(team) else restoreKit() end
end

local function kitValues()
    local g = gender()
    return g and { team = lockerTeam, parts = kits[g][lockerTeam] } or { team = lockerTeam }
end

RegisterNUICallback('locker', function(d, cb)
    if d.a == 'exit' then
        endLocker()
        return cb({})
    end
    local ped, g = PlayerPedId(), gender()
    if d.a == 'open' then
        lockerTeam = d.team == 'blue' and 'blue' or 'red'
        wearKit(lockerTeam)
        if not cam then
            ClearPedTasksImmediately(ped)
            baseHeading, basePos = GetEntityHeading(ped), GetEntityCoords(ped)
            baseFwd = GetEntityForwardVector(ped)
            baseRight = vector3(baseFwd.y, -baseFwd.x, 0.0)
            cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
            SetCamFov(cam, 50.0)
            setView('full')
            RenderScriptCams(true, true, 500, true, true)
            FreezeEntityPosition(ped, true)
            CreateThread(function()
                while cam do
                    local l = basePos + baseFwd * 1.5
                    DrawLightWithRange(l.x, l.y, l.z + 0.8, 255, 245, 230, 4.0, 2.0)
                    HideHudAndRadarThisFrame()
                    Wait(0)
                end
            end)
        end
    elseif d.a == 'turn' then
        if cam then SetEntityHeading(ped, GetEntityHeading(ped) + d.step) end
    elseif d.a == 'view' then
        setView(d.view)
    elseif g and d.a == 'part' then
        local slot = tonumber(d.slot)
        local c = kits[g][lockerTeam][tostring(slot)]
        if c then
            if d.field == 1 then
                c[1] = (c[1] + d.step) % GetNumberOfPedDrawableVariations(ped, slot)
                c[2] = 0
            else
                c[2] = (c[2] + d.step) % math.max(GetNumberOfPedTextureVariations(ped, slot, c[1]), 1)
            end
            SetPedComponentVariation(ped, slot, c[1], c[2], 0)
            SetResourceKvp('kits', json.encode(kits))
        end
    elseif g and d.a == 'reset' then
        kits[g][lockerTeam] = defaultKits()[g][lockerTeam]
        SetResourceKvp('kits', json.encode(kits))
        wearKit(lockerTeam)
    end
    cb(kitValues())
end)

AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then endLocker() end end)

-- unit vector from the centre spot into a team's own half, and the one across the pitch
local function halfAxes(t)
    local d = (t == 'red' and Config.RedGoal or Config.BlueGoal) - Config.Centre
    local u = vector3(d.x, d.y, 0.0) / #vector2(d.x, d.y)
    return u, vector3(-u.y, u.x, 0.0)
end

local OFFSETS = { 0.0, 6.0, -6.0, 12.0, -12.0 }

local function posDef(id)
    for _, p in ipairs(Config.Positions) do if p.id == id then return p end end
end

-- where a player lines up for their position (own half, spread across the pitch by slot)
local function posSpotFor(t, p, s)
    local u, side = halfAxes(t)
    local goal = t == 'red' and Config.RedGoal or Config.BlueGoal
    local dist = #vector2(goal.x - Config.Centre.x, goal.y - Config.Centre.y)
    local def = posDef(p)
    local set = (GlobalState.kvFormation or {})[p] or {}   -- changes made in the admin Formation tab
    local depth = set.depth or (def and def.depth) or 0.3
    local now = GlobalState.kvFootball
    local slots = def and (now and now.slots and now.slots[p] or def.slots) or 1
    local spread = (set.spread or 8.0) * (slots > 3 and 0.75 or 1.0)
    local lat = def and (set.side or 0.0) + ((s or 1) - (slots + 1) / 2) * spread or 0.0
    return Config.Centre + u * (dist * depth) + side * lat
end

local function posSpot() return posSpotFor(team, myPos, mySlot) end

local squads = {}   -- AI players by side: blue opponents, red teammates

local function level()
    local s = GlobalState.kvFootball
    return Config.Difficulty[s and s.aiLevel or ''] or Config.Difficulty[Config.DefaultDifficulty]
end

local function goalOf(t) return t == 'red' and Config.RedGoal or Config.BlueGoal end

local function endKeeperDive(q)
    if not q.rig then return end
    local b = q.bots[1]
    if b and DoesEntityExist(b) then
        DetachEntity(b, true, false)
        SetEntityCollision(b, true, true)
        ClearPedTasks(b)
    end
    DeleteEntity(q.rig)
    q.rig = nil
end

-- same technique as the player's dive: the keeper is attached to an invisible prop that flies and tips over
local function keeperDive(q, bot, f, right, off, height, ms, canSave)
    local model = joaat(Config.BallModel)
    RequestModel(model)
    RequestAnimDict(DIVE_DICT)
    local tries = 0
    while (not HasModelLoaded(model) or not HasAnimDictLoaded(DIVE_DICT)) and tries < 50 do Wait(10) tries = tries + 1 end
    if not HasModelLoaded(model) or not HasAnimDictLoaded(DIVE_DICT) or not DoesEntityExist(bot) then return end
    local start = GetEntityCoords(bot)
    local rig = CreateObjectNoOffset(model, start.x, start.y, start.z, true, true, false)
    q.rig = rig
    SetEntityVisible(rig, false, false)
    SetEntityCollision(rig, false, false)
    FreezeEntityPosition(rig, true)
    local heading = GetHeadingFromVector_2d(f.x, f.y)
    SetEntityHeading(rig, heading)
    ClearPedTasksImmediately(bot)
    SetEntityHeading(bot, heading)
    TaskPlayAnim(bot, DIVE_DICT, DIVE_ANIM, 8.0, -8.0, -1, 1, 0.0, false, false, false)

    local side, dist = off < 0 and -1.0 or 1.0, math.abs(off)
    local flat = dist < 0.7   -- straight at him: jump instead of tipping over
    local rest = flat and 0.0 or (Config.Dive.floorHeight or 0.5) - 1.0
    local saved = false
    local function trySave()
        local ball = ballEntity()
        if not canSave or saved or not ball then return end
        local d = GetEntityCoords(ball) - GetEntityCoords(bot)
        if #(d.xy) < level().reach and math.abs(d.z) < 1.8 then
            saved = true
            TriggerServerEvent('kv-football:botsave', NetworkGetNetworkIdFromEntity(bot), side * right.x, side * right.y, q.team)
        end
    end
    local function phase(len, step)
        local began = GetGameTimer()
        while q.rig == rig and DoesEntityExist(bot) do
            local p = math.min(1.0, (GetGameTimer() - began) / len)
            step(p)
            if p >= 1.0 then break end
            Wait(0)
        end
    end
    local function pose(along, z, tip)
        local to = start + right * (side * along)
        SetEntityCoordsNoOffset(rig, to.x, to.y, start.z + z, false, false, false)
        AttachEntityToEntity(bot, rig, 0, 0.0, 0.0, 0.0, 0.0, side * 90.0 * tip, 0.0, false, false, false, true, 2, true)
    end
    phase(ms, function(p)
        pose(dist * p * (1.4 - 0.4 * p), height * 4.0 * p * (1.0 - p) + rest * p * p, flat and 0.0 or math.min(1.0, p * 1.6))
        trySave()
    end)
    if not flat then
        phase(level().recover, function() pose(dist, rest, 1.0) trySave() end)
        phase(450, function(p) pose(dist, rest * (1.0 - p), 1.0 - p) end)
    end
    if q.rig == rig then endKeeperDive(q) end
end

-- watches every frame for shots heading at this side's goal, and applies the speed boost
local function watchShots(q)
    local seen
    while squads[q.team] == q do
        local s, ball, bot = GlobalState.kvFootball, ballEntity(), q.keeper and q.bots[1]
        local boost = level().boost
        if boost > 1.0 then
            for _, b in ipairs(q.bots) do SetPedMoveRateOverride(b, boost) end
        end
        if bot and ball and s and s.active and not s.kickoff and not s.holder then
            local goal = goalOf(q.team)
            local f = Config.Centre - goal
            f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
            local right = vector3(f.y, -f.x, 0.0)
            local function read()
                local bp, v = GetEntityCoords(ball), GetEntityVelocity(ball)
                local out = (bp.x - goal.x) * f.x + (bp.y - goal.y) * f.y
                local closing = -(v.x * f.x + v.y * f.y)
                if closing < 4.0 or out < 0.3 then return nil end
                local t = out / closing
                if t > 1.6 then return nil end
                local at = bp + v * t
                local across = (at.x - goal.x) * right.x + (at.y - goal.y) * right.y
                local high = math.max(0.0, at.z - 4.9 * t * t - goal.z)
                if math.abs(across) > Config.GoalWidth / 2 + 0.5 or high > Config.GoalHeight + 0.4 then return nil end
                return across, high, t
            end
            if not read() then
                seen = nil
            elseif not seen then
                seen = GetGameTimer()
            elseif GetGameTimer() - seen >= level().react then
                local across, high, t = read()
                local p = GetEntityCoords(bot)
                local off = across - ((p.x - goal.x) * right.x + (p.y - goal.y) * right.y)
                local d = level()
                local reads = math.random() < d.save
                off = math.min(math.max(off, -d.dive), d.dive)
                if not reads then off = off * 0.35 end   -- misjudged: falls short
                local ms = math.floor(math.min(math.max(t * 1000.0, 150.0), 550.0))
                keeperDive(q, bot, f, right, off, math.min(math.max(high - 0.9, 0.15), 1.6), ms, reads)
                seen = nil
                Wait(600)
            end
        end
        Wait(0)
    end
end

local function clearBots()
    for t, q in pairs(squads) do
        endKeeperDive(q)
        for _, b in ipairs(q.bots) do if DoesEntityExist(b) then DeleteEntity(b) end end
        squads[t] = nil
    end
end

local function spawnSquad(t, count, keeper, name)
    local q = { team = t, keeper = keeper, bots = {}, orders = {} }
    local model = joaat(name)
    RequestModel(model)
    local tries = 0
    while not HasModelLoaded(model) and tries < 200 do Wait(10) tries = tries + 1 end
    local u, side = halfAxes(t)
    for i = 1, count do
        local p = (i == 1 and keeper) and goalOf(t)
            or (Config.Centre + u * (6.0 + (i % 3) * 4.0) + side * OFFSETS[(i - 1) % 5 + 1])
        local b = CreatePed(4, model, p.x, p.y, p.z, 60.0, true, true)
        SetBlockingOfNonTemporaryEvents(b, true)
        SetEntityInvincible(b, true)
        SetPedCanRagdoll(b, false)
        q.bots[i] = b
    end
    SetModelAsNoLongerNeeded(model)
    squads[t] = q
    CreateThread(function() watchShots(q) end)
end

-- make each side's AI match the places real players are not filling (runs on the AI host)
local function balance()
    local s = GlobalState.kvFootball
    local humans, gk = { red = 0, blue = 0 }, {}
    for _, r in ipairs(s.roster or {}) do
        humans[r.team] = humans[r.team] + 1
        if r.pos == 'GK' then gk[r.team] = true end
    end
    local changed = false
    for _, t in ipairs({ 'red', 'blue' }) do
        local count, keeper = 0, not gk[t]
        if s.aiSize then count = math.max(s.aiSize - humans[t], 0)
        elseif t == 'blue' then count, keeper = level().bots, true end
        keeper = keeper and count > 0
        local q = squads[t]
        if (q and #q.bots or 0) ~= count or (q and q.keeper ~= keeper) then
            if q then
                endKeeperDive(q)
                for _, b in ipairs(q.bots) do if DoesEntityExist(b) then DeleteEntity(b) end end
                squads[t] = nil
            end
            if count > 0 then spawnSquad(t, count, keeper, t == 'red' and Config.MateModel or Config.BotModel) end
            changed = true
        end
    end
    if changed then
        local ids = {}
        for _, q in pairs(squads) do
            for _, b in ipairs(q.bots) do
                if NetworkGetEntityIsNetworked(b) then ids[#ids + 1] = NetworkGetNetworkIdFromEntity(b) end
            end
        end
        TriggerServerEvent('kv-football:botlist', ids)
    end
end

local LANES = { 5.0, -5.0, 9.0, -9.0, 2.0, -2.0, 12.0, -12.0, 7.0, -7.0 }

local function control(q, s, bp)
    local d = level()
    local own, target = goalOf(q.team), goalOf(q.team == 'red' and 'blue' or 'red')
    local u, across = halfAxes(q.team)
    local first = q.keeper and 2 or 1
    -- teammates leave the ball to you when you are near it
    local leave = false
    for _, id in ipairs(GetActivePlayers()) do
        local st = s.teams and s.teams[tostring(GetPlayerServerId(id))]
        if st == q.team and #(GetEntityCoords(GetPlayerPed(id)) - bp) < 5.0 then leave = true end
    end
    local order, rank = {}, {}
    for i = first, #q.bots do order[#order + 1] = { i = i, far = #(GetEntityCoords(q.bots[i]) - bp) } end
    table.sort(order, function(x, y) return x.far < y.far end)
    for n, o in ipairs(order) do rank[o.i] = n end

    local ball = ballEntity()
    local bv = ball and GetEntityVelocity(ball) or vector3(0.0, 0.0, 0.0)
    for i, b in ipairs(q.bots) do
        local p = GetEntityCoords(b)
        local aim = target - bp
        aim = aim / #aim
        -- run to where a rolling ball is going, not where it is now
        local lead = math.min(#(p - bp) / 8.0, 0.7)
        local to = bp + vector3(bv.x, bv.y, 0.0) * lead - aim * 0.6
        local isKeeper = q.keeper and i == 1
        if isKeeper then
            -- stay between the ball and the middle of the goal, only coming out when it is very close
            local rush = s.holder and 4.0 or (Config.KeeperRush or 7.0)
            if #(bp - own) > rush or leave then
                local toward = bp - own
                to = own + toward / #toward * 1.2
            end
        elseif leave or rank[i] > d.chasers then
            local lane = across * LANES[(i - first) % #LANES + 1]
            if (i - first) % 2 == 0 then to = own + (bp - own) * 0.45 + lane * 0.6   -- defender
            else to = bp + (target - bp) * 0.35 + lane end                            -- forward support
        end
        local taker = s.botTaker and s.kickoff == q.team and i == first
        local hold = (s.kickoff and not taker) or (isKeeper and (q.rig or s.botHeld == NetworkGetNetworkIdFromEntity(b)))
        -- only give a new run order when the target has moved, restarting it constantly slows them down
        local last = q.orders[b]
        if hold then
            q.orders[b] = nil
        elseif not last or #(last.to - to) > 1.0 or GetGameTimer() - last.at > 1000 then
            q.orders[b] = { to = to, at = GetGameTimer() }
            TaskGoStraightToCoord(b, to.x, to.y, to.z, d.speed, -1, 0.0, 0.2)
        end
        -- AI only steals from the other team
        local theirs = s.holder and (s.teams or {})[tostring(s.holder)] ~= q.team
        local mayKick = not s.caught and (not s.holder or (theirs and math.random() < d.steal))
        if not hold and mayKick and not (leave and not isKeeper) and #(p - bp) < 1.6 and NetworkGetEntityIsNetworked(b) then
            local power = #(bp - target) < 22.0 and d.power or d.power * 0.65
            -- too far to shoot: pass to the best placed teammate further up
            if #(bp - target) >= 22.0 then
                local best = #(bp - target) - 5.0
                for j, mate in ipairs(q.bots) do
                    local mp = GetEntityCoords(mate)
                    local gap, left = #(mp - bp), #(mp - target)
                    if j ~= i and gap > 5.0 and gap < 25.0 and left < best then
                        best, aim, power = left, (mp - bp) / gap, math.min(gap * 0.8 + 5.0, d.power)
                    end
                end
            end
            local e = math.rad(math.random(-d.aimError, d.aimError))
            local x, y = aim.x * math.cos(e) - aim.y * math.sin(e), aim.x * math.sin(e) + aim.y * math.cos(e)
            TriggerServerEvent('kv-football:botkick', NetworkGetNetworkIdFromEntity(b), x, y, power, q.team)
        end
    end
end

-- runs only for the player who started the AI match
local botRun = 0
local function runBots()
    botRun = botRun + 1
    local run = botRun
    clearBots()
    Wait(500)   -- let the match settings arrive first
    if run ~= botRun then return end
    balance()
    Wait(1000)
    local lastKickoff = false
    while true do
        local s, ball = GlobalState.kvFootball, ballEntity()
        if run ~= botRun then return end
        if not team or not s or not s.ai or not s.active or s.aiHost ~= GetPlayerServerId(PlayerId()) then break end
        balance()
        if s.kickoff and s.kickoff ~= lastKickoff then
            for t, q in pairs(squads) do
                local u, side = halfAxes(t)
                endKeeperDive(q)
                for i, b in ipairs(q.bots) do
                    local n = i - (q.keeper and 2 or 1)
                    local spot = (q.keeper and i == 1) and goalOf(t)
                        or (s.botTaker and s.kickoff == t and i == (q.keeper and 2 or 1)) and (Config.Centre + u * 1.0)
                        or (Config.Centre + u * (7.0 + math.floor(n / 5) * 5.0) + side * OFFSETS[n % 5 + 1])
                    ClearPedTasksImmediately(b)
                    SetEntityCoords(b, spot.x, spot.y, spot.z, false, false, false, false)
                end
            end
            Wait(3000)
        end
        lastKickoff = s.kickoff
        if ball then
            local bp = GetEntityCoords(ball)
            for _, q in pairs(squads) do control(q, s, bp) end
        end
        Wait(level().think)
    end
    clearBots()
end

RegisterNetEvent('kv-football:bots', function() CreateThread(runBots) end)
AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then clearBots() end end)

local function toHalf()
    local spot = posSpot()
    SetEntityCoords(PlayerPedId(), spot.x, spot.y, spot.z, false, false, false, false)
    SetEntityHeading(PlayerPedId(), GetHeadingFromVector_2d(Config.Centre.x - spot.x, Config.Centre.y - spot.y))
end

local kickoffs = 0

RegisterNetEvent('kv-football:kickoff', function(taker, index, forward)
    if not team then return end
    endLocker()
    if menuOpen then setMenu(false) end   -- closing a menu that isn't open would take focus from the admin panel
    local ped, u, side = PlayerPedId(), halfAxes(team)
    local spot = taker and (Config.Centre + u * 1.0)
        or forward and (Config.Centre + u * 1.0 + side * (index == 1 and -1.8 or 1.8))   -- other forward, beside the ball
        or posSpot()
    SetEntityCoords(ped, spot.x, spot.y, spot.z, false, false, false, false)
    SetEntityHeading(ped, GetHeadingFromVector_2d(-u.x, -u.y))
    kickoffs = kickoffs + 1
    local this = kickoffs
    Wait(3000)
    if this ~= kickoffs then return end   -- the kick off was reset while counting down
    SendNUIMessage({ whistle = true })
    local s = GlobalState.kvFootball
    local ours = s and s.kickoff == team
    notify(taker and ('Your kick off: touch the ball, or press %s to pass or %s to shoot.'):format(keyName('fbpass'), keyName('+fbuse')) or ours and 'Your team kicks off.'
        or 'Their kick off. Do not touch the ball.')
end)

local function loadFx(dict)
    if HasNamedPtfxAssetLoaded(dict) then return true end
    RequestNamedPtfxAsset(dict)
    local tries = 0
    while not HasNamedPtfxAssetLoaded(dict) and tries < 100 do Wait(20) tries = tries + 1 end
    return HasNamedPtfxAssetLoaded(dict)
end

-- goal effects: the list in Config.GoalEffects, played right at the goal. `at` = the goal line the ball went into
RegisterNetEvent('kv-football:goal', function(at)
    PlaySoundFrontend(-1, 'CHECKPOINT_PERFECT', 'HUD_MINI_GAME_SOUNDSET', true)
    if not Config.GoalFireworks then return end
    local out = Config.Centre - at
    out = vector3(out.x, out.y, 0.0) / #vector2(out.x, out.y)                 -- from the goal towards the pitch
    local side = vector3(-out.y, out.x, 0.0) * (Config.GoalWidth / 2)         -- from the middle of the goal to a post
    for _, fx in ipairs(Config.GoalEffects or {}) do
        local dict, name, where, height, scale, delay = fx[1], fx[2], fx[3], fx[4] or 0.0, fx[5] or 1.0, fx[6] or 0
        CreateThread(function()
            if delay > 0 then Wait(delay) end
            if not loadFx(dict) then return end
            local spots
            if where == 'post' then spots = { at + side, at - side }
            elseif where == 'front' then spots = { at + out * 3.0 }
            else spots = { at } end
            for _, s in ipairs(spots) do
                UseParticleFxAssetNextCall(dict)
                StartParticleFxNonLoopedAtCoord(name, s.x, s.y, s.z + height, 0.0, 0.0, 0.0, scale, false, false, false)
            end
        end)
    end
end)

RegisterNetEvent('kv-football:left', function()
    team, myPos, mySlot, charging = nil, nil, nil, nil
    SendNUIMessage({ gk = false })
    endLocker()
    restoreKit()
    notify('You left the match.')
end)

RegisterNetEvent('kv-football:msg', function(msg)
    notify(msg)
end)

RegisterNetEvent('kv-football:position', function(p, s)
    myPos, mySlot = p, s
    SendNUIMessage({ gk = myPos == 'GK' })
    local st = GlobalState.kvFootball
    if team and not (st and st.active) then toHalf() end
end)

RegisterNetEvent('kv-football:joined', function(t, p, s)
    team, myPos, mySlot = t, p, s
    SendNUIMessage({ gk = myPos == 'GK' })
    wearKit(t)
    toHalf()
end)

local releasedAt = 0

local pushes = 0

RegisterNetEvent('kv-football:push', function(netId, vel, flight)
    pushes = pushes + 1
    local this = pushes
    releasedAt = GetGameTimer()   -- stop dribbling so the kick can leave your feet
    if not NetworkDoesNetworkIdExist(netId) then return end
    local b = NetworkGetEntityFromNetworkId(netId)
    NetworkRequestControlOfEntity(b)
    SetEntityCollision(b, true, true)
    FreezeEntityPosition(b, false)
    SetEntityDynamic(b, true)
    ActivatePhysics(b)
    SetEntityVelocity(b, vel.x, vel.y, vel.z)
    CreateThread(function()
        local began = GetGameTimer()
        while this == pushes and DoesEntityExist(b) do
            local ms = GetGameTimer() - began
            local st = GlobalState.kvFootball
            local guide = flight and ms < flight * 1000 and not (st and st.holder)
                and not (ms > 150 and HasEntityCollidedWithAnything(b))
            if not guide and ms > 300 then break end
            if ms <= 300 then   -- do not let the ball bounce off your own body on the way out
                SetEntityNoCollisionEntity(b, PlayerPedId(), true)
                SetEntityNoCollisionEntity(PlayerPedId(), b, true)
            end
            -- aimed shots: hold the ball on the path to the marker, so drag cannot pull it off
            if guide then SetEntityVelocity(b, vel.x, vel.y, vel.z - (Config.ShotGravity or 9.8) * ms / 1000) end
            Wait(0)
        end
    end)
end)

-- dribbling: walk into the ball to take it, then it stays at your feet until you kick it or get tackled
CreateThread(function()
    local asked, gotAt = 0, nil
    while true do
        local st, b = GlobalState.kvFootball, ballEntity()
        if not Config.Dribble or not team or not st or not b then
            Wait(300)
        else
            local ped, me = PlayerPedId(), GetPlayerServerId(PlayerId())
            local pp, bp = GetEntityCoords(ped), GetEntityCoords(b)
            if st.holder ~= me then gotAt = nil else gotAt = gotAt or GetGameTimer() end
            if st.holder == me and not st.caught and GetGameTimer() - releasedAt > 500 then
                -- extra reach just after getting it, so a slide tackle does not lose the ball straight away
                local reach = GetGameTimer() - gotAt < 800 and 5.0 or 2.5
                if #(pp - bp) > reach or IsPedRagdoll(ped) or diveRig then
                    TriggerServerEvent('kv-football:drop')
                    releasedAt = GetGameTimer()
                else
                    NetworkRequestControlOfEntity(b)
                    local v, bv = GetEntityVelocity(ped), GetEntityVelocity(b)
                    -- the faster you run the further ahead it rolls, in little touches
                    local pace = math.min(GetEntitySpeed(ped) / 7.0, 1.0)
                    local near, far = Config.DribbleNear or 0.7, Config.DribbleFar or 1.25
                    local ahead = near + (far - near) * pace
                        + (Config.DribbleTouch or 0.25) * pace * math.abs(math.sin(GetGameTimer() / 170.0))
                    local to = pp + GetEntityForwardVector(ped) * ahead
                    local cx, cy = (to.x - bp.x) * 9.0, (to.y - bp.y) * 9.0
                    local c = math.sqrt(cx * cx + cy * cy)
                    if c > 8.0 then cx, cy = cx / c * 8.0, cy / c * 8.0 end   -- turn smoothly, never fling it
                    SetEntityVelocity(b, v.x + cx, v.y + cy, bv.z)
                end
            elseif not st.holder and not diveRig and #(pp - bp) < 1.3 and GetEntitySpeed(b) < 14.0
                and GetGameTimer() - asked > 250 then
                asked = GetGameTimer()
                TriggerServerEvent('kv-football:claim')
            end
            Wait(0)
        end
    end
end)

-- a caught ball sits in the keeper's hands: yours, or the AI keeper's if you are running the bots
local CARRY_DICT = 'anim@heists@box_carry@'
CreateThread(function()
    local held, since, carrying, windUp = nil, 0, false, nil
    while true do
        local st, b = GlobalState.kvFootball, ballEntity()
        local ped, mine = nil, false
        if st and st.caught and b and GetGameTimer() - releasedAt > 600 then   -- never grab back a ball just thrown
            if st.holder == GetPlayerServerId(PlayerId()) then
                ped, mine = PlayerPedId(), true
            elseif st.botHeld and next(squads) and NetworkDoesNetworkIdExist(st.botHeld) then
                ped = NetworkGetEntityFromNetworkId(st.botHeld)
            end
        end
        if not ped then
            if held and DoesEntityExist(held) then SetEntityCollision(held, true, true) end
            if carrying then StopAnimTask(PlayerPedId(), CARRY_DICT, 'idle', 4.0) end
            held, carrying, windUp = nil, false, nil
            Wait(st and st.caught and 0 or 100)
        else
            if held ~= b then held, since = b, GetGameTimer() end
            NetworkRequestControlOfEntity(b)
            SetEntityCollision(b, false, false)
            local l, r = GetPedBoneCoords(ped, 18905, 0.0, 0.0, 0.0), GetPedBoneCoords(ped, 57005, 0.0, 0.0, 0.0)
            local at = (l + r) * 0.5
            if (mine and throwing) or windUp then at = r end   -- in the throwing hand
            -- never let it drift back over your own goal line while you are lying on it
            for _, goal in ipairs({ Config.RedGoal, Config.BlueGoal }) do
                local f = Config.Centre - goal
                f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
                local out = (at.x - goal.x) * f.x + (at.y - goal.y) * f.y
                if #(at - goal) < Config.GoalWidth and out < 0.4 then at = at + f * (0.4 - out) end
            end
            SetEntityCoordsNoOffset(b, at.x, at.y, at.z, false, false, false)
            SetEntityVelocity(b, 0.0, 0.0, 0.0)
            local busy = mine and diveRig or not mine and squads.blue and squads.blue.rig or not mine and squads.red and squads.red.rig
            if mine and not busy then
                if not carrying then
                    RequestAnimDict(CARRY_DICT)
                    if HasAnimDictLoaded(CARRY_DICT) then
                        TaskPlayAnim(ped, CARRY_DICT, 'idle', 8.0, -8.0, -1, 49, 0.0, false, false, false)
                        carrying = true
                        help(('Hold %s to throw, let go for power'):format(helpKey('+fbuse')))
                    end
                end
            elseif not mine and not busy and not windUp and GetGameTimer() - since > 1500 then
                windUp = GetGameTimer()
                throwAnim(ped)
            elseif not mine and windUp and GetGameTimer() - windUp >= Config.ThrowAnim.releaseMs then
                -- the AI keeper throws to whichever team mate is furthest up the pitch
                local from, best, far = GetEntityCoords(ped), nil, 0.0
                for _, q in pairs(squads) do
                    for i, mate in ipairs(q.bots) do
                        if q.bots[1] == ped and i > 1 then
                            local gap = #(GetEntityCoords(mate) - from)
                            if gap > far and gap < 30.0 then best, far = mate, gap end
                        end
                    end
                end
                local to = (best and GetEntityCoords(best) or Config.Centre) - from
                TriggerServerEvent('kv-football:botthrow', st.botHeld, to.x, to.y, math.min(#to * 0.7 + 5.0, Config.ThrowMax or 24.0))
                since, windUp = GetGameTimer(), nil
            end
            Wait(0)
        end
    end
end)

-- green circle around the ball
CreateThread(function()
    while true do
        local b = Config.BallCircle and team and ballEntity()
        if not b then
            Wait(300)
        else
            local p = GetEntityCoords(b)
            DrawMarker(25, p.x, p.y, p.z - 0.1, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.8, 0.8, 0.8,
                0, 255, 0, 220, false, false, 2, false, nil, nil, false)
            Wait(0)
        end
    end
end)

-- goal line check every frame by whoever is simulating the ball, so a quick bounce off the net still counts
CreateThread(function()
    local prev, ball = nil, nil
    while true do
        local b = ballEntity()
        if not b or NetworkGetEntityOwner(b) ~= PlayerId() then
            prev = nil
            Wait(100)
        else
            local p = GetEntityCoords(b)
            if prev and b == ball and #(p - prev) < 3.0 then
                for team, goal in pairs({ red = Config.BlueGoal, blue = Config.RedGoal }) do
                    local f = Config.Centre - goal
                    f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
                    local was = -((prev.x - goal.x) * f.x + (prev.y - goal.y) * f.y)
                    local now = -((p.x - goal.x) * f.x + (p.y - goal.y) * f.y)
                    if was <= 0.0 and now > 0.0 then
                        local at = prev + (p - prev) * (-was / (now - was))   -- where it crossed the line
                        local off = math.abs((at.x - goal.x) * -f.y + (at.y - goal.y) * f.x)
                        if off < Config.GoalWidth / 2 and at.z < goal.z + Config.GoalHeight then
                            TriggerServerEvent('kv-football:goalline', team)
                        end
                    end
                end
            end
            prev, ball = p, b
            Wait(0)
        end
    end
end)

local function posts(goal, r, g, b)
    local d = goal - Config.Centre
    local side = vector3(-d.y, d.x, 0.0) / #vector2(d.x, d.y) * (Config.GoalWidth / 2)
    local l, rr = goal + side, goal - side
    local h = vector3(0.0, 0.0, Config.GoalHeight)
    local function line(a, c) DrawLine(a.x, a.y, a.z, c.x, c.y, c.z, r, g, b, 255) end
    line(l, l + h) line(rr, rr + h) line(l + h, rr + h)
end

-- the starter: stands by the Join spot holding a clipboard. Spawns when you are near, goes away when you leave
local starter = nil

local function removeStarter()
    if starter and DoesEntityExist(starter) then DeleteEntity(starter) end
    starter = nil
end

local function spawnStarter()
    local cfg = Config.StarterPed
    local model = joaat(cfg.model)
    RequestModel(model)
    local tries = 0
    while not HasModelLoaded(model) and tries < 100 do Wait(20) tries = tries + 1 end
    if not HasModelLoaded(model) then return end
    -- a little way from the Join spot towards the pitch, turned to face whoever stands on it
    local toward = Config.Centre - Config.Join
    toward = vector3(toward.x, toward.y, 0.0) / #vector2(toward.x, toward.y)
    local at = Config.Join + toward * (cfg.distance or 1.2)
    local found, gz = GetGroundZFor_3dCoord(at.x, at.y, at.z + 2.0, false)
    local z = found and gz or (at.z - 1.0)
    local ped = CreatePed(4, model, at.x, at.y, z, GetHeadingFromVector_2d(-toward.x, -toward.y), false, false)
    SetModelAsNoLongerNeeded(model)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedCanRagdoll(ped, false)
    SetPedDiesWhenInjured(ped, false)
    FreezeEntityPosition(ped, true)
    TaskStartScenarioInPlace(ped, cfg.scenario or 'WORLD_HUMAN_CLIPBOARD', 0, true)   -- holds a clipboard
    starter = ped
end

CreateThread(function()
    if not Config.StarterPed then return end
    while true do
        local near = #(GetEntityCoords(PlayerPedId()) - Config.Join) < (Config.StarterPed.spawnDistance or 80.0)
        if near and not (starter and DoesEntityExist(starter)) then spawnStarter()
        elseif not near and starter then removeStarter() end
        Wait(1500)
    end
end)
AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then removeStarter() end end)

CreateThread(function()
    local blip = AddBlipForCoord(Config.Join.x, Config.Join.y, Config.Join.z)
    SetBlipSprite(blip, 126)
    SetBlipColour(blip, 2)
    SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName('Football')
    EndTextCommandSetBlipName(blip)

    local hudShown = false
    while true do
        local wait = 500
        local pos = GetEntityCoords(PlayerPedId())
        local show = team ~= nil and not menuOpen and #(pos - Config.Centre) < 80.0
        if show ~= hudShown then
            hudShown = show
            SendNUIMessage({ hud = show, gk = myPos == 'GK' })
        end
        if #(pos - Config.Centre) < 80.0 then
            wait = 0
            if Config.ShowGoals then
                posts(Config.RedGoal, 255, 40, 40)
                posts(Config.BlueGoal, 40, 120, 255)
            end
            if not menuOpen and #(pos - Config.Join) < 2.0 then help(('Press %s for the football menu'):format(helpKey('+fbuse'))) end
            if team then
                DisableControlAction(0, 23, true) -- no car entry on F
                if nearBall(3.0) then DisableControlAction(0, 44, true) end -- no cover on Q
                RestorePlayerStamina(PlayerId(), 1.0)
            end
            for id, t in pairs((GlobalState.kvFootball or {}).teams or {}) do
                local player = GetPlayerFromServerId(tonumber(id))
                if player ~= -1 then
                    local p = GetEntityCoords(GetPlayerPed(player))
                    local r, g, b = 255, 40, 40
                    if t ~= 'red' then r, g, b = 40, 120, 255 end
                    SetDrawOrigin(p.x, p.y, p.z + 1.1, 0)
                    SetTextFont(4)
                    SetTextScale(0.0, 0.32)
                    SetTextColour(r, g, b, 255)
                    SetTextCentre(true)
                    SetTextOutline()
                    BeginTextCommandDisplayText('STRING')
                    local label, where = GetPlayerName(player), ((GlobalState.kvFootball or {}).pos or {})[id]
                    if where then label = label .. ' · ' .. where end
                    AddTextComponentSubstringPlayerName(label)
                    EndTextCommandDisplayText(0.0, 0.0)
                    ClearDrawOrigin()
                end
            end
            local s = GlobalState.kvFootball
            if team and s then
                SetTextFont(4)
                SetTextScale(0.6, 0.6)
                SetTextCentre(true)
                SetTextOutline()
                BeginTextCommandDisplayText('STRING')
                AddTextComponentSubstringPlayerName(('~r~%s %d~w~   %d:%02d   ~b~%d %s'):format(
                    s.redName, s.red, s.time // 60, s.time % 60, s.blue, s.blueName))
                EndTextCommandDisplayText(0.5, 0.03)
            end
        end
        Wait(wait)
    end
end)


-- ================= admin menu =================
local adminOpen = false
local dbg = { info = false, spots = false, goals = false, circle = false, ball = false, arrow = false, arrowDir = 'up', arrowPow = 0.6 }

local function circle(ctr, radius, r, g, b)
    for a = 0, 350, 10 do
        local a1, a2 = math.rad(a), math.rad(a + 10)
        DrawLine(ctr.x + math.cos(a1) * radius, ctr.y + math.sin(a1) * radius, ctr.z + 0.05,
            ctr.x + math.cos(a2) * radius, ctr.y + math.sin(a2) * radius, ctr.z + 0.05, r, g, b, 255)
    end
end

local function text3d(x, y, z, str, r, g, b)
    SetDrawOrigin(x, y, z, 0)
    SetTextFont(4)
    SetTextScale(0.0, 0.3)
    SetTextColour(r, g, b, 255)
    SetTextCentre(true)
    SetTextOutline()
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(str)
    EndTextCommandDisplayText(0.0, 0.0)
    ClearDrawOrigin()
end

-- titles above heads. Drawn by the UI, because the game's own text cannot show emojis
CreateThread(function()
    local shown = false
    while Config.ShowTitles do
        local titles, tags, match = GlobalState.kvTitles, {}, GlobalState.kvFootball
        -- worn in every mode: matches, tournaments, vs AI, practice and free play (not only while a match is live)
        if titles and not menuOpen and not IsPauseMenuActive() then
            local me = PlayerPedId()
            local from = GetEntityCoords(me)
            local joined = match and match.teams or {}
            for _, id in ipairs(GetActivePlayers()) do
                local sid = tostring(GetPlayerServerId(id))
                local list = (Config.TitlesEveryone or joined[sid]) and titles[sid]
                local ped = GetPlayerPed(id)
                if list and IsEntityVisible(ped) and #(GetEntityCoords(ped) - from) < (Config.TitleDistance or 20.0)
                    and (ped == me or HasEntityClearLosToEntity(me, ped, 17)) then
                    -- same anchor as the name tag; the UI hangs the titles just underneath it
                    local pp = GetEntityCoords(ped)
                    local on, x, y = GetScreenCoordFromWorldCoord(pp.x, pp.y, pp.z + 1.1)
                    if on then tags[#tags + 1] = { x = x, y = y, lines = list } end
                end
            end
        end
        if #tags > 0 or shown then SendNUIMessage({ tags = tags }) end
        shown = #tags > 0
        Wait(shown and 0 or 400)
    end
end)

local function infoOverlay()
    local s = GlobalState.kvFootball or {}
    local ball = ballEntity()
    local lines = {
        ('You: %s / %s / slot %s'):format(team or '-', myPos or '-', mySlot or '-'),
        ('Match: %s   %d - %d   %ss left'):format(s.active and 'live' or (s.practice and 'practice' or 'idle'), s.red or 0, s.blue or 0, s.time or 0),
        ('Kickoff: %s   golden: %s   ai: %s'):format(tostring(s.kickoff or false), tostring(s.golden or false), tostring(s.ai or false)),
        ('Players: red %d, blue %d'):format(s.redPlayers or 0, s.bluePlayers or 0),
        ball and ('Ball: %.1fm away, %.1f m/s'):format(#(GetEntityCoords(PlayerPedId()) - GetEntityCoords(ball)), GetEntitySpeed(ball)) or 'Ball: none',
        ('In keeper range: %s   dive cooldown: %.1fs'):format(tostring(team ~= nil and inKeeperRange()), math.max(0, nextMove - GetGameTimer()) / 1000.0),
    }
    for i, l in ipairs(lines) do
        SetTextFont(0)
        SetTextScale(0.0, 0.32)
        SetTextColour(255, 255, 255, 255)
        SetTextOutline()
        BeginTextCommandDisplayText('STRING')
        AddTextComponentSubstringPlayerName(l)
        EndTextCommandDisplayText(0.02, 0.58 + i * 0.026)
    end
end

CreateThread(function()
    while true do
        if dbg.info or dbg.spots or dbg.goals or dbg.circle or dbg.ball or dbg.arrow then
            if dbg.info then infoOverlay() end
            if dbg.spots then
                for _, t in ipairs({ 'red', 'blue' }) do
                    local r, g, b = 255, 40, 40
                    if t == 'blue' then r, g, b = 40, 120, 255 end
                    for _, def in ipairs(Config.Positions) do
                        for k = 1, def.slots do
                            local p = posSpotFor(t, def.id, k)
                            DrawMarker(25, p.x, p.y, p.z + 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.2, 1.2, 1.2, r, g, b, 180, false, false, 2, false, nil, nil, false)
                            text3d(p.x, p.y, p.z + 1.0, def.id .. k, r, g, b)
                        end
                    end
                end
            end
            if dbg.goals then
                posts(Config.RedGoal, 255, 40, 40)
                posts(Config.BlueGoal, 40, 120, 255)
                circle(Config.RedGoal, Config.KeeperRange, 255, 40, 40)
                circle(Config.BlueGoal, Config.KeeperRange, 40, 120, 255)
            end
            if dbg.circle then circle(Config.Centre, Config.CircleRadius, 255, 255, 255) end
            if dbg.ball then
                local b = ballEntity()
                if b then
                    local bp, me, v = GetEntityCoords(b), GetEntityCoords(PlayerPedId()), GetEntityVelocity(b)
                    DrawLine(me.x, me.y, me.z, bp.x, bp.y, bp.z, 255, 255, 0, 255)
                    DrawLine(bp.x, bp.y, bp.z, bp.x + v.x * 0.3, bp.y + v.y * 0.3, bp.z + v.z * 0.3, 255, 80, 0, 255)
                    DrawMarker(28, bp.x, bp.y, bp.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.45, 0.45, 0.45, 255, 255, 0, 120, false, false, 2, false, nil, nil, false)
                    text3d(bp.x, bp.y, bp.z + 0.6, ('%.1f m/s'):format(GetEntitySpeed(b)), 255, 255, 0)
                end
            end
            if dbg.arrow then drawArrow(dbg.arrowDir, dbg.arrowPow) end
            Wait(0)
        else
            Wait(300)
        end
    end
end)

local function loadDict(d)
    RequestAnimDict(d)
    local n = 0
    while not HasAnimDictLoaded(d) and n < 50 do Wait(10) n = n + 1 end
    return HasAnimDictLoaded(d)
end

local function loadModel(m)
    local h = joaat(m)
    if not IsModelInCdimage(h) then return false end
    RequestModel(h)
    local n = 0
    while not HasModelLoaded(h) and n < 100 do Wait(10) n = n + 1 end
    local ok = HasModelLoaded(h)
    SetModelAsNoLongerNeeded(h)
    return ok
end

local function clientChecks()
    local out = {}
    local function add(name, ok, info) out[#out + 1] = { name = name, ok = ok and true or false, info = info or '' } end
    add('Dive animation loads', loadDict('missminuteman_1ig_2'), 'missminuteman_1ig_2')
    add('Slide tackle animation loads', loadDict(Config.Slide.dict), Config.Slide.dict)
    add('Ball model loads', loadModel(Config.BallModel), Config.BallModel)
    add('AI bot model loads', loadModel(Config.BotModel), Config.BotModel)
    local g = gender()
    add('Freemode character (kits work)', g ~= nil, g or 'custom ped model, kits are skipped')
    add('Ped can ragdoll (floor dive)', CanPedRagdoll(PlayerPedId()) ~= false)
    add('Ball visible to this client', ballEntity() ~= nil, ballEntity() and 'yes' or 'no ball in the world yet')
    add('Goal fireworks asset loads', (function()
        RequestNamedPtfxAsset('proj_indep_firework_v2')
        local n = 0
        while not HasNamedPtfxAssetLoaded('proj_indep_firework_v2') and n < 100 do Wait(20) n = n + 1 end
        return HasNamedPtfxAssetLoaded('proj_indep_firework_v2')
    end)())
    return out
end

RegisterNetEvent('kv-football:admindiag', function(serverList)
    local list = {}
    for _, r in ipairs(serverList) do list[#list + 1] = r end
    for _, r in ipairs(clientChecks()) do list[#list + 1] = r end
    SendNUIMessage({ adminResult = { kind = 'diag', list = list } })
end)

RegisterNetEvent('kv-football:adminresult', function(kind, list)
    SendNUIMessage({ adminResult = { kind = kind, list = list } })
end)

local function closeAdmin()
    if not adminOpen then return end
    adminOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ admin = false })
end

RegisterNetEvent('kv-football:adminopen', function()
    if adminOpen then return end
    if menuOpen then setMenu(false) end
    adminOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({ admin = true, positions = Config.Positions, titles = Config.TitleList() })
    CreateThread(function()
        while adminOpen do
            SendNUIMessage({ adminState = {
                state = GlobalState.kvFootball, formation = GlobalState.kvFormation, team = team or false, pos = myPos or false, slot = mySlot or false,
                me = GetPlayerServerId(PlayerId()), dbg = dbg, players = GlobalState.kvPlayers,
            } })
            Wait(250)
        end
    end)
end)

AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then closeAdmin() end end)

local function teleport(where)
    local ped, to = PlayerPedId(), nil
    if where == 'join' then to = Config.Join
    elseif where == 'centre' then to = Config.Centre
    elseif where == 'red' then to = Config.RedGoal + (Config.Centre - Config.RedGoal) / #(Config.Centre - Config.RedGoal) * 3.0
    elseif where == 'blue' then to = Config.BlueGoal + (Config.Centre - Config.BlueGoal) / #(Config.Centre - Config.BlueGoal) * 3.0
    elseif where == 'owngoal' and team then
        local goal = team == 'red' and Config.RedGoal or Config.BlueGoal
        to = goal + (Config.Centre - goal) / #(Config.Centre - goal) * 3.0
    elseif where == 'spot' and team then to = posSpot() end
    if to then SetEntityCoords(ped, to.x, to.y, to.z + 1.0, false, false, false, false) end
end

local kickTesting = false

-- real pass, shot and tackle through the same server event the keys use
local function kickTest()
    if kickTesting then return end
    kickTesting = true
    local list = {}
    local function check(name, ok, info)
        list[#list + 1] = { name = name, ok = ok and true or false, info = info or '' }
        SendNUIMessage({ adminResult = { kind = 'kicks', list = list } })
    end
    local s = GlobalState.kvFootball
    if s and s.active then
        check('Ready to test', false, 'stop the running match first')
    else
        TriggerServerEvent('kv-football:adminact', 'practice')
        Wait(1500)
        if not team then
            check('Join practice', false, 'could not join a team')
        else
            for _, k in ipairs({ { 'pass', 'Pass' }, { 'shoot', 'Full power shot' }, { 'tackle', 'Tackle touch' } }) do
                TriggerServerEvent('kv-football:adminact', 'ball_feet')
                Wait(1200)
                TriggerServerEvent('kv-football:kick', k[1], 1.0)
                local top, began = 0.0, GetGameTimer()
                while GetGameTimer() - began < 800 do
                    local b = ballEntity()
                    if b then top = math.max(top, GetEntitySpeed(b)) end
                    Wait(0)
                end
                check(k[2] .. ' moves the ball', top > 3.0, ('%.1f m/s'):format(top))
            end
        end
    end
    kickTesting = false
end

local function openScreen(name)
    if not ({ match = 1, cup = 1, locker = 1, board = 1 })[name] then return end
    closeAdmin()
    setMenu(true)
    SendNUIMessage({ screen = name })
end

local function chargeTest()
    local began = GetGameTimer()
    while GetGameTimer() - began < Config.ChargeMs do
        SendNUIMessage({ charge = (GetGameTimer() - began) / Config.ChargeMs })
        Wait(30)
    end
    SendNUIMessage({ charge = -1 })
end

local drilling = false

-- picks the direction and power from where the ball is heading, then dives
local function autoDive(bp, vel, f, t)
    local me = GetEntityCoords(PlayerPedId())
    local at = bp + vel * t
    local right = diveAxes('right')
    local lateral = (at.x - me.x) * right.x + (at.y - me.y) * right.y
    local dir, power = lateral > 0 and 'right' or 'left', 0.0
    if math.abs(lateral) < 0.8 then
        dir, power = 'up', 0.6
    else
        local full = Config.Dive.speed * 0.7 * Config.Dive.ms / 1000.0   -- distance of a full power dive
        power = math.min(1.0, math.max(0.0, (math.abs(lateral) / full - 0.4) / 0.6))
    end
    if dir ~= 'up' and at.z - 4.9 * t * t - me.z > 0.6 then dir = 'top' .. dir end
    CreateThread(function() dive(dir, power, true) end)
end

-- save drill: five shots at your goal. auto = the script dives for you, otherwise use G
local function saveDrill(auto)
    if drilling then return end
    local s = GlobalState.kvFootball
    if s and s.active then notify('Stop the running match first.') return end
    drilling = true
    closeAdmin()   -- gives the keys back so you can dive
    local side = team or 'red'
    TriggerServerEvent('kv-football:adminact', 'practice')
    Wait(1000)
    TriggerServerEvent('kv-football:adminact', 'join_as', { team = side, pos = 'GK' })
    Wait(1000)
    if team ~= side or myPos ~= 'GK' then
        notify('Could not join as goalkeeper.')
        drilling = false
        return
    end
    teleport('owngoal')
    local goal = team == 'red' and Config.RedGoal or Config.BlueGoal
    local f = Config.Centre - goal
    f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
    SetEntityHeading(PlayerPedId(), GetHeadingFromVector_2d(f.x, f.y))

    local list, saves, taken = {}, 0, 0
    for i = 1, 5 do
        if not team or myPos ~= 'GK' then break end
        teleport('owngoal')   -- back to the middle after the last dive
        SetEntityHeading(PlayerPedId(), GetHeadingFromVector_2d(f.x, f.y))
        SetGameplayCamRelativeHeading(0.0)   -- dives are camera relative, so face up the pitch
        notify(('Shot %d of 5: get ready.%s'):format(i, auto and '' or ' Hold left click and move the mouse.'))
        Wait(3000)
        TriggerServerEvent('kv-football:adminact', 'ball_shot', { team = side, power = math.random(17, 26), lift = math.random(10, 35) / 10 })
        local began, scored, reached, launched, dived = GetGameTimer(), false, false, false, false
        while GetGameTimer() - began < 3600 and not scored do
            local b = ballEntity()
            if b then
                local rel = GetEntityCoords(b) - goal
                local out = rel.x * f.x + rel.y * f.y
                local across = math.abs(rel.x * -f.y + rel.y * f.x)
                local vel = GetEntityVelocity(b)
                local toward = -(vel.x * f.x + vel.y * f.y)   -- speed towards the goal
                if toward > 8.0 and out > 0.0 and out < 16.0 then launched = true end
                if launched and out < 8.0 then reached = true end
                if auto and launched and not dived and toward > 1.0 then
                    local me = GetEntityCoords(PlayerPedId()) - goal
                    local gap = out - (me.x * f.x + me.y * f.y)
                    if gap < math.max(5.0, toward * 0.35) then
                        dived = true
                        autoDive(GetEntityCoords(b), vel, f, math.max(0.0, gap / toward))
                    end
                end
                if launched and out < 0.0 and out > -4.0 and across < Config.GoalWidth / 2 and rel.z < Config.GoalHeight then scored = true end
            end
            Wait(0)
        end
        local result = scored and 'goal' or (reached and 'saved' or 'shot fell short, not counted')
        if reached then
            taken = taken + 1
            if not scored then saves = saves + 1 end
        end
        list[#list + 1] = { name = ('Shot %d: %s'):format(i, result), ok = reached and not scored, info = '' }
        SendNUIMessage({ drill = { list = list, saves = saves, taken = taken } })
        notify(('Shot %d: %s'):format(i, result))
    end
    notify(('Save drill over: %d of %d saved. Open /fbadmin for the list.'):format(saves, taken))
    drilling = false
end

local shooting = false

-- shooting test: five shots from 12m at the other team's goal. auto = the script shoots at set spots
local function shootTest(auto)
    if shooting then return end
    local s = GlobalState.kvFootball
    if s and s.active then notify('Stop the running match first.') return end
    shooting = true
    if not auto then closeAdmin() end   -- gives the keys back so you can shoot
    TriggerServerEvent('kv-football:adminact', 'practice')
    Wait(1500)
    if not team then
        notify('Could not join practice.')
        shooting = false
        return
    end
    local goal = team == 'red' and Config.BlueGoal or Config.RedGoal
    local f = Config.Centre - goal
    f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
    local from = goal + f * 12.0
    local corner, top = Config.GoalWidth / 2 - 0.7, Config.GoalHeight - 0.7
    local targets = { { 'Top left', -corner, top }, { 'Top right', corner, top }, { 'Bottom left', -corner, 0.3 },
        { 'Bottom right', corner, 0.3 }, { 'Middle', 0.0, 1.2 } }
    local list = {}
    for i, t in ipairs(targets) do
        if not team then break end
        local ped = PlayerPedId()
        SetEntityCoords(ped, from.x, from.y, from.z, false, false, false, false)
        SetEntityHeading(ped, GetHeadingFromVector_2d(-f.x, -f.y))
        SetGameplayCamRelativeHeading(0.0)
        Wait(500)
        TriggerServerEvent('kv-football:adminact', 'ball_feet')
        Wait(1200)
        if auto then
            TriggerServerEvent('kv-football:kick', 'shoot', 0.6, t[2], t[3])
        else
            notify(('Shot %d of 5: aim and shoot with E (10 seconds).'):format(i))
        end
        local began, limit, launched, scored, info = GetGameTimer(), auto and 3000 or 10000, nil, false, 'did not cross the line'
        while GetGameTimer() - began < limit and not scored and not (launched and GetGameTimer() - launched > 3000) do
            local b = ballEntity()
            if b then
                local rel, vel = GetEntityCoords(b) - goal, GetEntityVelocity(b)
                local out = rel.x * f.x + rel.y * f.y
                local across = rel.x * -f.y + rel.y * f.x
                if not launched and -(vel.x * f.x + vel.y * f.y) > 5.0 then launched = GetGameTimer() end
                if launched and out < 0.0 and out > -4.0 then
                    info = ('crossed %.1fm %s of middle, %.1fm high'):format(math.abs(across), across < 0 and 'left' or 'right', rel.z)
                    scored = math.abs(across) < Config.GoalWidth / 2 and rel.z < Config.GoalHeight
                    break
                end
            end
            Wait(0)
        end
        if not launched then info = 'no shot taken' end
        list[#list + 1] = { name = ('%s: %s'):format(auto and t[1] or ('Shot ' .. i), scored and 'goal' or 'no goal'), ok = scored, info = info }
        SendNUIMessage({ adminResult = { kind = 'shots', list = list } })
        notify(list[#list].name)
        Wait(2500)
    end
    if not auto then notify('Shooting test over. Open /fbadmin and check the Tests tab.') end
    shooting = false
end

local tackling = false

local function tackleTest()
    if tackling then return end
    tackling = true
    local list, dummy = {}, nil
    local function check(name, ok, info)
        list[#list + 1] = { name = name, ok = ok and true or false, info = info or '' }
        SendNUIMessage({ adminResult = { kind = 'tackle', list = list } })
    end
    local function mine()
        local s = GlobalState.kvFootball
        return s and s.holder == GetPlayerServerId(PlayerId())
    end
    local function run()
        local s = GlobalState.kvFootball
        if not Config.Dribble then return check('Dribbling is on', false, 'set Config.Dribble = true') end
        if s and s.active then return check('Ready to test', false, 'stop the running match first') end
        TriggerServerEvent('kv-football:adminact', 'practice')
        Wait(1500)
        if not team then return check('Join practice', false, 'could not join a team') end
        TriggerServerEvent('kv-football:adminact', 'ball_feet')
        Wait(1500)
        check('You pick up the ball', mine())
        if not mine() then return end

        local ped = PlayerPedId()
        local ahead = GetOffsetFromEntityInWorldCoords(ped, 0.0, 3.0, 0.0)
        TaskGoStraightToCoord(ped, ahead.x, ahead.y, ahead.z, 1.5, 3000, GetEntityHeading(ped), 0.1)
        Wait(2500)
        local b = ballEntity()
        check('Ball stays with you as you move', mine() and b and #(GetEntityCoords(ped) - GetEntityCoords(b)) < 2.5)

        local model = joaat(Config.BotModel)
        RequestModel(model)
        local tries = 0
        while not HasModelLoaded(model) and tries < 200 do Wait(10) tries = tries + 1 end
        if not HasModelLoaded(model) then return check('Dummy loads', false, Config.BotModel) end
        local from = GetOffsetFromEntityInWorldCoords(ped, 0.0, 7.0, -1.0)
        dummy = CreatePed(4, model, from.x, from.y, from.z, GetEntityHeading(ped) + 180.0, true, true)
        SetModelAsNoLongerNeeded(model)
        SetBlockingOfNonTemporaryEvents(dummy, true)
        SetEntityInvincible(dummy, true)
        notify('Tackle incoming!')
        TaskGoToEntity(dummy, ped, -1, 1.5, 4.0, 0, 0)
        local began = GetGameTimer()
        while #(GetEntityCoords(dummy) - GetEntityCoords(ped)) > 2.5 and GetGameTimer() - began < 6000 do Wait(0) end
        local a = Config.Slide
        RequestAnimDict(a.dict)
        Wait(100)
        TaskPlayAnim(dummy, a.dict, a.name, 8.0, -4.0, a.ms, 0, 0.0, false, false, false)
        Wait(250)
        TriggerServerEvent('kv-football:adminact', 'test_tackle')
        Wait(300)
        check('Tackle takes the ball off you', not mine())

        -- keep the ball at the dummy's feet for as long as it holds it
        ClearPedTasks(dummy)
        TaskTurnPedToFaceEntity(dummy, ped, 1000)
        CreateThread(function()
            while dummy and DoesEntityExist(dummy) do
                local st, bl = GlobalState.kvFootball, ballEntity()
                if not st or st.holder ~= -1 or not bl then break end
                NetworkRequestControlOfEntity(bl)
                local bp = GetEntityCoords(bl)
                local to = GetEntityCoords(dummy) + GetEntityForwardVector(dummy) * 0.8
                local bv = GetEntityVelocity(bl)
                local v = GetEntityVelocity(dummy)
                SetEntityVelocity(bl, v.x + (to.x - bp.x) * 8.0, v.y + (to.y - bp.y) * 8.0, bv.z)
                Wait(0)
            end
        end)
        Wait(1500)
        b = ballEntity()
        check('Ball attaches to the tackler', b and #(GetEntityCoords(dummy) - GetEntityCoords(b)) < 2.0)
        TriggerServerEvent('kv-football:claim')
        Wait(500)
        check('You cannot just walk it back', not mine())

        -- run to the far side of the centre spot, so the ball stays on the pitch
        notify('The dummy is running away!')
        local axis = Config.RedGoal - Config.Centre
        local side = vector3(-axis.y, axis.x, 0.0) / #vector2(axis.x, axis.y)
        local off = GetEntityCoords(ped) - Config.Centre
        if off.x * side.x + off.y * side.y > 0 then side = -side end
        local away = Config.Centre + side * 10.0
        local start = GetEntityCoords(dummy)
        TaskGoStraightToCoord(dummy, away.x, away.y, away.z, 2.0, 6000, 0.0, 0.5)
        began = GetGameTimer()
        while #(GetEntityCoords(dummy).xy - away.xy) > 1.0 and GetGameTimer() - began < 6000 do Wait(50) end
        b = ballEntity()
        check('Dummy runs away with the ball', b and #(GetEntityCoords(dummy) - start) > 4.0
            and #(GetEntityCoords(dummy) - GetEntityCoords(b)) < 2.5)

        notify('Chase it down!')
        TaskGoToEntity(ped, dummy, -1, 2.0, 3.0, 0, 0)
        began = GetGameTimer()
        while b and #(GetEntityCoords(ped) - GetEntityCoords(b)) > 3.0 and GetGameTimer() - began < 8000 do Wait(0) end
        ClearPedTasks(ped)
        b = ballEntity()
        if not b then return check('Ball still there', false) end
        local d = GetEntityCoords(b) - GetEntityCoords(ped)
        SetEntityHeading(ped, GetHeadingFromVector_2d(d.x, d.y))
        Wait(200)
        slide()
        Wait(1000)
        b = ballEntity()
        check('Your tackle attaches the ball to you', mine() and b and #(GetEntityCoords(ped) - GetEntityCoords(b)) < 2.5)
    end
    local ok, err = pcall(run)
    if not ok then check('Test crashed', false, tostring(err)) end
    if dummy and DoesEntityExist(dummy) then DeleteEntity(dummy) end
    local s = GlobalState.kvFootball
    if s and s.holder == -1 then TriggerServerEvent('kv-football:adminact', 'ball_feet') end
    tackling = false
end

RegisterNUICallback('admin', function(d, cb)
    cb('ok')
    local a, v = d.a, d.v
    if a == 'close' then closeAdmin()
    elseif a == 'dbg' then
        if v.k == 'arrowCfg' then
            dbg.arrowDir = ({ left = 1, right = 1, back = 1, up = 1, topleft = 1, topright = 1 })[v.dir] and v.dir or 'up'
            dbg.arrowPow = math.min(math.max(tonumber(v.pow) or 0.6, 0.0), 1.0)
        elseif dbg[v.k] ~= nil and type(dbg[v.k]) == 'boolean' then
            dbg[v.k] = not dbg[v.k]
        end
    elseif a == 'tp' then teleport(v)
    elseif a == 'drill' then CreateThread(function() saveDrill(v == 'auto') end)
    elseif a == 'shoottest' then CreateThread(function() shootTest(v == 'auto') end)
    elseif a == 'tackletest' then CreateThread(tackleTest)
    elseif a == 'kicktest' then CreateThread(kickTest)
    elseif a == 'screen' then openScreen(v)
    elseif a == 'chargetest' then CreateThread(chargeTest)
    elseif a == 'slide' then CreateThread(slide)
    elseif a == 'whistle' then SendNUIMessage({ whistle = true })
    elseif a == 'dive' then
        local dir = ({ left = 1, right = 1, back = 1, up = 1, topleft = 1, topright = 1 })[v.dir] and v.dir or 'up'
        CreateThread(function() dive(dir, math.min(math.max(tonumber(v.pow) or 0.6, 0.0), 1.0), true) end)
    else
        TriggerServerEvent('kv-football:adminact', a, v)
    end
end)
