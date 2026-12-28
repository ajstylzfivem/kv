-- attachment bench: a local copy of the gun, shown high above the player where nothing is in the way
local bench

local COMMON = { 'AT_PI_FLSH', 'AT_AR_FLSH', 'AT_PI_SUPP', 'AT_PI_SUPP_02', 'AT_AR_SUPP', 'AT_AR_SUPP_02', 'AT_SR_SUPP',
    'AT_PI_COMP', 'AT_PI_RAIL', 'AT_AR_AFGRIP', 'AT_SIGHTS', 'AT_SCOPE_MACRO', 'AT_SCOPE_MACRO_02', 'AT_SCOPE_SMALL',
    'AT_SCOPE_SMALL_02', 'AT_SCOPE_MEDIUM', 'AT_SCOPE_LARGE', 'AT_SCOPE_MAX' }
local OWN = { 'CLIP_01', 'CLIP_02', 'CLIP_03', 'CLIP_DRUM', 'CLIP_BOX', 'VARMOD_LUXE', 'VARMOD_LOWRIDER', 'SCOPE', 'BARREL_01', 'BARREL_02' }

local function load_model(model)
    if model == 0 or HasModelLoaded(model) then return end
    RequestModel(model)
    local limit = GetGameTimer() + 1000
    while not HasModelLoaded(model) and GetGameTimer() < limit do Wait(0) end
end

local function remove_object()
    if bench.object and DoesEntityExist(bench.object) then DeleteEntity(bench.object) end
    bench.object = nil
end

local function build(list, tint)
    local b = bench
    local object = CreateWeaponObject(b.hash, 0, b.origin.x, b.origin.y, b.origin.z, true, 1.0, 0)
    for _, name in ipairs(list or {}) do
        local comp = joaat(name)
        if DoesWeaponTakeWeaponComponent(b.hash, comp) then
            load_model(GetWeaponComponentTypeModel(comp))
            GiveWeaponComponentToWeaponObject(object, comp)
        end
    end
    -- the bench may have been closed while models were loading
    if bench ~= b then return DeleteEntity(object) end
    remove_object()
    if (tint or -1) >= 0 then SetWeaponObjectTintIndex(object, tint) end
    SetEntityCollision(object, false, false)
    FreezeEntityPosition(object, true)
    SetEntityCoordsNoOffset(object, b.origin.x, b.origin.y, b.origin.z, false, false, false)
    SetEntityRotation(object, b.pitch, 0.0, b.heading, 2, true)
    b.object = object
end

local function close_bench()
    if not bench then return end
    remove_object()
    RenderScriptCams(false, false, 0, true, true)
    DestroyCam(bench.cam, false)
    bench = nil
end

local function open_bench(data)
    close_bench()
    local hash = joaat(data.name)
    if not IsWeaponValid(hash) then return false end
    RequestWeaponAsset(hash, 31, 0)
    local limit = GetGameTimer() + 3000
    while not HasWeaponAssetLoaded(hash) do
        if GetGameTimer() > limit then return false end
        Wait(0)
    end

    local model = GetWeapontypeModel(hash)
    load_model(model)
    local low, high = GetModelDimensions(model)
    local distance = math.max(0.55, (high.x - low.x) * 1.6)
    local origin = GetEntityCoords(PlayerPedId()) + vector3(0.0, 0.0, 60.0)

    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(cam, origin.x, origin.y - distance, origin.z)
    SetCamRot(cam, 0.0, 0.0, 0.0, 2)
    SetCamFov(cam, 40.0)
    RenderScriptCams(true, false, 0, true, true)
    bench = { hash = hash, origin = origin, cam = cam, heading = 0.0, pitch = 0.0 }
    build(data.list, data.tint)

    CreateThread(function()
        local mine = bench
        while bench == mine do
            HideHudAndRadarThisFrame()
            DrawLightWithRange(origin.x - 0.6, origin.y - 0.8, origin.z + 0.5, 255, 255, 255, 3.0, 4.0)
            DrawLightWithRange(origin.x + 0.8, origin.y - 0.5, origin.z - 0.3, 224, 179, 82, 3.0, 2.0)
            Wait(0)
        end
    end)
    return true
end

RegisterNUICallback('attachOpen', function(data, cb)
    if not open_bench(data) then return cb({ ok = false, available = {} }) end
    local names, seen, available = {}, {}, {}
    local short = data.name:gsub('^WEAPON_', '')
    for _, c in ipairs(data.components or {}) do names[#names + 1] = c end
    for _, s in ipairs(OWN) do names[#names + 1] = { name = ('COMPONENT_%s_%s'):format(short, s) } end
    for _, s in ipairs(COMMON) do names[#names + 1] = { name = 'COMPONENT_' .. s } end
    for _, c in ipairs(names) do
        if not seen[c.name] and DoesWeaponTakeWeaponComponent(bench.hash, joaat(c.name)) then
            seen[c.name] = true
            available[#available + 1] = c
        end
    end
    cb({ ok = true, available = available })
end)

RegisterNUICallback('attachSet', function(data, cb)
    if bench then build(data.list, data.tint) end
    cb('ok')
end)

RegisterNUICallback('attachTurn', function(data, cb)
    if bench and bench.object then
        bench.heading = bench.heading + (data.x or 0) * 0.4
        bench.pitch = math.max(-45.0, math.min(45.0, bench.pitch + (data.y or 0) * 0.2))
        SetEntityRotation(bench.object, bench.pitch, 0.0, bench.heading, 2, true)
    end
    cb('ok')
end)

RegisterNUICallback('attachClose', function(_, cb)
    close_bench()
    cb('ok')
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and bench then close_bench() end
end)
