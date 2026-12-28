local KV = exports['kv-core']:GetCoreObject()

local SLOTS = { 'chest', 'back', 'thigh', 'belt' }
local props = {}            -- slot -> { entity, item, ped, entry }
local enabled = true        -- the player's own toggle
local editing = false       -- admin position editor active
local editEntry = nil       -- the entry being edited
local awaiting = nil        -- timestamp of a /slingedit request that has not been answered yet

local function say(msg, kind) KV.Functions.Notify(msg, kind or 'info') end

-- Pre-hash the config once. Offsets are kept as plain numbers so the admin editor can change them live.
local entries = {}
for i, e in ipairs(Config.Weapons) do
    entries[i] = {
        item = e.item, hash = joaat(e.item), slot = e.slot, bone = e.bone or Config.Bone,
        px = e.pos.x, py = e.pos.y, pz = e.pos.z,
        rx = e.rot.x, ry = e.rot.y, rz = e.rot.z,
        def = { e.pos.x, e.pos.y, e.pos.z, e.rot.x, e.rot.y, e.rot.z },   -- config defaults
    }
end

-- where a weapon sits on the body (used by wire.lua for the start of the cord)
function HolsterOffset(weapon)
    for _, e in ipairs(entries) do
        if (e.hash & 0xFFFFFFFF) == (weapon & 0xFFFFFFFF) then return e.bone, e.px, e.py, e.pz end
    end
end

-- ---------------------------------------------------------------------------
-- Props
-- ---------------------------------------------------------------------------
local function attachTo(obj, ped, e)
    AttachEntityToEntity(
        obj, ped, GetPedBoneIndex(ped, e.bone),
        e.px, e.py, e.pz, e.rx, e.ry, e.rz,
        false, false, false, false, 2, true
    )
end

local function deleteProp(slot)
    local p = props[slot]
    if p and DoesEntityExist(p.entity) then DeleteEntity(p.entity) end
    props[slot] = nil
end

local function clearAll()
    for _, slot in ipairs(SLOTS) do deleteProp(slot) end
end

local function show(slot, entry, ped)
    local p = props[slot]
    -- already showing this weapon on this ped
    if p and p.item == entry.item and p.ped == ped and DoesEntityExist(p.entity) then return end
    deleteProp(slot)

    local model = GetWeapontypeModel(entry.hash)
    if model == 0 or not KV.Functions.LoadModel(model) then return end

    local c = GetEntityCoords(ped)
    local obj = CreateObject(model, c.x, c.y, c.z, true, true, false)
    SetModelAsNoLongerNeeded(model)
    if obj == 0 then return end

    SetEntityCollision(obj, false, false)
    SetEntityAsMissionEntity(obj, true, true)
    attachTo(obj, ped, entry)
    props[slot] = { entity = obj, item = entry.item, ped = ped, entry = entry }
end

-- ---------------------------------------------------------------------------
-- Rules
-- NOTE: exports hand us a COPY of the KV table, so KV.PlayerData / KV.LoggedIn would be frozen at
-- the moment this resource started. Live data must come from KV.Functions.GetPlayerData().
-- ---------------------------------------------------------------------------
local function jobAllowed(pd)
    if Config.AllJobs then return true end
    local job = pd and pd.job
    if not job or not Config.Jobs[job.name] then return false end
    if Config.RequireOnDuty and not job.onduty then return false end
    return true
end

-- Item names the player is carrying right now (from the live player data)
local function carried(pd)
    local set = {}
    if pd and pd.items then
        for _, it in pairs(pd.items) do
            if it and it.name and (it.amount or 1) > 0 then set[it.name] = true end
        end
    end
    return set
end

local function shouldHide(pd, ped)
    if not enabled then return true end
    if not pd or not pd.citizenid then return true end     -- not logged in / between characters
    if not jobAllowed(pd) then return true end
    if (pd.metadata and pd.metadata.isdead) or IsEntityDead(ped) then return true end
    if Config.HideInVehicle and IsPedInAnyVehicle(ped, false) then return true end
    if Config.HideWhenRagdoll and IsPedRagdoll(ped) then return true end
    return false
end

-- ---------------------------------------------------------------------------
-- Update: work out what should be on the body and make the props match
-- ---------------------------------------------------------------------------
local updating = false
local cached, cachedAt = nil, 0     -- last player data seen
local REFRESH = 3000                -- ms before asking kv-core again, as a backstop

local function update(pd)
    if updating then return end
    updating = true

    local now = GetGameTimer()
    if pd then
        cached, cachedAt = pd, now
    elseif not cached or not cached.citizenid or now - cachedAt > REFRESH then
        cached, cachedAt = KV.Functions.GetPlayerData(), now
    end
    pd = cached
    local ped = PlayerPedId()

    if shouldHide(pd, ped) then
        clearAll()
    else
        -- kv-inventory only gives the weapon to the ped while it is equipped, so the weapon
        -- in the hands is the "drawn" one. Everything else the player carries is shown.
        local _, inHand = GetCurrentPedWeapon(ped, true)
        local have = carried(pd)
        local wanted = {}

        for _, e in ipairs(entries) do
            if not wanted[e.slot] and have[e.item] and inHand ~= e.hash then
                wanted[e.slot] = e
            end
        end

        for _, slot in ipairs(SLOTS) do
            if wanted[slot] then show(slot, wanted[slot], ped) else deleteProp(slot) end
        end
    end

    updating = false
