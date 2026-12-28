local KV = exports['kv-core']:GetCoreObject()

local isOpen, opening = false, false
local worn = {}           -- what the server says is worn right now: { serial, kind, metal, gem, grade, broken }
local fx = {}             -- bonus levels from the worn pieces: { hardening = 2, ... }
local origin = nil

local kindByItem = {}
for id, k in pairs(Config.Kinds) do kindByItem[k.item] = id end
for name, v in pairs(Config.PieceItems) do kindByItem[name] = v.kind end

-- tooltips in our panels only show the traits
local function showInfo(i) return { traits = type(i) == 'table' and i.traits or nil } end

local function notify(text, kind) KV.Functions.Notify(text, kind or 'info', 4000) end

-- the tablet the staff member holds while a till is open
local tablet = { prop = nil, dict = nil }

local function stopTablet()
    local ped = PlayerPedId()
    if tablet.dict then StopAnimTask(ped, tablet.dict, Config.Till.Anim.clip, 1.0) end
    if tablet.prop and DoesEntityExist(tablet.prop) then DeleteEntity(tablet.prop) end
    tablet.prop, tablet.dict = nil, nil
end

local function startTablet()
    stopTablet()
    local a, ped = Config.Till.Anim, PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then return end
    RequestAnimDict(a.dict)
    local model = joaat(a.prop)
    RequestModel(model)
    local t = GetGameTimer() + 3000
    while (not HasAnimDictLoaded(a.dict) or not HasModelLoaded(model)) and GetGameTimer() < t do Wait(10) end
    if HasAnimDictLoaded(a.dict) then
        TaskPlayAnim(ped, a.dict, a.clip, 3.0, 3.0, -1, 49, 0, false, false, false)
        tablet.dict = a.dict
    end
    if HasModelLoaded(model) then
        local c = GetEntityCoords(ped)
        local prop = CreateObject(model, c.x, c.y, c.z + 0.2, true, true, false)
        AttachEntityToEntity(prop, ped, GetPedBoneIndex(ped, a.bone), a.pos.x, a.pos.y, a.pos.z, a.rot.x, a.rot.y, a.rot.z, true, true, false, true, 1, true)
        SetModelAsNoLongerNeeded(model)
        tablet.prop = prop
    end
end


local function setHud(visible)
    DisplayRadar(visible)
    if GetResourceState('kv-hud') == 'started' then
        pcall(function() exports['kv-hud']:SetHudVisible(visible) end)
    end
end

-- ---------------------------------------------------------------------------------------------
-- The little squares above the health icon
-- ---------------------------------------------------------------------------------------------
local function hudPos()
    local saved = GetResourceKvpString('hud')
    if saved then
        local ok, t = pcall(json.decode, saved)
        if ok and type(t) == 'table' and tonumber(t.x) and tonumber(t.b) then return tonumber(t.x), tonumber(t.b) end
    end
    return Config.Hud.shiftX, Config.Hud.bottom
end

local function gradeColor(name)
    for _, g in ipairs(Config.Grades) do
        if g.name == name then return g.color end
    end
    return nil
end

local function pushHud()
    local items = {}
    for _, w in ipairs(worn) do
        local k = Config.Kinds[w.kind]
        local m = Config.Metals[w.metal]
        local g = w.gem and Config.Gems[w.gem]
        items[#items + 1] = {
            icon = k and k.icon or 'ring', metal = m and m.color or '#c9d3e0', gem = nil,
            edge = w.traitColor or nil, broken = w.broken and true or false,   -- square colour = the piece's primary (first) trait
            -- the fill and the number = how full the main trait is (its roll against the top of its range); Config.Hud.ShowBonus shows the bonus itself
            pct = w.hudPct or w.pct, appraised = w.appraised and true or false,
            label = Config.Hud.ShowBonus and w.hudVal and ('%s%%'):format(tostring(w.hudVal)) or nil,
            title = ('%s%s%s'):format(m and m.label .. ' ' or '', k and k.label or 'Jewelry',
                w.appraised and (' · %s +%s%% · %s · %d%% condition'):format(w.traitLabel or '', tostring(w.hudVal or 0), w.grade or '', w.cond or 100) or ' · unappraised'),
        }
    end
    local x, b = hudPos()
    SendNUIMessage({ action = 'hud', items = items, x = x, bottom = b, size = Config.Hud.size, gap = Config.Hud.gap })
