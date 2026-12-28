local KV = exports['kv-core']:GetCoreObject()

CreateThread(function()
    MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_mechanic_ranks (id INT AUTO_INCREMENT PRIMARY KEY, shop_id INT NOT NULL, name VARCHAR(40) NOT NULL, pos INT NOT NULL, boss TINYINT NOT NULL DEFAULT 0)')
    MySQL.query.await('CREATE TABLE IF NOT EXISTS kv_mechanic_staff (shop_id INT NOT NULL, citizenid VARCHAR(50) NOT NULL, name VARCHAR(80) NOT NULL, rank_id INT NOT NULL, fired TINYINT NOT NULL DEFAULT 0, PRIMARY KEY (shop_id, citizenid))')
end)

local function charName(P)
    local c = P.PlayerData.charinfo or {}
    local n = ((c.firstname or '') .. ' ' .. (c.lastname or '')):gsub('^%s+', ''):gsub('%s+$', '')
    return n ~= '' and n or P.PlayerData.citizenid
end

local function shopJob(shop) return (shop.jobs or ''):match('[^,]+') or Config.DefaultJob end

local function online(cid)
    for _, id in ipairs(GetPlayers()) do
        local P = KV.Functions.GetPlayer(tonumber(id))
        if P and P.PlayerData.citizenid == cid then return P, tonumber(id) end
    end
end

-- is this player a boss of the shop (kv-core boss grade, or a boss rank made in the menu)? No location check.
local function bossRole(P, shop)
    local job = P.PlayerData.job or {}
    if not Mechanic.ShopHasJob(shop, job.name) then return false end
    if job.isboss or (type(job.grade) == 'table' and job.grade.isboss) then return true end
    return MySQL.scalar.await('SELECT r.boss FROM kv_mechanic_staff s JOIN kv_mechanic_ranks r ON r.id = s.rank_id WHERE s.shop_id = ? AND s.citizenid = ? AND s.fired = 0',
        { shop.id, P.PlayerData.citizenid }) == 1
end
Mechanic.IsShopBoss = bossRole      -- used by the till ("only bosses can discount")

local function isBoss(src, P, shop)
    if Mechanic.IsAdmin(src) then return true end
    if not Mechanic.AtBoss(src, shop.id) then return false end      -- bosses have to be at their boss menu spot
    return bossRole(P, shop)
end

local function ranksOf(shopId)
    local q = 'SELECT id, name, pos, boss FROM kv_mechanic_ranks WHERE shop_id = ? ORDER BY pos, id'
    local rows = MySQL.query.await(q, { shopId })
    if #rows == 0 then
        for i, r in ipairs(Config.Boss.Ranks) do
            MySQL.insert.await('INSERT INTO kv_mechanic_ranks (shop_id, name, pos, boss) VALUES (?,?,?,?)', { shopId, r.name, i, r.boss and 1 or 0 })
        end
        rows = MySQL.query.await(q, { shopId })
    end
    return rows
end

