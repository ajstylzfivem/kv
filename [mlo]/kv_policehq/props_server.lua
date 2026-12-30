local FILE = 'props_save.json' -- created on the first prop you place
local CENTRE, RADIUS = vector3(-3854.0, 30.0, 34.0), 120.0
local MAX_PROPS = 1500
local props, nextId, broken = {}, 1, false

local raw = LoadResourceFile(GetCurrentResourceName(), FILE)
if raw and raw ~= '' then
    local ok, data = pcall(json.decode, raw)
    if ok and type(data) == 'table' then
        for _, p in ipairs(data) do
            props[p.id] = p
            nextId = math.max(nextId, p.id + 1)
        end
    else
        broken = true -- never overwrite a file we could not read
        print('^1[kv_policehq] props_save.json is damaged, saving is off until it is fixed^0')
    end
end

-- maps positions from the old building size to the smaller one
local MX, MY = {{-184.250,-180.120}, {15.750,19.880}, {22.300,23.941}, {23.700,25.341}, {24.300,25.713}, {25.700,27.113}, {25.850,27.206}, {26.000,27.356}, {26.150,27.506}, {27.850,28.951}, {28.150,29.251}, {28.250,29.336}, {28.300,29.386}, {28.500,29.586}, {28.500,29.586}, {28.550,29.636}, {29.300,30.386}, {29.700,30.786}, {29.900,30.986}, {30.000,31.086}, {30.700,31.786}, {31.400,32.486}, {31.850,32.765}, {32.150,33.065}, {32.800,33.468}, {34.200,34.868}, {35.800,35.860}, {36.300,36.360}, {36.500,36.560}, {37.700,37.760}, {37.900,37.960}, {39.850,39.910}, {40.000,40.060}, {40.150,40.210}, {42.250,42.310}, {42.400,42.460}, {42.550,42.610}, {43.850,43.910}, {44.000,44.060}, {44.100,44.160}, {44.150,44.210}, {44.450,44.465}, {44.500,44.515}, {45.850,45.865}, {45.900,45.915}, {46.150,46.127}, {46.250,46.228}, {46.400,46.377}, {46.500,46.477}, {46.550,46.528}, {47.550,47.527}, {47.800,47.777}, {47.850,47.828}, {47.900,47.877}, {48.000,47.977}, {48.150,48.127}, {49.600,49.026}, {51.000,50.426}, {51.850,50.953}, {52.000,51.103}, {52.150,51.253}, {53.300,52.231}, {54.300,53.231}, {54.300,53.231}, {54.700,53.631}, {55.550,54.481}, {55.700,54.631}, {56.100,55.031}, {56.950,55.881}, {57.500,56.431}, {57.500,56.431}, {58.500,57.431}, {58.900,57.831}, {59.900,58.831}, {61.450,59.792}, {61.600,59.942}, {61.750,60.092}, {62.050,60.347}, {63.450,61.747}, {63.850,62.087}, {64.000,62.237}, {64.150,62.387}, {65.300,63.365}, {66.700,64.764}, {67.300,65.274}, {67.300,65.275}, {67.850,65.824}, {68.150,66.124}, {68.700,66.674}, {68.700,66.675}, {69.300,67.184}, {70.700,68.584}, {70.800,68.669}, {72.200,70.069}, {74.300,71.854}, {75.700,73.254}, {76.250,73.722}, {276.250,273.722}}, {{-200.250,-194.133}, {-0.250,5.867}, {-0.100,5.960}, {0.200,6.260}, {4.300,8.802}, {5.700,10.202}, {9.300,12.434}, {9.850,12.984}, {10.150,13.284}, {10.300,13.434}, {10.700,13.834}, {11.700,14.834}, {11.850,14.927}, {12.150,15.227}, {13.900,16.312}, {15.300,17.712}, {16.100,18.208}, {17.500,19.608}, {17.850,19.825}, {18.150,20.125}, {19.050,20.683}, {19.200,20.833}, {19.350,20.983}, {19.700,21.280}, {21.100,22.681}, {21.150,22.723}, {21.450,23.023}, {21.450,23.023}, {21.600,23.173}, {21.750,23.323}, {25.300,25.524}, {25.850,26.074}, {26.700,26.924}, {27.250,27.474}, {27.800,27.815}, {28.800,28.815}, {29.200,29.215}, {29.300,29.300}, {29.300,29.300}, {30.650,30.650}, {30.700,30.700}, {30.800,30.800}, {30.800,30.800}, {30.950,30.950}, {31.200,31.200}, {32.200,32.200}, {32.850,32.752}, {33.000,32.903}, {33.150,33.052}, {34.000,33.903}, {34.400,34.302}, {36.800,35.790}, {38.000,36.990}, {38.200,37.191}, {38.300,37.290}, {38.850,37.841}, {39.000,37.990}, {39.150,38.141}, {39.400,38.391}, {39.700,38.691}, {41.000,39.796}, {41.250,40.046}, {41.400,40.195}, {41.550,40.346}, {42.400,41.195}, {43.800,42.064}, {45.200,43.463}, {46.250,44.115}, {46.400,44.264}, {46.550,44.415}, {47.850,45.520}, {48.150,45.820}, {50.250,47.605}, {50.400,47.755}, {50.550,47.904}, {50.850,48.205}, {51.000,48.355}, {51.150,48.505}, {57.200,54.555}, {60.250,56.446}, {260.250,256.446}}
local function remap(t, v)
    for i = 1, #t - 1 do
        local a, b = t[i], t[i + 1]
        if v <= b[1] then return a[2] + (v - a[1]) * (b[2] - a[2]) / (b[1] - a[1]) end
    end
    return v