end

RegisterCommand('jewelryhud', function(_, args)
    if args[1] == 'reset' then
        DeleteResourceKvp('hud')
        notify('Jewelry squares back to the default spot.', 'info')
    else
        local x, b = tonumber(args[1]), tonumber(args[2])
        if not (x and b) then
            local cx, cb = hudPos()
            return notify(('Usage: /jewelryhud <shiftX> <bottom>   (now %d %d, /jewelryhud reset)'):format(cx, cb), 'info')
        end
        SetResourceKvp('hud', json.encode({ x = x, b = b }))
        notify(('Jewelry squares moved: %d %d'):format(x, b), 'success')
    end
    pushHud()
end, false)

-- ---------------------------------------------------------------------------------------------
-- Bonuses (the server decides the levels, these apply them)
-- ---------------------------------------------------------------------------------------------
local appliedDefense, appliedRun = false, false

local function applyDefense()
    local reduction = Config.Hardening.ReducesDamage and math.min(Config.MaxReduction, (fx.hardening or 0) / 100) or 0
    if reduction > 0 then
        local mod = 1.0 - reduction
        SetPlayerWeaponDefenseModifier(PlayerId(), mod)
        SetPlayerMeleeWeaponDefenseModifier(PlayerId(), mod)
        appliedDefense = true
    elseif appliedDefense then
        SetPlayerWeaponDefenseModifier(PlayerId(), 1.0)
        SetPlayerMeleeWeaponDefenseModifier(PlayerId(), 1.0)
        appliedDefense = false
    end
end

RegisterNetEvent('kv-jewelry:client:refresh', function(list, levels)
    worn = type(list) == 'table' and list or {}
    fx = type(levels) == 'table' and levels or {}
    applyDefense()
    pushHud()
end)

