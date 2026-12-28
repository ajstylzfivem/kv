local KV = exports['kv-core']:GetCoreObject()

local MODELS = { [0] = `mp_m_freemode_01`, [1] = `mp_f_freemode_01` }
local OVERLAY_COLOR = { [1] = 1, [2] = 1, [10] = 1, [4] = 2, [5] = 2, [8] = 2 }   -- 1 = hair colours, 2 = makeup colours

local COMP_LABEL = {
    [1] = 'Mask', [3] = 'Arms', [4] = 'Pants', [5] = 'Bag', [6] = 'Shoes',
    [7] = 'Accessory', [8] = 'Undershirt', [9] = 'Body armour', [10] = 'Decals', [11] = 'Top / jacket',
}
local PROP_LABEL = { [0] = 'Hat', [1] = 'Glasses', [2] = 'Ear piece', [6] = 'Watch', [7] = 'Bracelet' }
local OVERLAY_LABEL = {
    [0] = 'Blemishes', [1] = 'Facial hair', [2] = 'Eyebrows', [3] = 'Ageing', [4] = 'Makeup', [5] = 'Blush',
    [6] = 'Complexion', [7] = 'Sun damage', [8] = 'Lipstick', [9] = 'Moles and freckles', [10] = 'Chest hair',
    [11] = 'Body blemishes', [12] = 'More body blemishes',
}
local FACE_LABEL = {
    'Nose width', 'Nose peak height', 'Nose peak length', 'Nose bone height', 'Nose peak lowering', 'Nose bone twist',
    'Eyebrow height', 'Eyebrow depth', 'Cheekbone height', 'Cheekbone width', 'Cheeks width', 'Eye opening',
    'Lip thickness', 'Jaw width', 'Jaw length', 'Chin height', 'Chin length', 'Chin width', 'Chin hole size', 'Neck thickness',
}

local COMPSET, PROPSET = {}, {}
for _, id in ipairs(KVSkin.COMPS) do COMPSET[id] = true end
for _, id in ipairs(KVSkin.PROPS) do PROPSET[id] = true end

local state = { open = false, saving = false, zoom = 1.0 }
local removed = {}   -- clothes taken off with the radial menu: [key] = { d, t, arm }. Temporary, never saved.

-- ---------------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------------
local function clamp(v, lo, hi)
    v = math.floor((tonumber(v) or lo) + 0.5)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function pedGender(ped)
    local m = GetEntityModel(ped)
    if m == MODELS[1] then return 1 elseif m == MODELS[0] then return 0 end
    return nil
end

local function notify(text, kind)
    KV.Functions.Notify(text, kind or 'info', 4000)
end

local function setHud(visible)
    DisplayRadar(visible)
    if GetResourceState('kv-hud') == 'started' then
        pcall(function() exports['kv-hud']:SetHudVisible(visible) end)
    end
end

-- ---------------------------------------------------------------------------------
-- Applying a skin to a ped
-- ---------------------------------------------------------------------------------
local function applyHead(ped, s)
    local h = s.head
    SetPedHeadBlendData(ped, h.sf, h.ss, 0, h.kf, h.ks, 0, h.sm / 100.0, h.km / 100.0, 0.0, false)
end

local function applyFaceFeature(ped, s, i)   -- i = 0..19
    SetPedFaceFeature(ped, i, (s.face[i + 1] or 0) / 100.0)
end

local function applyOverlay(ped, s, id)
    local o = s.overlays[tostring(id)]
    if not o or o.s < 0 then
        SetPedHeadOverlay(ped, id, 255, 0.0)
        return
    end
    SetPedHeadOverlay(ped, id, o.s, o.o / 100.0)
    local ct = OVERLAY_COLOR[id]
    if ct then SetPedHeadOverlayColor(ped, id, ct, o.c, o.c) end
end

local function applyHair(ped, s)
    SetPedComponentVariation(ped, 2, s.hair.style, 0, 0)
    SetPedHairColor(ped, s.hair.color, s.hair.highlight)
end

local function applyComp(ped, s, id)
    local c = s.comps[tostring(id)] or { d = 0, t = 0 }
    SetPedComponentVariation(ped, id, c.d, c.t, 0)
end

local function applyProp(ped, s, id)
    local p = s.props[tostring(id)]
    if not p or p.d < 0 then
        ClearPedProp(ped, id)
    else
        SetPedPropIndex(ped, id, p.d, p.t, true)
    end
end

local function applySkin(ped, skin, gender)
    if not ped or not DoesEntityExist(ped) then return end
    gender = gender or pedGender(ped)
    if gender == nil then return end
    local s = KVSkin.Normalize(skin, gender)
    applyHead(ped, s)
    for i = 0, 19 do applyFaceFeature(ped, s, i) end
    for id = 0, 12 do applyOverlay(ped, s, id) end
    applyHair(ped, s)
    SetPedEyeColor(ped, s.eyes)
    for _, id in ipairs(KVSkin.COMPS) do applyComp(ped, s, id) end
    for _, id in ipairs(KVSkin.PROPS) do applyProp(ped, s, id) end
    return s
end

exports('ApplySkin', function(ped, skin, gender) applySkin(ped, skin, gender) end)

