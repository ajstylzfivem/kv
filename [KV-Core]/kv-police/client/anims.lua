-- shared cuff / escort animations, used for real players and the admin test dummy
Anims = { cuffTime = 3500, uncuffTime = 3000 }

local function load(dict)
    RequestAnimDict(dict)
    local stop = GetGameTimer() + 3000
    while not HasAnimDictLoaded(dict) and GetGameTimer() < stop do Wait(10) end
end

function Anims.play(ped, dict, name, time, flag)
    load(dict)
    TaskPlayAnim(ped, dict, name, 8.0, -8.0, time or -1, flag or 49, 0.0, false, false, false)
end

local function front() return Config.CuffStyle == 'front' end
local function pose()
    local p = Config.CuffAnim[Config.CuffStyle]
    if DoesAnimDictExist(p.dict) then return p.dict, p.name end
    print(('[kv-police] cuff animation %s not found, using the default'):format(p.dict))
    return 'mp_arresting', 'idle'
end
function Anims.idle(ped)
    local dict, name = pose()
    Anims.play(ped, dict, name, -1, 49)
end
function Anims.isIdle(ped)
    local dict, name = pose()
    return IsEntityPlayingAnim(ped, dict, name, 3)
end

-- stand the officer in front of the suspect (UK front cuffing) or behind (rear)
function Anims.lineUp(other)
    local c = GetOffsetFromEntityInWorldCoords(other, 0.0, front() and 0.65 or -0.65, 0.0)
    local me = PlayerPedId()
    SetEntityCoords(me, c.x, c.y, c.z - 1.0, false, false, false, false)
    SetEntityHeading(me, GetEntityHeading(other) + (front() and 180.0 or 0.0))
end

local function hold(ped, time)
    FreezeEntityPosition(ped, true)
    SetTimeout(time, function() if DoesEntityExist(ped) then FreezeEntityPosition(ped, false) end end)
end

function Anims.officer(other, on)
    local me, time = PlayerPedId(), on and Anims.cuffTime or Anims.uncuffTime
    if other and DoesEntityExist(other) then Anims.lineUp(other) end
    hold(me, time)
    if on and not front() then Anims.play(me, 'mp_arrest_paired', 'cop_p2_back_left', time, 48)
    else Anims.play(me, 'mp_arresting', 'a_uncuff', time, 48) end
end

function Anims.suspect(ped, on)
    local time = on and Anims.cuffTime or Anims.uncuffTime
    hold(ped, time)
    if on and front() then Anims.idle(ped)
    elseif on then Anims.play(ped, 'mp_arrest_paired', 'crook_p2_back_left', time, 32)
    else Anims.play(ped, 'mp_arresting', 'b_uncuff', time, 32) end
end

-- officer's arm holding the prisoner
local ARM = 'amb@world_human_drinking@coffee@male@base'
function Anims.grip(on)
    if on then Anims.play(PlayerPedId(), ARM, 'base', -1, 49)
    else StopAnimTask(PlayerPedId(), ARM, 'base', 3.0) end
end

-- call repeatedly: keeps an escorted ped's legs walking in time with the officer
function Anims.walk(ped, officer)
    local dict = 'move_m@generic_variations@walk'
    local moving = officer and GetEntitySpeed(officer) > 0.3
    local playing = IsEntityPlayingAnim(ped, dict, 'walk_a', 3)
    if moving and not playing then Anims.play(ped, dict, 'walk_a', -1, 1)
    elseif not moving and playing then StopAnimTask(ped, dict, 'walk_a', 2.0) end
end

CreateThread(function()
    local gripping = false
    while true do
        local on = LocalPlayer.state.escorting or (Dummy and Dummy.escorted) or false
        if on and not IsEntityPlayingAnim(PlayerPedId(), ARM, 'base', 3) then
            Anims.grip(true)
        elseif not on and gripping then
            Anims.grip(false)
        end
        if on then
            local me = PlayerPedId()
            SetCurrentPedWeapon(me, `WEAPON_UNARMED`, true)
            -- freeze the arm on one frame and stop the idle fidgets so the officer does not sway
            if IsEntityPlayingAnim(me, ARM, 'base', 3) then SetEntityAnimSpeed(me, ARM, 'base', 0.0) end
            SetPedCanPlayAmbientAnims(me, false)
            SetPedCanPlayAmbientBaseAnims(me, false)
        elseif gripping then
            SetPedCanPlayAmbientAnims(PlayerPedId(), true)
            SetPedCanPlayAmbientBaseAnims(PlayerPedId(), true)
        end
        gripping = on
        Wait(on and 0 or 250)
    end
end)
