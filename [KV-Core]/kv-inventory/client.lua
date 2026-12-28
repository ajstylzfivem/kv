local KV = exports['kv-core']:GetCoreObject()

local KVP_KEY = 'kv_inventory_settings'
local isOpen = false
local panel = nil          -- extra side panel another resource asked for (e.g. the jewelry pouch): { id, title, event, slots, items, hint }
local Drops, Spawned, Spawning = {}, {}, {}
local loaded = false

local MaxSlots = (KV.Config and KV.Config.Player and KV.Config.Player.MaxInvSlots) or 41
local MaxWeight = (KV.Config and KV.Config.Player and KV.Config.Player.MaxWeight) or 120000

local function notify(text, ntype)
    exports['kv-notify']:Notify(text, ntype or 'info', 3500)
end

local function playerData()
    return KV.Functions.GetPlayerData()
end

local function loadAnim(dict)
    if HasAnimDictLoaded(dict) then return true end
    RequestAnimDict(dict)
    local t = GetGameTimer()
    while not HasAnimDictLoaded(dict) do
        Wait(0)
        if GetGameTimer() - t > 3000 then return false end
    end
    return true
end

local function playPickupAnim()
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then return end
    if loadAnim('pickup_object') then
        TaskPlayAnim(ped, 'pickup_object', 'pickup_low', 8.0, -8.0, 800, 0, 0, false, false, false)
    end
end

-- Saved items keep the values they had when they were created. Overlay the live definitions from
-- kv-core so label / weight / image / description / `useable` always match shared/items.lua.
local function decorate(items)
    local defs = KV.Shared and KV.Shared.Items or {}
    local out = {}
    for i, it in ipairs(items or {}) do
        local c = {}
        for k, v in pairs(it) do c[k] = v end
        local def = defs[it.name]
        if def then
            c.label, c.weight, c.image, c.description = def.label, def.weight, def.image, def.description
            c.shouldClose, c.type = def.shouldClose, def.type
            c.useable = def.useable and true or false
        end
        out[i] = c
    end
    return out
end

local function nearestPlayer()
    local myId = PlayerId()
    local mc = GetEntityCoords(PlayerPedId())
    local best, bestDist
    for _, pid in ipairs(GetActivePlayers()) do
        if pid ~= myId then
            local d = #(mc - GetEntityCoords(GetPlayerPed(pid)))
            if d <= Config.GiveDistance and (not bestDist or d < bestDist) then
                best, bestDist = GetPlayerServerId(pid), d
            end
        end
    end
    return best
end

-- Ground panel (drops near you) ---------------------------------------------------
local lastGroundSig = ''

local focusDrop = nil    -- set when a bag was chosen at the "press E" prompt: the Ground panel then shows only that bag

local function nearbyDrops()
    local pc = GetEntityCoords(PlayerPedId())
    local list = {}
    for _, d in pairs(Drops) do
        if (not focusDrop or d.id == focusDrop) and #(pc - vec3(d.x, d.y, d.z)) <= Config.PickupRadius + 0.5 then list[#list + 1] = d end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

local function sendGround(force)
    if not isOpen then return end
    local list = nearbyDrops()
    local sig = {}
    for i, d in ipairs(list) do sig[i] = d.id .. ':' .. d.amount end
    sig = table.concat(sig, ',')
    if not force and sig == lastGroundSig then return end
    lastGroundSig = sig
    SendNUIMessage({ action = 'ground', drops = list })
end

-- Open / close ----------------------------------------------------------------
local function loadSettings()
    local raw = GetResourceKvpString(KVP_KEY)
    if not raw then return nil end
    local ok, data = pcall(json.decode, raw)
    return ok and data or nil
end

-- lying on their side on the kv-ambulance death screen: the inventory and hotbar do nothing
local function locked() return LocalPlayer.state.kvaLocked == true end

local function closeInventory()
    if not isOpen then return end
    isOpen = false
    local closedPanel = panel and panel.id
    panel = nil
    focusDrop = nil
    lastGroundSig = ''
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
    -- lets the resource that opened a side panel know it was closed (kv-jewelry starts the appraisal on this)
    if closedPanel then TriggerEvent('kv-inventory:client:panelClosed', closedPanel) end
end