-- ---------------------------------------------------------------------------------
-- Menu content. Every control has an id; the NUI sends { id, value } back when it changes.
--   c:<comp>:d|t   clothing style / colour        p:<prop>:d|t   prop style / colour
--   o:<overlay>:s|o|c  style / opacity / colour   h:s|c|h        hair style / colour / highlight
--   hb:sf|ss|kf|ks|sm|km  heritage                f:<0-19>       face feature
--   e:c            eye colour
-- ---------------------------------------------------------------------------------
local function T(label, hint) return { title = label, hint = hint } end
local function C(id, label, min, max, value, swatches)
    max = math.max(min, max)
    return { id = id, label = label, min = min, max = max, value = math.min(math.max(value, min), max), swatches = swatches }
end

-- The game's own hair colour palette (index 0-63 -> rrggbb), so the menu can show real colour swatches.
-- If this build does not have the native, no swatches are sent and the number/arrows still work.
local hairPalette

-- Different builds expose this native under different names, so try each one and keep the last three numbers returned.
local rgbReaders = {
    function(i) return GetPedHairRgbColor(i) end,
    function(i) return GetHairRgbColor(i) end,
    function(i) return Citizen.InvokeNative(0x4852FC386E2E1BB5, i, Citizen.PointerValueInt(), Citizen.PointerValueInt(), Citizen.PointerValueInt()) end,
}