-- The price list mirrors the in-game menus (Performance, Body, Wheels & Tyres, Lights, Extras, Trim & Interior, Paint).
-- Each item is one thing a customer can buy; `fields` are the price paths (see Mechanic.PriceSlot) behind it.
local function priceList(shop)
    Mechanic.UsePrices(shop.prices)
    local out = {}
    local function field(path, label)
        local t, k = Mechanic.PriceSlot(Config.Prices, path)
        if not t then return nil end
        return { key = path, label = label, value = t[k], def = Mechanic.DefaultPrice(path) }
    end
    local function add(group, label, fields, hint)
        local f = {}
        for _, x in ipairs(fields) do if x then f[#f + 1] = x end end
        if #f > 0 then out[#out + 1] = { group = group, label = label, fields = f, hint = hint, tiered = #f == 2 and f[2].label == 'Per level' } end
    end
    local function part(group, label, n)       -- a mod slot: base price + price per level
        add(group, label, { field(('mod.%d.base'):format(n), 'Base'), field(('mod.%d.step'):format(n), 'Per level') })
    end
    local function one(group, label, path, hint)
        add(group, label, { field(path, 'Price') }, hint)
    end

    for _, m in ipairs({ { 11, 'Engine' }, { 12, 'Brakes' }, { 13, 'Transmission' }, { 15, 'Suspension' }, { 16, 'Armour' } }) do part('Performance', m[2], m[1]) end
    one('Performance', 'Turbo', 'toggle.18')

    for _, m in ipairs({ { 0, 'Spoiler' }, { 1, 'Front Bumper' }, { 2, 'Rear Bumper' }, { 3, 'Side Skirts' }, { 4, 'Exhaust' }, { 5, 'Roll Cage' },
        { 6, 'Grille' }, { 7, 'Bonnet' }, { 8, 'Left Fender' }, { 9, 'Right Fender' }, { 10, 'Roof' } }) do part('Body', m[2], m[1]) end

    for t = 0, 12 do
        if Config.WheelTypes[t] then one('Wheels & Tyres', Config.WheelTypes[t] .. ' wheels', 'wheels.' .. t) end
    end
    one('Wheels & Tyres', 'Any other wheel type', 'wheelDefault')
    one('Wheels & Tyres', 'Custom tyres', 'simple.tyres')
    one('Wheels & Tyres', 'Tyre smoke', 'toggle.20')

    one('Lights', 'Xenon headlights', 'toggle.22')
    one('Lights', 'Xenon colour', 'simple.xenoncol')
    one('Lights', 'Underglow kit', 'simple.neon')
    one('Lights', 'Underglow colour', 'simple.neoncol')

    part('Extras', 'Horn', 14)
    one('Extras', 'Window tint', 'simple.tint')
    one('Extras', 'Plate style', 'simple.plate')
    one('Extras', 'Livery', 'simple.livery')
    one('Extras', 'Vehicle extras', 'extra', 'Charged per extra switched on (Extra 1 to 12)')

    add('Trim & Interior', 'Every trim / interior slot', { field('modDefault.base', 'Base'), field('modDefault.step', 'Per level') },
        'Plate holder, dashboard, seats, steering wheel, trunk, aerial... all use this price')

    for _, cat in ipairs(Config.Paints or {}) do
        one('Paint', cat.label or cat.id, 'paint.' .. cat.id, cat.desc)
    end
    return out
end

-- any stackable item can go on a service (not weapons, or one-off items like IDs and receipts)
local function serviceItem(name)
    local it = KV.Shared.Items[name]
    if it and it.type ~= 'weapon' and not it.unique then return it end
end

local function withPart(shop, partId, list)
    local all = {}
    for _, p in ipairs(Config.Service.Parts) do
        local old = type(shop.service) == 'table' and shop.service[p.id] or nil
        if type(old) == 'table' then all[p.id] = old end
    end
    all[partId] = list
    return all
end

local function serviceData(shop)
    local parts, items = {}, {}
    for _, p in ipairs(Config.Service.Parts) do
        local list = Mechanic.ServiceAmounts(shop, p.id)
        for _, m in ipairs(list) do
            local it = KV.Shared.Items[m.name]
            if it then m.label = it.label end
        end
        parts[#parts + 1] = { id = p.id, label = p.label, list = list }
    end
    for name, it in pairs(KV.Shared.Items) do
        if serviceItem(name) then items[#items + 1] = { name = name, label = it.label or name } end
    end
    table.sort(items, function(a, b) return a.label:lower() < b.label:lower() end)
    return parts, items
end

local function payload(src, P, shopId, msg)
    local shops, list = Mechanic.Shops(), {}
    for _, s in pairs(shops) do if isBoss(src, P, s) then list[#list + 1] = { id = s.id, name = s.name } end end
    if #list == 0 then return { ok = false, error = 'Only a shop boss can use this, at the boss menu spot.' } end
    table.sort(list, function(a, b) return a.id < b.id end)
    local shop = shops[shopId]
    if not shop or not isBoss(src, P, shop) then shop = shops[list[1].id] end
    local ranks = ranksOf(shop.id)
    local staff = MySQL.query.await('SELECT citizenid, name, rank_id FROM kv_mechanic_staff WHERE shop_id = ? AND fired = 0 ORDER BY name', { shop.id })
    local seen, byCid = {}, {}
    for _, id in ipairs(GetPlayers()) do
        local T = KV.Functions.GetPlayer(tonumber(id))
        if T then byCid[T.PlayerData.citizenid] = T end
    end
    for _, s in ipairs(staff) do seen[s.citizenid] = true end
    -- people who already had the job before the boss menu existed
    for cid, T in pairs(byCid) do
        if not seen[cid] and Mechanic.ShopHasJob(shop, T.PlayerData.job and T.PlayerData.job.name) then
            staff[#staff + 1] = { citizenid = cid, name = charName(T), rank_id = 0 }
        end
    end
    -- extra info for the menu: the in-game job grade, online state, and which row is the viewer
    for _, s in ipairs(staff) do
        local T = byCid[s.citizenid]
        local j = T and T.PlayerData.job or nil
        local g = j and j.grade
        s.online = T ~= nil
        s.you = s.citizenid == P.PlayerData.citizenid
        s.grade = type(g) == 'table' and (g.name or g.label) or (j and (j.grade_label or j.gradeLabel)) or nil
    end
    table.sort(staff, function(a, b) return tostring(a.name):lower() < tostring(b.name):lower() end)
    local defaults = Mechanic.DiscountDefaults()
    local serviceList, serviceItems = serviceData(shop)
    return {
        ok = true, msg = msg, shop = shop.id, shops = list, ranks = ranks, staff = staff, prices = priceList(shop), currency = Config.Currency,
        discounts = Mechanic.ShopDiscounts(shop), discountDefaults = defaults,
        limits = { job = Config.Boss.MaxJobDiscount, till = Config.Boss.MaxTillPercent, presets = Config.Boss.MaxPresets, jobs = Config.Boss.MaxJobs,
            named = Config.Boss.MaxNamed, nameLen = Config.Boss.MaxNameLen },
        service = serviceList, serviceItems = serviceItems,
        serviceMax = Config.Service.MaxAmount, serviceMaxItems = Config.Service.MaxItems,
        shopJobs = shop.jobs ~= '' and shop.jobs or Config.DefaultJob,
    }
end

KV.Functions.CreateCallback('kv-mechanic:boss', function(src, cb, d)
    local P = KV.Functions.GetPlayer(src)
    if not P or type(d) ~= 'table' then return cb({ ok = false, error = 'Try again.' }) end
    local shop = Mechanic.Shops()[tonumber(d.shop) or 0]
    local act = d.act
    if act == 'open' then return cb(payload(src, P, tonumber(d.shop))) end
    if not shop or not isBoss(src, P, shop) then return cb({ ok = false, error = 'You are not the boss of this shop.' }) end
    local function fail(e) cb({ ok = false, error = e }) end
    local function done(msg) cb(payload(src, P, shop.id, msg)) end
    local rank
    for _, r in ipairs(ranksOf(shop.id)) do if r.id == tonumber(d.rank) then rank = r end end
    local name = tostring(d.name or ''):gsub('%c', ''):sub(1, 40)

    if act == 'hire' then
        local T = KV.Functions.GetPlayer(tonumber(d.player) or 0)
        if not T then return fail('No player online with that ID.') end
        if not rank then return fail('Pick a rank.') end
        if T.Functions.SetJob(shopJob(shop), 0) == false then return fail('That job does not exist in kv-core.') end
        MySQL.query.await('REPLACE INTO kv_mechanic_staff (shop_id, citizenid, name, rank_id, fired) VALUES (?,?,?,?,0)', { shop.id, T.PlayerData.citizenid, charName(T), rank.id })
        return done(charName(T) .. ' hired.')
    elseif act == 'rank' or act == 'fire' then
        local cid = tostring(d.citizenid or '')
        if cid == P.PlayerData.citizenid then return fail('You cannot change your own job here.') end
        local row = MySQL.single.await('SELECT name FROM kv_mechanic_staff WHERE shop_id = ? AND citizenid = ?', { shop.id, cid })
        local T = online(cid)
        if not row and not (T and Mechanic.ShopHasJob(shop, T.PlayerData.job and T.PlayerData.job.name)) then return fail('They do not work here.') end
        local who = row and row.name or charName(T)
        if act == 'rank' and not rank then return fail('Pick a rank.') end
        MySQL.query.await('REPLACE INTO kv_mechanic_staff (shop_id, citizenid, name, rank_id, fired) VALUES (?,?,?,?,?)',
            { shop.id, cid, who, rank and rank.id or 0, act == 'fire' and 1 or 0 })
        return done(who .. (act == 'fire' and ' fired.' or (' is now ' .. rank.name .. '.')))
    elseif act == 'rankAdd' then
        if name == '' then return fail('Type a rank name.') end
        MySQL.insert.await('INSERT INTO kv_mechanic_ranks (shop_id, name, pos, boss) VALUES (?,?,?,?)', { shop.id, name, math.floor(tonumber(d.pos) or 1), d.boss and 1 or 0 })
        return done('Rank added.')
    elseif act == 'rankDelete' then
        if not rank then return fail('Rank not found.') end
        if (MySQL.scalar.await('SELECT COUNT(*) FROM kv_mechanic_staff WHERE rank_id = ? AND fired = 0', { rank.id }) or 0) > 0 then
            return fail('Move the staff off that rank first.')
        end
        MySQL.query.await('DELETE FROM kv_mechanic_ranks WHERE id = ?', { rank.id })
        return done('Rank deleted.')
    elseif act == 'discounts' then
        local inp = type(d.disc) == 'table' and d.disc or {}
        local B = Config.Boss
        local out = { jobs = {}, presets = {} }

        -- job discounts: { jobname = percent }
        local n = 0
        for raw, pct in pairs(type(inp.jobs) == 'table' and inp.jobs or {}) do
            local j = tostring(raw):gsub('[^%w_%-]', ''):lower():sub(1, 30)
            local v = math.floor((tonumber(pct) or -1) + 0.5)
            if j == '' then return fail('A job discount has no job name.') end
            if v < 0 or v > B.MaxJobDiscount then return fail(('Job discounts go from 0 to %d%%.'):format(B.MaxJobDiscount)) end
            if v > 0 then
                n = n + 1
                if n > B.MaxJobs then return fail('Too many job discounts.') end
                out.jobs[j] = v
            end
        end

        -- till limits
        local maxP = math.floor(tonumber(inp.maxPercent) or -1)
        if maxP < 1 or maxP > B.MaxTillPercent then return fail(('The till maximum must be 1 to %d%%.'):format(B.MaxTillPercent)) end
        out.maxPercent = maxP

        -- quick buttons: whole percents, no repeats, nothing above the maximum
        local seenP = {}
        for _, v in ipairs(type(inp.presets) == 'table' and inp.presets or {}) do
            local p = math.floor(tonumber(v) or 0)
            if p < 1 or p > maxP then return fail(('Quick buttons must be between 1 and %d%% (the till maximum).'):format(maxP)) end
            if not seenP[p] then seenP[p] = true out.presets[#out.presets + 1] = p end
        end
        if #out.presets > B.MaxPresets then return fail(('You can have up to %d quick buttons.'):format(B.MaxPresets)) end
        table.sort(out.presets)

        -- saved discounts: { name, pct }. The id is made from the name, so it stays the same when a percentage is edited.
        out.named = {}
        local seenN = {}
        for _, it in ipairs(type(inp.named) == 'table' and inp.named or {}) do
            local nm = ((tostring(type(it) == 'table' and it.name or ''):gsub('%c', '')):gsub('^%s+', ''):gsub('%s+$', '')):sub(1, B.MaxNameLen)
            local pct = math.floor((tonumber(type(it) == 'table' and it.pct) or 0) + 0.5)
            if nm == '' then return fail('A saved discount needs a name.') end
            local id = nm:lower():gsub('[^%w]+', '-'):gsub('^%-+', ''):gsub('%-+$', '')
            if id == '' then id = 'discount' end
            if seenN[id] then return fail(('You already have a discount called "%s".'):format(nm)) end
            if pct < 1 or pct > maxP then return fail(('"%s" must be between 1 and %d%% (the till maximum).'):format(nm, maxP)) end
            seenN[id] = true
            out.named[#out.named + 1] = { id = id, name = nm, pct = pct }
        end
        if #out.named > B.MaxNamed then return fail(('You can save up to %d discounts.'):format(B.MaxNamed)) end

        out.allowCustom = inp.allowCustom == true
        out.allowFlat = inp.allowFlat == true
        out.bossOnly = inp.bossOnly == true
        if not out.allowCustom and #out.presets == 0 and #out.named == 0 then
            return fail('Keep at least one way to discount: a quick button, a saved discount, or custom percentages.')
        end

        MySQL.query.await('REPLACE INTO kv_mechanic_discounts (shop_id, data) VALUES (?,?)', { shop.id, json.encode(out) })
        Mechanic.Reload()
        return done('Discounts saved.')
    elseif act == 'service' then
        if not Mechanic.ServicePart(d.part) then return fail('Unknown part.') end
        local inp = type(d.amounts) == 'table' and d.amounts or {}
        local out, count = {}, 0
        for name, raw in pairs(inp) do
            local it = serviceItem(name)
            if not it then return fail('That item cannot be used in a service.') end
            local v = tonumber(raw)
            if not v or v ~= math.floor(v) or v < 1 or v > Config.Service.MaxAmount then
                return fail(('%s must be a whole number from 1 to %d.'):format(it.label, Config.Service.MaxAmount))
            end
            out[name] = math.floor(v)
            count = count + 1
        end
        if count == 0 then return fail('A service has to need at least one item.') end
        if count > Config.Service.MaxItems then return fail(('A service can use up to %d items.'):format(Config.Service.MaxItems)) end
        MySQL.query.await('REPLACE INTO kv_mechanic_service (shop_id, data) VALUES (?,?)', { shop.id, json.encode(withPart(shop, d.part, out)) })
        Mechanic.Reload()
        return done('Service list saved.')
    elseif act == 'serviceReset' then
        if not Mechanic.ServicePart(d.part) then return fail('Unknown part.') end
        MySQL.query.await('REPLACE INTO kv_mechanic_service (shop_id, data) VALUES (?,?)', { shop.id, json.encode(withPart(shop, d.part, nil)) })
        Mechanic.Reload()
        return done('Service list reset to the default.')
    elseif act == 'discountsReset' then
        MySQL.query.await('DELETE FROM kv_mechanic_discounts WHERE shop_id = ?', { shop.id })
        Mechanic.Reload()
        return done('Discounts reset to the defaults.')
    elseif act == 'prices' then
        Mechanic.UsePrices()
        local list = type(d.list) == 'table' and d.list or {}
        if #list == 0 or #list > 300 then return fail('Nothing to save.') end
        local prices = shop.prices or {}
        local nextPrices = {}
        for k, v in pairs(prices) do nextPrices[k] = v end
        for _, it in ipairs(list) do
            local v = math.floor(tonumber(type(it) == 'table' and it.value) or -1)
            if type(it) ~= 'table' or type(it.key) ~= 'string' or not Mechanic.PriceSlot(Config.Prices, it.key) or v < 0 or v > Config.Boss.MaxPrice then
                return fail('Enter a valid price.')
            end
            nextPrices[it.key] = v
        end
        MySQL.query.await('REPLACE INTO kv_mechanic_prices (shop_id, prices) VALUES (?,?)', { shop.id, json.encode(nextPrices) })
        Mechanic.Reload()
        return done(#list == 1 and 'Price saved.' or (#list .. ' prices saved.'))
    elseif act == 'price' then
        Mechanic.UsePrices()
        local v = math.floor(tonumber(d.value) or -1)
        if not Mechanic.PriceSlot(Config.Prices, d.key) or v < 0 or v > Config.Boss.MaxPrice then return fail('Enter a valid price.') end
        local prices = shop.prices or {}
        prices[d.key] = v
        MySQL.query.await('REPLACE INTO kv_mechanic_prices (shop_id, prices) VALUES (?,?)', { shop.id, json.encode(prices) })
        Mechanic.Reload()
        return done('Price saved.')
    end
    fail('Unknown action.')
end)

-- fired staff lose the job (straight away if online, otherwise next time they are)
CreateThread(function()
    while true do
        Wait(5000)
        for _, r in ipairs(MySQL.query.await('SELECT shop_id, citizenid FROM kv_mechanic_staff WHERE fired = 1') or {}) do
            local P = online(r.citizenid)
            local shop = Mechanic.Shops()[r.shop_id]
            if P then
                if shop and Mechanic.ShopHasJob(shop, P.PlayerData.job and P.PlayerData.job.name) then P.Functions.SetJob('unemployed', 0) end
                MySQL.query.await('DELETE FROM kv_mechanic_staff WHERE shop_id = ? AND citizenid = ?', { r.shop_id, r.citizenid })
            end
        end
    end
end)