local function openInventory(withPanel)
    if isOpen then return end
    if locked() then return end
    local pd = playerData()
    if not pd or not pd.citizenid then return end
    if pd.metadata and (pd.metadata.isdead or pd.metadata.inlaststand) then return end

    isOpen = true
    panel = type(withPanel) == 'table' and withPanel or nil
    SetNuiFocus(true, true)
    SendNUIMessage({
        action = 'open',
        items = decorate(pd.items),
        slots = MaxSlots,
        maxWeight = MaxWeight,
        settings = loadSettings(),
        imagePath = Config.ImagePath,
        groundSlots = Config.GroundSlots,
        groundColumns = Config.GroundColumns,
        panel = panel,
    })
    sendGround(true)

    CreateThread(function()
        while isOpen do
            if IsEntityDead(PlayerPedId()) or locked() then closeInventory() end
            sendGround()
            Wait(400)
        end
    end)
end

RegisterCommand('kv-inventory', function()
    if isOpen then closeInventory() else openInventory() end
end, false)
RegisterKeyMapping('kv-inventory', 'Open inventory', 'keyboard', Config.OpenKey)

exports('OpenInventory', function() openInventory() end)

-- Side panel (a small stash-style grid beside the inventory), used by other resources such as kv-jewelry:
--   exports['kv-inventory']:OpenWithPanel({
--       id = 'my_panel', title = 'My panel', event = 'my-res:server:panelMove',   -- server event that receives the moves
--       slots = { { label = 'Ring', accepts = { 'jewelry_ring' } }, ... },        -- one entry per slot, accepts = item names allowed
--       items = { { slot = 1, name, label, image, amount, weight, description, info }, ... }, hint = 'footer text' })
--   exports['kv-inventory']:UpdatePanel(sameShape)      -- refresh it while it is open
-- Dragging in / out / between slots calls TriggerServerEvent(event, { from = 'inv'|'panel', slot, to = 'inv'|'panel', toSlot }).
-- When the inventory (and so the panel) is closed, AddEventHandler('kv-inventory:client:panelClosed', function(panelId) ... end) fires.
local function cleanPanel(p)
    if type(p) ~= 'table' or type(p.event) ~= 'string' or type(p.slots) ~= 'table' or #p.slots == 0 then return nil end
    return p
end

exports('OpenWithPanel', function(p)
    p = cleanPanel(p)
    if not p then return end
    if isOpen then
        panel = p
        SendNUIMessage({ action = 'panel', panel = p })
    else
        openInventory(p)
    end
end)

exports('UpdatePanel', function(p)
    p = cleanPanel(p)
    if not (isOpen and panel and p and p.id == panel.id) then return end
    panel = p
    SendNUIMessage({ action = 'panel', panel = p })
end)
exports('CloseInventory', closeInventory)
exports('IsInventoryOpen', function() return isOpen end)

-- Weapons ---------------------------------------------------------------------
-- The weapon item stores how many rounds are loaded (info.ammo). Reserve ammo lives in the
-- inventory as ammo items; pressing R pulls rounds from there into the gun.
local equipped, equippedSerial, equippedAmmoItem = nil, nil, nil
local lastSavedAmmo = nil
local reloadPending = false

local function hasSerial(items, serial)
    for _, it in ipairs(items or {}) do
        if type(it.info) == 'table' and it.info.serial == serial then return true end
    end
    return false
end

local function saveAmmo(force)
    if not equipped or not equippedAmmoItem or not equippedSerial then return end
    local ammo = GetAmmoInPedWeapon(PlayerPedId(), joaat(equipped))
    if force or ammo ~= lastSavedAmmo then
        lastSavedAmmo = ammo
        TriggerServerEvent('kv-inventory:server:saveAmmo', equippedSerial, equipped, ammo)
    end
end

local function holster()
    if not equipped then return end
    saveAmmo(true)
    RemoveWeaponFromPed(PlayerPedId(), joaat(equipped))
    equipped, equippedSerial, equippedAmmoItem = nil, nil, nil
    lastSavedAmmo = nil
    reloadPending = false
end

local drawing = false

local function playUpperAnim(anim)
    if not anim or not loadAnim(anim.dict) then return end
    TaskPlayAnim(PlayerPedId(), anim.dict, anim.clip, 8.0, -8.0, anim.time, 48, 0, false, false, false)
end