-- /jewelryfx: prints what your worn jewelry is doing RIGHT NOW (the totals after the caps) to the F8 console, so every ability can be checked
RegisterCommand('jewelryfx', function()
    local lines, any = {}, false
    local function add(t) lines[#lines + 1] = t; any = true end
    local v
    v = fx.hardening or 0;    if v > 0 then add(('Hardening %.1f%%: +%d armour every %.1f s, up to %d%s'):format(v, math.max(1, math.floor(v * Config.Hardening.RegenPerPercent + 0.5)), Config.Hardening.ArmourInterval / 1000, Config.Hardening.MaxArmour, Config.Hardening.ReducesDamage and (', and %.0f%% less damage taken'):format(math.min(Config.MaxReduction, v / 100) * 100) or '')) end
    v = fx.revitalising or 0; if v > 0 then add(('Revitalising %.1f%%: heals %.1f HP every %.1f s while hurt'):format(v, v, Config.RegenInterval / (1 + v * Config.RegenSpeedPerPercent) / 1000)) end
    v = fx.civility or 0;     if v > 0 then add(('Civility %.1f%%: stress -%.1f every %d s'):format(v, v * Config.Rates.CivilityPerPercent, Config.Rates.Interval / 1000)) end
    v = fx.endurance or 0;    if v > 0 then add(('Stamina %.1f%%: +%.1f%% stamina per second while sprinting'):format(v, math.min(100, v))) end
    v = fx.fleet or 0;        if v > 0 then add(('Agility %.1f%%: run speed +%.1f%% (max +%.0f%%)'):format(v, math.min(Config.MaxRunBoost * 100, v), Config.MaxRunBoost * 100)) end
    v = (fx.focus or 0) + (fx.charisma or 0)
    if v > 0 then add(('Focus %.1f%% + Charisma %.1f%%: jail time -%.1f%% (only if the jail script calls exports["kv-jewelry"]:ReduceJailTime)'):format(fx.focus or 0, fx.charisma or 0, math.min(v, Config.Jail.MaxReduction))) end
    print('^3[kv-jewelry] worn bonuses^7')
    if not any then print('  none: nothing appraised and unbroken is in the Jewelry pouch') end
    for _, l in ipairs(lines) do print('  ' .. l) end
    notify(any and ('%d jewelry bonus(es) active. Details in the F8 console.'):format(#lines) or 'No jewelry bonuses active.', any and 'success' or 'error')
end, false)

-- fleet (agility): the boost builds up slowly while you run, up to the worn %, and fades when you stop
CreateThread(function()
    local cur = 0.0
    while true do
        local lvl = fx.fleet or 0
        local target = 0.0
        if lvl > 0 then
            local ped = PlayerPedId()
            if IsPedRunning(ped) or IsPedSprinting(ped) then target = math.min(Config.MaxRunBoost, lvl / 100) end
        end
        if target > cur then
            -- reach the full boost in RampSeconds, a bit quicker the higher the %
            local step = (Config.MaxRunBoost / Config.Fleet.RampSeconds) * (0.5 + (fx.fleet or 0) / 10) * (GetFrameTime())
            cur = math.min(target, cur + step)
        elseif target < cur then
            cur = math.max(target, cur - (Config.MaxRunBoost / Config.Fleet.FadeSeconds) * GetFrameTime())
        end
        if cur > 0.0005 or lvl > 0 then
            SetRunSprintMultiplierForPlayer(PlayerId(), 1.0 + cur)
            appliedRun = true
            Wait(0)
        else
            if appliedRun then
                SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
                appliedRun = false
            end
            Wait(500)
        end
    end
end)

-- hardening: body armour. The ceiling and the speed both follow the % of the worn pieces.
CreateThread(function()
    while true do
        Wait(Config.Hardening.ArmourInterval)
        local lvl = fx.hardening or 0
        if lvl > 0 then
            local ped = PlayerPedId()
            local ceiling = Config.Hardening.MaxArmour
            local armour = GetPedArmour(ped)
            if armour < ceiling and not IsEntityDead(ped) and LocalPlayer.state.kvaLocked ~= true then
                local add = lvl * Config.Hardening.RegenPerPercent
                SetPedArmour(ped, math.min(ceiling, armour + math.max(1, math.floor(add + math.random()))))
            end
        end
    end
end)

-- revitalising: health regeneration, faster the higher the %
CreateThread(function()
    while true do
        local lvl = fx.revitalising or 0
        Wait(lvl > 0 and math.floor(Config.RegenInterval / (1 + lvl * Config.RegenSpeedPerPercent)) or 1000)
        if lvl > 0 then
            local ped = PlayerPedId()
            local hp, max = GetEntityHealth(ped), GetEntityMaxHealth(ped)
            -- not while dead / down (kv-ambulance sets kvaLocked), and only while below full
            if hp > 105 and hp < max and not IsEntityDead(ped) and LocalPlayer.state.kvaLocked ~= true then
                local heal = (max - 100) * lvl / 100   -- % of max health, fractions are rolled so 0.6 HP heals 1 HP six times in ten
                SetEntityHealth(ped, math.min(max, hp + math.floor(heal + math.random())))
            end
        end
    end
end)

-- endurance: stamina refills while sprinting
CreateThread(function()
    while true do
        Wait(1000)
        local lvl = fx.endurance or 0
        if lvl > 0 and IsPedSprinting(PlayerPedId()) then
            RestorePlayerStamina(PlayerId(), math.min(1.0, lvl / 100))
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    SetPlayerWeaponDefenseModifier(PlayerId(), 1.0)
    SetPlayerMeleeWeaponDefenseModifier(PlayerId(), 1.0)
    SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
    stopTablet()
    if isOpen then SetNuiFocus(false, false) end
end)

-- tell the server we are here so it can send what is worn (on spawn and when this resource restarts)
AddEventHandler('KV:Client:OnPlayerSpawned', function() TriggerServerEvent('kv-jewelry:server:ready') end)
CreateThread(function()
    Wait(3000)
    TriggerServerEvent('kv-jewelry:server:ready')
    pushHud()
end)

-- ---------------------------------------------------------------------------------------------
-- The bench
-- ---------------------------------------------------------------------------------------------
local function closeBench()
    if not isOpen then return end
    isOpen = false
    stopTablet()
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
    setHud(true)
end

local function openBench(bossMenu)
    if isOpen or opening then return end
    opening = true
    SetTimeout(5000, function() opening = false end)

    KV.Functions.TriggerCallback('kv-jewelry:open', function(res)
        opening = false
        if isOpen then return end
        if not res or not res.ok then return notify(res and res.error or 'The jeweller is closed right now.', 'error') end

        isOpen = true
        origin = GetEntityCoords(PlayerPedId())
        setHud(false)
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'open', cfg = res.cfg, data = res.data, bossOnly = res.bossOnly and true or false })

        CreateThread(function()
            while isOpen do
                Wait(500)
                local ped = PlayerPedId()
                if IsEntityDead(ped) or #(GetEntityCoords(ped) - origin) > 8.0 then closeBench() end
            end
        end)
    end, { boss = bossMenu and true or false })
end

-- watches a till / pay screen: closes it when you walk away or go down
local function watchDistance(limit)
    CreateThread(function()
        while isOpen do
            Wait(500)
            local ped = PlayerPedId()
            if IsEntityDead(ped) or #(GetEntityCoords(ped) - origin) > limit then closeBench() end
        end
    end)
end

-- staff till: tablet out, custom till screen
local function openTill()
    if isOpen or opening then return end
    opening = true
    SetTimeout(5000, function() opening = false end)
    KV.Functions.TriggerCallback('kv-jewelry:till:open', function(res)
        opening = false
        if isOpen then return end
        if not res or not res.ok then return notify(res and res.error or 'The till is closed right now.', 'error') end
        isOpen = true
        origin = GetEntityCoords(PlayerPedId())
        setHud(false)
        CreateThread(startTablet)
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'open', mode = 'till', cfg = res.cfg, data = res.data })
        watchDistance(8.0)
    end)
