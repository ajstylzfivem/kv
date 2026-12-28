local byHash = {}
local current = {}
local groups = {}

local function key(hash) return hash % 0x100000000 end

local function parse(code)
    local env = {}
    local chunk, err = load(code, '@config/weapons.lua', 't', env)
    if not chunk then return nil, err end
    local ok, runErr = pcall(chunk)
    if not ok then return nil, runErr end
    if type(env.Weapons) ~= 'table' then return nil, 'Weapons table missing' end

    -- remember the group headings and order so saving keeps the file tidy
    local found, group = {}, nil
    for line in code:gmatch('[^\n]+') do
        local title = line:match('^%s*%-%-%-%-+ (.-) %-%-%-%-+')
        if title then
            group = { title = title, names = {} }
            found[#found + 1] = group
        end
        local name = line:match("^%s*%['([%w_]+)'%]%s*=")
        if name and env.Weapons[name] then
            if not group then group = { title = 'OTHER', names = {} } found[1] = group end
            group.names[#group.names + 1] = name
        end
    end
    return env.Weapons, found
end

local function load_weapons()
    local res = GetCurrentResourceName()
    local code = LoadResourceFile(res, 'config/weapons.lua')
    -- a copy of the last save is kept outside the folder. A replaced weapons.lua gets
    -- those settings back, and keeps any weapons that are new in it
    local backup = GetResourceKvpString('weapons')
    local fresh
    if code and code:find('^%-%- Saved by the kv%-weapons editor') then
        SetResourceKvp('weapons', code)
    elseif backup then
        code, fresh = backup, code
    end
    if not code then return false, 'config/weapons.lua not found' end
    local weapons, parsed = parse(code)
    if not weapons then return false, parsed end

    if fresh then
        local added, addedGroups = parse(fresh)
        if not added then return false, addedGroups end
        for _, from in ipairs(addedGroups) do
            local to
            for _, g in ipairs(parsed) do if g.title == from.title then to = g end end
            for _, name in ipairs(from.names) do
                if not weapons[name] then
                    if not to then
                        to = { title = from.title, names = {} }
                        parsed[#parsed + 1] = to
                    end
                    to.names[#to.names + 1] = name
                    weapons[name] = added[name]
                end
            end
        end
    end
    groups = parsed

    for _, cfg in pairs(weapons) do
        cfg.headshot, cfg.limbs = cfg.headshot or -1, cfg.limbs or 1.0
        cfg.bodyHits = cfg.bodyHits or -1
        if cfg.lunge == nil then cfg.lunge = true end
        if cfg.takedowns == nil then cfg.takedowns = true end
    end
    current, byHash = weapons, {}
    for name, cfg in pairs(current) do byHash[key(joaat(name))] = cfg end
    return true
end

---------------- writing settings into the metas ----------------
local function read_json(path)
    local ok, data = pcall(json.decode, LoadResourceFile(GetCurrentResourceName(), path) or '')
    return ok and type(data) == 'table' and data or {}
end

-- where one weapon or component starts and ends inside a meta
local function block_of(text, name)
    local from = text:find('<Name>%s*' .. name .. '%s*</Name>')
    if not from then return end
    local next_item = text:find('<Item type="C', from, true)
    return from, (next_item or #text + 1) - 1
end

local function tag_value(text, name, tag)
    local from, to = block_of(text, name)
    if from then return tonumber(text:sub(from, to):match('<' .. tag .. '%s+value="([^"]*)"')) end
end

local function set_tag(text, name, tag, value)
    local from, to = block_of(text, name)
    local part = text:sub(from, to):gsub('(<' .. tag .. '%s+value=")[^"]*"', function(start) return start .. value .. '"' end, 1)
    return text:sub(1, from - 1) .. part .. text:sub(to + 1)
end

-- every weapon (or its magazine) that has an entry in one of our metas
local function targets(text, weapon)
    local found = {}
    if block_of(text, weapon) then found[1] = weapon end
    local clip = 'COMPONENT_' .. weapon:gsub('^WEAPON_', '') .. '_CLIP'
    for name in text:gmatch('<Name>%s*(' .. clip .. '[%w_]*)%s*</Name>') do found[#found + 1] = name end
    return found
end

local function write_metas(names)
    local res, originals, changed = GetCurrentResourceName(), read_json('meta/originals.json'), 0
    for _, file in ipairs(read_json('meta/index.json')) do
        local text = LoadResourceFile(res, 'meta/' .. file)
        if text then
            local before = text
            for _, weapon in ipairs(names) do
                local cfg = current[weapon]
                for _, name in ipairs(targets(text, weapon)) do
                    local function put(tag, make)
                        local now = tag_value(text, name, tag)
                        if not now then return end
                        local id = ('%s|%s|%s'):format(file, name, tag)
                        local base = originals[id] or now
                        local value = make(base)
                        if value == now then return end
                        originals[id] = base
                        text = set_tag(text, name, tag, tag == 'ClipSize' and ('%d'):format(value) or ('%.6f'):format(value))
                    end
                    put('ClipSize', function(base) return (cfg.clipSize or 0) > 0 and cfg.clipSize or base end)
                    if name == weapon then
                        put('Damage', function(base) return base * (cfg.damage or 1.0) end)
                        put('TimeBetweenShots', function(base) return math.max(base, (cfg.fireDelay or 0) / 1000) end)
                        put('WeaponRange', function(base) return (cfg.maxRange or 0) > 0 and cfg.maxRange or base end)
                        put('RecoilShakeAmplitude', function(base) return (cfg.shake or -1) >= 0 and cfg.shake or base end)
                    end
                end
            end
            if text ~= before then
                SaveResourceFile(res, 'meta/' .. file .. '.bak', before, -1)
                if SaveResourceFile(res, 'meta/' .. file, text, -1) then changed = changed + 1 end
            end
        end
    end
    if changed > 0 then SaveResourceFile(res, 'meta/originals.json', json.encode(originals), -1) end
    return changed
end

-- a value edited by hand on the Meta files page becomes the new starting point
local function forget_edited(file, old, new)
    local originals = read_json('meta/originals.json')
    for id in pairs(originals) do
        local f, name, tag = id:match('^(.-)|(.-)|(.+)$')
        if f == file and tag_value(old, name, tag) ~= tag_value(new, name, tag) then originals[id] = nil end
    end
    SaveResourceFile(GetCurrentResourceName(), 'meta/originals.json', json.encode(originals), -1)
end

-- tell clients the damage wanted, so a meta that is already loaded is not multiplied twice
local function synced()
    local originals, out = read_json('meta/originals.json'), {}
    for name, cfg in pairs(current) do out[name] = cfg end
    for id, base in pairs(originals) do
        local name = id:match('^.-|(WEAPON_[%w_]+)|Damage$')
        if name and current[name] then
            local copy = {}
            for k, v in pairs(current[name]) do copy[k] = v end
            copy.metaDamage = base * (copy.damage or 1.0)
            out[name] = copy
        end
    end
    return out
end

RegisterNetEvent('kv-weapons:request', function()
    TriggerClientEvent('kv-weapons:sync', source, synced())
end)

-- restricted: console, or players with the ace below
RegisterCommand('reloadweapons', function(src)
    local good, why = load_weapons()
    local msg = good and 'Weapons reloaded' or ('Reload failed: ' .. why)
    if good then TriggerClientEvent('kv-weapons:sync', -1, synced()) end
    print('[kv-weapons] ' .. msg)
    if src > 0 then TriggerClientEvent('chat:addMessage', src, { args = { 'kv-weapons', msg } }) end
end, true)

-- one Discord line per changed setting. In server.cfg: set kv_weapons_webhook "url"
local function log_change(src, title, before, after)
    local url = GetConvar('kv_weapons_webhook', '')
    if url == '' then return end
    local lines = {}
    for k, v in pairs(after) do
        local old, new = json.encode(before[k]), json.encode(v)
        if old ~= new then lines[#lines + 1] = ('%s: %s -> %s'):format(k, old, new) end
    end
    if #lines == 0 then return end
    local text = ('**%s** changed **%s**\n%s'):format(GetPlayerName(src), title, table.concat(lines, '\n'))
    PerformHttpRequest(url, function() end, 'POST', json.encode({ content = text:sub(1, 1900), allowed_mentions = { parse = {} } }), { ['Content-Type'] = 'application/json' })
end

-- block damage from disabled weapons and beyond maxRange
AddEventHandler('weaponDamageEvent', function(sender, data)
    local cfg = data.weaponType and byHash[key(data.weaponType)]
    if not cfg then return end
    if not cfg.enabled then return CancelEvent() end

    if (cfg.maxRange or 0) > 0 then
        local target = NetworkGetEntityFromNetworkId(data.hitGlobalId or (data.hitGlobalIds and data.hitGlobalIds[1]) or 0)
        if target ~= 0 and DoesEntityExist(target) then
            local dist = #(GetEntityCoords(GetPlayerPed(sender)) - GetEntityCoords(target))
            if dist > cfg.maxRange then CancelEvent() end
        end
    end
end)

---------------- in-game editor ----------------
local ACE = 'command.reloadweapons'

-- QBCore and Qbox admins already hold the 'admin' or 'god' ace
local function is_admin(src)
    return IsPlayerAceAllowed(src, ACE) or IsPlayerAceAllowed(src, 'admin') or IsPlayerAceAllowed(src, 'god')
end

-- field = { min, max } for numbers, or the expected type
local FIELDS = {
    { 'enabled', 'boolean' }, { 'damage', { 0, 10 } }, { 'headshot', { -1, 100 } }, { 'limbs', { 0, 5 } },
    { 'recoil', { 0, 10 } }, { 'sideRecoil', { 0, 10 } }, { 'shake', { -1, 10 } },
    { 'fireDelay', { 0, 5000 } }, { 'semiAuto', 'boolean' }, { 'clipSize', { 0, 9999 } },
    { 'maxRange', { 0, 2000 } }, { 'infiniteAmmo', 'boolean' },
    { 'tint', { -1, 31 } }, { 'attachments', 'list' }, { 'takedowns', 'boolean' }, { 'bodyHits', { -1, 100 } }, { 'lunge', 'boolean' },
}
local WHOLE = { fireDelay = true, clipSize = true, tint = true, bodyHits = true }

local function clean(input, old)
    local out = {}
    for _, f in ipairs(FIELDS) do
        local name, rule = f[1], f[2]
        local v = input[name]
        if rule == 'boolean' then
            if type(v) ~= 'boolean' then v = old[name] end
        elseif rule == 'list' then
            local list = {}
            for _, c in ipairs(type(v) == 'table' and v or {}) do
                if type(c) == 'string' and c:match('^COMPONENT_[%w_]+$') and #list < 12 then list[#list + 1] = c end
            end
            v = list
        else
            v = tonumber(v)
            if not v or v ~= v then v = old[name] end
            if v then
                v = math.max(rule[1], math.min(rule[2], v))
                if WHOLE[name] then v = math.floor(v) end
            end
        end
        out[name] = v
    end
    return out
end

local function serialise()
    local out = { '-- Saved by the kv-weapons editor. You can still edit this file by hand.', '', 'Weapons = {' }
    for _, group in ipairs(groups) do
        out[#out + 1] = ('\n    ---------------- %s ----------------'):format(group.title)
        for _, name in ipairs(group.names) do
            local cfg, parts = current[name], {}
            for _, f in ipairs(FIELDS) do
                local v = cfg[f[1]]
                if f[2] == 'list' then
                    local q = {}
                    for i, c in ipairs(v or {}) do q[i] = ("'%s'"):format(c) end
                    parts[#parts + 1] = ('%s = { %s }'):format(f[1], table.concat(q, ', '))
                elseif v ~= nil then
                    parts[#parts + 1] = ('%s = %s'):format(f[1], tostring(v))
                end
            end
            out[#out + 1] = ("    ['%s'] = {\n        %s,\n    },"):format(name, table.concat(parts, ',\n        '))
        end
    end
    out[#out + 1] = '}\n'
    return table.concat(out, '\n')
end

local function store_weapons()
    local text = serialise()
    local saved = SaveResourceFile(GetCurrentResourceName(), 'config/weapons.lua', text, -1)
    if saved then SetResourceKvp('weapons', text) end
    return saved
end

local ok, err = load_weapons()
if not ok then
    print('^1[kv-weapons] ' .. err .. '^7')
elseif not (LoadResourceFile(GetCurrentResourceName(), 'config/weapons.lua') or ''):find('^%-%- Saved by') and GetResourceKvpString('weapons') then
    store_weapons() -- write the merged settings back into the file
    print('[kv-weapons] restored your saved settings')
end

local LABELS = {}

local KINDS = {
    { 'CWeaponInfoBlob', 'weapon' }, { 'CWeaponComponentInfoBlob', 'comp' },
    { 'CWeaponModelInfo__InitDataList', 'arch' }, { 'CWeaponAnimationsSets', 'anim' },
}

local function meta_list()
    local raw = LoadResourceFile(GetCurrentResourceName(), 'meta/index.json')
    local ok, list = pcall(json.decode, raw or '[]')
    return ok and type(list) == 'table' and list or {}
end

-- attachment names for the bench: from ox_inventory and from our own component metas
local function component_list()
    local list = {}
    local code = GetResourceState('ox_inventory') ~= 'missing' and LoadResourceFile('ox_inventory', 'data/weapons.lua')
    local chunk = code and load(code:gsub('`([%w_]+)`', "'%1'"), '@ox weapons', 't', setmetatable({}, { __index = _G }))
    local ok, data = pcall(chunk or function() end)
    if ok and type(data) == 'table' then
        for _, item in pairs(data.Components or {}) do
            for _, name in ipairs(item.client and item.client.component or {}) do
                if type(name) == 'string' then list[#list + 1] = { name = name, label = item.label } end
            end
        end
    end
    for _, file in ipairs(meta_list()) do
        local text = LoadResourceFile(GetCurrentResourceName(), 'meta/' .. file) or ''
        for name in text:gmatch('<Name>%s*(COMPONENT_[%w_]+)%s*</Name>') do list[#list + 1] = { name = name } end
    end
    return list
end

local function payload() return { weapons = current, groups = groups, metas = meta_list(), labels = LABELS, components = component_list() } end

-- catches half-pasted files before they reach the game
local function xml_ok(text)
    local stack, roots = {}, 0
    local body = text:gsub('<!%-%-.-%-%->', ''):gsub('<%?.-%?>', '')
    for close, tag, rest in body:gmatch('<(/?)([%a_][%w_:%.%-]*)([^<>]*)>') do
        if close == '/' then
            if table.remove(stack) ~= tag then return false end
        else
            if #stack == 0 then roots = roots + 1 end
            if rest:sub(-1) ~= '/' then stack[#stack + 1] = tag end
        end
    end
    return #stack == 0 and roots == 1
end

-- adds new weapons to a category; with move = true also moves existing ones
local function add_weapons(names, title, move)
    local group
    for _, g in ipairs(groups) do if g.title == title then group = g end end
    if not group then group = { title = title, names = {} } end

    local added, changed = {}, false
    for _, name in ipairs(names) do
        local new = not current[name]
        if new then
            current[name] = {
                enabled = true, damage = 1.0, headshot = -1, limbs = 1.0, recoil = 0.0, sideRecoil = 0.0, shake = -1.0,
                fireDelay = 0, semiAuto = false, clipSize = 0, maxRange = 0,
                infiniteAmmo = false,
                tint = -1, attachments = {}, takedowns = true, bodyHits = -1, lunge = true,
            }
            added[#added + 1] = name
        end
        if new or move then
            for _, g in ipairs(groups) do
                for i = #g.names, 1, -1 do if g.names[i] == name then table.remove(g.names, i) end end
            end
            group.names[#group.names + 1] = name
            changed = true
        end
    end
    if not changed then return added end

    local known = false
    for _, g in ipairs(groups) do if g == group then known = true end end
    if not known then groups[#groups + 1] = group end
    for i = #groups, 1, -1 do if #groups[i].names == 0 then table.remove(groups, i) end end

    local res = GetCurrentResourceName()
    local before = LoadResourceFile(res, 'config/weapons.lua')
    if before then SaveResourceFile(res, 'config/weapons.backup.lua', before, -1) end
    local saved = store_weapons()
    load_weapons()
    if not saved then return {} end
    TriggerClientEvent('kv-weapons:sync', -1, synced())
    return added
end

local function weapon_names(text, into, seen)
    for found in text:gmatch('<Name>%s*(WEAPON_[%w_]+)%s*</Name>') do
        local name = found:upper()
        if not seen[name] then seen[name] = true into[#into + 1] = name end
    end
end

-- looks through other resources for weapon metas. Wildcard paths can only be guessed
-- weapon lists kv-weapons copies from. Add yours here if it lives somewhere else
local SOURCES = {
    { 'ox_inventory', 'data/weapons.lua' },
    { 'qbx_core', 'shared/weapons.lua' },
    { 'qb-core', 'shared/weapons.lua' },
}
local function category_of(name, info)
    local ammo = tostring(info.ammoname or info.ammotype or ''):lower():gsub('_', '-')
    local text = name .. ' ' .. tostring(info.label or ''):upper()
    local function has(...)
        for _, word in ipairs({ ... }) do if text:find(word, 1, true) then return true end end
        return false
    end
    if info.throwable then return 'THROWABLES AND MISC' end
    if has('LAUNCHER', 'MINIGUN', 'RPG') or ammo:find('rocket') or ammo:find('grenade') then return 'HEAVY' end
    if ammo:find('shotgun') or ammo:find('musket') or has('SHOTGUN') then return 'SHOTGUNS' end
    if ammo:find('sniper') or has('SNIPER', 'MARKSMAN') then return 'SNIPERS' end
    if has('SMG', 'PDW', 'UZI', 'MP5', 'MP7') then return 'SMGS' end
    if has('WEAPON_MG', 'COMBATMG', 'GUSENBERG', 'MACHINE GUN') then return 'MACHINE GUNS' end
    if ammo:find('rifle') or has('RIFLE', 'CARBINE') then return 'RIFLES' end
    for _, size in ipairs({ '9', '22', '38', '44', '45', '50' }) do
        if ammo == 'ammo-' .. size then return 'PISTOLS' end
    end
    if has('PISTOL', 'REVOLVER') then return 'PISTOLS' end
    if ammo == '' then return 'MELEE' end
    return 'THROWABLES AND MISC'
end

local function read_list(res, path)
    local code = LoadResourceFile(res, path)
    if not code then return {} end
    code = code:gsub('`([%w_]+)`', "'%1'") -- hashes are not needed here

    local env = setmetatable({ QBShared = {} }, { __index = _G })
    local chunk = load(code, '@' .. path, 't', env)
    if not chunk then return print(('^3[kv-weapons] could not read %s/%s^7'):format(res, path)) or {} end
    local ok, result = pcall(chunk)
    if not ok then return print(('^3[kv-weapons] could not run %s/%s^7'):format(res, path)) or {} end

    if type(result) == 'table' then return result.Weapons or result end
    return env.QBShared.Weapons or {}
end

local function sync_inventory()
    local found, seen = {}, {}
    for _, source_file in ipairs(SOURCES) do
        if GetResourceState(source_file[1]) ~= 'missing' then
            for k, info in pairs(read_list(source_file[1], source_file[2])) do
                if type(info) == 'table' then
                    local name = tostring(info.name or k):upper()
                    if name:match('^WEAPON_[%w_]+$') then
                        if info.label then LABELS[name] = LABELS[name] or info.label end
                        if not current[name] and not seen[name] then
                            seen[name] = true
                            local cat = category_of(name, info)
                            found[cat] = found[cat] or {}
                            found[cat][#found[cat] + 1] = name
                        end
                    end
                end
            end
        end
    end

    local total = 0
    if next(found) then
        local res = GetCurrentResourceName()
        local before = LoadResourceFile(res, 'config/weapons.lua')
        if before then SaveResourceFile(res, 'config/weapons.before-sync.lua', before, -1) end
        for cat, names in pairs(found) do
            table.sort(names)
            total = total + #add_weapons(names, cat)
        end
        print(('[kv-weapons] added %d weapons from your inventory'):format(total))
    end
    return total
end

AddEventHandler('onResourceStart', function(started)
    for _, source_file in ipairs(SOURCES) do
        if started == source_file[1] then sync_inventory() end
    end
end)

local function scan_addons()
    sync_inventory()
    local names, seen = {}, {}
    for r = 0, GetNumResources() - 1 do
        local res = GetResourceByFindIndex(r)
        if res and GetResourceState(res) == 'started' then
            for i = 0, GetNumResourceMetadata(res, 'data_file') - 1 do
                local kind = GetResourceMetadata(res, 'data_file', i)
                if kind == 'WEAPONINFO_FILE' or kind == 'WEAPONINFO_FILE_PATCH' then
                    local ok, path = pcall(json.decode, GetResourceMetadata(res, 'data_file_extra', i) or '')
                    if ok and type(path) == 'string' then
                        local tries = { path }
                        if path:find('*', 1, true) then
                            local dir = path:match('^([^%*]*/)') or ''
                            tries = { dir .. 'weapons.meta', dir .. 'weapon.meta', (path:gsub('%*%*/', ''):gsub('%*', '')) }
                        end
                        for _, p in ipairs(tries) do
                            local text = LoadResourceFile(res, p)
                            if text then weapon_names(text, names, seen) end
                        end
                    end
                end
            end
        end
    end
    add_weapons(names, 'ADDON')
end

-- picks up metas placed in this resource's meta folder, including ones added by hand
local function scan_own_metas()
    local res = GetCurrentResourceName()
    local list, known, changed = meta_list(), {}, false
    for _, file in ipairs(list) do known[file] = true end

    -- reading the folder is not allowed on every server build; index.json still works without it
    pcall(function()
        local dir = io.readdir(GetResourcePath(res) .. '/meta')
        for file in dir:lines() do
            if file:match('%.meta$') and not known[file] then
                list[#list + 1], known[file], changed = file, true, true
            end
        end
        dir:close()
    end)
    if changed then SaveResourceFile(res, 'meta/index.json', json.encode(list), -1) end

    local names, seen = {}, {}
    for _, file in ipairs(list) do
        if file:match('%.weapon%.meta$') then
            weapon_names(LoadResourceFile(res, 'meta/' .. file) or '', names, seen)
        end
    end
    local added = add_weapons(names, 'ADDON')
    if #added > 0 then print(('[kv-weapons] added %d weapons from the meta folder'):format(#added)) end
end

CreateThread(function()
    Wait(2000)
    scan_own_metas()
    scan_addons()
end)

local function reply(src, data)
    TriggerLatentClientEvent('kv-weapons:meta', src, 500000, data)
end

RegisterNetEvent('kv-weapons:metaOpen', function(file)
    local src = source
    if not is_admin(src) or type(file) ~= 'string' then return end
    file = file:gsub('%.meta$', ''):gsub('%.%a+$', '')
    if not file:match('^[%w_%-]+$') then return reply(src, { msg = 'Use letters, numbers, _ or - in the name' }) end
    for _, k in ipairs(KINDS) do
        local full = ('%s.%s.meta'):format(file, k[2])
        local text = LoadResourceFile(GetCurrentResourceName(), 'meta/' .. full)
        if text then return reply(src, { name = file, text = text, msg = 'Opened ' .. full }) end
    end
    reply(src, { msg = 'No meta file with that name' })
end)

RegisterNetEvent('kv-weapons:metaSave', function(file, text)
    local src = source
    if not is_admin(src) or type(file) ~= 'string' or type(text) ~= 'string' then return end
    file = file:gsub('%.meta$', ''):gsub('%.%a+$', '')
    if not file:match('^[%w_%-]+$') or #file > 50 then return reply(src, { msg = 'Use letters, numbers, _ or - in the name' }) end
    if #text > 1000000 or not xml_ok(text) then return reply(src, { msg = 'Not saved: the XML is incomplete or too big' }) end

    local kind
    for _, k in ipairs(KINDS) do
        if text:find('<' .. k[1], 1, true) then kind = k[2] break end
    end
    if not kind then return reply(src, { msg = 'Not saved: this is not a weapon meta' }) end

    local res = GetCurrentResourceName()
    local full = ('%s.%s.meta'):format(file, kind)
    local old = LoadResourceFile(res, 'meta/' .. full)
    if old then
        SaveResourceFile(res, 'meta/' .. full .. '.bak', old, -1)
        forget_edited(full, old, text)
    end
    if not SaveResourceFile(res, 'meta/' .. full, text, -1) then return reply(src, { msg = 'Could not write the file' }) end

    local list, found = meta_list(), false
    for _, n in ipairs(list) do if n == full then found = true end end
    if not found then
        list[#list + 1] = full
        SaveResourceFile(res, 'meta/index.json', json.encode(list), -1)
    end

    local names = {}
    if kind == 'weapon' then weapon_names(text, names, {}) end
    local added = add_weapons(names, 'ADDON')
    local data = payload()
    data.name = file
    data.msg = ('Saved %s (%d new weapons). In the server console: refresh, then ensure %s'):format(full, #added, res)
    reply(src, data)
end)

RegisterCommand('weaponeditor', function(src)
    if src == 0 then return print('[kv-weapons] use /weaponeditor in game') end
    if not is_admin(src) then return end
    scan_addons()
    TriggerClientEvent('kv-weapons:open', src, payload())
end, false)

RegisterNetEvent('kv-weapons:save', function(title, patch)
    local src = source
    if not is_admin(src) or type(patch) ~= 'table' then return end
    local group
    for _, g in ipairs(groups) do if g.title == title then group = g end end
    if not group and type(title) == 'string' and current[title] then group = { names = { title } } end
    if not group then return end

    local res = GetCurrentResourceName()
    local before = LoadResourceFile(res, 'config/weapons.lua')
    if before then SaveResourceFile(res, 'config/weapons.backup.lua', before, -1) end

    -- only the settings that were changed are applied, the rest stay per weapon
    for _, name in ipairs(group.names) do
        local old, merged = current[name], {}
        for k, v in pairs(old) do merged[k] = v end
        for k, v in pairs(patch) do merged[k] = v end
        current[name] = clean(merged, old)
        if name == group.names[1] then log_change(src, title, old, current[name]) end
    end
    local saved = store_weapons()
    load_weapons()
    local changed = saved and write_metas(group.names) or 0
    local note = changed > 0 and 'Meta updated. Restart the server to load it.' or 'No meta values changed.'
    if saved then TriggerClientEvent('kv-weapons:sync', -1, synced()) end
    TriggerClientEvent('kv-weapons:saved', src, saved and true or false, title, current, note)
end)