RegisterNetEvent('kv-inventory:client:useWeapon', function(name, ammo, serial)
    if drawing then return end
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) then return notify('You can\'t do that in a vehicle.', 'error') end

    if equipped and equippedSerial == serial then
        if Config.DrawFromBack then
            drawing = true
            playUpperAnim(Config.HolsterAnim)
            Wait(Config.HolsterAnim.removeAt)
        end
        holster()
        drawing = false
        return notify('Weapon holstered.', 'info')
    end

    drawing = true
    holster()
    ammo = tonumber(ammo) or 0
    local hash = joaat(name)
    local ammoItem = Config.WeaponAmmo[name]

    -- reach for the back pocket, then the weapon appears in the hand (nothing is shown on the back)
    if Config.DrawFromBack then
        playUpperAnim(Config.DrawAnim)
        Wait(Config.DrawAnim.giveAt)
        ped = PlayerPedId()
        if IsPedInAnyVehicle(ped, false) or IsEntityDead(ped) then drawing = false return end
    end

    GiveWeaponToPed(ped, hash, 0, false, true)
    SetPedAmmo(ped, hash, 0)
    if ammoItem and ammo > 0 then
        SetPedAmmo(ped, hash, ammo)
        local clip = GetMaxAmmoInClip(ped, hash, true)
        SetAmmoInClip(ped, hash, clip > 0 and math.min(ammo, clip) or ammo)
    end
    SetCurrentPedWeapon(ped, hash, true)

    equipped, equippedSerial, equippedAmmoItem = name, serial, ammoItem
    lastSavedAmmo = ammo
    drawing = false
    if ammoItem and ammo <= 0 then notify('Weapon is empty. Press R to reload.', 'warning') end
end)

-- R / using an ammo item: ask the server for rounds
local function requestReload()
    if reloadPending or not equipped or not equippedAmmoItem then return end
    local ped = PlayerPedId()
    if IsPedInAnyVehicle(ped, false) or IsPedReloading(ped) then return end

    local hash = joaat(equipped)
    local need = GetMaxAmmoInClip(ped, hash, true) - GetAmmoInPedWeapon(ped, hash)
    if need <= 0 then return end

    reloadPending = true
    TriggerServerEvent('kv-inventory:server:reload', equipped, need)
    SetTimeout(3000, function() reloadPending = false end)
end

RegisterNetEvent('kv-inventory:client:useAmmo', function(ammoName)
    if not equipped or Config.WeaponAmmo[equipped] ~= ammoName then
        return notify('Equip a weapon that uses this ammo first.', 'error')
    end
    requestReload()
end)

RegisterNetEvent('kv-inventory:client:reload', function(rounds)
    reloadPending = false
    rounds = tonumber(rounds) or 0
    if rounds <= 0 or not equipped then return end
    local ped = PlayerPedId()
    local hash = joaat(equipped)
    SetCurrentPedWeapon(ped, hash, true)
    AddAmmoToPed(ped, hash, rounds)
    MakePedReload(ped)
end)

-- save the loaded rounds shortly after you stop shooting / finish reloading
CreateThread(function()
    local lastShot = 0
    while true do
        Wait(250)
        if equipped and equippedAmmoItem then
            local ped = PlayerPedId()
            if IsPedShooting(ped) then lastShot = GetGameTimer() end
            if GetGameTimer() - lastShot > 1000 and not IsPedReloading(ped) then saveAmmo() end
        end
    end
end)

-- Keep the UI in sync with the core ----------------------------------------------
RegisterNetEvent('KV:Player:SetPlayerData', function(data)
    -- holster automatically if the equipped weapon left the inventory (dropped / given)
    if equipped and data and data.items and not hasSerial(data.items, equippedSerial) then holster() end
    if loaded and data and data.items then
        SendNUIMessage({ action = 'items', items = decorate(data.items) })
    end
end)

RegisterNetEvent('kv-inventory:client:sync', function()
    if not loaded then return end
    local pd = playerData()
    SendNUIMessage({ action = 'items', items = decorate(pd and pd.items), force = true })
end)

RegisterNetEvent('kv-inventory:client:playAnim', playPickupAnim)

RegisterNetEvent('KV:Client:OnPlayerUnload', function()
    loaded = false
    equipped, equippedSerial, equippedAmmoItem = nil, nil, nil
    closeInventory()
end)

-- NUI callbacks -----------------------------------------------------------------
RegisterNUICallback('close', function(_, cb)
    closeInventory()
    cb({})
end)

RegisterNUICallback('move', function(d, cb)
    TriggerServerEvent('kv-inventory:server:move', d.from, d.to)
    cb({})
end)

RegisterNUICallback('panelMove', function(d, cb)
    if panel and type(d) == 'table' then
        TriggerServerEvent(panel.event, {
            from = d.from, to = d.to, slot = tonumber(d.slot), toSlot = tonumber(d.toSlot),
        })
    end
    cb({})
end)

RegisterNUICallback('split', function(d, cb)
    TriggerServerEvent('kv-inventory:server:split', d.slot, d.amount)
    cb({})
end)

