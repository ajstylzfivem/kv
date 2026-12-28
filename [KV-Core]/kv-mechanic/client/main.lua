local KV = exports['kv-core']:GetCoreObject()

local S = {
    open = false, veh = 0, cam = nil, view = nil, root = nil,
    cart = {}, order = {},       -- cart[key] = line, order = keys in the order they were ticked
    snap = {},                   -- original value of every key touched (hover preview / cart), used to revert
    hoverKey = nil, target = 'primary',
}
local applied, propCache, propPending = {}, {}, {}
local Locs = {}          -- every location of every shop (see setLocs): { id, kind, label, coords, radius, shop = { id, name, jobs } }
local refreshZones       -- rebuilds the kv-notify zones + blips (defined at the bottom)

-- ---------------------------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------------------------
local function commaValue(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    local k
    repeat s, k = s:gsub('^(-?%d+)(%d%d%d)', '%1,%2') until k == 0
    return s
end
local function money(n) return Config.Currency .. commaValue(n) end
local function notify(text, kind) KV.Functions.Notify(text, kind or 'info', 4000) end

local function setHud(visible)
    DisplayRadar(visible)
    if GetResourceState('kv-hud') == 'started' then
        pcall(function() exports['kv-hud']:SetHudVisible(visible) end)
    end
end

local function plateOf(veh)
    return ((GetVehicleNumberPlateText(veh) or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

local function playerJob()
    local pd = KV.Functions.GetPlayerData()
    return pd and pd.job and pd.job.name or 'unemployed'
end

local function isBike(veh)
    local m = GetEntityModel(veh)
    return IsThisModelABike(m) or IsThisModelAQuadbike(m)
end

-- numbers coming back from the UI can be 2.0, make them proper integers
local function norm(v)
    if type(v) == 'number' then return (v == math.floor(v)) and math.floor(v) or v end
    if type(v) == 'table' then
        local t = {}
        for k, x in pairs(v) do t[k] = norm(x) end
        return t
    end
    return v
end

-- signature of a value: used to tell if "the option on the car" == "this row"
local function sigOf(v)
    if type(v) == 'table' then
        if v.idx ~= nil then return v.idx == -1 and 'stock' or ('%s:%s'):format(v.type, v.idx) end
        if v.id ~= nil then return tostring(v.id) end
    end
    return tostring(v)
end

local function idxOf(v)
    if type(v) == 'table' then return v.idx ~= nil and v.idx or v.id end
    return v
end

-- ---------------------------------------------------------------------------------------------
-- What can be changed (group -> items). `k` is the key used in orders, see Mechanic.Price in config.lua
-- ---------------------------------------------------------------------------------------------
local TOGGLE_NAMES = { [18] = 'Turbo', [20] = 'Tyre Smoke', [22] = 'Xenon Headlights' }

local MOD_GROUPS = {
    { name = 'Performance', items = {
        { k = 'mod:11', n = 'Engine' }, { k = 'mod:12', n = 'Brakes' }, { k = 'mod:13', n = 'Transmission' },
        { k = 'mod:15', n = 'Suspension' }, { k = 'mod:16', n = 'Armour' }, { k = 'toggle:18', n = 'Turbo' },
    } },
    { name = 'Body', items = {
        { k = 'mod:0', n = 'Spoiler' }, { k = 'mod:1', n = 'Front Bumper' }, { k = 'mod:2', n = 'Rear Bumper' },
        { k = 'mod:3', n = 'Side Skirts' }, { k = 'mod:4', n = 'Exhaust' }, { k = 'mod:5', n = 'Roll Cage' },
        { k = 'mod:6', n = 'Grille' }, { k = 'mod:7', n = 'Bonnet' }, { k = 'mod:8', n = 'Left Fender' },
        { k = 'mod:9', n = 'Right Fender' }, { k = 'mod:10', n = 'Roof' },
    } },
    { name = 'Wheels & Tyres', items = {
        { nav = 'wheeltypes', n = 'Wheels', k = 'wheels' }, { nav = 'tyres', n = 'Tyres' },
    } },
    { name = 'Lights', items = {
        { k = 'toggle:22', n = 'Xenon Headlights' }, { k = 'xenoncol', n = 'Xenon Colour' },
        { k = 'neon', n = 'Underglow Kit' }, { k = 'neoncol', n = 'Underglow Colour' },
    } },
    { name = 'Extras', items = {
        { k = 'mod:14', n = 'Horn' }, { k = 'tint', n = 'Window Tint' }, { k = 'plate', n = 'Plate Style' },
        { k = 'livery', n = 'Livery' },
        { k = 'extra:1', n = 'Extra 1' }, { k = 'extra:2', n = 'Extra 2' }, { k = 'extra:3', n = 'Extra 3' },
        { k = 'extra:4', n = 'Extra 4' }, { k = 'extra:5', n = 'Extra 5' }, { k = 'extra:6', n = 'Extra 6' },
        { k = 'extra:7', n = 'Extra 7' }, { k = 'extra:8', n = 'Extra 8' }, { k = 'extra:9', n = 'Extra 9' },
        { k = 'extra:10', n = 'Extra 10' }, { k = 'extra:11', n = 'Extra 11' }, { k = 'extra:12', n = 'Extra 12' },
    } },
    -- every other mod slot a (usually addon) vehicle can have; only the ones the model really has are listed
    { name = 'Trim & Interior', items = {
        { k = 'mod:25', n = 'Plate Holder' }, { k = 'mod:26', n = 'Vanity Plate' }, { k = 'mod:27', n = 'Trim' },
        { k = 'mod:28', n = 'Ornaments' }, { k = 'mod:29', n = 'Dashboard' }, { k = 'mod:30', n = 'Dial' },
        { k = 'mod:31', n = 'Door Speaker' }, { k = 'mod:32', n = 'Seats' }, { k = 'mod:33', n = 'Steering Wheel' },
        { k = 'mod:34', n = 'Shifter' }, { k = 'mod:35', n = 'Plaque' }, { k = 'mod:36', n = 'Speakers' },
        { k = 'mod:37', n = 'Trunk' }, { k = 'mod:38', n = 'Hydraulics' }, { k = 'mod:39', n = 'Engine Cover' },
        { k = 'mod:40', n = 'Air Filter' }, { k = 'mod:41', n = 'Strut Brace' }, { k = 'mod:42', n = 'Arch Cover' },
        { k = 'mod:43', n = 'Aerial' }, { k = 'mod:44', n = 'Trim 2' }, { k = 'mod:45', n = 'Fuel Tank' },
        { k = 'mod:46', n = 'Window' }, { k = 'mod:48', n = 'Livery (Mod)' },
    } },
}

local KEYNAMES = {
    ['toggle:20'] = 'Tyre Smoke', tyres = 'Custom Tyres', bproof = 'Bulletproof Tyres', wheels = 'Wheels',
    ['paint:primary'] = 'Primary Colour', ['paint:secondary'] = 'Secondary Colour',
    ['paint:pearl'] = 'Pearlescent', ['paint:wheel'] = 'Wheel Colour',
}
for _, g in ipairs(MOD_GROUPS) do
    for _, it in ipairs(g.items) do if it.k then KEYNAMES[it.k] = it.n end end
end

local VIEW_FOR = {
    ['mod:0'] = 'rear', ['mod:1'] = 'front', ['mod:2'] = 'rear', ['mod:3'] = 'side', ['mod:4'] = 'rear', ['mod:5'] = 'side',
    ['mod:6'] = 'front', ['mod:7'] = 'front', ['mod:8'] = 'side', ['mod:9'] = 'side', ['mod:10'] = 'top',
    ['mod:11'] = 'front', ['mod:12'] = 'wheel', ['mod:14'] = 'front', ['toggle:18'] = 'front', ['toggle:22'] = 'front',
    ['toggle:20'] = 'wheel', xenoncol = 'front', neon = 'side', neoncol = 'side', tyres = 'wheel', bproof = 'wheel',
    wheels = 'wheel', tint = 'side', plate = 'rear', livery = 'side',
}

-- ---------------------------------------------------------------------------------------------
-- Read / apply one key on the vehicle
-- ---------------------------------------------------------------------------------------------
local function readKey(veh, key)
    local kind, rest = key:match('^(%a+):?(.*)$')
    if kind == 'mod' then
        return GetVehicleMod(veh, tonumber(rest))
    elseif kind == 'toggle' then
        return IsToggleModOn(veh, tonumber(rest)) and 0 or -1
    elseif kind == 'extra' then
        return IsVehicleExtraTurnedOn(veh, tonumber(rest)) and 0 or -1
    elseif kind == 'paint' then
        if rest == 'primary' then
            local pt = GetVehicleModColor_1(veh)
            if GetIsVehiclePrimaryColourCustom(veh) then
                local r, g, b = GetVehicleCustomPrimaryColour(veh)
                return { id = -1, type = pt, r = r, g = g, b = b }
            end
            local p = GetVehicleColours(veh)
            return { id = p, type = pt }
        elseif rest == 'secondary' then
            local pt = GetVehicleModColor_2(veh)
            if GetIsVehicleSecondaryColourCustom(veh) then
                local r, g, b = GetVehicleCustomSecondaryColour(veh)
                return { id = -1, type = pt, r = r, g = g, b = b }
            end
            local _, s = GetVehicleColours(veh)
            return { id = s, type = pt }
        elseif rest == 'pearl' then
            local pearl = GetVehicleExtraColours(veh)
            return { id = pearl, type = 0 }
        else
            local _, wheel = GetVehicleExtraColours(veh)
            return { id = wheel, type = 0 }
        end
    elseif key == 'wheels' then
        return { type = GetVehicleWheelType(veh), idx = GetVehicleMod(veh, 23) }
    elseif key == 'tyres' then
        return GetVehicleModVariation(veh, 23) and 0 or -1
    elseif key == 'bproof' then
        return GetVehicleTyresCanBurst(veh) and -1 or 0
    elseif key == 'neon' then
        return IsVehicleNeonLightEnabled(veh, 0) and 0 or -1
    elseif key == 'neoncol' then
        local r, g, b = GetVehicleNeonLightsColour(veh)
        for i, c in ipairs(Config.NeonColours) do
            if c.r == r and c.g == g and c.b == b then return i end
        end
        return 0
    elseif key == 'xenoncol' then
        local c = GetVehicleXenonLightsColor(veh)
        if c == 255 or c < -1 or c > 12 then c = -1 end
        return c
    elseif key == 'tint' then
        local t = GetVehicleWindowTint(veh)
        return (t >= 0 and t <= 6) and t or 0
    elseif key == 'plate' then
        return GetVehicleNumberPlateTextIndex(veh)
    elseif key == 'livery' then
        return GetVehicleLivery(veh)
    end
    return -1
end

local function applyKey(veh, key, v)
    if v == nil or not DoesEntityExist(veh) then return end
    local kind, rest = key:match('^(%a+):?(.*)$')
    if kind == 'mod' then
        SetVehicleMod(veh, tonumber(rest), v, false)
    elseif kind == 'toggle' then
        ToggleVehicleMod(veh, tonumber(rest), v == 0)
    elseif kind == 'extra' then
        SetVehicleExtra(veh, tonumber(rest), v ~= 0)    -- 3rd argument = disable
    elseif kind == 'paint' then
        SetVehicleModKit(veh, 0)
        local id = v.id
        local pearl, wheel = GetVehicleExtraColours(veh)
        -- SetVehicleModColor_1/2 only pick the finish here (their colour number is NOT the colour id used by the menu, so
        -- they must run BEFORE the real colour is set, or they paint over it)
        if rest == 'primary' then
            local _, s = GetVehicleColours(veh)
            ClearVehicleCustomPrimaryColour(veh)
            if id == -1 then SetVehicleCustomPrimaryColour(veh, v.r or 0, v.g or 0, v.b or 0)
            else
                SetVehicleModColor_1(veh, v.type or 0, 0, 0)
                SetVehicleColours(veh, id, s)
            end
        elseif rest == 'secondary' then
            local p = GetVehicleColours(veh)
            ClearVehicleCustomSecondaryColour(veh)
            if id == -1 then SetVehicleCustomSecondaryColour(veh, v.r or 0, v.g or 0, v.b or 0)
            else
                SetVehicleModColor_2(veh, v.type or 0, 0)
                SetVehicleColours(veh, p, id)
            end
        elseif rest == 'pearl' then
            pearl = id
        else
            wheel = id
        end
        SetVehicleExtraColours(veh, pearl, wheel)      -- always put back, the calls above can reset them
    elseif key == 'wheels' then
        local custom = GetVehicleModVariation(veh, 23)
        SetVehicleWheelType(veh, v.type)
        SetVehicleMod(veh, 23, v.idx, custom)
        if isBike(veh) then SetVehicleMod(veh, 24, v.idx, custom) end
    elseif key == 'tyres' then
        SetVehicleMod(veh, 23, GetVehicleMod(veh, 23), v == 0)
        if isBike(veh) then SetVehicleMod(veh, 24, GetVehicleMod(veh, 24), v == 0) end
    elseif key == 'bproof' then
        SetVehicleTyresCanBurst(veh, v ~= 0)
    elseif key == 'neon' then
        for i = 0, 3 do SetVehicleNeonLightEnabled(veh, i, v == 0) end
    elseif key == 'neoncol' then
        local c = Config.NeonColours[v]
        if c then SetVehicleNeonLightsColour(veh, c.r, c.g, c.b) end
    elseif key == 'xenoncol' then
        SetVehicleXenonLightsColor(veh, v)
    elseif key == 'tint' then
        SetVehicleWindowTint(veh, v)
    elseif key == 'plate' then
        SetVehicleNumberPlateTextIndex(veh, v)
    elseif key == 'livery' then
        SetVehicleLivery(veh, v)
    end
end

local function available(veh, key)
    local kind, rest = key:match('^(%a+):?(.*)$')
    if kind == 'extra' then return DoesExtraExist(veh, tonumber(rest)) end
    if kind == 'mod' then
        local n = tonumber(rest)
        if n == 48 and GetVehicleLiveryCount(veh) > 0 then return false end    -- already offered as "Livery"
        return GetNumVehicleMods(veh, n) > 0
    end
    if key == 'livery' then return GetVehicleLiveryCount(veh) > 0 end
    return true
end

-- ---------------------------------------------------------------------------------------------
-- Options of a key: list of { value, label }. Index -1 is always "stock", 0 is the first upgrade...
-- ---------------------------------------------------------------------------------------------
-- Option names are "<Part> <number>" (Engine Block 1, Engine Block 2, ...). Set Config.NumberedMods = false to use GTA's own names.
local MOD_PART_NAMES = {
    [0] = 'Spoiler', [1] = 'Front Bumper', [2] = 'Rear Bumper', [3] = 'Side Skirt', [4] = 'Exhaust', [5] = 'Roll Cage',
    [6] = 'Grille', [7] = 'Bonnet', [8] = 'Left Fender', [9] = 'Right Fender', [10] = 'Roof', [11] = 'Engine Block',
    [12] = 'Brakes', [13] = 'Transmission', [14] = 'Horn', [15] = 'Suspension', [16] = 'Armour',
    [25] = 'Plate Holder', [26] = 'Vanity Plate', [27] = 'Trim', [28] = 'Ornament', [29] = 'Dashboard', [30] = 'Dial',
    [31] = 'Door Speaker', [32] = 'Seat', [33] = 'Steering Wheel', [34] = 'Shifter', [35] = 'Plaque', [36] = 'Speaker',
    [37] = 'Trunk', [38] = 'Hydraulics', [39] = 'Engine Cover', [40] = 'Air Filter', [41] = 'Strut Brace', [42] = 'Arch Cover',
    [43] = 'Aerial', [44] = 'Trim', [45] = 'Fuel Tank', [46] = 'Window', [48] = 'Livery',
}

local function modLabel(veh, n, i)
    local part = MOD_PART_NAMES[n]
    if part and Config.NumberedMods ~= false then return ('%s %d'):format(part, i + 1) end
    local l = GetModTextLabel(veh, n, i)
    local t = l and GetLabelText(l)
    if t and t ~= 'NULL' and t ~= '' then return t end
    return ('Option %d'):format(i + 1)
end

local function options(veh, key)
    local kind, rest = key:match('^(%a+):?(.*)$')
    local list = {}
    if kind == 'mod' then
        local n = tonumber(rest)
        list[1] = { value = -1, label = 'Stock' }
        for i = 0, GetNumVehicleMods(veh, n) - 1 do
            list[#list + 1] = { value = i, label = modLabel(veh, n, i) }
        end
    elseif kind == 'toggle' then
        list = { { value = -1, label = 'Stock' }, { value = 0, label = TOGGLE_NAMES[tonumber(rest)] or 'Fitted' } }
    elseif kind == 'extra' then
        list = { { value = -1, label = 'Off' }, { value = 0, label = 'On' } }
    elseif key == 'tyres' then
        list = { { value = -1, label = 'Standard Tyres' }, { value = 0, label = 'Custom Tyres' } }
    elseif key == 'bproof' then
        list = { { value = -1, label = 'Standard Tyres' }, { value = 0, label = 'Bulletproof Tyres' } }
    elseif key == 'neon' then
        list = { { value = -1, label = 'No Underglow' }, { value = 0, label = 'Underglow Kit' } }
    elseif key == 'neoncol' then
        for i, c in ipairs(Config.NeonColours) do list[#list + 1] = { value = i, label = c.name } end
    elseif key == 'xenoncol' then
        for v = -1, 12 do list[#list + 1] = { value = v, label = Config.XenonColours[v] } end
    elseif key == 'tint' then
        for v = 0, 6 do list[#list + 1] = { value = v, label = Config.Tints[v] } end
    elseif key == 'plate' then
        for v = 0, 5 do list[#list + 1] = { value = v, label = Config.Plates[v] } end
    elseif key == 'livery' then
        list[1] = { value = -1, label = 'Stock' }
        for i = 0, GetVehicleLiveryCount(veh) - 1 do list[#list + 1] = { value = i, label = ('Livery %d'):format(i + 1) } end
    end
    return list
end

-- wheel designs of one wheel type (the type has to be set to count them, it is put back afterwards)
local function wheelOptions(veh, t)
    local old = GetVehicleWheelType(veh)
    SetVehicleWheelType(veh, t)
    local n = GetNumVehicleMods(veh, 23)
    local list = { { value = { type = t, idx = -1 }, label = 'Stock' } }
    for i = 0, n - 1 do
        list[#list + 1] = { value = { type = t, idx = i }, label = modLabel(veh, 23, i) }
    end
    SetVehicleWheelType(veh, old)
    return list, n
end

-- ---------------------------------------------------------------------------------------------
-- Cart + preview
-- ---------------------------------------------------------------------------------------------
local function installedValue(key)
    if S.snap[key] ~= nil then return S.snap[key] end
    return readKey(S.veh, key)
end

local function touch(key)
    if S.snap[key] == nil then S.snap[key] = readKey(S.veh, key) end
end

local function previewRestore(key)
    local want = S.cart[key] and S.cart[key].value or S.snap[key]
    if want ~= nil then applyKey(S.veh, key, want) end
end

local function hover(key, value)
    if S.hoverKey and S.hoverKey ~= key then previewRestore(S.hoverKey) end
    touch(key)
    applyKey(S.veh, key, value)
    S.hoverKey = key
end

local function unhover()
    if S.hoverKey then previewRestore(S.hoverKey) S.hoverKey = nil end
end

local function cartRemove(key)
    if not S.cart[key] then return end
    S.cart[key] = nil
    for i, k in ipairs(S.order) do if k == key then table.remove(S.order, i) break end end
    if S.snap[key] ~= nil then applyKey(S.veh, key, S.snap[key]) end
end

local function cartClear()
    for _, key in ipairs({ table.unpack(S.order) }) do cartRemove(key) end
end

local function statePayload()
    local list, sub = {}, 0
    for _, key in ipairs(S.order) do
        local l = S.cart[key]
        list[#list + 1] = l
        sub = sub + l.price
    end
    local t = Mechanic.Totals(sub, playerJob(), Mechanic.ShopDiscounts(S.shop))
    local md = (KV.Functions.GetPlayerData() or {}).money or {}
    return {
        cart = list, count = #list, subtotal = sub, labour = t.labour, discount = t.discount, total = t.total,
        cash = md.cash or 0, bank = md.bank or 0, currency = Config.Currency,
    }
end

-- ---------------------------------------------------------------------------------------------
-- Camera
-- ---------------------------------------------------------------------------------------------
local function setView(name)
    if not S.open or not DoesEntityExist(S.veh) then return end
    name = name or 'three'
    if S.view == name and S.cam then return end
    S.view = name
    local min, max = GetModelDimensions(GetEntityModel(S.veh))
    local w, l, h = max.x - min.x, max.y - min.y, max.z - min.z
    local d = math.max(l, 4.2)
    local off, look
    if name == 'front' then
        off, look = vec3(w * 0.35, max.y + d * 0.65, h * 0.75), vec3(0.0, max.y * 0.5, h * 0.35)
    elseif name == 'rear' then
        off, look = vec3(-w * 0.35, min.y - d * 0.65, h * 0.75), vec3(0.0, min.y * 0.5, h * 0.4)
    elseif name == 'side' then
        off, look = vec3(max.x + d * 0.95, 0.0, h * 0.7), vec3(0.0, 0.0, h * 0.35)
    elseif name == 'wheel' then
        off, look = vec3(max.x + 2.4, max.y * 0.55, h * 0.35), vec3(0.0, max.y * 0.55, h * 0.12)
    elseif name == 'top' then
        off, look = vec3(0.0, -d * 0.35, h + d * 0.8), vec3(0.0, 0.0, h * 0.4)
    else
        off, look = vec3(max.x + d * 0.62, max.y + d * 0.72, h * 0.9 + 0.3), vec3(0.0, 0.0, h * 0.3)
    end
    local pos = GetOffsetFromEntityInWorldCoords(S.veh, off.x, off.y, off.z)
    local tgt = GetOffsetFromEntityInWorldCoords(S.veh, look.x, look.y, look.z)
    local new = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(new, pos.x, pos.y, pos.z)
    PointCamAtCoord(new, tgt.x, tgt.y, tgt.z)
    SetCamFov(new, 50.0)
    if S.cam then
        local old = S.cam
        SetCamActiveWithInterp(new, old, 700, 1, 1)
        SetTimeout(1000, function() DestroyCam(old, false) end)
    else
        SetCamActive(new, true)
        RenderScriptCams(true, true, 600, true, false)
    end
    S.cam = new
end

-- ---------------------------------------------------------------------------------------------
-- Node builders (every screen of the UI)
--   row.t: 'h' heading | 'nav' opens another node | 'opt' tick-able option | 'act' action | 'info' read only
-- ---------------------------------------------------------------------------------------------
local function insText(key)
    local v = installedValue(key)
    if key:sub(1, 6) == 'paint:' then
        if type(v) == 'table' and v.id == -1 then return 'Custom colour' end
        return ('%s · %s'):format(idxOf(v), Mechanic.ColourName(v.id) or 'Unknown')
    elseif key == 'wheels' then
        if v.idx == -1 then return '-1 · Stock' end
        return ('%d · %s wheel %d'):format(v.idx, Config.WheelTypes[v.type] or 'Wheel', v.idx + 1)
    end
    local sig = sigOf(v)
    for _, o in ipairs(options(S.veh, key)) do
        if sigOf(o.value) == sig then return ('%s · %s'):format(idxOf(o.value), o.label) end
    end
    return ('%s · Custom'):format(idxOf(v))
end

local function cartText(key)
    local l = S.cart[key]
    if not l then return nil end
    return ('%s · %s'):format(l.idx, l.opt)
end

local function optRow(key, value, label, extra)
    local cat = extra and extra.cat
    local price = Mechanic.Price({ key = key, value = value, cat = cat }) or 0
    local r = {
        t = 'opt', key = key, value = value, sig = sigOf(value), idx = idxOf(value), label = label,
        price = price, cat = cat, swatch = extra and extra.hex,
    }
    local cur = installedValue(key)
    r.onCar = (sigOf(cur) == r.sig)
    return r
end

local function nodeModGroup(gi)
    local g = MOD_GROUPS[gi]
    if not g then return nil end
    local rows = {}
    for _, it in ipairs(g.items) do
        if it.nav then
            local row = { t = 'nav', id = it.nav, label = it.n, sub = nil }
            if it.k then row.key = it.k row.ins = insText(it.k) row.ord = cartText(it.k) end
            rows[#rows + 1] = row
        elseif available(S.veh, it.k) then
            rows[#rows + 1] = { t = 'nav', id = 'k:' .. it.k, key = it.k, label = it.n, ins = insText(it.k), ord = cartText(it.k) }
        end
    end
    if #rows == 0 then rows[1] = { t = 'info', label = 'Nothing to fit here', sub = 'This vehicle has no options in this category' } end
    return {
        id = gi == 1 and 'mods' or ('modgroup:' .. gi), title = g.name,
        sub = 'Enter opens a part. Tick what you want, then print the receipt from Receipts.',
        rows = rows, root = true, view = 'three',
    }
end

local function nodePaint()
    local rows = { { t = 'h', label = ('Choose a finish for the %s colour'):format(S.target) } }
    for _, cat in ipairs(Config.Paints) do
        if not cat.target then    -- pearlescent and wheel colour have their own tabs
            rows[#rows + 1] = {
                t = 'nav', id = 'paintcat:' .. cat.id, label = cat.label,
                sub = ('%d colours · %s each · %s'):format(#cat.colours, money(Config.Prices.paint[cat.id] or 0), cat.desc or ''),
                swatch = cat.colours[1] and cat.colours[1].hex,
            }
        end
    end
    rows[#rows + 1] = { t = 'h', label = 'On the car now' }
    for _, k in ipairs({ 'paint:primary', 'paint:secondary', 'paint:pearl', 'paint:wheel' }) do
        rows[#rows + 1] = { t = 'info', label = KEYNAMES[k], ins = insText(k) }
    end
    return { id = 'paint', title = 'Paint & colours', sub = ('Painting the %s colour. Pick a finish, then a colour.'):format(S.target), rows = rows, root = true, view = 'three' }
end

local function nodeKey(key)
    local title = KEYNAMES[key] or key
    local rows = {}
    for _, o in ipairs(options(S.veh, key)) do rows[#rows + 1] = optRow(key, o.value, o.label) end
    return {
        id = 'k:' .. key, title = title, sub = 'Enter ticks an option into your order. Enter again removes it.',
        rows = rows, key = key, ins = insText(key), view = VIEW_FOR[key] or 'three',
    }
end

local function nodeWheelTypes()
    local rows = {}
    local bike = isBike(S.veh)
    for t = 0, 12 do
        if (t == 6) == bike then
            local _, n = wheelOptions(S.veh, t)
            if n > 0 then
                rows[#rows + 1] = { t = 'nav', id = 'wheels:' .. t, label = Config.WheelTypes[t], sub = ('%d designs · %s each'):format(n, money(Config.Prices.wheels[t] or Config.Prices.wheelDefault)) }
            end
        end
    end
    if #rows == 0 then rows[1] = { t = 'info', label = 'No wheel options for this vehicle' } end
    return { id = 'wheeltypes', title = 'Wheels', sub = 'Choose a wheel type', rows = rows, key = 'wheels', ins = insText('wheels'), view = 'wheel' }
end

local function nodeWheels(t)
    local rows = {}
    for _, o in ipairs(wheelOptions(S.veh, t)) do rows[#rows + 1] = optRow('wheels', o.value, o.label) end
    return { id = 'wheels:' .. t, title = Config.WheelTypes[t] or 'Wheels', sub = 'Enter ticks a wheel into your order.', rows = rows, key = 'wheels', ins = insText('wheels'), view = 'wheel' }
end

local function nodeTyres()
    local rows = {}
    for _, k in ipairs({ 'tyres', 'toggle:20' }) do
        rows[#rows + 1] = { t = 'nav', id = 'k:' .. k, key = k, label = KEYNAMES[k], ins = insText(k), ord = cartText(k) }
    end
    return { id = 'tyres', title = 'Tyres', sub = 'Custom tyres and tyre smoke', rows = rows, view = 'wheel' }
end

local function nodePaintCat(id)
    local cat = Mechanic.PaintCat(id)
    if not cat then return nil end
    local key = cat.target and ('paint:' .. cat.target) or ('paint:' .. S.target)
    local rows = {}
    for _, c in ipairs(cat.colours) do
        rows[#rows + 1] = optRow(key, { id = c.id, type = cat.paintType }, c.name, { cat = cat.id, hex = c.hex })
    end
    return {
        id = 'paintcat:' .. id, title = cat.label, rows = rows, key = key, ins = insText(key), cat = cat.id,
        targets = (not cat.target) and S.target or nil,
        sub = cat.target and 'Enter ticks a colour into your order.' or ('Painting the %s colour. Left / Right to switch.'):format(S.target),
        view = 'three',
    }
end

local function nodeInstalled()
    local rows = {}
    for _, g in ipairs(MOD_GROUPS) do
        local grp = {}
        for _, it in ipairs(g.items) do
            local k = it.k
            if k and (it.nav or available(S.veh, k)) then
                local v = installedValue(k)
                grp[#grp + 1] = { t = 'info', label = it.n, ins = insText(k), stock = (idxOf(v) == -1) }
            end
        end
        if #grp > 0 then
            rows[#rows + 1] = { t = 'h', label = g.name }
            for _, r in ipairs(grp) do rows[#rows + 1] = r end
        end
    end
    rows[#rows + 1] = { t = 'h', label = 'Tyres' }
    for _, k in ipairs({ 'tyres', 'toggle:20' }) do
        rows[#rows + 1] = { t = 'info', label = KEYNAMES[k], ins = insText(k), stock = (idxOf(installedValue(k)) == -1) }
    end
    rows[#rows + 1] = { t = 'h', label = 'Paint' }
    for _, k in ipairs({ 'paint:primary', 'paint:secondary', 'paint:pearl', 'paint:wheel' }) do
        rows[#rows + 1] = { t = 'info', label = KEYNAMES[k], ins = insText(k) }
    end
    return { id = 'installed', title = 'On this vehicle', sub = '-1 = stock / not fitted, 0 = first upgrade, 1 = second...', rows = rows, view = 'three' }
end

-- cart lines split into resprays (paint) and mods (everything else)
local function splitCart()
    local mods, paint = {}, {}
    for _, key in ipairs(S.order) do
        local l = S.cart[key]
        if l then
            if key:sub(1, 6) == 'paint:' then paint[#paint + 1] = l else mods[#mods + 1] = l end
        end
    end
    return mods, paint
end

local function sumLines(list)
    local n = 0
    for _, l in ipairs(list) do n = n + l.price end
    return n
end

local function nodeOrder()
    local mods, paint = splitCart()
    local rows = { { t = 'h', label = 'Receipts' } }
    if #mods == 0 and #paint == 0 then
        rows[#rows + 1] = { t = 'info', label = 'Nothing ticked yet', sub = 'Tick an option on the other tabs first' }
    end

    local function group(title, list, kind, button)
        if #list == 0 then return end
        local t = Mechanic.Totals(sumLines(list), playerJob(), Mechanic.ShopDiscounts(S.shop))
        rows[#rows + 1] = { t = 'h', label = title }
        for _, l in ipairs(list) do
            rows[#rows + 1] = { t = 'act', act = 'remove:' .. l.key, label = l.label, sub = ('%s · %s'):format(l.idx, l.opt), price = l.price, hint = 'Enter removes' }
        end
        rows[#rows + 1] = { t = 'info', label = 'Subtotal', ins = money(t.subtotal) }
        if t.discount > 0 then rows[#rows + 1] = { t = 'info', label = 'Mechanic discount', ins = '-' .. money(t.discount) } end
        rows[#rows + 1] = { t = 'info', label = 'Total', ins = money(t.total), strong = true }
        rows[#rows + 1] = {
            t = 'act', act = 'issue:' .. kind, label = button,
            sub = 'Fits it to the car and puts the receipt in your inventory', price = t.total, accent = true,
        }
    end
    group('Mods', mods, 'mods', 'Print mods receipt')
    group('Respray', paint, 'respray', 'Print respray receipt')

    if #mods + #paint > 0 then
        rows[#rows + 1] = { t = 'h', label = 'Order' }
        rows[#rows + 1] = { t = 'act', act = 'clear', label = 'Clear order', sub = 'Remove everything and revert the preview' }
    end
    return { id = 'order', title = 'Receipts', sub = 'Print the receipt for the mods and / or the respray.', rows = rows, view = 'three' }
end

-- Tabs shown at the top of every screen of the Vehicle mods and Paint & colours sections
local WHEEL_GROUP = 3

local function groupOfKey(key)
    for gi, g in ipairs(MOD_GROUPS) do
        for _, it in ipairs(g.items) do
            if it.k == key then return gi end
        end
    end
    if key == 'tyres' or key == 'toggle:20' then return WHEEL_GROUP end
end

local function activeTab(node)
    local id = node.id
    if id == 'installed' then return 'installed' elseif id == 'order' then return 'order' end
    if S.root == 'paint' then
        if id == 'paint' then return S.target
        elseif id:sub(1, 9) == 'paintcat:' then
            local cat = Mechanic.PaintCat(id:sub(10))
            if cat and cat.target then return cat.target end
            return S.target
        end
        return nil
    end
    -- vehicle mods
    if id == 'mods' then return 'g1' end
    if id == 'wheeltypes' or id == 'tyres' or id:sub(1, 7) == 'wheels:' then return 'g' .. WHEEL_GROUP end
    local kind, rest = id:match('^(%a+):(.+)$')
    if kind == 'modgroup' then return 'g' .. rest end
    if kind == 'k' then
        local gi = groupOfKey(rest)
        return gi and ('g' .. gi) or nil
    end
end

local function attachTabs(node)
    if not node or (S.root ~= 'paint' and S.root ~= 'mods') then return node end
    local active = activeTab(node)
    if not active then return node end
    local count = #S.order
    local tabs = {}
    if S.root == 'paint' then
        tabs = {
            { id = 'paint', target = 'primary', key = 'primary', label = 'Primary' },
            { id = 'paint', target = 'secondary', key = 'secondary', label = 'Secondary' },
            { id = 'paintcat:pearl', key = 'pearl', label = 'Pearlescent' },
            { id = 'paintcat:wheel', key = 'wheel', label = 'Tyre colour' },
        }
    else
        for gi, g in ipairs(MOD_GROUPS) do
            tabs[#tabs + 1] = { id = gi == 1 and 'mods' or ('modgroup:' .. gi), key = 'g' .. gi, label = g.name }
        end
    end
    tabs[#tabs + 1] = { id = 'installed', key = 'installed', label = 'On this vehicle' }
    tabs[#tabs + 1] = { id = 'order', key = 'order', label = 'Receipts', badge = count > 0 and count or nil }
    for _, t in ipairs(tabs) do t.active = (t.key == active) end
    node.tabs = tabs
    return node
end

local function buildNode(id)
    if id == 'mods' then return nodeModGroup(1)
    elseif id == 'paint' then return nodePaint()
    elseif id == 'installed' then return nodeInstalled()
    elseif id == 'order' then return nodeOrder()
    elseif id == 'wheeltypes' then return nodeWheelTypes()
    elseif id == 'tyres' then return nodeTyres()
    end
    local kind, rest = id:match('^(%a+):(.+)$')
    if kind == 'k' then
        if rest:sub(1, 6) ~= 'paint:' and (rest:find('^mod:') and not available(S.veh, rest)) then return nil end
        return nodeKey(rest)
    elseif kind == 'modgroup' then return nodeModGroup(tonumber(rest) or 1)
    elseif kind == 'wheels' then return nodeWheels(tonumber(rest) or 0)
    elseif kind == 'paintcat' then return nodePaintCat(rest)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Open / close
-- ---------------------------------------------------------------------------------------------
local function closeMechanic()
    if not S.open then return end
    S.open = false
    unhover()
    local pending = #S.order
    for key, orig in pairs(S.snap) do applyKey(S.veh, key, orig) end
    if pending > 0 then notify('Order cancelled, nothing was fitted.', 'info') end

    if S.cam then
        RenderScriptCams(false, true, 600, true, false)
        local cam = S.cam
        SetTimeout(700, function() DestroyCam(cam, false) end)
        S.cam = nil
    end
    if DoesEntityExist(S.veh) then FreezeEntityPosition(S.veh, false) end
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
    setHud(true)
    S.cart, S.order, S.snap, S.hoverKey, S.view, S.root = {}, {}, {}, nil, nil, nil
end

-- ---------------------------------------------------------------------------------------------
-- Damage + repair helpers
-- ---------------------------------------------------------------------------------------------
local repairing = false

-- staff of the shop that owns this location (a bay)
local function isMechanic(loc)
    return loc ~= nil and Mechanic.ShopHasJob(loc.shop, playerJob())
end

-- Returns true + a reason when the vehicle needs repairing (reason is shown by /mechdamage)
local function damageReason(veh)
    if not Config.Repair.Enabled or not DoesEntityExist(veh) then return false end
    local t = Config.Repair.Threshold
    if GetVehicleBodyHealth(veh) < t then return true, 'body health' end
    if GetVehicleEngineHealth(veh) < t then return true, 'engine health' end
    if GetVehiclePetrolTankHealth(veh) < t then return true, 'petrol tank' end
    for _, w in ipairs({ 0, 1, 2, 3, 4, 5, 45, 47 }) do
        if IsVehicleTyreBurst(veh, w, false) then return true, 'burst tyre ' .. w end
    end
    return false
end

local function isDamaged(veh)
    return (damageReason(veh))
end

RegisterCommand('mechdamage', function()
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then return print('[kv-mechanic] not in a vehicle') end
    local dmg, why = damageReason(veh)
    local msg = ('body %.0f engine %.0f tank %.0f damaged=%s %s'):format(
        GetVehicleBodyHealth(veh), GetVehicleEngineHealth(veh), GetVehiclePetrolTankHealth(veh), tostring(dmg), why or '')
    print('[kv-mechanic] ' .. msg)
    TriggerEvent('chat:addMessage', { args = { 'kv-mechanic', msg } })
end, false)

-- The vehicle the alert is about: the one you drive, or (mechanics on foot) the one parked on the bay
local function zoneVehicle(bay)
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then
        local veh = GetVehiclePedIsIn(ped, false)
        if GetPedInVehicleSeat(veh, -1) ~= ped then return nil end
        return veh
    end
    if not bay or not isMechanic(bay) then return nil end
    local best, bestD = nil, bay.radius + 1.5
    for _, v in ipairs(GetGamePool('CVehicle')) do
        local d = #(GetEntityCoords(v) - bay.coords)
        if d < bestD then best, bestD = v, d end
    end
    return best
end

local function canUseZone(bay)
    if S.open or repairing then return false end
    local ped = PlayerPedId()
    if IsEntityDead(ped) then return false end
    local veh = zoneVehicle(bay)
    if not veh or not DoesEntityExist(veh) then return false end
    if GetEntitySpeed(veh) > Config.MaxSpeed then return false end
    local class = GetVehicleClass(veh)
    if class == 14 or class == 15 or class == 16 or class == 21 then return false end   -- boats, helis, planes, trains
    if not IsPedInAnyVehicle(ped, false) then
        return isDamaged(veh) and true or false    -- on foot: repairs only, mods / paint need you in the car
    end
    if Config.RequiredJob and playerJob() ~= Config.RequiredJob then return false end
    return true
end

local function openMechanic(root)
    if S.open then return end
    local ped = PlayerPedId()
    local onFoot = not IsPedInAnyVehicle(ped, false)
    local pos, bay, bestD = GetEntityCoords(ped), nil, nil
    for _, l in ipairs(Locs) do
        if l.kind == 'bay' then
            local d = #(pos - l.coords)
            if d <= l.radius + 1.5 and (not bestD or d < bestD) then bay, bestD = l, d end
        end
    end
    if onFoot then return notify('Get in the driver seat to use mods and paint.', 'error') end
    if not canUseZone(bay) then return end
    local veh = zoneVehicle(bay)
    Mechanic.UsePrices(bay and bay.shop.prices)
    if isDamaged(veh) then
        return notify('This vehicle is damaged. A mechanic needs to repair it before it can be modded.', 'error')
    end
    SetVehicleModKit(veh, 0)

    S.open, S.veh, S.root = true, veh, root
    S.shop = bay and bay.shop or nil          -- its discounts decide the mechanic discount shown on the order
    S.cart, S.order, S.snap, S.hoverKey, S.view, S.target = {}, {}, {}, nil, nil, 'primary'

    local model = GetEntityModel(veh)
    local name = GetLabelText(GetDisplayNameFromVehicleModel(model))
    if not name or name == 'NULL' then name = GetDisplayNameFromVehicleModel(model) end

    FreezeEntityPosition(veh, true)
    setHud(false)
    setView('three')
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'open', root = root, vehicle = name, plate = plateOf(veh), currency = Config.Currency })

    CreateThread(function()
        while S.open do
            Wait(500)
            local p = PlayerPedId()
            local gone = IsEntityDead(p) or not DoesEntityExist(S.veh)
            if not gone and onFoot then
                gone = IsPedInAnyVehicle(p, false) or not IsVehicleSeatFree(S.veh, -1) or #(GetEntityCoords(p) - GetEntityCoords(S.veh)) > 12.0
            elseif not gone then
                gone = GetVehiclePedIsIn(p, false) ~= S.veh
            end
            if gone then closeMechanic() end
        end
    end)
end

exports('OpenMods', function() openMechanic('mods') end)
exports('OpenPaint', function() openMechanic('paint') end)
AddEventHandler('kv-mechanic:open:mods', function() openMechanic('mods') end)
AddEventHandler('kv-mechanic:open:paint', function() openMechanic('paint') end)

-- ---------------------------------------------------------------------------------------------
-- NUI callbacks
-- ---------------------------------------------------------------------------------------------
RegisterNUICallback('close', function(_, cb) cb({}) closeMechanic() end)

RegisterNUICallback('node', function(data, cb)
    if not S.open then return cb({}) end
    if data.target == 'primary' or data.target == 'secondary' then S.target = data.target end
    local id = tostring(data.id or '')

    local node = attachTabs(buildNode(id))
    if node and node.view then setView(node.view) end
    cb({ node = node, state = statePayload() })
end)

RegisterNUICallback('hover', function(data, cb)
    cb({})
    if not S.open then return end
    local key, value = tostring(data.key or ''), norm(data.value)
    if Mechanic.Price({ key = key, value = value, cat = data.cat }) then hover(key, value) end
end)

RegisterNUICallback('unhover', function(_, cb)
    cb({})
    if S.open then unhover() end
end)

RegisterNUICallback('toggle', function(data, cb)
    if not S.open then return cb({ ok = false }) end
    local key, value = tostring(data.key or ''), norm(data.value)
    local line = S.cart[key]
    if line and sigOf(line.value) == sigOf(value) then
        cartRemove(key)
        return cb({ ok = true, msg = 'Removed from your order.', state = statePayload() })
    end
    local price = Mechanic.Price({ key = key, value = value, cat = data.cat })
    if not price then return cb({ ok = false, msg = 'That option is not available.', state = statePayload() }) end
    touch(key)
    if sigOf(S.snap[key]) == sigOf(value) then
        return cb({ ok = false, msg = 'That is already fitted to the car.', state = statePayload() })
    end
    local opt = tostring(data.opt or '')
    if key:sub(1, 6) == 'paint:' then
        local cat = Mechanic.PaintCat(data.cat)
        if cat then opt = ('%s (%s)'):format(opt, cat.label) end
    elseif key == 'wheels' and type(value) == 'table' then
        opt = ('%s (%s)'):format(opt, Config.WheelTypes[value.type] or 'Wheel')
    end
    if not S.cart[key] then S.order[#S.order + 1] = key end
    S.cart[key] = {
        key = key, value = value, cat = data.cat, label = (KEYNAMES[key] or key):sub(1, 40),
        opt = opt:sub(1, 60), idx = norm(data.idx) or 0, price = price,
    }
    applyKey(S.veh, key, value)
    cb({ ok = true, msg = 'Added to your order.', state = statePayload() })
end)

local function issue(kind, cb)
    local mods, paint = splitCart()
    local list = (kind == 'respray') and paint or mods
    if #list == 0 then return cb({ ok = false, msg = 'Nothing to print for that.' }) end
    unhover()
    local lines = {}
    for _, l in ipairs(list) do
        lines[#lines + 1] = { key = l.key, value = l.value, cat = l.cat, label = l.label, opt = l.opt, idx = l.idx }
    end
    local veh = S.veh
    local plate = plateOf(veh)
    KV.Functions.TriggerCallback('kv-mechanic:issue', function(res)
        if not res or not res.ok then
            return cb({ ok = false, msg = res and res.error or 'The garage did not answer. Try again.', state = statePayload() })
        end
        for _, l in ipairs(list) do      -- committed, nothing to revert any more
            if kind == 'respray' and S.snap[l.key] ~= nil then
                applyKey(veh, l.key, S.snap[l.key])     -- a respray is NOT painted on yet: the spray cans do that after the booth
            end
            S.snap[l.key] = nil
            S.cart[l.key] = nil
            for i, k in ipairs(S.order) do if k == l.key then table.remove(S.order, i) break end end
        end
        if kind == 'mods' then
            applied[veh] = plate
            propCache[plate] = { props = res.props, at = GetGameTimer() }
        end
        local what = kind == 'respray' and 'Respray receipt' or 'Mods receipt'
        notify(('%s printed (order #%d).'):format(what, res.order.id), 'success')
        cb({ ok = true, msg = what .. (kind == 'respray' and ' printed. Take it to the respray booth.' or ' printed and added to your inventory.'), state = statePayload() })
    end, { kind = kind, plate = plate, lines = lines })
end

RegisterNUICallback('act', function(data, cb)
    if not S.open then return cb({ ok = false }) end
    local act = tostring(data.act or '')
    local verb, arg = act:match('^(%a+):?(.*)$')
    if verb == 'remove' then
        cartRemove(arg)
        cb({ ok = true, refresh = true, state = statePayload() })
    elseif verb == 'clear' then
        unhover()
        cartClear()
        cb({ ok = true, refresh = true, msg = 'Order cleared.', state = statePayload() })
    elseif verb == 'issue' then
        if arg ~= 'mods' and arg ~= 'respray' then return cb({ ok = false }) end
        issue(arg, cb)
    else
        cb({ ok = false })
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Repair vehicle (mechanics only): progress bar, then the car is fixed
-- ---------------------------------------------------------------------------------------------
local function nearestBay()
    local pos = GetEntityCoords(PlayerPedId())
    local best, bestD
    for _, b in ipairs(Locs) do
        if b.kind == 'bay' then
            local d = #(pos - b.coords)
            if d <= b.radius + 6.0 and (not bestD or d < bestD) then best, bestD = b, d end
        end
    end
    return best
end

local function fixVehicle(veh)
    local tries = 0
    while not NetworkHasControlOfEntity(veh) and tries < 40 do
        NetworkRequestControlOfEntity(veh)
        tries = tries + 1
        Wait(50)
    end
    if not NetworkHasControlOfEntity(veh) then return false end
    SetVehicleFixed(veh)
    SetVehicleDeformationFixed(veh)
    for i = 0, 7 do FixVehicleWindow(veh, i) end
    SetVehicleEngineHealth(veh, 1000.0)
    SetVehicleBodyHealth(veh, 1000.0)
    SetVehiclePetrolTankHealth(veh, 1000.0)
    SetVehicleUndriveable(veh, false)
    SetVehicleEngineOn(veh, GetIsVehicleEngineRunning(veh), true, false)
    return true
end

local function startRepair()
    if repairing or S.open or not Config.Repair.Enabled then return end
    local bay = nearestBay()
    local veh = bay and zoneVehicle(bay)
    if not veh or not DoesEntityExist(veh) or not isDamaged(veh) then
        return notify('There is nothing to repair on this vehicle.', 'info')
    end
    if not isMechanic(bay) then
        return notify('Only ' .. bay.shop.name .. ' staff can repair vehicles.', 'error')
    end

    KV.Functions.TriggerCallback('kv-mechanic:repair:begin', function(res)
        if not res or not res.ok then
            return notify(res and res.error or 'The garage did not answer. Try again.', 'error')
        end

        repairing = true
        local ped = PlayerPedId()
        local onFoot = not IsPedInAnyVehicle(ped, false)
        local duration = res.duration or Config.Repair.Duration

        if onFoot then
            TaskTurnPedToFaceEntity(ped, veh, 800)
            Wait(800)
            SetVehicleDoorOpen(veh, 4, false, false)
            RequestAnimDict('mini@repair')
            local t = 0
            while not HasAnimDictLoaded('mini@repair') and t < 50 do Wait(50) t = t + 1 end
            TaskPlayAnim(ped, 'mini@repair', 'fixing_a_ped', 8.0, -8.0, -1, 1, 0.0, false, false, false)
        end

        SendNUIMessage({ action = 'progress', label = 'Repairing vehicle', duration = duration, hint = 'Backspace to cancel' })

        local start, cancelled = GetGameTimer(), false
        while GetGameTimer() - start < duration do
            Wait(0)
            DisableControlAction(0, 21, true) DisableControlAction(0, 22, true) DisableControlAction(0, 23, true)
            DisableControlAction(0, 24, true) DisableControlAction(0, 25, true) DisableControlAction(0, 47, true)
            DisableControlAction(0, 58, true) DisableControlAction(0, 140, true) DisableControlAction(0, 141, true)
            DisableControlAction(0, 142, true) DisableControlAction(0, 143, true)
            if onFoot then DisableControlAction(0, 30, true) DisableControlAction(0, 31, true) end

            local p = PlayerPedId()
            if IsEntityDead(p) or not DoesEntityExist(veh) then cancelled = true break end
            if IsControlJustPressed(0, Config.Repair.Cancel) then cancelled = true break end
            if onFoot and #(GetEntityCoords(p) - GetEntityCoords(veh)) > 6.0 then cancelled = true break end
            if not onFoot and GetVehiclePedIsIn(p, false) ~= veh then cancelled = true break end
            if GetEntitySpeed(veh) > Config.MaxSpeed then cancelled = true break end
        end

        if onFoot then
            ClearPedTasks(PlayerPedId())
            RemoveAnimDict('mini@repair')
        end

        if cancelled then
            TriggerServerEvent('kv-mechanic:repair:cancel')
            SendNUIMessage({ action = 'progressStop', result = 'fail' })
            if DoesEntityExist(veh) then SetVehicleDoorShut(veh, 4, false) end
            repairing = false
            return notify('Repair cancelled.', 'info')
        end

        KV.Functions.TriggerCallback('kv-mechanic:repair:finish', function(done)
            local ok = done and done.ok and DoesEntityExist(veh) and fixVehicle(veh)
            if DoesEntityExist(veh) then SetVehicleDoorShut(veh, 4, false) end
            SendNUIMessage({ action = 'progressStop', result = ok and 'done' or 'fail' })
            repairing = false
            if ok then
                notify('Vehicle repaired.', 'success')
            else
                notify(done and done.error or 'Could not repair the vehicle.', 'error')
            end
        end)
    end)
end

AddEventHandler('kv-mechanic:repair:start', startRepair)

-- ---------------------------------------------------------------------------------------------
-- STATIONS (client): the TILL (mods receipts) and the RESPRAY BOOTH (respray receipts).
-- Staff walk up on foot, "!" -> Open. "Open receipt stash" opens the inventory with a 1 slot stash beside it:
-- drag a receipt in, close the inventory and the screen comes back showing it.
-- ---------------------------------------------------------------------------------------------
-- ---------------------------------------------------------------------------------------------
-- LOCATIONS: shops and all their bays / tills / booths / bags come from the server (admin panel) and are pushed to
-- every player whenever an admin changes something.
-- ---------------------------------------------------------------------------------------------
local function setLocs(list)
    local fresh = {}
    for _, l in ipairs(type(list) == 'table' and list or {}) do
        if type(l.shop) == 'table' and Config.LocationKinds[l.kind] then
            fresh[#fresh + 1] = {
                id = l.id, kind = l.kind, label = l.label or '', radius = (tonumber(l.radius) or 2.0) + 0.0, shop = l.shop,
                coords = vec3((tonumber(l.x) or 0.0) + 0.0, (tonumber(l.y) or 0.0) + 0.0, (tonumber(l.z) or 0.0) + 0.0),
            }
        end
    end
    Locs = fresh
    if refreshZones then refreshZones() end
end
RegisterNetEvent('kv-mechanic:client:locs', setLocs)

local function fetchLocs()
    KV.Functions.TriggerCallback('kv-mechanic:getLocs', function(list) if list then setLocs(list) end end)
end

local STATION = {
    till  = {
        panel = 'kv_mechanic_till', event = 'kv-mechanic:server:stashMove', meta = 'mechanic_till',
        title = function() return Config.Till.StashTitle end, item = 'Mods Receipt',
        hint = 'Drag a mods receipt in from your inventory, then close the inventory to put it on the till. Respray receipts go in the respray booth.',
        enabled = function() return Config.Till.Enabled end,
    },
    booth = {
        panel = 'kv_mechanic_booth', event = 'kv-mechanic:server:boothMove', meta = 'mechanic_booth',
        title = function() return Config.Booth.StashTitle end, item = 'Respray Receipt',
        hint = 'Drag a respray receipt in from your inventory, then close the inventory to put it on the booth screen. Mods receipts go at the till.',
        enabled = function() return Config.Booth.Enabled end,
    },
}

STATION.cans = {
    panel = 'kv_mechanic_cans', event = 'kv-mechanic:server:canMove', meta = 'mechanic_cans',
    title = function() return 'Spray cans' end, item = 'Empty Spray Can',
    hint = 'Drag one empty spray can into each slot, then close the inventory to start processing.',
    enabled = function() return Config.Booth.Enabled end,
}
local cansNeeded = 0

local stOpen = nil          -- station whose screen is showing
local stStashOpen = nil     -- station whose stash (inventory side panel) is showing

local function nearLocOf(kind, extra)
    local pos = GetEntityCoords(PlayerPedId())
    for _, l in ipairs(Locs) do
        if l.kind == kind and #(pos - l.coords) <= l.radius + (extra or 1.5) then return l end
    end
end

-- the car parked in a booth (nearest to its centre)
local function boothVehicle(loc)
    if not loc then return nil end
    local best, bestD = nil, loc.radius + 1.0
    for _, v in ipairs(GetGamePool('CVehicle')) do
        local d = #(GetEntityCoords(v) - loc.coords)
        if d < bestD then best, bestD = v, d end
    end
    return best
end

local function canUseStation(st, loc)
    if not STATION[st].enabled() or stOpen or stStashOpen or S.open or repairing then return false end
    local ped = PlayerPedId()
    if IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) then return false end
    if not loc or not Mechanic.ShopHasJob(loc.shop, playerJob()) then return false end
    if st == 'booth' and Config.Booth.NeedVehicle then
        local v = boothVehicle(loc)
        if not v or not DoesEntityExist(v) then return false end
    end
    return true
end

-- hide the screen. giveBack = tell the server (the receipt in the stash goes back to the inventory)
local function closeStation(giveBack)
    if not stOpen then return end
    local st = stOpen
    stOpen = nil
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'till:close' })
    setHud(true)
    if giveBack then TriggerServerEvent('kv-mechanic:st:closed', st) end
end

local function showStation(st, state)
    stOpen = st
    setHud(false)
    SetNuiFocus(true, true)
    local loc = nearLocOf(st)
    local veh = st == 'booth' and boothVehicle(loc) or nil
    state.action = 'till:open'
    state.station = st
    state.currency = Config.Currency
    state.shopName = loc and loc.shop and loc.shop.name or nil
    state.carPlate = veh and plateOf(veh) or nil
    state.needCar = (st == 'booth') and Config.Booth.NeedVehicle or false
    SendNUIMessage(state)

    CreateThread(function()
        while stOpen == st do
            Wait(500)
            local ped = PlayerPedId()
            if IsEntityDead(ped) or IsPedInAnyVehicle(ped, false) or not nearLocOf(st) then closeStation(true) end
        end
    end)
end

local function openStation(st)
    local loc = nearLocOf(st)
    if not loc or not canUseStation(st, loc) then return end
    KV.Functions.TriggerCallback('kv-mechanic:st:open', function(res)
        if not res or not res.ok then
            return notify(res and res.error or 'It did not answer. Try again.', 'error')
        end
        showStation(st, res)
    end, st)
end

AddEventHandler('kv-mechanic:till:open', function() openStation('till') end)
AddEventHandler('kv-mechanic:booth:open', function() openStation('booth') end)
exports('OpenTill', function() openStation('till') end)
exports('OpenBooth', function() openStation('booth') end)

-- ---- the 1 slot stash beside the inventory ----
local function stationPanel(st, data)
    local def = STATION[st]
    local pd = data or KV.Functions.GetPlayerData() or {}
    local list = type((pd.metadata or {})[def.meta]) == 'table' and pd.metadata[def.meta] or {}
    local slots = st ~= 'cans' and { { label = 'Receipt', accepts = Mechanic.StationAccepts(st) } } or nil
    local items = {}
    if st == 'cans' then
        slots = {}
        for i = 1, cansNeeded do slots[i] = { label = 'Spray can ' .. i, accepts = { Config.Spray.CanItem } } end
        for _, e in ipairs(list) do
            items[#items + 1] = { slot = e.slot, name = e.name, label = def.item, amount = 1, weight = 5,
                description = '', image = 'mech_spray_can.png', useable = false, info = {} }
        end
        list = {}
    end
    for _, e in ipairs(list) do
        if type(e) == 'table' and type(e.name) == 'string' then
            items[#items + 1] = {
                slot = 1, name = e.name, label = def.item, amount = 1, weight = 5,
                description = '', image = e.name .. '.png', useable = false, info = type(e.info) == 'table' and e.info or {},
            }
            break
        end
    end
    return { id = def.panel, title = def.title(), event = def.event, slots = slots, items = items, hint = def.hint }
end

-- the inventory closed (or never opened): ask the server what is in the stash and bring the screen back
local function stashDone()
    local st = stStashOpen
    if not st then return end
    stStashOpen = nil
    if st == 'cans' then
        return KV.Functions.TriggerCallback('kv-mechanic:cans:closed', function(res)
            if not res or not res.ok then return notify(res and res.error or 'It did not answer. Try again.', 'error') end
            if res.msg then notify(res.msg, 'error') end
            showStation('booth', res)
        end)
    end
    KV.Functions.TriggerCallback('kv-mechanic:st:stashClosed', function(res)
        if not res or not res.ok then
            return notify(res and res.error or 'It did not answer. Try again.', 'error')
        end
        showStation(st, res)
    end, st)
end

local function openStash(st)
    if GetResourceState('kv-inventory') ~= 'started' then
        stStashOpen = st
        stashDone()
        return notify('The inventory is not running.', 'error')
    end
    stStashOpen = st
    exports['kv-inventory']:OpenWithPanel(stationPanel(st))
    -- the inventory refuses to open when you are dead / down: do not leave the server waiting
    SetTimeout(600, function()
        if stStashOpen == st and not exports['kv-inventory']:IsInventoryOpen() then stashDone() end
    end)
end

AddEventHandler('kv-inventory:client:panelClosed', function(id)
    for st, def in pairs(STATION) do
        if id == def.panel and stStashOpen == st then stashDone() end
    end
end)

-- keep the panel in step while it is open (the server moves the receipt, kv-core sends the new player data)
RegisterNetEvent('KV:Player:SetPlayerData', function(data)
    if not stStashOpen then return end
    if GetResourceState('kv-inventory') ~= 'started' or not exports['kv-inventory']:IsInventoryOpen() then return end
    local pd = type(data) == 'table' and data.metadata and data or nil
    exports['kv-inventory']:UpdatePanel(stationPanel(stStashOpen, pd))
end)

-- anything left in a stash after a relog / crash is given back, and the shops arrive
AddEventHandler('KV:Client:OnPlayerSpawned', function() fetchLocs() TriggerServerEvent('kv-mechanic:server:ready') end)
CreateThread(function() Wait(1500) fetchLocs() TriggerServerEvent('kv-mechanic:server:ready') end)

-- ---- NUI ----
local function boothCall(name, cb)
    if stOpen ~= 'booth' then return cb({ ok = false }) end
    KV.Functions.TriggerCallback(name, function(res) cb(res or { ok = false, error = 'It did not answer. Try again.' }) end)
end
RegisterNUICallback('cansGet', function(_, cb) boothCall('kv-mechanic:cans:get', cb) end)
RegisterNUICallback('cansCollect', function(_, cb)
    boothCall('kv-mechanic:cans:collect', function(res)
        if res.ok and res.msg then notify(res.msg, 'success') end
        cb(res)
    end)
end)
RegisterNUICallback('cansOpen', function(_, cb)
    boothCall('kv-mechanic:cans:open', function(res)
        cb(res)
        if res.ok then
            cansNeeded = res.need
            closeStation(false)
            SetTimeout(150, function() openStash('cans') end)
        end
    end)
end)
RegisterNUICallback('tillClose', function(_, cb) cb({}) closeStation(true) end)

RegisterNUICallback('tillStash', function(_, cb)
    local st = stOpen
    if not st then return cb({ ok = false }) end
    KV.Functions.TriggerCallback('kv-mechanic:st:stash', function(res)
        res = res or { ok = false, error = 'It did not answer. Try again.' }
        cb(res)
        if res.ok then
            closeStation(false)                    -- the receipt stays where it is, the screen just hides
            SetTimeout(150, function() openStash(st) end)
        end
    end, st)
end)

RegisterNUICallback('tillRemove', function(_, cb)
    if not stOpen then return cb({ ok = false }) end
    KV.Functions.TriggerCallback('kv-mechanic:st:remove', function(res) cb(res or { ok = false, error = 'It did not answer. Try again.' }) end, stOpen)
end)

RegisterNUICallback('tillRefresh', function(_, cb)
    if not stOpen then return cb({ ok = false }) end
    KV.Functions.TriggerCallback('kv-mechanic:st:refresh', function(res) cb(res or { ok = false, error = 'It did not answer. Try again.' }) end, stOpen)
end)

RegisterNUICallback('tillPay', function(data, cb)
    local st = stOpen
    if not st then return cb({ ok = false }) end
    data = data or {}
    local netId
    if st == 'booth' then
        local veh = boothVehicle(nearLocOf('booth'))
        if veh and DoesEntityExist(veh) then netId = NetworkGetNetworkIdFromEntity(veh) end
    end
    KV.Functions.TriggerCallback('kv-mechanic:st:pay', function(res)
        if res and res.ok then
            notify(('Charged %s %s.'):format(res.customer or 'the customer', money(res.paid)), 'success')
        end
        cb(res or { ok = false, error = 'It did not answer. Try again.' })
    end, {
        st = st, netId = netId,
        customer = tonumber(data.customer),
        discount = type(data.discount) == 'table' and { mode = tostring(data.discount.mode or 'none'), value = tonumber(data.discount.value) } or nil,
    })
end)

-- /tillpos prints the coords of where you stand (same as /mechpos)
RegisterCommand('tillpos', function()
    local c = GetEntityCoords(PlayerPedId())
    local str = ('vec3(%.2f, %.2f, %.2f)'):format(c.x, c.y, c.z)
    print('[kv-mechanic] ' .. str)
    TriggerEvent('chat:addMessage', { args = { 'kv-mechanic', str } })
end, false)

-- ---------------------------------------------------------------------------------------------
-- SPRAYING: use a spray can next to the car in the booth. Spray animation, a cloud of the colour, a progress bar,
-- and when it finishes the server hands back the colour and it goes on the car.
-- ---------------------------------------------------------------------------------------------
local spraying = false

local function hexToRgb(hex)
    hex = tostring(hex or Config.Spray.FallbackColour):gsub('#', '')
    if #hex ~= 6 then hex = Config.Spray.FallbackColour:gsub('#', '') end
    return tonumber(hex:sub(1, 2), 16) or 150, tonumber(hex:sub(3, 4), 16) or 150, tonumber(hex:sub(5, 6), 16) or 150
end

local function loadAnim(dict)
    RequestAnimDict(dict)
    local t = 0
    while not HasAnimDictLoaded(dict) and t < 60 do Wait(50) t = t + 1 end
    return HasAnimDictLoaded(dict)
end

local function loadPtfx(asset)
    RequestNamedPtfxAsset(asset)
    local t = 0
    while not HasNamedPtfxAssetLoaded(asset) and t < 60 do Wait(50) t = t + 1 end
    return HasNamedPtfxAssetLoaded(asset)
end

local function takeControl(veh)
    local tries = 0
    while not NetworkHasControlOfEntity(veh) and tries < 40 do
        NetworkRequestControlOfEntity(veh)
        tries = tries + 1
        Wait(50)
    end
    return NetworkHasControlOfEntity(veh)
end

local function cancelSpray(why)
    TriggerServerEvent('kv-mechanic:spray:cancel')
    if why then notify(why, 'error') end
end

local function startSpray(d)
    if spraying then return end
    -- the car with the plate on the receipt, wherever it is parked, as long as you are standing by it
    local want = tostring(d.plate or ''):upper():gsub('^%s+', ''):gsub('%s+$', '')
    local me, veh, bestD = GetEntityCoords(PlayerPedId()), nil, Config.Spray.MaxVehicleDistance
    for _, v in ipairs(GetGamePool('CVehicle')) do
        local dist = #(me - GetEntityCoords(v))
        if dist <= bestD and plateOf(v):upper() == want then veh, bestD = v, dist end
    end
    if not veh then return cancelSpray(('Stand next to the car with plate %s.'):format(want)) end
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then return cancelSpray('Get out of the vehicle first.') end

    spraying = true
    local r, g, b = hexToRgb(d.hex)
    TaskTurnPedToFaceEntity(ped, veh, 700)
    Wait(700)

    -- can in hand + standing spray animation
    local animOk = Config.Spray.Anim and loadAnim(Config.Spray.Anim.dict)
    if animOk then
        TaskPlayAnim(ped, Config.Spray.Anim.dict, Config.Spray.Anim.clip, 8.0, -8.0, -1, 1, 0.0, false, false, false)
    end
    local prop
    local pm = joaat(Config.Spray.CanProp)
    RequestModel(pm)
    local t0 = 0
    while not HasModelLoaded(pm) and t0 < 40 do Wait(50) t0 = t0 + 1 end
    if HasModelLoaded(pm) then
        local pc = GetEntityCoords(ped)
        prop = CreateObject(pm, pc.x, pc.y, pc.z + 0.2, true, true, false)   -- networked: others see it
        AttachEntityToEntity(prop, ped, GetPedBoneIndex(ped, 28422), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, true, 1, true)
        SetModelAsNoLongerNeeded(pm)
    end
    local ptfxOk = Config.Spray.Ptfx and loadPtfx(Config.Spray.Ptfx.asset)

    local duration = d.duration or Config.Spray.Duration
    SendNUIMessage({ action = 'progress', label = ('Spraying %s: %s'):format(d.part or 'paint', d.colour or ''), duration = duration, hint = 'Backspace to cancel' })

    local start, cancelled, fx = GetGameTimer(), false, nil
    -- the mist: comes out of the can itself and follows the hand, in the paint colour
    if ptfxOk and prop then
        local cfg = Config.Spray.Ptfx
        local o, rot = cfg.offset, cfg.rot
        UseParticleFxAsset(cfg.asset)
        fx = StartNetworkedParticleFxLoopedOnEntity(cfg.name, prop, o.x, o.y, o.z, rot.x, rot.y, rot.z, cfg.scale, false, false, false)
        if fx and fx ~= 0 then SetParticleFxLoopedColour(fx, r / 255.0, g / 255.0, b / 255.0, false) end
    end
    while true do
        local now = GetGameTimer()
        local el = now - start
        if el >= duration then break end
        Wait(0)
        DisableControlAction(0, 21, true) DisableControlAction(0, 22, true) DisableControlAction(0, 23, true)
        DisableControlAction(0, 24, true) DisableControlAction(0, 25, true) DisableControlAction(0, 47, true)
        DisableControlAction(0, 58, true) DisableControlAction(0, 140, true) DisableControlAction(0, 141, true)
        DisableControlAction(0, 142, true) DisableControlAction(0, 143, true)

        local p = PlayerPedId()
        if IsEntityDead(p) or not DoesEntityExist(veh) then cancelled = true break end
        if IsControlJustPressed(0, Config.Spray.Cancel) then cancelled = true break end
        if #(GetEntityCoords(p) - GetEntityCoords(veh)) > Config.Spray.MaxVehicleDistance then cancelled = true break end
    end

    if fx then StopParticleFxLooped(fx, false) end
    if ptfxOk then RemoveNamedPtfxAsset(Config.Spray.Ptfx.asset) end
    ClearPedTasks(PlayerPedId())
    if animOk then RemoveAnimDict(Config.Spray.Anim.dict) end
    if prop and DoesEntityExist(prop) then DeleteObject(prop) end

    if cancelled then
        SendNUIMessage({ action = 'progressStop', result = 'fail' })
        spraying = false
        return cancelSpray('Spraying cancelled. The can was not used.')
    end

    KV.Functions.TriggerCallback('kv-mechanic:spray:finish', function(res)
        if not res or not res.ok then
            SendNUIMessage({ action = 'progressStop', result = 'fail' })
            spraying = false
            return notify(res and res.error or 'The booth did not answer. Try again.', 'error')
        end
        local ok = DoesEntityExist(veh) and takeControl(veh)
        if ok then
            applyKey(veh, res.key, norm(res.value))
            applied[veh] = plateOf(veh)
            propCache[plateOf(veh)] = nil          -- the server saved the new colour on this plate, fetch it fresh next time
        end
        SendNUIMessage({ action = 'progressStop', result = ok and 'done' or 'fail' })
        spraying = false
        if ok then
            notify(res.done and 'Respray finished. All colours are on the car.' or ('%s is now %s.'):format(res.part or 'Paint', res.colour or 'sprayed'), 'success')
        else
            notify('Could not take control of the car. Move around the car and use the can again.', 'error')
        end
    end, NetworkGetNetworkIdFromEntity(veh))
end

RegisterNetEvent('kv-mechanic:client:spray', startSpray)

-- ---------------------------------------------------------------------------------------------
-- MECHANIC BAG: collect the spray cans for processed respray orders
-- ---------------------------------------------------------------------------------------------
local bagOpen = false

local function closeBag()
    if not bagOpen then return end
    bagOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'bag:close' })
    setHud(true)
end

local function openBag()
    if bagOpen or stOpen or stStashOpen or S.open or repairing or spraying then return end
    local loc = nearLocOf('bag')
    if not loc or not Mechanic.ShopHasJob(loc.shop, playerJob()) then return end
    KV.Functions.TriggerCallback('kv-mechanic:bag:open', function(res)
        if not res or not res.ok then return notify(res and res.error or 'The bag did not answer. Try again.', 'error') end
        bagOpen = true
        setHud(false)
        SetNuiFocus(true, true)
        res.action = 'bag:open'
        SendNUIMessage(res)
        CreateThread(function()
            while bagOpen do
                Wait(500)
                local ped = PlayerPedId()
                if IsEntityDead(ped) or not nearLocOf('bag') then closeBag() end
            end
        end)
    end)
end
AddEventHandler('kv-mechanic:bag:open', openBag)
exports('OpenBag', openBag)

RegisterNUICallback('bagClose', function(_, cb) cb({}) closeBag() end)
RegisterNUICallback('bagRefresh', function(_, cb)
    if not bagOpen then return cb({ ok = false }) end
    KV.Functions.TriggerCallback('kv-mechanic:bag:open', function(res) cb(res or { ok = false, error = 'The bag did not answer.' }) end)
end)
RegisterNUICallback('bagCollect', function(data, cb)
    if not bagOpen then return cb({ ok = false }) end
    KV.Functions.TriggerCallback('kv-mechanic:bag:collect', function(res)
        if res and res.ok and res.msg then notify(res.msg, 'success') end
        cb(res or { ok = false, error = 'The bag did not answer.' })
    end, tonumber(data and data.id))
end)

-- ---------------------------------------------------------------------------------------------
-- ADMIN PANEL (/mechadmin): shops, jobs and every location, edited live
-- ---------------------------------------------------------------------------------------------
local adminOpen = false

local function closeAdmin()
    if not adminOpen then return end
    adminOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'admin:close' })
    setHud(true)
end

local function openAdmin()
    if adminOpen or S.open or stOpen or bagOpen then return end
    KV.Functions.TriggerCallback('kv-mechanic:admin:open', function(res)
        if not res or not res.ok then return notify(res and res.error or 'The admin panel did not answer.', 'error') end
        adminOpen = true
        setHud(false)
        SetNuiFocus(true, true)
        res.action = 'admin:open'
        SendNUIMessage(res)

        -- markers so you can see where everything is while you edit
        CreateThread(function()
            while adminOpen do
                Wait(0)
                for _, l in ipairs(Locs) do
                    if l.kind == 'booth' then goto continue end      -- the booth is just a spot to stand at: no circle
                    local c = Config.LocationKinds[l.kind] and Config.LocationKinds[l.kind].colour or { 255, 255, 255 }
                    DrawMarker(1, l.coords.x, l.coords.y, l.coords.z - 0.95, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
                        l.radius * 2.0, l.radius * 2.0, 0.6, c[1], c[2], c[3], 90, false, false, 2, false, nil, nil, false)
                    ::continue::
                end
            end
        end)
    end)
end
RegisterCommand(Config.Admin.Command or 'mechadmin', openAdmin, false)

RegisterNUICallback('adminClose', function(_, cb) cb({}) closeAdmin() end)
RegisterNUICallback('adminDo', function(data, cb)
    if not adminOpen then return cb({ ok = false }) end
    KV.Functions.TriggerCallback('kv-mechanic:admin:do', function(res) cb(res or { ok = false, error = 'The server did not answer.' }) end, data or {})
end)
RegisterNUICallback('adminPos', function(_, cb)
    local c = GetEntityCoords(PlayerPedId())
    cb({ x = tonumber(('%.2f'):format(c.x)), y = tonumber(('%.2f'):format(c.y)), z = tonumber(('%.2f'):format(c.z)) })
end)
RegisterNUICallback('adminTp', function(data, cb)
    cb({})
    if not adminOpen or type(data) ~= 'table' then return end
    local x, y, z = tonumber(data.x), tonumber(data.y), tonumber(data.z)
    if x and y and z then SetEntityCoords(PlayerPedId(), x + 0.0, y + 0.0, z + 0.0, false, false, false, false) end
end)

-- ---------------------------------------------------------------------------------------------
-- ZONES + BLIPS (kv-notify): built from the shops the server sends, rebuilt whenever an admin changes something.
-- Every zone gets a fresh id each time and only the newest ids are allowed to show, so a location that was moved or
-- deleted can never keep an old "!" behind.
-- ---------------------------------------------------------------------------------------------
local zoneGen, liveZone, zoneIds, blips = 0, {}, {}, {}

local function zoneDef(loc, id)
    local common = { coords = loc.coords, radius = loc.radius, text = loc.label ~= '' and loc.label or Config.LocationKinds[loc.kind].label, style = 'alert' }

    if loc.kind == 'bay' then
        common.key = Config.Key
        common.canShow = function() return liveZone[id] == true and canUseZone(loc) end
        common.options = function()
            local veh = zoneVehicle(loc)
            if veh and isDamaged(veh) then
                return {
                    { label = 'Repair vehicle', sub = isMechanic(loc) and 'Damage found - repair it' or ('Only ' .. loc.shop.name .. ' staff'), onSelect = 'kv-mechanic:repair:start' },
                }
            end
            return {
                { label = 'Vehicle mods', sub = 'Engine, turbo, body, wheels, lights', onSelect = 'kv-mechanic:open:mods' },
                { label = 'Paint & colours', sub = 'Classic, metallic, matte, chrome...', onSelect = 'kv-mechanic:open:paint' },
            }
        end
    elseif loc.kind == 'service' then
        common.key = Config.Key
        common.canShow = function()
            return liveZone[id] == true and not stOpen and not S.open and not repairing and MechanicService.CanUse(loc)
        end
        common.options = function() return MechanicService.Options(loc) end
    elseif loc.kind == 'stash' then
        common.key = Config.Stash.Key
        common.canShow = function() return liveZone[id] == true and not stOpen and not S.open and MechanicService.CanStash(loc) end
        common.options = function()
            return { { label = 'Open job stash', sub = 'Shared storage for shop staff', onSelect = 'kv-mechanic:jobstash:open' } }
        end
    elseif loc.kind == 'till' then
        common.key = Config.Till.Key
        common.canShow = function() return liveZone[id] == true and canUseStation('till', loc) end
        common.options = function()
            return { { label = 'Open till', sub = 'Put a mods receipt in the stash, charge by player ID', onSelect = 'kv-mechanic:till:open' } }
        end
    elseif loc.kind == 'booth' then
        common.key = Config.Booth.Key
        common.canShow = function() return liveZone[id] == true and canUseStation('booth', loc) end
        common.options = function()
            return { { label = 'Open booth', sub = 'Respray receipt, process, charge, spray', onSelect = 'kv-mechanic:booth:open' } }
        end
    elseif loc.kind == 'boss' then
        common.key = 'E'
        common.canShow = function()
            return liveZone[id] == true and not stOpen and not S.open and not IsPedInAnyVehicle(PlayerPedId(), false)
                and Mechanic.ShopHasJob(loc.shop, playerJob())
        end
        common.options = function()
            return { { label = 'Boss menu', sub = 'Staff, ranks and prices', onSelect = 'kv-mechanic:boss:open' } }
        end
    elseif loc.kind == 'bag' then
        common.key = Config.Bag.Key
        common.canShow = function()
            return liveZone[id] == true and Config.Bag.Enabled and not bagOpen and not stOpen and not stStashOpen and not S.open
                and not repairing and not spraying and not IsEntityDead(PlayerPedId()) and not IsPedInAnyVehicle(PlayerPedId(), false)
                and Mechanic.ShopHasJob(loc.shop, playerJob())
        end
        common.options = function()
            return { { label = 'Open mechanic bag', sub = 'Collect spray cans for a processed respray', onSelect = 'kv-mechanic:bag:open' } }
        end
    end
    return common
end

local function refreshBlips()
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    blips = {}
    if not (Config.Blips and Config.Blips.enabled) then return end
    for _, loc in ipairs(Locs) do
        if loc.kind == 'blip' then       -- only blips placed in the admin menu, never one per bay
            local blip = AddBlipForCoord(loc.coords.x, loc.coords.y, loc.coords.z)
            SetBlipSprite(blip, Config.Blips.sprite)
            SetBlipColour(blip, Config.Blips.colour)
            SetBlipScale(blip, Config.Blips.scale)
            SetBlipAsShortRange(blip, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentString(loc.shop and loc.shop.name or Config.Blips.label)
            EndTextCommandSetBlipName(blip)
            blips[#blips + 1] = blip
        end
    end
end

function refreshZones()
    refreshBlips()
    if GetResourceState('kv-notify') ~= 'started' then return end
    for _, id in ipairs(zoneIds) do pcall(function() exports['kv-notify']:RemoveZone(id) end) end
    zoneIds, liveZone = {}, {}
    zoneGen = zoneGen + 1
    for _, loc in ipairs(Locs) do
        if loc.kind ~= 'blip' then       -- a blip is just a map icon, no interaction zone
            local id = ('kv-mechanic:%s:%d:%d'):format(loc.kind, loc.id, zoneGen)
            liveZone[id] = true
            zoneIds[#zoneIds + 1] = id
            exports['kv-notify']:AddZone(id, zoneDef(loc, id))
        end
    end
end

AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-notify' then Wait(500) refreshZones() end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if stOpen or stStashOpen or bagOpen or adminOpen then SetNuiFocus(false, false) setHud(true) end
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
end)

-- /mechpos prints the coords of where you stand (the admin panel can also use your position directly)
RegisterCommand('mechpos', function()
    local c = GetEntityCoords(PlayerPedId())
    local s = ('vec3(%.2f, %.2f, %.2f)'):format(c.x, c.y, c.z)
    print('[kv-mechanic] ' .. s)
    TriggerEvent('chat:addMessage', { args = { 'kv-mechanic', s } })
end, false)


-- ---------------------------------------------------------------------------------------------
-- Saved mods: put them back on vehicles (by plate) that are close to you
-- ---------------------------------------------------------------------------------------------
local function applyProps(veh, props)
    if not DoesEntityExist(veh) then return end
    SetVehicleModKit(veh, 0)
    local keys = {}
    for k in pairs(props) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        local wa, wb = (a == 'wheels') and 0 or 1, (b == 'wheels') and 0 or 1
        if wa ~= wb then return wa < wb end
        return a < b
    end)
    for _, k in ipairs(keys) do pcall(applyKey, veh, k, norm(props[k])) end
end

if Config.ApplySavedMods then
    CreateThread(function()
        while true do
            Wait(2500)
            local ped = PlayerPedId()
            local pos = GetEntityCoords(ped)
            for _, veh in ipairs(GetGamePool('CVehicle')) do
                if veh ~= S.veh and #(pos - GetEntityCoords(veh)) < 50.0 and NetworkHasControlOfEntity(veh) then
                    local plate = plateOf(veh)
                    if plate ~= '' and applied[veh] ~= plate then
                        local cached = propCache[plate]
                        if cached and GetGameTimer() - cached.at < 60000 then
                            if cached.props then applyProps(veh, cached.props) end
                            applied[veh] = plate
                        elseif not propPending[plate] then
                            propPending[plate] = true
                            KV.Functions.TriggerCallback('kv-mechanic:getProps', function(props)
                                propPending[plate] = nil
                                propCache[plate] = { props = props, at = GetGameTimer() }
                            end, plate)
                        end
                    end
                end
            end
            for veh in pairs(applied) do
                if not DoesEntityExist(veh) then applied[veh] = nil end
            end
        end
    end)
end

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if S.open then
        for key, orig in pairs(S.snap) do applyKey(S.veh, key, orig) end
        if DoesEntityExist(S.veh) then FreezeEntityPosition(S.veh, false) end
        if S.cam then RenderScriptCams(false, false, 0, true, false) DestroyCam(S.cam, false) end
        SetNuiFocus(false, false)
        setHud(true)
    end
end)