local function readRgb(reader, i)
    local ok, a, b, c, d = pcall(reader, i)
    if not ok then return nil end
    local nums = {}
    for _, v in ipairs({ a, b, c, d }) do if type(v) == 'number' then nums[#nums + 1] = v end end
    local n = #nums
    if n < 3 then return nil end
    return nums[n - 2], nums[n - 1], nums[n]
end

local function hairSwatches()
    if hairPalette ~= nil then return hairPalette or nil end
    for _, reader in ipairs(rgbReaders) do
        local list = {}
        for i = 0, 63 do
            local r, g, b = readRgb(reader, i)
            if not r then list = nil; break end
            list[#list + 1] = ('%02x%02x%02x'):format(math.floor(r) & 255, math.floor(g) & 255, math.floor(b) & 255)
        end
        -- a real palette has more than one colour in it
        if list and list[1] ~= list[33] then hairPalette = list; return list end
    end
    hairPalette = false
    print('[kv-clothing] could not read the hair colour palette on this game build - colour swatches are hidden')
    return nil
end

local function compControls(ped, s, id, hint)
    local key = tostring(id)
    s.comps[key] = s.comps[key] or { d = 0, t = 0 }
    local c = s.comps[key]
    -- GetNumberOf... counts addon (streamed) clothing too. The saved values are left alone even if a pack is not
    -- loaded right now, so saving never wipes an addon item; the control only shows a clamped number.
    local n = GetNumberOfPedDrawableVariations(ped, id)
    local tn = GetNumberOfPedTextureVariations(ped, id, c.d)
    return {
        T(COMP_LABEL[id], hint),
        C(('c:%d:d'):format(id), 'Style', 0, n - 1, c.d),
        C(('c:%d:t'):format(id), 'Colour', 0, tn - 1, c.t),
    }
end

local function propControls(ped, s, id)
    local key = tostring(id)
    s.props[key] = s.props[key] or { d = -1, t = 0 }
    local p = s.props[key]
    local n = GetNumberOfPedPropDrawableVariations(ped, id)
    local tn = p.d >= 0 and GetNumberOfPedPropTextureVariations(ped, id, p.d) or 1
    return {
        T(PROP_LABEL[id]),
        C(('p:%d:d'):format(id), 'Style', -1, n - 1, p.d),
        C(('p:%d:t'):format(id), 'Colour', 0, tn - 1, p.t),
    }
end

local function overlayControls(s, id)
    local key = tostring(id)
    s.overlays[key] = s.overlays[key] or { s = -1, o = 100, c = 0 }
    local o = s.overlays[key]
    local list = {
        T(OVERLAY_LABEL[id]),
        C(('o:%d:s'):format(id), 'Style', -1, GetPedHeadOverlayNum(id) - 1, o.s),
        C(('o:%d:o'):format(id), 'Opacity', 0, 100, o.o),
    }
    if OVERLAY_COLOR[id] then list[#list + 1] = C(('o:%d:c'):format(id), 'Colour', 0, 63, o.c, OVERLAY_COLOR[id] == 1 and hairSwatches() or nil) end
    return list
end

local function join(...)
    local out = {}
    for _, list in ipairs({ ... }) do
        for _, c in ipairs(list) do out[#out + 1] = c end
    end
    return out
end

local function buildCategories(ped, s, gender, mode)
    local cats = {}
    local function add(id, label, camera, controls) cats[#cats + 1] = { id = id, label = label, camera = camera, controls = controls } end

    if mode == 'barber' then
        local hairdresser = join({
            T('Hair'),
            C('h:s', 'Style', 0, GetNumberOfPedDrawableVariations(ped, 2) - 1, s.hair.style),
            C('h:c', 'Primary colour', 0, 63, s.hair.color, hairSwatches()),
            C('h:h', 'Secondary colour', 0, 63, s.hair.highlight, hairSwatches()),
        }, overlayControls(s, 2))
        if gender == 0 then hairdresser = join(hairdresser, overlayControls(s, 1), overlayControls(s, 10)) end
        add('hair', gender == 0 and 'Hair and beard' or 'Hair', 'head', hairdresser)
        return cats
    end

    if mode == 'creator' then
        add('heritage', 'Heritage', 'head', {
            C('hb:sf', 'Face shape A', 0, 45, s.head.sf), C('hb:ss', 'Face shape B', 0, 45, s.head.ss),
            C('hb:sm', 'Shape blend', 0, 100, s.head.sm),
            C('hb:kf', 'Skin tone A', 0, 45, s.head.kf), C('hb:ks', 'Skin tone B', 0, 45, s.head.ks),
            C('hb:km', 'Skin blend', 0, 100, s.head.km),
        })

        local face = {}
        for i = 0, 19 do face[#face + 1] = C(('f:%d'):format(i), FACE_LABEL[i + 1], -100, 100, s.face[i + 1]) end
        add('face', 'Face', 'head', face)

        add('hair', 'Hair and eyes', 'head', {
            T('Hair'),
            C('h:s', 'Style', 0, GetNumberOfPedDrawableVariations(ped, 2) - 1, s.hair.style),
            C('h:c', 'Primary colour', 0, 63, s.hair.color, hairSwatches()),
            C('h:h', 'Secondary colour', 0, 63, s.hair.highlight, hairSwatches()),
            T('Eyes'),
            C('e:c', 'Colour', 0, 31, s.eyes),
        })

        local brows = overlayControls(s, 2)
        if gender == 0 then brows = join(brows, overlayControls(s, 1), overlayControls(s, 10)) end
        add('brows', gender == 0 and 'Brows and beard' or 'Brows', 'head', brows)
        add('makeup', 'Makeup', 'head', join(overlayControls(s, 4), overlayControls(s, 5), overlayControls(s, 8)))
        add('skin', 'Skin', 'head', join(
            overlayControls(s, 0), overlayControls(s, 3), overlayControls(s, 6), overlayControls(s, 7),
            overlayControls(s, 9), overlayControls(s, 11), overlayControls(s, 12)))
    end

    add('tops', 'Tops', 'torso', join(
        compControls(ped, s, 11), compControls(ped, s, 8),
        compControls(ped, s, 3, 'Change this if bare arms show through your sleeves.')))
    add('pants', 'Pants', 'legs', compControls(ped, s, 4))
    add('shoes', 'Shoes', 'feet', compControls(ped, s, 6))
    add('headwear', 'Hats and glasses', 'head', join(propControls(ped, s, 0), propControls(ped, s, 1)))
    add('accessories', 'Accessories', 'torso', join(
        compControls(ped, s, 7), compControls(ped, s, 5),
        propControls(ped, s, 2), propControls(ped, s, 6), propControls(ped, s, 7)))
    add('extras', 'Masks and more', 'torso', join(compControls(ped, s, 1), compControls(ped, s, 9), compControls(ped, s, 10)))
    return cats
end

-- Applies one changed control to the ped and returns the controls whose limits changed with it.
local function setControl(ped, s, id, v)
    local updates = {}

    local a, b = id:match('^c:(%d+):([dt])$')
    if a then
        a = tonumber(a)
        if not COMPSET[a] then return updates end
        local key = tostring(a)
        s.comps[key] = s.comps[key] or { d = 0, t = 0 }
        local c = s.comps[key]
        if b == 'd' then
            c.d = clamp(v, 0, math.max(0, GetNumberOfPedDrawableVariations(ped, a) - 1))
            c.t = 0
            local tn = GetNumberOfPedTextureVariations(ped, a, c.d)
            updates[1] = { id = ('c:%d:t'):format(a), max = math.max(0, tn - 1), value = 0 }
        else
            c.t = clamp(v, 0, math.max(0, GetNumberOfPedTextureVariations(ped, a, c.d) - 1))
        end
        applyComp(ped, s, a)
        return updates
    end

    a, b = id:match('^p:(%d+):([dt])$')
    if a then
        a = tonumber(a)
        if not PROPSET[a] then return updates end
        local key = tostring(a)
        s.props[key] = s.props[key] or { d = -1, t = 0 }
        local p = s.props[key]
        if b == 'd' then
            p.d = clamp(v, -1, GetNumberOfPedPropDrawableVariations(ped, a) - 1)
            p.t = 0
            local tn = p.d >= 0 and GetNumberOfPedPropTextureVariations(ped, a, p.d) or 1
            updates[1] = { id = ('p:%d:t'):format(a), max = math.max(0, tn - 1), value = 0 }
        else
            local tn = p.d >= 0 and GetNumberOfPedPropTextureVariations(ped, a, p.d) or 1
            p.t = clamp(v, 0, math.max(0, tn - 1))
        end
        applyProp(ped, s, a)
        return updates
    end

    a, b = id:match('^o:(%d+):([soc])$')
    if a then
        a = tonumber(a)
        if a < 0 or a > 12 then return updates end
        local key = tostring(a)
        s.overlays[key] = s.overlays[key] or { s = -1, o = 100, c = 0 }
        local o = s.overlays[key]
        if b == 's' then o.s = clamp(v, -1, GetPedHeadOverlayNum(a) - 1)
        elseif b == 'o' then o.o = clamp(v, 0, 100)
        else o.c = clamp(v, 0, 63) end
        applyOverlay(ped, s, a)
        return updates
    end

    b = id:match('^h:([sch])$')
    if b then
        if b == 's' then s.hair.style = clamp(v, 0, math.max(0, GetNumberOfPedDrawableVariations(ped, 2) - 1))
        elseif b == 'c' then s.hair.color = clamp(v, 0, 63)
        else s.hair.highlight = clamp(v, 0, 63) end
        applyHair(ped, s)
        return updates
    end

    b = id:match('^hb:(%a%a)$')
    if b and s.head[b] ~= nil then
        s.head[b] = clamp(v, 0, (b == 'sm' or b == 'km') and 100 or 45)
        applyHead(ped, s)
        return updates
    end

    a = id:match('^f:(%d+)$')
    if a then
        a = tonumber(a)
        if a < 0 or a > 19 then return updates end
        s.face[a + 1] = clamp(v, -100, 100)
        applyFaceFeature(ped, s, a)
        return updates
    end

    if id == 'e:c' then
        s.eyes = clamp(v, 0, 31)
        SetPedEyeColor(ped, s.eyes)
    end
    return updates
end

-- ---------------------------------------------------------------------------------
-- Side panel: rotate buttons and poses
-- ---------------------------------------------------------------------------------
local function turnTo(target)
    state.pedH = target % 360.0
    if state.turning then return end
    state.turning = true
    CreateThread(function()
        while state.open do
            local ped = PlayerPedId()
            local cur = GetEntityHeading(ped)
            local diff = ((state.pedH - cur + 540.0) % 360.0) - 180.0
            if math.abs(diff) < 1.5 then
                SetEntityHeading(ped, state.pedH)
                break
            end
            SetEntityHeading(ped, cur + diff * 0.25)   -- eases into the new angle
            Wait(0)
        end
        state.turning = false
    end)
end

local function findPose(id)
    for _, p in ipairs(Config.Poses or {}) do
        if p.id == id then return p end
    end
end

local function setPose(id)
    local ped = PlayerPedId()
    local pose = id and findPose(id)
    if not pose then
        state.pose = nil
        ClearPedTasksImmediately(ped)
        return
    end
    CreateThread(function()
        if not HasAnimDictLoaded(pose.dict) then
            RequestAnimDict(pose.dict)
            local t = GetGameTimer()
            while not HasAnimDictLoaded(pose.dict) and GetGameTimer() - t < 2000 do Wait(0) end
            if not HasAnimDictLoaded(pose.dict) then return end
        end
        if not state.open then return end
        local p = PlayerPedId()
        state.pose = pose.id
        TaskPlayAnim(p, pose.dict, pose.clip, 4.0, 4.0, -1, pose.flag or 49, 0.0, false, false, false)
    end)
end

-- ---------------------------------------------------------------------------------
-- Camera
-- ---------------------------------------------------------------------------------
local function pickCamHeading(ped, base, h0)
    for _, off in ipairs({ 0.0, 35.0, -35.0, 75.0, -75.0, 180.0 }) do
        local h = (h0 + off) % 360.0
        local r = math.rad(h)
        local to = vec3(base.x - math.sin(r) * 3.0, base.y + math.cos(r) * 3.0, base.z + 0.4)
        local ray = StartShapeTestLosProbe(base.x, base.y, base.z + 0.4, to.x, to.y, to.z, 17, ped, 4)
        local rv, hit = 1, 0
        local t = GetGameTimer()
        repeat
            rv, hit = GetShapeTestResult(ray)
            if rv == 1 then Wait(0) end
        until rv ~= 1 or GetGameTimer() - t > 500
        if rv == 2 and hit == 0 then return h end
    end
    return h0
end

local function camPose(name)
    local sec = Config.Camera[name] or Config.Camera.full
    local dist = sec.dist * state.zoom
    local shift = dist * 0.22   -- the panel is on the right, so the ped sits left of centre
    local z = vec3(0.0, 0.0, sec.z)
    return state.base + state.f * dist + state.right * shift + z, state.base + state.right * shift + z, sec.fov
end

local function gotoSection(name, instant)
    if not Config.Camera[name] then name = 'full' end
    state.section = name
    local pos, tgt, fov = camPose(name)
    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(cam, pos.x, pos.y, pos.z)
    PointCamAtCoord(cam, tgt.x, tgt.y, tgt.z)
    SetCamFov(cam, fov)
    local old = state.cam
    if old and not instant then
        SetCamActiveWithInterp(cam, old, 550, 1, 1)
        SetTimeout(800, function() if DoesCamExist(old) then DestroyCam(old, false) end end)
    else
        SetCamActive(cam, true)
        RenderScriptCams(true, false, 0, true, true)
        if old then DestroyCam(old, false) end
    end
    state.cam = cam
end

local function nudgeCam()
    if not state.cam or not DoesCamExist(state.cam) then return end
    local pos, tgt, fov = camPose(state.section or 'full')
    SetCamCoord(state.cam, pos.x, pos.y, pos.z)
    PointCamAtCoord(state.cam, tgt.x, tgt.y, tgt.z)
    SetCamFov(state.cam, fov)
end

-- ---------------------------------------------------------------------------------
-- Open / close
-- ---------------------------------------------------------------------------------
local function closeMenu(revert)
    if not state.open then return end
    state.open = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
    local ped = PlayerPedId()
    if revert then applySkin(ped, state.orig, state.gender) end

    DoScreenFadeOut(200)
    while not IsScreenFadedOut() do Wait(0) end
    state.pose = nil
    ClearPedTasksImmediately(ped)
    RenderScriptCams(false, false, 0, true, true)
    if state.cam and DoesCamExist(state.cam) then DestroyCam(state.cam, false) end
    state.cam = nil
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    setHud(true)
    DoScreenFadeIn(350)
    TriggerServerEvent('kv-clothing:server:closed')
end

local function openMenu(mode, shopId)
    if state.open then return end
    local ped = PlayerPedId()
    local gender = pedGender(ped)
    if gender == nil then return notify('Your character cannot use the clothing menu right now.', 'error') end
    if IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) then return end

    state.open, state.saving, state.zoom = true, false, 1.0
    state.mode, state.shopId, state.gender = mode, shopId, gender
    state.pose, state.turning = nil, false
    removed = {}   -- the menu re-dresses the ped with the saved look

    local pd = KV.Functions.GetPlayerData()
    local saved = pd and pd.metadata and pd.metadata.skin
    state.orig = KVSkin.Normalize(saved, gender)
    state.cur = KVSkin.Normalize(saved, gender)

    DoScreenFadeOut(250)
    while not IsScreenFadedOut() do Wait(0) end

    ClearPedTasksImmediately(ped)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    setHud(false)

    local cats = buildCategories(ped, state.cur, gender, mode)   -- also clamps values the ped does not have
    applySkin(ped, state.cur, gender)

    local base = GetEntityCoords(ped)
    local h = pickCamHeading(ped, base, GetEntityHeading(ped))
    local r = math.rad(h)
    state.base = base
    state.camH, state.pedH = h, h
    state.f = vec3(-math.sin(r), math.cos(r), 0.0)
    state.right = vec3(-math.cos(r), -math.sin(r), 0.0)
    SetEntityHeading(ped, h)
    state.cam = nil

    local shop
    for _, sp in ipairs(mode == 'barber' and Config.Barbers or Config.Shops) do if sp.id == shopId then shop = sp end end
    local price = 0
    if shopId and mode == 'shop' then price = Config.ShopPrice or 0 end
    if shopId and mode == 'barber' then price = Config.BarberPrice or 0 end

    gotoSection(cats[1].camera, true)
    SendNUIMessage({
        action = 'open', mode = mode, categories = cats, section = state.section, price = price,
        title = mode == 'creator' and 'Create your look' or (shop and shop.label or (mode == 'barber' and 'Hairdresser' or 'Clothing menu')),
        sub = mode == 'creator' and 'Choose how your character looks, then step into Los Santos.'
            or (mode == 'barber' and 'Pick a new style, then save to keep it.' or 'Try things on, then save to keep them.'),
        canCancel = mode ~= 'creator',
        turns = Config.Turns or {},
        poses = (function()
            local list = {}
            for _, p in ipairs(Config.Poses or {}) do list[#list + 1] = { id = p.id, label = p.label } end
            return list
        end)(),
    })
    SetNuiFocus(true, true)
    DoScreenFadeIn(400)

    CreateThread(function()
        while state.open do
            DisableAllControlActions(0)
            HideHudAndRadarThisFrame()
            if state.cam and DoesCamExist(state.cam) then
                local c = GetCamCoord(state.cam)
                DrawLightWithRange(c.x, c.y, c.z + 0.3, 255, 244, 232, 5.0, 1.0)
            end
            Wait(0)
        end
    end)
end

-- ---------------------------------------------------------------------------------
-- NUI callbacks
-- ---------------------------------------------------------------------------------
RegisterNUICallback('change', function(d, cb)
    if not state.open or type(d.id) ~= 'string' then return cb({ updates = {} }) end
    cb({ updates = setControl(PlayerPedId(), state.cur, d.id, d.value) })
end)

RegisterNUICallback('section', function(d, cb)
    cb(1)
    if state.open and type(d.name) == 'string' and d.name ~= state.section then gotoSection(d.name) end
end)

RegisterNUICallback('rotate', function(d, cb)
    cb(1)
    if not state.open then return end
    state.pedH = (state.pedH + (tonumber(d.dx) or 0) * 0.6) % 360.0
    SetEntityHeading(PlayerPedId(), state.pedH)
end)

RegisterNUICallback('turn', function(d, cb)
    cb(1)
    if not state.open then return end
    turnTo(state.pedH + (tonumber(d.deg) or 0))
end)

RegisterNUICallback('pose', function(d, cb)
    cb(1)
    if not state.open then return end
    setPose(type(d.id) == 'string' and d.id or nil)
end)

RegisterNUICallback('zoom', function(d, cb)
    cb(1)
    if not state.open then return end
    state.zoom = math.max(0.6, math.min(1.4, state.zoom + (tonumber(d.dir) or 0) * 0.06))
    nudgeCam()
end)

RegisterNUICallback('save', function(_, cb)
    cb(1)
    if not state.open or state.saving then return end
    state.saving = true
    local p = promise.new()
    state.savePromise = p
    TriggerServerEvent('kv-clothing:server:save', state.mode, state.shopId, state.cur)
    SetTimeout(8000, function()
        if state.savePromise == p then
            state.savePromise = nil
            p:resolve({ false, 'The server took too long to answer.' })
        end
    end)
    local res = Citizen.Await(p)
    if res[1] then
        local creator = state.mode == 'creator'
        closeMenu(false)
        notify(creator and 'Looking good. Welcome to Los Santos.' or (state.mode == 'barber' and 'Hair saved.' or 'Outfit saved.'), 'success')
    else
        state.saving = false
        SendNUIMessage({ action = 'saveFailed', text = res[2] or 'Could not save.' })
    end
end)

RegisterNUICallback('close', function(_, cb)
    cb(1)
    if state.open and state.mode ~= 'creator' and not state.saving then closeMenu(true) end
end)

RegisterNetEvent('kv-clothing:client:saved', function(ok, msg)
    local p = state.savePromise
    if p then
        state.savePromise = nil
        p:resolve({ ok, msg })
    end
end)

RegisterNetEvent('kv-clothing:client:open', function(mode, shopId)
    if mode == 'shop' or mode == 'creator' or mode == 'barber' then openMenu(mode, shopId) end
end)

-- ---------------------------------------------------------------------------------
-- Exports for other resources (kv-multicharacter opens the creator after the flight)
-- ---------------------------------------------------------------------------------
exports('OpenCreator', function() CreateThread(function() openMenu('creator') end) end)
exports('OpenShop', function(shopId) CreateThread(function() openMenu('shop', shopId) end) end)
exports('OpenBarber', function(shopId) CreateThread(function() openMenu('barber', shopId) end) end)
exports('IsOpen', function() return state.open end)

local function reloadSkin()
    removed = {}
    local pd = KV.Functions.GetPlayerData()
    local skin = pd and pd.metadata and pd.metadata.skin
    if skin and not KVSkin.NeedsCreator(skin) then applySkin(PlayerPedId(), skin) end
end
exports('ReloadSkin', reloadSkin)
RegisterNetEvent('kv-clothing:client:reload', reloadSkin)

AddEventHandler('onClientResourceStart', function(res)
    if res ~= GetCurrentResourceName() then return end
    CreateThread(function() Wait(1500); reloadSkin() end)
end)

-- ---------------------------------------------------------------------------------
-- Stores: blips, floor ring and kv-notify zones (the "!", the prompt and the key all live in kv-notify)
-- ---------------------------------------------------------------------------------
local function addBlips(list, cfg)
    if not cfg or not cfg.enabled then return end
    for _, spot in ipairs(list) do
        local blip = AddBlipForCoord(spot.coords.x, spot.coords.y, spot.coords.z)
        SetBlipSprite(blip, cfg.sprite)
        SetBlipColour(blip, cfg.colour)
        SetBlipScale(blip, cfg.scale)
        SetBlipAsShortRange(blip, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(cfg.label)
        EndTextCommandSetBlipName(blip)
    end
end

CreateThread(function()
    addBlips(Config.Shops, Config.Blips)
    addBlips(Config.Barbers, Config.BarberBlips)
end)

-- Floor ring while you are close. The "!" and the "Press E" prompt + key are handled by kv-notify zones.
CreateThread(function()
    if not Config.Marker then return end
    while true do
        local sleep = 600
        if not state.open and IsGameplayCamRendering() then
            local ped = PlayerPedId()
            if not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false) then
                local c = GetEntityCoords(ped)
                for _, shop in ipairs(Config.Shops) do
                    if #(c - shop.coords) <= 12.0 then
                        sleep = 0
                        DrawMarker(27, shop.coords.x, shop.coords.y, shop.coords.z - 0.95, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
                            1.1, 1.1, 0.6, 255, 178, 31, 130, false, false, 2, false, nil, nil, false)
                    end
                end
            end
        end
        Wait(sleep)
    end
end)

AddEventHandler('kv-clothing:openShop', function(zoneId)
    if state.open then return end
    local id = tostring(zoneId):gsub('^kv%-clothing:', '')
    CreateThread(function() openMenu('shop', id) end)
end)

AddEventHandler('kv-clothing:openBarber', function(zoneId)
    if state.open then return end
    local id = tostring(zoneId):gsub('^kv%-clothing:', '')
    CreateThread(function() openMenu('barber', id) end)
end)

local function canUseZone()
    if state.open then return false end
    local pd = KV.Functions.GetPlayerData()
    if not (pd and pd.citizenid) then return false end
    local ped = PlayerPedId()
    return IsGameplayCamRendering() and not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false)
end

local function registerZones()
    for _, shop in ipairs(Config.Shops) do
        exports['kv-notify']:AddZone('kv-clothing:' .. shop.id, {
            coords = shop.coords,
            radius = Config.InteractRadius,
            text = Config.PromptText,
            key = Config.Key,
            style = 'alert',
            canShow = canUseZone,
            onSelect = 'kv-clothing:openShop',   -- kv-notify fires this event with the zone id
        })
    end
    for _, spot in ipairs(Config.Barbers) do
        exports['kv-notify']:AddZone('kv-clothing:' .. spot.id, {
            coords = spot.coords,
            radius = Config.InteractRadius,
            text = Config.BarberPromptText,
            key = Config.Key,
            style = 'alert',
            canShow = canUseZone,
            onSelect = 'kv-clothing:openBarber',
        })
    end
end

CreateThread(function() Wait(500); registerZones() end)
-- if kv-notify is restarted it forgets its zones, so register them again
AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-notify' then Wait(500); registerZones() end
end)

-- ---------------------------------------------------------------------------------
-- Radial menu (kv-radial): General > Clothing > group > item. Click an item to take it off, click it again to put it back.
-- This only changes what the ped shows right now; the saved look is not touched, so relogging or opening the
-- clothing menu dresses you again.
-- ---------------------------------------------------------------------------------
local GROUPS = {
    { id = 'head', label = 'Head', icon = 'hat', items = {
        { key = 'p0', kind = 'p', slot = 0, label = 'Hat',       icon = 'hat' },
        { key = 'p1', kind = 'p', slot = 1, label = 'Glasses',   icon = 'glasses' },
        { key = 'c1', kind = 'c', slot = 1, label = 'Mask',      icon = 'mask' },
        { key = 'p2', kind = 'p', slot = 2, label = 'Ear piece', icon = 'earpiece' },
    } },
    { id = 'upper', label = 'Upper body', icon = 'shirt', items = {
        { key = 'c11', kind = 'c', slot = 11, label = 'Top',        icon = 'shirt' },
        { key = 'c8',  kind = 'c', slot = 8,  label = 'Undershirt', icon = 'shirt' },
        { key = 'c9',  kind = 'c', slot = 9,  label = 'Vest',       icon = 'vest' },
        { key = 'c7',  kind = 'c', slot = 7,  label = 'Accessory',  icon = 'chain' },
        { key = 'c5',  kind = 'c', slot = 5,  label = 'Bag',        icon = 'bag' },
    } },
    { id = 'lower', label = 'Lower body', icon = 'pants', items = {
        { key = 'c4', kind = 'c', slot = 4, label = 'Pants', icon = 'pants' },
        { key = 'c6', kind = 'c', slot = 6, label = 'Shoes', icon = 'shoe' },
    } },
    { id = 'hands', label = 'Hands', icon = 'glove', items = {
        { key = 'c3', kind = 'c', slot = 3, label = 'Gloves',   icon = 'glove', glove = true },
        { key = 'p6', kind = 'p', slot = 6, label = 'Watch',    icon = 'watch' },
        { key = 'p7', kind = 'p', slot = 7, label = 'Bracelet', icon = 'bracelet' },
    } },
}

local override = {}   -- [key] = 'off' | 'on' while its animation plays, so the list already shows the new state
local busy = false

local function nakedDrawable(gender, slot)
    return ((Config.Naked or {})[gender] or {})[slot] or 0
end

-- returns off (taken off with the menu), worn (on the ped right now)
local function itemState(ped, gender, it)
    local ov = override[it.key]
    if ov then return ov == 'off', ov == 'on' end

    local worn
    if it.kind == 'p' then
        worn = GetPedPropIndex(ped, it.slot) ~= -1
    elseif it.glove then
        -- gloves are arms (component 3) above the bare-arm drawables
        worn = GetPedDrawableVariation(ped, 3) > (Config.BareArmsMax or 15)
    else
        worn = GetPedDrawableVariation(ped, it.slot) ~= nakedDrawable(gender, it.slot)
    end
    if removed[it.key] and worn then removed[it.key] = nil end   -- something else dressed the ped again
    return removed[it.key] ~= nil, worn
end

local function takeOff(ped, gender, it)
    if it.kind == 'p' then
        removed[it.key] = { d = GetPedPropIndex(ped, it.slot), t = GetPedPropTextureIndex(ped, it.slot) }
        ClearPedProp(ped, it.slot)
        return
    end
    local r = { d = GetPedDrawableVariation(ped, it.slot), t = GetPedTextureVariation(ped, it.slot) }
    if it.slot == 11 then
        -- the arms belong to the top (sleeves), so they go bare together with it
        r.arm = { d = GetPedDrawableVariation(ped, 3), t = GetPedTextureVariation(ped, 3) }
        SetPedComponentVariation(ped, 3, nakedDrawable(gender, 3), 0, 0)
    end
    removed[it.key] = r
    SetPedComponentVariation(ped, it.slot, nakedDrawable(gender, it.slot), 0, 0)
end

local function putOn(ped, it)
    local r = removed[it.key]
    if not r then return end
    removed[it.key] = nil
    if it.kind == 'p' then
        SetPedPropIndex(ped, it.slot, r.d, r.t, true)
        return
    end
    SetPedComponentVariation(ped, it.slot, r.d, r.t, 0)
    if r.arm then SetPedComponentVariation(ped, 3, r.arm.d, r.arm.t, 0) end
end

-- plays the little animation for an item (upper body only, so you can keep walking). Returns true if it played.
local function playClothingAnim(ped, anim)
    if not anim or Config.ClothingAnimations == false then return false end
    if IsPedInAnyVehicle(ped, false) or IsPedRagdoll(ped) or IsPedFalling(ped) or IsPedSwimming(ped) or IsEntityDead(ped) then return false end
    if not HasAnimDictLoaded(anim.dict) then
        RequestAnimDict(anim.dict)
        local t = GetGameTimer()
        while not HasAnimDictLoaded(anim.dict) and GetGameTimer() - t < 1500 do Wait(0) end
        if not HasAnimDictLoaded(anim.dict) then return false end
    end
    TaskPlayAnim(ped, anim.dict, anim.clip, 3.0, 3.0, anim.dur or 1500, 48, 0.0, false, false, false)
    return true
end

local function radialCanShow()
    if state.open then return false end
    local ped = PlayerPedId()
    return pedGender(ped) ~= nil and not IsEntityDead(ped)
end

-- path = {} : General (Clothing); { 'clothing' } : the groups; { 'clothing', 'head' } : every item of that group (greyed out if you are not wearing it)
local function radialChildren(path)
    local out = {}
    local ped = PlayerPedId()
    local gender = pedGender(ped)
    if gender == nil then return out end

    path = type(path) == 'table' and path or {}
    -- General > Clothing > group > item
    if not path[1] then
        return { { id = 'clothing', label = 'Clothing', icon = 'hanger', branch = true, hint = 'Click to open' } }
    end
    if path[1] ~= 'clothing' then return out end

    local gid = path[2]
    for _, g in ipairs(GROUPS) do
        if not gid or g.id == gid then
            local list = {}
            for _, it in ipairs(g.items) do
                local off, worn = itemState(ped, gender, it)
                -- everything is listed; what you are not wearing is greyed out and does nothing
                list[#list + 1] = {
                    id = it.key, label = it.label, icon = it.icon, off = off or not worn,
                    hint = off and 'Click to put on' or (worn and 'Click to take off' or 'Not wearing'),
                }
            end
            if gid then return list end
            out[#out + 1] = { id = g.id, label = g.label, icon = g.icon, branch = true, hint = 'Click to open' }
        end
    end
    return out
end

local function radialToggle(path, key)
    if busy then return end
    local ped = PlayerPedId()
    local gender = pedGender(ped)
    if gender == nil or IsEntityDead(ped) then return end
    if type(path) ~= 'table' or path[1] ~= 'clothing' then return end
    local gid = path[2]

    for _, g in ipairs(GROUPS) do
        if g.id == gid then
            for _, it in ipairs(g.items) do
                if it.key == key then
                    local off, worn = itemState(ped, gender, it)
                    if not off and not worn then return end

                    busy = true
                    override[it.key] = off and 'on' or 'off'   -- the list already shows the new state
                    CreateThread(function()
                        local anim = (Config.ClothingAnims or {})[it.key]
                        if LocalPlayer.state.kvaDowned == true then anim = nil end   -- lying on their side or back (death screen): change clothes without playing an animation
                        local played = playClothingAnim(PlayerPedId(), anim)
                        if played then Wait(anim.at or 600) end   -- the clothes change halfway through the animation
                        local p = PlayerPedId()
                        if off then putOn(p, it) else takeOff(p, gender, it) end
                        override[it.key] = nil
                        Wait(played and 300 or 0)
                        busy = false
                    end)
                    return
                end
            end
        end
    end
end

local function registerRadial()
    if GetResourceState('kv-radial') ~= 'started' then return end
    pcall(function()
        exports['kv-radial']:AddItem('kv-clothing:general', {
            label = 'General',
            icon = 'gear',
            order = 30,
            canShow = radialCanShow,
            children = radialChildren,
            onChild = radialToggle,
        })
    end)
end

CreateThread(function() Wait(1000); registerRadial() end)
-- if kv-radial is restarted it forgets its items, so add ours again
AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-radial' then Wait(500); registerRadial() end
end)

-- /clothingcounts: how many styles the game has for your ped, addon clothing included (to check a pack is loaded)
RegisterCommand('clothingcounts', function()
    local ped = PlayerPedId()
    if pedGender(ped) == nil then return end
    local parts = { ('Hair %d'):format(GetNumberOfPedDrawableVariations(ped, 2)) }
    for _, id in ipairs(KVSkin.COMPS) do
        parts[#parts + 1] = ('%s %d'):format(COMP_LABEL[id], GetNumberOfPedDrawableVariations(ped, id))
    end
    for _, id in ipairs(KVSkin.PROPS) do
        parts[#parts + 1] = ('%s %d'):format(PROP_LABEL[id], GetNumberOfPedPropDrawableVariations(ped, id))
    end
    local msg = table.concat(parts, ', ')
    print('[kv-clothing] ' .. msg)
    TriggerEvent('chat:addMessage', { args = { 'kv-clothing', msg } })
end, false)

-- Copy a new store spot into config.lua
RegisterCommand('clothingpos', function()
    local c = GetEntityCoords(PlayerPedId())
    local s = ('vec3(%.1f, %.1f, %.1f)'):format(c.x, c.y, c.z)
    print('[kv-clothing] ' .. s)
    TriggerEvent('chat:addMessage', { args = { 'kv-clothing', s } })
end, false)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, list in ipairs({ Config.Shops, Config.Barbers }) do
        for _, spot in ipairs(list) do pcall(function() exports['kv-notify']:RemoveZone('kv-clothing:' .. spot.id) end) end
    end
    SetNuiFocus(false, false)
    if state.open then
        RenderScriptCams(false, false, 0, true, true)
        if state.cam and DoesCamExist(state.cam) then DestroyCam(state.cam, false) end
        local ped = PlayerPedId()
        FreezeEntityPosition(ped, false)
        SetEntityInvincible(ped, false)
        setHud(true)
    end
end)