RegisterNUICallback('use', function(d, cb)
    TriggerServerEvent('kv-inventory:server:use', d.slot)
    cb({})
end)

RegisterNUICallback('drop', function(d, cb)
    saveAmmo(true)
    TriggerServerEvent('kv-inventory:server:drop', d.slot, d.amount)
    cb({})
end)

RegisterNUICallback('pickup', function(d, cb)
    if not IsPedInAnyVehicle(PlayerPedId(), false) then
        TriggerServerEvent('kv-inventory:server:pickup', d.id, d.slot)
    end
    cb({})
end)

RegisterNUICallback('nearby', function(_, cb)
    local target = nearestPlayer()
    if not target then notify('No one is close enough.', 'error') end
    cb({ ok = target ~= nil })
end)

RegisterNUICallback('give', function(d, cb)
    local target = nearestPlayer()
    if not target then
        notify('No one is close enough.', 'error')
    else
        saveAmmo(true)
        TriggerServerEvent('kv-inventory:server:give', d.slot, d.amount, target)
    end
    cb({})
end)

RegisterNUICallback('saveSettings', function(d, cb)
    SetResourceKvp(KVP_KEY, json.encode(d))
    cb({})
end)

-- Ground drops --------------------------------------------------------------------
local function dropModel(name)
    if Config.AllDropsAreBackpacks then
        for _, m in ipairs(Config.BackpackModels or {}) do
            local h = joaat(m)
            if IsModelInCdimage(h) then return h end
        end
    end
    local hash = joaat(Config.DropModels[name] or Config.DefaultDropModel)
    if not IsModelInCdimage(hash) then hash = joaat(Config.DefaultDropModel) end
    return hash
end

local function despawnDrop(id)
    local obj = Spawned[id]
    if obj then
        if DoesEntityExist(obj) then DeleteObject(obj) end
        Spawned[id] = nil
    end
end

local function spawnDrop(drop)
    if Spawned[drop.id] or Spawning[drop.id] then return end
    Spawning[drop.id] = true

    local hash = dropModel(drop.name)
    RequestModel(hash)
    local t = GetGameTimer()
    while not HasModelLoaded(hash) do
        Wait(0)
        if GetGameTimer() - t > 5000 then Spawning[drop.id] = nil return end
    end

    -- the drop may have been picked up / moved out of range while the model loaded
    if not Drops[drop.id] then Spawning[drop.id] = nil SetModelAsNoLongerNeeded(hash) return end

    RequestCollisionAtCoord(drop.x, drop.y, drop.z)
    local z = drop.z - 0.95
    local found, gz = GetGroundZFor_3dCoord(drop.x, drop.y, drop.z + 0.5, false)
    if found then z = gz end

    local obj = CreateObject(hash, drop.x, drop.y, z + 0.1, false, false, false)
    SetEntityAsMissionEntity(obj, true, true)
    PlaceObjectOnGroundProperly(obj)
    FreezeEntityPosition(obj, true)
    SetEntityCollision(obj, false, false)
    SetModelAsNoLongerNeeded(hash)

    Spawned[drop.id] = obj
    Spawning[drop.id] = nil

end

CreateThread(function()
    while true do
        local pc = GetEntityCoords(PlayerPedId())
        for id, drop in pairs(Drops) do
            local dist = #(pc - vec3(drop.x, drop.y, drop.z))
            if dist <= Config.SpawnDistance then
                if not Spawned[id] and not Spawning[id] then CreateThread(function() spawnDrop(drop) end) end
            elseif Spawned[id] and dist > Config.SpawnDistance + 10.0 then
                despawnDrop(id)
            end
        end
        Wait(750)
    end
end)

-- "Press E" on a bag --------------------------------------------------------------
-- Every bag on the floor is a kv-notify zone. Walk up: the small "!" shows, E opens the box, and the box lists EVERY bag within
-- Config.BagPromptRadius (so when two bags lie next to each other you choose which one to open: Up / Down, Enter). Choosing a bag opens
-- the inventory with only that bag in the Ground panel.
local bagZones = {}

