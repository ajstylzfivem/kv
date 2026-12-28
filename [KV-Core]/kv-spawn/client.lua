local state = { open = false, cam = nil, oldCams = {}, list = {}, current = nil, pose = nil }
local extra = {}

local function norm(s)
    local c = s.coords
    return {
        id = s.id, label = s.label, sub = s.sub or '',
        code = s.code or tostring(s.id):sub(1, 3):upper(),
        job = s.job, coords = vec4(c.x, c.y, c.z, c.w or 0.0),
    }
end

-- Other resources (apartments, houses...) can add spawn points:
--   exports['kv-spawn']:AddSpawn({ id = 'apt1', label = 'My Apartment', sub = 'Alta Street', coords = vec4(...) })
exports('AddSpawn', function(s)
    if type(s) == 'table' and s.id and s.coords and s.label then extra[s.id] = norm(s) end
end)
exports('RemoveSpawn', function(id) extra[id] = nil end)

local function zoneLabel(c)
    local label = GetLabelText(GetNameOfZone(c.x, c.y, c.z))
    if not label or label == 'NULL' then return 'Los Santos' end
    return label
end

local function buildList(data, last)
    local jobName = data and data.job and data.job.name
    local list = {
        { id = 'last', label = 'Last location', sub = zoneLabel(last), code = 'LST', last = true,
          coords = vec4(last.x, last.y, last.z, last.w or 0.0) },
    }
    local function add(s)
        if not s.job or s.job == jobName then list[#list + 1] = s end
    end
    for _, s in ipairs(Config.Spawns) do add(norm(s)) end
    for _, s in pairs(extra) do add(s) end
    return list
end

local function glideTo(c)
    local alt = Config.CameraAlt
    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(cam, c.x, c.y, c.z + alt)
    SetCamRot(cam, -89.0, 0.0, 0.0, 2)
    SetCamFov(cam, 55.0)
    SetFocusPosAndVel(c.x, c.y, c.z + alt, 0.0, 0.0, 0.0)
    if state.cam then
        SetCamActiveWithInterp(cam, state.cam, Config.GlideTime, 1, 1)
        state.oldCams[#state.oldCams + 1] = state.cam
    else
        SetCamActive(cam, true)
        RenderScriptCams(true, false, 0, true, true)
    end
    state.cam = cam
    state.pose = { x = c.x, y = c.y, z = c.z + alt, rz = 0.0 }
end

local function destroyLater(cams)
    SetTimeout(1500, function()
        for _, cam in ipairs(cams) do
            if DoesCamExist(cam) then DestroyCam(cam, false) end
        end
    end)
end

-- kv-multicharacter asks us where the character should land
AddEventHandler('kv-spawn:client:choose', function(p)
    local last = p.last
    local md = p.data and p.data.metadata or {}

    -- dead or jailed characters always go to their last location
    if Config.SkipSelector or md.isdead or (tonumber(md.injail) or 0) > 0 then
        TriggerEvent('kv-spawn:client:chosen', { x = last.x, y = last.y, z = last.z, w = last.w, snap = false })
        return
    end

    state.list = buildList(p.data, last)
    state.current = 'last'
    state.open = true
    glideTo(state.list[1].coords)

    local ui = {}
    for _, s in ipairs(state.list) do
        ui[#ui + 1] = { id = s.id, label = s.label, sub = s.sub, code = s.code, last = s.last or false }
    end

    Wait(600)  -- let the area stream in before fading up
    SendNUIMessage({ action = 'open', list = ui })
    SetNuiFocus(true, true)
    DoScreenFadeIn(700)
end)

RegisterNUICallback('select', function(d, cb)
    cb(1)
    if not state.open or state.current == d.id then return end
    for _, s in ipairs(state.list) do
        if s.id == d.id then
            state.current = s.id
            glideTo(s.coords)
            return
        end
    end
end)

RegisterNUICallback('confirm', function(d, cb)
    cb(1)
    if not state.open then return end
    for _, s in ipairs(state.list) do
        if s.id == d.id then
            state.open = false
            SetNuiFocus(false, false)
            SendNUIMessage({ action = 'close' })

            local c, pose = s.coords, state.pose
            local cams = state.oldCams
            cams[#cams + 1] = state.cam
            state.cam, state.oldCams, state.current = nil, {}, nil

            TriggerEvent('kv-spawn:client:chosen', {
                x = c.x, y = c.y, z = c.z, w = c.w,
                snap = not s.last, cam = pose, id = s.id,
            })
            destroyLater(cams)
            return
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    SetNuiFocus(false, false)
    if state.cam and DoesCamExist(state.cam) then DestroyCam(state.cam, false) end
    for _, cam in ipairs(state.oldCams) do
        if DoesCamExist(cam) then DestroyCam(cam, false) end
    end
end)