end

CreateThread(function()
    while true do
        Wait(Config.CheckInterval)
        update()
    end
end)

-- The moment the inventory changes (drop, give, take, use) re-check, so a dropped weapon leaves the
-- body immediately instead of on the next timer tick.
RegisterNetEvent('KV:Player:SetPlayerData', function(data)
    if data then update(data) end
end)

-- ---------------------------------------------------------------------------
-- Saved positions (positions.json on the server) override the config defaults
-- ---------------------------------------------------------------------------
local function applyOverrides(tbl)
    tbl = type(tbl) == 'table' and tbl or {}
    for _, e in ipairs(entries) do
        if not (editing and e == editEntry) then
            local o = tbl[e.item]
            if type(o) == 'table' and type(o.pos) == 'table' and type(o.rot) == 'table' then
                e.px, e.py, e.pz = o.pos.x, o.pos.y, o.pos.z
                e.rx, e.ry, e.rz = o.rot.x, o.rot.y, o.rot.z
            else
                e.px, e.py, e.pz, e.rx, e.ry, e.rz = table.unpack(e.def)
            end
        end
    end
    -- re-attach whatever is already on the body
    local ped = PlayerPedId()
    for _, slot in ipairs(SLOTS) do
        local p = props[slot]
        if p and DoesEntityExist(p.entity) and not (editing and p.entry == editEntry) then
            attachTo(p.entity, ped, p.entry)
        end
    end
end

RegisterNetEvent('kv-sling:client:positions', applyOverrides)
RegisterNetEvent('kv-sling:client:notify', function(msg, kind)
    awaiting = nil          -- the server answered (even a refusal)
    say(msg, kind)
end)

CreateThread(function()
    Wait(1500)
    TriggerServerEvent('kv-sling:server:requestPositions')
end)

-- ---------------------------------------------------------------------------
-- Admin editor: /slingedit [chest|back|thigh|belt]
--   Arrows ........ move up/down + left/right (relative to the player)
--   PageUp/PageDn . move forward / back
--   Q / E ......... rotate: roll (lean the weapon)
--   R / F ......... rotate: pitch (tip it)
--   Z / X ......... rotate: yaw (turn it)
--   Hold CTRL ..... arrows + PageUp/PageDn also rotate
--   SHIFT / ALT ... faster / slower
--   ENTER ......... save for everyone, permanently      BACKSPACE ... cancel
-- ---------------------------------------------------------------------------
local C = {
    UP = 172, DOWN = 173, LEFT = 174, RIGHT = 175, PGUP = 10, PGDN = 11,
    SHIFT = 21, ALT = 19, CTRL = 36,
    Q = 44, E = 38, R = 45, F = 23, Z = 20, X = 73,
    ENTER1 = 191, ENTER2 = 201, ENTER3 = 176, BACK = 177,
}

local function held(c)  return IsDisabledControlPressed(0, c) end
local function tapped(c) return IsDisabledControlJustPressed(0, c) end

-- a text entry is used because a plain 'STRING' component is cut off at 99 characters
local function help(text)
    AddTextEntry('KV_SLING_HELP', text)
    BeginTextCommandDisplayHelp('KV_SLING_HELP')
    EndTextCommandDisplayHelp(0, false, false, -1)
end

local function sign(v, invert) return invert and -v or v end

-- +1 / -1 / 0 from a pair of keys
local function axis(plus, minus) return (held(plus) and 1 or 0) - (held(minus) and 1 or 0) end

-- keep angles in -180..180 so long spins never exceed the server's limit
local function wrap(a) return (a + 180.0) % 360.0 - 180.0 end

