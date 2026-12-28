-- Shared skin format (version 2). Used by the client to apply it and by the server to validate it.
--
-- skin = {
--   version  = 2,
--   head     = { sf, ss, kf, ks, sm, km },          -- shape A/B, skin A/B, shape blend, skin blend
--   face     = { [1..20] = -100..100 },             -- face features
--   overlays = { ['0'..'12'] = { s = -1..n, o = 0..100, c = 0..63 } },
--   hair     = { style, color, highlight },
--   eyes     = 0..31,
--   comps    = { ['1'..'11'] = { d = drawable, t = texture } },
--   props    = { ['0','1','2','6','7'] = { d = -1..n, t = texture } },
-- }
KVSkin = {}

KVSkin.COMPS = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 11 }

-- Upper limits for what a saved look may contain. They are high on purpose so addon (streamed) clothing and hair
-- packs fit; the real limit for the ped is always what the game reports for it.
KVSkin.MAX_DRAWABLE = 5000
KVSkin.MAX_TEXTURE = 1000
KVSkin.PROPS = { 0, 1, 2, 6, 7 }

local function clamp(v, lo, hi, def)
    v = tonumber(v)
    if not v then return def end
    v = math.floor(v + 0.5)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function pick(t, id)
    if type(t) ~= 'table' then return nil end
    local v = t[tostring(id)]
    if v == nil then v = t[id] end
    return v
end

function KVSkin.Default(gender)
    gender = gender == 1 and 1 or 0
    local s = {
        version = 2,
        head = { sf = 0, ss = 0, kf = 0, ks = 0, sm = 50, km = 50 },
        face = {},
        overlays = {},
        hair = { style = 0, color = 0, highlight = 0 },
        eyes = 0,
        comps = {},
        props = {},
    }
    for i = 1, 20 do s.face[i] = 0 end
    for id, v in pairs(Config.DefaultOutfit[gender] or {}) do
        s.comps[tostring(id)] = { d = v[1], t = v[2] or 0 }
    end
    return s
end

-- Characters made before the clothing menu stored a flat table. Keep their face.
local function fromLegacy(old, base)
    local a, b = clamp(old.faceA, 0, 45, 0), clamp(old.faceB, 0, 45, 0)
    base.head = { sf = a, ss = b, kf = a, ks = b, sm = clamp(old.faceMix, 0, 100, 50), km = clamp(old.skinMix, 0, 100, 50) }
    local hc = clamp(old.hairColor, 0, 63, 0)
    base.hair = { style = clamp(old.hair, 0, KVSkin.MAX_DRAWABLE, 0), color = hc, highlight = hc }
    base.eyes = clamp(old.eyes, 0, 31, 0)
    base.overlays['2'] = { s = clamp(old.brows, 0, 33, 0), o = 100, c = hc }
    local beard = clamp(old.beard, 0, 29, 0)
    if beard > 0 then base.overlays['1'] = { s = beard - 1, o = 100, c = hc } end
    return base
end

-- Always returns a complete, clamped v2 skin, whatever it is given.
function KVSkin.Normalize(skin, gender)
    local base = KVSkin.Default(gender)
    if type(skin) ~= 'table' then return base end
    if skin.version ~= 2 then return fromLegacy(skin, base) end

    local h = type(skin.head) == 'table' and skin.head or {}
    base.head = {
        sf = clamp(h.sf, 0, 45, 0), ss = clamp(h.ss, 0, 45, 0),
        kf = clamp(h.kf, 0, 45, 0), ks = clamp(h.ks, 0, 45, 0),
        sm = clamp(h.sm, 0, 100, 50), km = clamp(h.km, 0, 100, 50),
    }

    local f = type(skin.face) == 'table' and skin.face or {}
    for i = 1, 20 do base.face[i] = clamp(f[i], -100, 100, 0) end

    for id = 0, 12 do
        local o = pick(skin.overlays, id)
        if type(o) == 'table' then
            base.overlays[tostring(id)] = { s = clamp(o.s, -1, 100, -1), o = clamp(o.o, 0, 100, 100), c = clamp(o.c, 0, 63, 0) }
        end
    end

    local hr = type(skin.hair) == 'table' and skin.hair or {}
    base.hair = { style = clamp(hr.style, 0, KVSkin.MAX_DRAWABLE, 0), color = clamp(hr.color, 0, 63, 0), highlight = clamp(hr.highlight, 0, 63, 0) }
    base.eyes = clamp(skin.eyes, 0, 31, 0)

    for _, id in ipairs(KVSkin.COMPS) do
        local c = pick(skin.comps, id)
        if type(c) == 'table' then
            base.comps[tostring(id)] = { d = clamp(c.d, 0, KVSkin.MAX_DRAWABLE, 0), t = clamp(c.t, 0, KVSkin.MAX_TEXTURE, 0) }
        end
    end
    for _, id in ipairs(KVSkin.PROPS) do
        local p = pick(skin.props, id)
        if type(p) == 'table' then
            base.props[tostring(id)] = { d = clamp(p.d, -1, KVSkin.MAX_DRAWABLE, -1), t = clamp(p.t, 0, KVSkin.MAX_TEXTURE, 0) }
        end
    end
    return base
end

function KVSkin.NeedsCreator(skin)
    return type(skin) ~= 'table' or skin.version ~= 2
end