end

-- customer at the front desk: pay the order a staff member sent
local pendingOrder = nil      -- { text } while this player has an unpaid order (set by the server)
RegisterNetEvent('kv-jewelry:client:order', function(o) pendingOrder = type(o) == 'table' and o or nil end)

local function openPayOrder()
    if isOpen or opening then return end
    opening = true
    SetTimeout(5000, function() opening = false end)
    KV.Functions.TriggerCallback('kv-jewelry:order:get', function(res)
        opening = false
        if isOpen then return end
        if not res or not res.ok then return notify(res and res.error or 'You have no payment request.', 'error') end
        isOpen = true
        origin = GetEntityCoords(PlayerPedId())
        setHud(false)
        SetNuiFocus(true, true)
        SendNUIMessage({ action = 'open', mode = 'pay', cfg = res.cfg, data = res.data })
        watchDistance(6.0)
    end)
end

AddEventHandler('kv-jewelry:till', openTill)
AddEventHandler('kv-jewelry:payorder', openPayOrder)

exports('OpenBench', function() openBench(false) end)
AddEventHandler('kv-jewelry:open', function() openBench(false) end)
AddEventHandler('kv-jewelry:openBoss', function() openBench(true) end)

RegisterNUICallback('close', function(_, cb)
    cb({})
    closeBench()
end)