end

-- one-time move of saved props into the smaller building (a backup is kept)
if not broken and next(props) and not LoadResourceFile(GetCurrentResourceName(), 'props_resized.txt') then
    SaveResourceFile(GetCurrentResourceName(), 'props_save.backup.json', raw, -1)
    local list = {}
    for _, p in pairs(props) do
        p.x = remap(MX, p.x + 3900.0) - 3900.0
        p.y = remap(MY, p.y)
        list[#list + 1] = p
    end
    if SaveResourceFile(GetCurrentResourceName(), FILE, json.encode(list), -1) then
        SaveResourceFile(GetCurrentResourceName(), 'props_resized.txt', 'done', -1)
    end
end

-- maps positions from the previous size to the smallest one
local MX2, MY2 = {{-180.150,-177.443}, {19.850,22.557}, {23.940,25.502}, {25.250,26.812}, {25.340,26.902}, {25.710,27.272}, {26.650,28.212}, {27.110,28.672}, {29.390,30.314}, {30.790,31.714}, {32.760,33.132}, {33.060,33.432}, {33.470,33.727}, {34.870,35.127}, {35.700,35.725}, {37.300,37.325}, {38.700,38.725}, {43.850,43.875}, {43.910,43.935}, {44.000,44.025}, {44.100,44.125}, {44.150,44.175}, {44.210,44.235}, {44.460,44.460}, {44.500,44.500}, {45.860,45.860}, {46.130,46.130}, {46.380,46.380}, {47.500,47.500}, {47.530,47.530}, {47.780,47.780}, {47.830,47.825}, {47.850,47.845}, {48.000,47.995}, {48.130,48.125}, {48.150,48.145}, {52.230,51.083}, {53.230,52.083}, {53.630,52.483}, {53.800,52.653}, {54.630,53.483}, {55.200,54.053}, {63.360,59.928}, {64.760,61.328}, {65.270,61.695}, {66.650,63.075}, {66.670,63.095}, {68.050,64.475}, {73.750,68.579}, {273.750,268.579}}, {{-194.150,-190.054}, {5.850,9.946}, {5.960,10.026}, {6.260,10.326}, {10.800,13.594}, {12.200,14.994}, {12.200,14.994}, {12.430,15.224}, {13.430,16.224}, {13.600,16.394}, {13.830,16.624}, {14.830,17.624}, {17.250,19.367}, {17.550,19.667}, {19.830,21.308}, {20.000,21.478}, {20.130,21.608}, {22.720,23.939}, {23.000,24.219}, {23.020,24.239}, {25.520,26.039}, {26.920,27.439}, {28.650,28.685}, {28.800,28.835}, {28.950,28.985}, {29.300,29.300}, {30.650,30.650}, {30.700,30.700}, {30.800,30.800}, {30.950,30.950}, {31.050,31.040}, {31.200,31.190}, {31.350,31.340}, {34.000,33.725}, {37.290,36.094}, {38.690,37.494}, {42.060,39.920}, {43.350,41.210}, {43.460,41.320}, {43.650,41.510}, {44.100,41.834}, {44.110,41.843}, {44.410,42.143}, {45.300,42.944}, {46.700,44.344}, {48.200,45.694}, {48.400,45.894}, {48.500,45.994}, {48.900,46.282}, {51.750,49.132}, {53.150,50.532}, {54.700,52.082}, {56.450,53.342}, {256.450,253.342}}
local function remap2(t, v)
    for i = 1, #t - 1 do
        local a, b = t[i], t[i + 1]
        if v <= b[1] then return a[2] + (v - a[1]) * (b[2] - a[2]) / (b[1] - a[1]) end
    end
    return v
end

if not broken and next(props) and not LoadResourceFile(GetCurrentResourceName(), 'props_resized2.txt') then
    SaveResourceFile(GetCurrentResourceName(), 'props_save.backup2.json', raw, -1)
    local list = {}
    for _, p in pairs(props) do
        p.x = remap2(MX2, p.x + 3900.0) - 3900.0
        p.y = remap2(MY2, p.y)
        list[#list + 1] = p
    end
    if SaveResourceFile(GetCurrentResourceName(), FILE, json.encode(list), -1) then
        SaveResourceFile(GetCurrentResourceName(), 'props_resized2.txt', 'done', -1)
    end
end

-- nothing to move on a fresh install: mark it, so props placed from now on are never shifted
if not broken and not next(props) then
    SaveResourceFile(GetCurrentResourceName(), 'props_resized.txt', 'done', -1)
    SaveResourceFile(GetCurrentResourceName(), 'props_resized2.txt', 'done', -1)
end

local function list()
    local t = {}
    for _, p in pairs(props) do t[#t + 1] = p end
    return t
end

local function save()
    if broken then return end
    if not SaveResourceFile(GetCurrentResourceName(), FILE, json.encode(list()), -1) then
        print('^1[kv_policehq] could not write props_save.json, check folder permissions^0')
    end
end

local function allowed(src) return IsPlayerAceAllowed(src, 'kv.props') end

local function valid(d)
    return type(d) == 'table' and type(d.x) == 'number' and type(d.y) == 'number'
        and type(d.z) == 'number' and type(d.h) == 'number'
        and #(vector3(d.x, d.y, d.z) - CENTRE) <= RADIUS
end

RegisterNetEvent('kv_hqprops:request', function()
    TriggerClientEvent('kv_hqprops:all', source, list())
    TriggerClientEvent('kv_hqprops:allowed', source, allowed(source))
end)

RegisterNetEvent('kv_hqprops:open', function()
    local src = source
    if allowed(src) then TriggerClientEvent('kv_hqprops:open', src)
    else TriggerClientEvent('kv_hqprops:msg', src, 'You do not have permission to place props') end
end)

RegisterNetEvent('kv_hqprops:save', function(d)
    local src = source
    if not allowed(src) then return end
    if not valid(d) then return TriggerClientEvent('kv_hqprops:msg', src, 'Too far from the police HQ') end
    local p = d.id and props[d.id]
    if not p then
        if type(d.model) ~= 'string' or #d.model > 64 or not d.model:match('^[%w_]+$') then return end
        if #list() >= MAX_PROPS then return TriggerClientEvent('kv_hqprops:msg', src, 'Prop limit reached') end
        p = { id = nextId, model = d.model }
        nextId = nextId + 1
        props[p.id] = p
    end
    p.x, p.y, p.z, p.h = d.x, d.y, d.z, d.h
    if type(d.t) == 'number' and d.t >= -180.0 and d.t <= 180.0 then p.t = d.t ~= 0.0 and d.t or nil end
    if type(d.r) == 'number' and d.r >= -180.0 and d.r <= 180.0 then p.r = d.r ~= 0.0 and d.r or nil end
    for _, k in ipairs({ 'sx', 'sy', 'sz' }) do
        local v = d[k]
        if type(v) == 'number' and v >= 0.1 and v <= 10.0 then p[k] = v ~= 1.0 and v or nil end
    end
    p.floor = nil -- a moved prop is saved at its real position
    save()
    TriggerClientEvent('kv_hqprops:set', -1, p)
end)

RegisterNetEvent('kv_hqprops:delete', function(id)
    if not allowed(source) or not props[id] then return end
    props[id] = nil
    save()
    TriggerClientEvent('kv_hqprops:remove', -1, id)
end)