local function bagsAround()
    local pc = GetEntityCoords(PlayerPedId())
    local list = {}
    for _, d in pairs(Drops) do
        local dist = #(pc - vec3(d.x, d.y, d.z))
        if dist <= (Config.BagPromptRadius or 1.8) + 0.3 then list[#list + 1] = { drop = d, dist = dist } end
    end
    table.sort(list, function(a, b) if a.dist ~= b.dist then return a.dist < b.dist end return a.drop.id < b.drop.id end)
    return list
end

local function openBag(id)
    if isOpen or not Drops[id] then return end
    focusDrop = id
    openInventory()
    if not isOpen then focusDrop = nil end   -- the inventory refused to open (dead / locked)
end

local function bagOptions()
    local out = {}
    for i, b in ipairs(bagsAround()) do
        local d = b.drop
        local id = d.id
        out[#out + 1] = {
            label = ('Bag %d: %s%s'):format(i, (d.amount and d.amount > 1) and (d.amount .. '× ') or '', d.label or d.name),
            sub = ('%.1f m away'):format(b.dist),
            onSelect = function() openBag(id) end,
        }
    end
    return out
end

local function addBagZone(d)
    if bagZones[d.id] or GetResourceState('kv-notify') ~= 'started' then return end
    bagZones[d.id] = true
    exports['kv-notify']:AddZone('kv-inventory:bag:' .. d.id, {
        coords = vec3(d.x + 0.0, d.y + 0.0, d.z + 0.0), radius = Config.BagPromptRadius or 1.8,
        text = 'Open bag', key = 'E', style = 'alert',
        options = bagOptions,
        canShow = function()
            if isOpen or locked() or IsPedInAnyVehicle(PlayerPedId(), false) then return false end
            return #bagsAround() > 0
        end,
    })
end

local function removeBagZone(id)
    if not bagZones[id] then return end
    bagZones[id] = nil
    if GetResourceState('kv-notify') == 'started' then exports['kv-notify']:RemoveZone('kv-inventory:bag:' .. id) end
end

local function rebuildBagZones()
    for id in pairs(bagZones) do removeBagZone(id) end
    for _, d in pairs(Drops) do addBagZone(d) end
end

AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-notify' then Wait(500); bagZones = {}; rebuildBagZones() end
end)

RegisterNetEvent('kv-inventory:client:setDrops', function(list)
    for id in pairs(Drops) do despawnDrop(id); removeBagZone(id) end
    Drops = {}
    for _, d in pairs(list or {}) do Drops[d.id] = d end
    rebuildBagZones()
end)

RegisterNetEvent('kv-inventory:client:addDrop', function(drop)
    Drops[drop.id] = drop
    addBagZone(drop)
    sendGround()
end)

RegisterNetEvent('kv-inventory:client:removeDrop', function(id)
    Drops[id] = nil
    removeBagZone(id)
    despawnDrop(id)
    if focusDrop == id then focusDrop = nil end
    sendGround()
end)

RegisterNetEvent('kv-inventory:client:updateDrop', function(id, amount)
    if not Drops[id] then return end
    Drops[id].amount = amount
    despawnDrop(id) -- the loop respawns the prop
    sendGround()
end)

-- Hotbar + floor items once we are in the game
local function sendInit()
    local pd = playerData()
    if not pd or not pd.citizenid then return end
    loaded = true
    SendNUIMessage({
        action = 'init',
        items = decorate(pd.items),
        slots = MaxSlots,
        maxWeight = MaxWeight,
        settings = loadSettings(),
        imagePath = Config.ImagePath,
    })
    TriggerServerEvent('kv-inventory:server:requestDrops')
end

RegisterNetEvent('KV:Client:OnPlayerLoaded', function()
    Wait(500)
    sendInit()
end)

CreateThread(function()
    Wait(1500)
    sendInit()
end)

-- Replace the GTA weapon wheel / number-key weapon select -----------------------
-- Keys 1-6 use the item in that hotbar slot. TAB opens the inventory (key mapping above).
local HOTBAR_KEYS = { 157, 158, 160, 164, 165, 159 } -- 1 2 3 4 5 6
local BLOCKED = { 14, 15, 16, 17, 37, 99, 100, 157, 158, 159, 160, 161, 162, 163, 164, 165, 261, 262 }

CreateThread(function()
    while true do
        Wait(0)
        BlockWeaponWheelThisFrame()
        HideHudComponentThisFrame(19)
        HideHudComponentThisFrame(20)
        for i = 1, #BLOCKED do DisableControlAction(0, BLOCKED[i], true) end

        if loaded and not isOpen and not IsPauseMenuActive() and not locked() then
            if equippedAmmoItem and IsControlJustPressed(0, Config.ReloadKey) then requestReload() end
            for i = 1, #HOTBAR_KEYS do
                if IsDisabledControlJustPressed(0, HOTBAR_KEYS[i]) then
                    TriggerServerEvent('kv-inventory:server:use', i)
                end
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if isOpen then SetNuiFocus(false, false) end
    for id in pairs(Spawned) do despawnDrop(id) end
end)