local function proxy(nuiName, serverName)
    RegisterNUICallback(nuiName, function(data, cb)
        KV.Functions.TriggerCallback(serverName, function(res)
            cb(res or { ok = false, error = 'No response from the jeweller. Try again.' })
        end, data)
    end)
end

proxy('refresh', 'kv-jewelry:refresh')
proxy('craft', 'kv-jewelry:craft')
-- Appraise / Repair: the server checks everything, then the bench closes and a stash with several slots opens beside the inventory
local openStash
local function stashRoute(nuiName, serverName, mode)
    RegisterNUICallback(nuiName, function(data, cb)
        KV.Functions.TriggerCallback(serverName, function(res)
            res = res or { ok = false, error = 'No response from the jeweller. Try again.' }
            cb(res)
            if res.ok then
                closeBench()
                SetTimeout(150, function() openStash(mode) end)
            end
        end, data)
    end)
end
stashRoute('appraise', 'kv-jewelry:appraise', 'appraise')
stashRoute('repair', 'kv-jewelry:repair', 'repair')

proxy('customer', 'kv-jewelry:customer')
proxy('collect', 'kv-jewelry:collect')
proxy('setPrices', 'kv-jewelry:setPrices')
proxy('setTimes', 'kv-jewelry:setTimes')
proxy('addDiscount', 'kv-jewelry:addDiscount')
proxy('removeDiscount', 'kv-jewelry:removeDiscount')
proxy('hireCheck', 'kv-jewelry:hire:check')
proxy('hire', 'kv-jewelry:hire')
proxy('tillSend', 'kv-jewelry:till:send')
proxy('tillCancel', 'kv-jewelry:till:cancel')
proxy('orderPay', 'kv-jewelry:order:pay')
proxy('orderDecline', 'kv-jewelry:order:decline')

-- shops: kv-notify prompts at the benches and the front desks (walk up: "!", E, then Enter for the bench), and the map blips.
-- Blips, benches and desks are separate lists (Config.Shops), a shop can have as many blips as it likes.
-- the "!" for a bench only shows for the jobs the shop is locked to (the server checks again when the bench opens)
local function mayUse(shop)
    if type(shop.jobs) ~= 'table' or #shop.jobs == 0 then return true end
    local job = (KV.Functions.GetPlayerData() or {}).job or {}
    if Config.RequireDuty and not job.onduty then return false end
    for _, name in ipairs(shop.jobs) do
        if job.name == name then return true end
    end
    return false
end

local function isBossClient()
    local job = (KV.Functions.GetPlayerData() or {}).job or {}
    return (job.isboss or (type(job.grade) == 'table' and job.grade.isboss)) and true or false
end