local function startEdit(slot)
    if editing then return end

    local valid = false
    for _, s in ipairs(SLOTS) do if s == slot then valid = true end end
    if not valid then
        slot = nil
        for _, s in ipairs(SLOTS) do
            if props[s] and DoesEntityExist(props[s].entity) then slot = s break end
        end
    end

    local p = slot and props[slot]
    if not p or not DoesEntityExist(p.entity) then
        return say('Carry a weapon (not drawn) first. Use /' .. Config.EditCommand .. ' chest|back|thigh|belt', 'error')
    end

    local e = p.entry
    local backup = { e.px, e.py, e.pz, e.rx, e.ry, e.rz }
    editing, editEntry = true, e
    local armed = GetGameTimer() + 600   -- ignore the ENTER that submitted the chat command

    CreateThread(function()
        local result = 'cancel'
        while editing do
            Wait(0)
            local ped = PlayerPedId()

            -- the weapon left the body (drawn, dropped, died...): stop editing
            if props[slot] ~= p or not DoesEntityExist(p.entity) or IsEntityDead(ped) then break end

            DisableAllControlActions(0)
            EnableControlAction(0, 1, true)   -- look left/right
            EnableControlAction(0, 2, true)   -- look up/down

            local dt, cfg = GetFrameTime(), Config.Edit
            local mult = held(C.SHIFT) and cfg.Fast or (held(C.ALT) and cfg.Slow or 1.0)
            local h, v, d = axis(C.RIGHT, C.LEFT), axis(C.UP, C.DOWN), axis(C.PGUP, C.PGDN)
            local roll, pitch, yaw = axis(C.E, C.Q), axis(C.R, C.F), axis(C.X, C.Z)

            -- CTRL turns the movement keys into rotation keys
            if held(C.CTRL) then
                roll, pitch, yaw = roll + h, pitch + v, yaw + d
                h, v, d = 0, 0, 0
            end

            if h ~= 0 or v ~= 0 or d ~= 0 or roll ~= 0 or pitch ~= 0 or yaw ~= 0 then
                local m = cfg.Move * mult * dt
                e.px = e.px + sign(v, cfg.Invert.x) * m   -- up / down
                e.pz = e.pz - sign(h, cfg.Invert.z) * m   -- right arrow = player's right
                e.py = e.py + sign(d, cfg.Invert.y) * m   -- forward / back

                local r = cfg.Rotate * mult * dt
                if roll ~= 0 then e.ry = wrap(e.ry + roll * r) end
                if pitch ~= 0 then e.rx = wrap(e.rx + pitch * r) end
                if yaw ~= 0 then e.rz = wrap(e.rz + yaw * r) end

                attachTo(p.entity, ped, e)
            end

            help(('~y~Sling editor~s~: %s (%s)~n~Arrows: up/down, left/right    PgUp/PgDn: forward/back~n~~y~Rotate~s~  Q/E: roll    R/F: pitch    Z/X: yaw~n~SHIFT: faster    ALT: slower~n~~g~ENTER~s~: save for everyone    ~r~BACKSPACE~s~: cancel~n~pos %.3f  %.3f  %.3f~n~rot %.1f  %.1f  %.1f')
                :format(e.item, slot, e.px, e.py, e.pz, e.rx, e.ry, e.rz))

            if GetGameTimer() > armed then
                if tapped(C.ENTER1) or tapped(C.ENTER2) or tapped(C.ENTER3) then result = 'save' break end
                if tapped(C.BACK) then break end
            end
        end

        editing = false
        local ped = PlayerPedId()
        if result == 'save' then
            TriggerServerEvent('kv-sling:server:save', e.item,
                { x = e.px, y = e.py, z = e.pz }, { x = e.rx, y = e.ry, z = e.rz })
        else
            e.px, e.py, e.pz, e.rx, e.ry, e.rz = table.unpack(backup)
            if DoesEntityExist(p.entity) then attachTo(p.entity, ped, e) end
            say('Edit cancelled.', 'info')
        end
        editEntry = nil
    end)
end

RegisterNetEvent('kv-sling:client:startEdit', function(slot)
    awaiting = nil
    startEdit(slot)
end)

-- the server checks the permission before it lets the editor open
RegisterCommand(Config.EditCommand, function(_, args)
    local stamp = GetGameTimer()
    awaiting = stamp
    TriggerServerEvent('kv-sling:server:canEdit', args[1] and args[1]:lower() or nil)

    -- the server always answers (editor or refusal). No answer = the server script is not running.
    SetTimeout(3000, function()
        if awaiting == stamp then
            awaiting = nil
            say('kv-sling: no answer from the server script. Run "refresh" then "restart kv-sling" in the server console, then check it for errors.', 'error')
            print('[kv-sling] NO ANSWER from the server. Is server.lua loaded? (fxmanifest needs server_scripts, and a new manifest needs "refresh")')
        end
    end)
end, false)

RegisterCommand(Config.ResetCommand, function(_, args)
    if not args[1] then return say('Usage: /' .. Config.ResetCommand .. ' <weapon_item | all>', 'error') end
    TriggerServerEvent('kv-sling:server:reset', args[1]:lower())
end, false)

-- ---------------------------------------------------------------------------
-- Player toggle + export
-- ---------------------------------------------------------------------------
RegisterCommand(Config.Command, function()
    if not jobAllowed(KV.Functions.GetPlayerData()) then
        return KV.Functions.Notify('You are not carrying a slung weapon.', 'error')
    end
    enabled = not enabled
    if enabled then update() else clearAll() end
    KV.Functions.Notify(enabled and 'Weapon sling visible.' or 'Weapon sling hidden.', 'info')
end, false)

RegisterKeyMapping(Config.Command, 'Toggle weapon sling', 'keyboard', Config.DefaultKey or '')

exports('SetEnabled', function(state)
    enabled = state and true or false
    if enabled then update() else clearAll() end
end)

-- ---------------------------------------------------------------------------
-- Cleanup (logout / character switch / resource stop)
-- ---------------------------------------------------------------------------
RegisterNetEvent('KV:Client:OnPlayerUnload', function()
    cached = nil
    clearAll()
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then clearAll() end
end)