local function registerZones()
    for _, shop in ipairs(Config.Shops) do
        for i, b in ipairs(shop.benches or {}) do
            exports['kv-notify']:AddZone(('kv-jewelry:bench:%s:%d'):format(shop.id, i), {
                coords = Config.Coords(b), radius = Config.InteractRadius, text = Config.PromptText,
                key = Config.Key, style = 'alert', onSelect = 'kv-jewelry:open',
                canShow = function() return mayUse(shop) end,
            })
        end
        for i, b in ipairs(shop.bosses or {}) do
            exports['kv-notify']:AddZone(('kv-jewelry:boss:%s:%d'):format(shop.id, i), {
                coords = Config.Coords(b), radius = Config.InteractRadius, text = Config.BossPromptText,
                key = Config.Key, style = 'alert', onSelect = 'kv-jewelry:openBoss',
                canShow = function() return mayUse(shop) and isBossClient() end,
            })
        end
        -- front desk: "Open front desk", and under it "Pay order" when a staff member sent this player an order
        for i, d in ipairs(shop.desks or {}) do
            exports['kv-notify']:AddZone(('kv-jewelry:desk:%s:%d'):format(shop.id, i), {
                coords = Config.Coords(d), radius = Config.Desk.Radius, text = Config.Desk.Title,
                key = Config.Key, style = 'alert',
                options = function()
                    local list = { { label = Config.Desk.Prompt, onSelect = 'kv-jewelry:desk' } }
                    -- the pay prompt only shows at the desk of the shop that sent the order
                    if pendingOrder and (pendingOrder.shop == nil or pendingOrder.shop == shop.id) then
                        list[#list + 1] = { label = Config.Till.PayPrompt, sub = pendingOrder.text, onSelect = 'kv-jewelry:payorder' }
                    end
                    return list
                end,
            })
        end
        -- tills: staff only
        for i, t in ipairs(shop.tills or {}) do
            exports['kv-notify']:AddZone(('kv-jewelry:till:%s:%d'):format(shop.id, i), {
                coords = Config.Coords(t), radius = Config.Till.Radius, text = Config.Till.Prompt,
                key = Config.Key, style = 'alert', onSelect = 'kv-jewelry:till',
                canShow = function() return type(shop.jobs) == 'table' and #shop.jobs > 0 and mayUse(shop) end,   -- staff only
            })
        end
    end
end

local function addBlips()
    if not Config.Blip.enabled then return end
    for _, shop in ipairs(Config.Shops) do
        for _, b in ipairs(shop.blips or {}) do
            local c = Config.Coords(b)
            local o = type(b) == 'table' and b or {}
            local blip = AddBlipForCoord(c.x, c.y, c.z)
            SetBlipSprite(blip, o.sprite or shop.sprite or Config.Blip.sprite)
            SetBlipColour(blip, o.colour or shop.colour or Config.Blip.colour)
            SetBlipScale(blip, o.scale or shop.scale or Config.Blip.scale)
            SetBlipAsShortRange(blip, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentString(o.label or shop.label or Config.Blip.label)
            EndTextCommandSetBlipName(blip)
        end
    end
end

CreateThread(function()
    Wait(500)
    registerZones()
    addBlips()
end)

AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-notify' then Wait(500); registerZones() end
    if res == 'kv-radial' then Wait(500); TriggerEvent('kv-jewelry:registerRadial') end
end)

RegisterCommand('jewelrypos', function()
    local c = GetEntityCoords(PlayerPedId())
    local text = ('vec3(%.2f, %.2f, %.2f)'):format(c.x, c.y, c.z - 1.0)
    print('[kv-jewelry] ' .. text)
    notify('Coords printed to the F8 console: ' .. text, 'info')
end, false)

-- ---------------------------------------------------------------------------------------------
-- Jewelry pouch: radial menu > General > Jewelry pouch opens the inventory with a 5 slot panel beside it
-- ---------------------------------------------------------------------------------------------
local pouchOpen = false
local panelMode = nil     -- 'pouch', 'appraise', 'repair' or 'desk' while one of our panels is open beside the inventory
local DESK_ID = 'kv_jewelry_desk'
local desk = nil          -- { title, slots, staff } while the front desk stash is open

local function pouchPanel(data)
    local pd = data or KV.Functions.GetPlayerData() or {}
    local list = type((pd.metadata or {}).jewelry_pouch) == 'table' and pd.metadata.jewelry_pouch or {}

    local slots, items = {}, {}
    local count = type(Config.Pouch.Slots) == 'table' and #Config.Pouch.Slots or math.max(1, math.floor(tonumber(Config.Pouch.Slots) or 5))
    for i = 1, count do
        slots[i] = { label = 'Jewelry' }   -- no `accepts` list = any piece fits in any slot
    end
    for _, e in ipairs(list) do
        local def = Config.Items[e.name] or {}
        local kind = kindByItem[e.name]
        if kind and tonumber(e.slot) and slots[tonumber(e.slot)] then
            items[#items + 1] = {
                slot = tonumber(e.slot), name = e.name, label = def.label or Config.Kinds[kind].label, amount = 1,
                weight = def.weight or 0, description = '', image = def.image or (e.name .. '.png'),
                useable = false, info = showInfo(e.info),
            }
        end
    end
    return {
        id = Config.Pouch.Id, title = Config.Pouch.Title, event = 'kv-jewelry:server:pouchMove',
        slots = slots, items = items, hint = 'Drag jewelry in from your inventory to wear it · drag it back out to take it off',
    }
end

local function openPouch()
    if GetResourceState('kv-inventory') ~= 'started' then return notify('The inventory is not running.', 'error') end
    pouchOpen = true
    panelMode = 'pouch'
    exports['kv-inventory']:OpenWithPanel(pouchPanel())
end

-- the appraisal / repair stashes (Config.*.Slots boxes). The server keeps the pieces in the player's metadata
-- (`jewelry_appraisal` / `jewelry_repair`) while the stash is open.
local STASH = {
    appraise = { id = 'kv_jewelry_appraise', meta = 'jewelry_appraisal', cfg = Config.Appraisal, label = 'Appraise' },
    repair   = { id = 'kv_jewelry_repair',   meta = 'jewelry_repair',    cfg = Config.Repair,    label = 'Repair' },
}

local function stashPanel(mode, data)
    local def = STASH[mode]
    local pd = data or KV.Functions.GetPlayerData() or {}
    local list = type((pd.metadata or {})[def.meta]) == 'table' and pd.metadata[def.meta] or {}
    local accepts = {}
    for _, name in ipairs(Config.PieceItemList) do accepts[#accepts + 1] = name end
    local count = math.max(1, math.floor(tonumber(def.cfg.Slots) or 1))
    local slots, items = {}, {}
    for i = 1, count do slots[i] = { label = def.label, accepts = accepts } end
    for _, e in ipairs(list) do
        local n = type(e) == 'table' and tonumber(e.slot)
        if n and slots[n] and kindByItem[e.name] then
            local idef = Config.Items[e.name] or {}
            items[#items + 1] = {
                slot = n, name = e.name, label = idef.label or e.name, amount = 1, weight = idef.weight or 0,
                description = '', image = idef.image or (e.name .. '.png'), useable = false, info = showInfo(e.info),
            }
        end
    end
    local hint
    if mode == 'repair' then
        hint = ('Drag up to %d pieces in, then close the inventory to start the repair (the time depends on the piece, the slowest one sets it). The fee and materials are per piece.'):format(count)
    else
        hint = ('Drag up to %d unappraised pieces in, then close the inventory to start the appraisal (the time depends on the piece, the slowest one sets it). The price is per piece.'):format(count)
    end
    return { id = def.id, title = def.cfg.Title, event = 'kv-jewelry:server:stashMove', slots = slots, items = items, hint = hint }
end

openStash = function(mode)
    if GetResourceState('kv-inventory') ~= 'started' then
        TriggerServerEvent('kv-jewelry:server:stashClosed')
        return notify('The inventory is not running.', 'error')
    end
    panelMode = mode
    exports['kv-inventory']:OpenWithPanel(stashPanel(mode))
    -- the inventory refuses to open when you are dead / down: do not leave the server waiting
    SetTimeout(500, function()
        if panelMode == mode and not exports['kv-inventory']:IsInventoryOpen() then
            panelMode = nil
            TriggerServerEvent('kv-jewelry:server:stashClosed')
        end
    end)
end

-- the inventory closed: closing a stash is what starts the order
AddEventHandler('kv-inventory:client:panelClosed', function(id)
    if id == STASH.appraise.id or id == STASH.repair.id then
        panelMode = nil
        TriggerServerEvent('kv-jewelry:server:stashClosed')
    elseif id == Config.Pouch.Id then
        pouchOpen = false
        if panelMode == 'pouch' then panelMode = nil end
    elseif id == DESK_ID then
        panelMode, desk = nil, nil
        TriggerServerEvent('kv-jewelry:server:deskClosed')
    end
end)

-- keep the panel in step while it is open (the server changes the pouch, kv-core sends the new player data)
RegisterNetEvent('KV:Player:SetPlayerData', function(data)
    if not panelMode then return end
    if GetResourceState('kv-inventory') ~= 'started' or not exports['kv-inventory']:IsInventoryOpen() then
        pouchOpen = false
        panelMode = nil
        return
    end
    if panelMode == 'desk' then return end   -- the desk panel is refreshed by the server's deskUpdate event
    local pd = type(data) == 'table' and data.metadata and data or nil
    exports['kv-inventory']:UpdatePanel(STASH[panelMode] and stashPanel(panelMode, pd) or pouchPanel(pd))
end)

-- ---------------------------------------------------------------------------------------------
-- Front desk stash: customers drop jewelry in, staff take it out. The server owns the contents and pushes the new list to everybody
-- who has the desk open.
-- ---------------------------------------------------------------------------------------------
local function deskPanel(entries)
    local accepts = {}
    for _, name in ipairs(Config.PieceItemList) do accepts[#accepts + 1] = name end
    local slots, items = {}, {}
    for i = 1, desk.slots do slots[i] = { label = 'Desk', accepts = accepts } end
    for _, e in ipairs(entries or {}) do
        local def, n = Config.Items[e.name] or {}, tonumber(e.slot)
        if n and slots[n] and kindByItem[e.name] then
            items[#items + 1] = {
                slot = n, name = e.name, label = def.label or e.name, amount = 1, weight = def.weight or 0,
                description = e.owner and ('Dropped off by ' .. e.owner) or '', image = def.image or (e.name .. '.png'),
                useable = false, info = showInfo(e.info),
            }
        end
    end
    return {
        id = DESK_ID, title = desk.title, event = 'kv-jewelry:server:deskMove', slots = slots, items = items,
        hint = desk.staff and 'Staff: drag a piece out to take it · drag jewelry in to leave it for a customer'
            or 'Drag your jewelry in to hand it to the staff · you can only take your own pieces back out',
    }
end

local function openDesk()
    if panelMode then return end
    if GetResourceState('kv-inventory') ~= 'started' then return notify('The inventory is not running.', 'error') end
    KV.Functions.TriggerCallback('kv-jewelry:desk:open', function(res)
        if not res or not res.ok then return notify(res and res.error or 'The front desk is closed right now.', 'error') end
        desk = { title = res.title, slots = res.slots, staff = res.staff and true or false }
        panelMode = 'desk'
        exports['kv-inventory']:OpenWithPanel(deskPanel(res.entries))
        -- the inventory refuses to open when you are dead / down: do not leave the server thinking the desk is open
        SetTimeout(500, function()
            if panelMode == 'desk' and not exports['kv-inventory']:IsInventoryOpen() then
                panelMode, desk = nil, nil
                TriggerServerEvent('kv-jewelry:server:deskClosed')
            end
        end)
    end)
end
AddEventHandler('kv-jewelry:desk', openDesk)

RegisterNetEvent('kv-jewelry:client:deskUpdate', function(entries)
    if panelMode ~= 'desk' or not desk then return end
    if GetResourceState('kv-inventory') ~= 'started' or not exports['kv-inventory']:IsInventoryOpen() then return end
    exports['kv-inventory']:UpdatePanel(deskPanel(entries))
end)

local function registerRadial()
    if GetResourceState('kv-radial') ~= 'started' then return end
    local entry = { label = Config.Radial.Label, icon = 'bag', order = Config.Radial.Order, onSelect = openPouch }
    -- put it inside the General menu; an old kv-radial without AddChild gets its own slot on the main ring instead
    local ok = pcall(function() exports['kv-radial']:AddChild(Config.Radial.Parent, 'kv_jewelry', entry) end)
    if not ok then
        pcall(function() exports['kv-radial']:AddItem('kv_jewelry', entry) end)
    end
end

AddEventHandler('kv-jewelry:registerRadial', registerRadial)
CreateThread(function() Wait(800); registerRadial() end)
