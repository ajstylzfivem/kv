local KV = exports['kv-core']:GetCoreObject()

-- ---------------------------------------------------------------------------
-- Paramedic status check. Everything that matters is decided HERE:
-- who may treat, what a wound needs, items, drugs, overdoses and CPR odds.
-- The minigames only run on the client, so each one has a minimum time the server enforces.
-- ---------------------------------------------------------------------------
local sessions = {}     -- [medic] = { target, step = {...}, cpr = ms }
local doses = {}        -- [patient] = { [drug] = { os.time, ... } }
local adrenaline = {}   -- [patient] = os.time of the last adrenaline

-- IsEntityDead is not a server native, so "dead" is read from the health instead (0 = dead for a normal ped)
local function isDead(ped)
    return GetEntityHealth(ped) <= (Config.Treat.DeadHealth or 0)
end

-- Admin test: a SIMULATED cardiac arrest. The admin is not really dead (so they can still open the screen),
-- but the server treats them as having no pulse until CPR works or the test is cancelled.
local fakeArrest = {}       -- [player] = true

-- CPR / ECG state per PATIENT (server id). All of it is wiped when they are brought back.
local cprFails = {}         -- failed CPR rounds
local ecgConnected = {}     -- leads are on
local rhythms = {}          -- 'vf' | 'asystole'
local shocks = {}           -- failed shocks since the last CPR cycle

-- does this PLAYER (server id) count as having no pulse?
local function noPulse(playerId)
    if fakeArrest[playerId] then return true end
    return isDead(GetPlayerPed(playerId))
end

-- every callback runs inside a pcall: an error is printed to the txAdmin console and the player gets told,
-- instead of the screen silently doing nothing
local function Callback(name, fn)
    KV.Functions.CreateCallback(name, function(src, cb, ...)
        local ok, err = pcall(fn, src, cb, ...)
        if not ok then
            print(('^1[kv-ambulance] %s failed: %s^7'):format(name, tostring(err)))
            cb(false, 'Server error, check the txAdmin console.')
        end
    end)
end

local emsNames = {}
for _, name in ipairs(Config.EMSJobs) do emsNames[name] = true end

local function isOnDutyEMS(src)
    local Player = KV.Functions.GetPlayer(src)
    local job = Player and Player.PlayerData and Player.PlayerData.job
    if job and job.onduty and (emsNames[job.name] or job.type == 'ems') then return true, Player end
    return false, Player
end

local function isAdmin(src)
    if not Config.Treat.AdminTest then return false end
    -- kv-core's own permission check, or the 'command' ace that group.admin gets in server.cfg
    if KV.Functions.HasPermission(src, 'admin') then return true end
    return IsPlayerAceAllowed(src, 'command') and true or false
end

-- on-duty EMS, or an admin testing
local function canTreat(src)
    local ems = isOnDutyEMS(src)
    return ems or isAdmin(src)
end

-- shared with server/transport.lua
KVA_IsAdmin = isAdmin
KVA_IsOnDutyEMS = function(src) return (isOnDutyEMS(src)) end
exports('IsOnDutyEMS', function(src) return (isOnDutyEMS(src)) end)   -- used by kv-gps for the green EMS dots
KVA_NoPulse = function(src) local ped = GetPlayerPed(src) return ped ~= 0 and noPulse(src) end

-- items (only when Config.Treat.RequireItems is on): taken from the medic's inventory
local function itemsNotNeeded(src)
    return not Config.Treat.RequireItems or (isAdmin(src) and Config.Treat.AdminBypassItems)
end

local function hasItem(src, Player, name)
    if itemsNotNeeded(src) then return true end
    if not Player then return false end
    local it = Player.Functions.GetItemByName(name)
    return it ~= nil and (it.amount or it.count or 0) > 0
end

local function useItem(src, Player, name)
    if itemsNotNeeded(src) then return true end
    return Player.Functions.RemoveItem(name, 1) and true or false
end

-- ---------------------------------------------------------------------------
-- ECG machines put down on the floor. The server owns the list (client/ecgmachine.lua only draws it),
-- and every ECG step checks that the medic stands at one that is next to the patient.
-- ---------------------------------------------------------------------------
local machines = {}         -- [id] = { id, owner, x, y, z, w, at }
local nextMachine = 1
local lastPlace = {}        -- [medic] = ms

local function finite(n) return type(n) == 'number' and n == n and n > -100000 and n < 100000 end

local function within(a, b, r)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy) <= r and math.abs(a.z - b.z) <= 3.0
end

local function broadcastMachines(target)
    local list = {}
    for _, m in pairs(machines) do list[#list + 1] = { id = m.id, x = m.x, y = m.y, z = m.z, w = m.w } end
    TriggerClientEvent('kv-ambulance:client:ecgMachines', target or -1, list)
end

-- the machine closest to `coords` and within `radius`, or nil
local function machineNear(coords, radius)
    local best, bestD
    for _, m in pairs(machines) do
        local pos = vec3(m.x, m.y, m.z)
        if within(coords, pos, radius) then
            local d = #(coords - pos)
            if not bestD or d < bestD then best, bestD = m, d end
        end
    end
    return best
end

local function medicAtMachine(src)
    return machineNear(GetEntityCoords(GetPlayerPed(src)), Config.ECG.Machine.UseRadius + 1.5)
end

local function toPatient(target, kind, amount)
    TriggerClientEvent('kv-ambulance:client:patient', target, kind, amount)
end

local function planFor(inj)
    local byCause = Config.Plans[inj.cause]
    return (byCause and byCause[inj.severity]) or {}
end

local function findInjury(list, id)
    for i, inj in ipairs(list) do
        if inj.id == id then return inj, i end
    end
end

-- ---------------------------------------------------------------------------
-- Pain (see Config.Pain). Computed here, played on the patient's client (client/pain.lua).
-- ---------------------------------------------------------------------------
local effects = {}      -- [patient] = { relief = os.time, rush = os.time, over = os.time }

local function rawPain(target)
    local list = KVA_GetInjuryList(target)
    if not list then return 0 end
    local pain = 0
    for _, inj in ipairs(list) do
        local total = #planFor(inj)
        if total > 0 then
            local left = 1 - math.min(inj.done or 0, total) / total
            pain = pain + (Config.Pain.PerSeverity[inj.severity] or 0) * left
        end
    end
    return math.min(100, pain)
end

local function painState(target)
    local P = Config.Pain
    if not P.Enabled or noPulse(target) then return { pain = 0, raw = 0, relief = 0, woozy = 0, rush = 0 } end

    local now = os.time()
    local fx = effects[target] or {}
    local relief = math.max(0, (fx.relief or 0) - now)
    local rush = math.max(0, (fx.rush or 0) - now)

    local raw = rawPain(target)
    local felt = raw
    if relief > 0 then felt = felt * (1 - P.MorphineRelief) end
    if rush > 0 then felt = felt * (1 - P.AdrenalineRelief) end

    local woozy = 0
    if relief > 0 then
        local peak = ((fx.over or 0) > now) and P.OverdoseWoozy or P.Woozy
        woozy = peak * math.min(1, relief / (P.MorphineSeconds * 0.5))   -- fades out over the last half
    end
    return { pain = math.floor(felt), raw = math.floor(raw), relief = relief, woozy = woozy, rush = rush }
end

local function pushPain(target)
    if target and GetPlayerPed(target) ~= 0 then
        TriggerClientEvent('kv-ambulance:client:pain', target, painState(target))
    end
end
KVA_PushPain = pushPain

local function applyDrugEffect(target, def, overdose)
    local P, now = Config.Pain, os.time()
    effects[target] = effects[target] or {}
    local fx = effects[target]
    if def.effect == 'analgesic' then
        fx.relief = math.max(now, fx.relief or 0) + P.MorphineSeconds
        if overdose then fx.over = now + P.MorphineSeconds end
    elseif def.effect == 'stimulant' then
        fx.rush = math.max(now, fx.rush or 0) + P.AdrenalineSeconds
    end
    pushPain(target)
end

Callback('kv-ambulance:pain:get', function(src, cb)
    cb(true, painState(src))
end)

-- ---------------------------------------------------------------------------
-- Drugs
-- ---------------------------------------------------------------------------
local drugOrder = {}
for id in pairs(Config.Drugs) do drugOrder[#drugOrder + 1] = id end
table.sort(drugOrder, function(a, b)
    local oa, ob = Config.Drugs[a].order or 99, Config.Drugs[b].order or 99
    if oa ~= ob then return oa < ob end
    return a < b
end)

local function doseCount(target, id)
    local t = doses[target] and doses[target][id]
    if not t then return 0 end
    local now, keep = os.time(), {}
    for _, ts in ipairs(t) do
        if now - ts < Config.Treat.DoseWindow then keep[#keep + 1] = ts end
    end
    doses[target][id] = keep
    return #keep
end

-- ---------------------------------------------------------------------------
-- What the medic sees
-- ---------------------------------------------------------------------------
local function buildSnapshot(medic, target)
    local list, TP = KVA_GetInjuryList(target)
    if not list then return nil end
    local MP = KV.Functions.GetPlayer(medic)

    local injuries, bleed = {}, 0
    for _, inj in ipairs(list) do
        local plan = planFor(inj)
        if #plan > 0 then
            local done = inj.done or 0
            local steps = {}
            for i, sid in ipairs(plan) do
                local def = Config.Steps[sid]
                if def then
                    steps[#steps + 1] = {
                        id = sid, label = def.label, desc = def.desc, icon = def.icon,
                        item = def.itemLabel, have = hasItem(medic, MP, def.item),
                        state = (i <= done) and 'done' or ((i == done + 1) and 'next' or 'locked'),
                    }
                end
            end
            injuries[#injuries + 1] = {
                id = inj.id, region = inj.region, regionLabel = KVA_REGION_LABEL[inj.region],
                cause = inj.cause, causeLabel = KVA_CAUSE_LABEL[inj.cause],
                severity = inj.severity, severityLabel = KVA_SEV_WORD[inj.severity],
                count = inj.count or 1, done = done, total = #steps, steps = steps,
            }
            if (inj.cause == 'gunshot' or inj.cause == 'vehicle' or inj.cause == 'explosion')
                and done < #plan and inj.severity > bleed then
                bleed = inj.severity
            end
        end
    end
    table.sort(injuries, function(a, b)
        if a.severity ~= b.severity then return a.severity > b.severity end
        return a.regionLabel < b.regionLabel
    end)

    local ped = GetPlayerPed(target)
    local hp, maxhp = GetEntityHealth(ped), GetEntityMaxHealth(ped)
    local dead = noPulse(target)
    local pct = dead and 0 or math.max(0, math.min(1, (hp - 100) / math.max(1, maxhp - 100)))
    local bpm = 0
    if not dead then bpm = math.floor(62 + (1 - pct) * 68 + bleed * 6) end

    local ps = painState(target)
    local fails = cprFails[target] or 0
    local needsEcg = dead and fails >= Config.CPR.MaxFails
    local ecgReady = dead and (needsEcg or not Config.ECG.RequireFailedCpr)

    local state = 'conscious'
    if dead then state = 'arrest' elseif pct < 0.2 then state = 'critical' end

    local drugs = {}
    for _, id in ipairs(drugOrder) do
        local def = Config.Drugs[id]
        drugs[#drugs + 1] = {
            id = id, label = def.label, desc = def.desc, max = def.max,
            given = doseCount(target, id), have = hasItem(medic, MP, def.item), item = def.item,
        }
    end

    local ci = TP.PlayerData.charinfo or {}
    return {
        patient = { name = ('%s %s'):format(ci.firstname or 'Unknown', ci.lastname or 'patient'), self = target == medic },
        vitals = { pct = pct, bpm = bpm, bleed = bleed, state = state, pain = ps.pain, relief = ps.relief > 0 },
        injuries = injuries,
        drugs = drugs,
        cpr = {
            available = dead and not needsEcg, fails = fails, max = Config.CPR.MaxFails, needsEcg = needsEcg, ecgReady = ecgReady,
        },
        ecg = { have = hasItem(medic, MP, Config.ECG.Item), item = Config.ECG.ItemLabel, machine = medicAtMachine(medic) ~= nil },
    }
end

-- the session, or nil + the reason it is no good any more
local function getSession(src)
    local s = sessions[src]
    if not s then return nil, 'No patient selected.' end
    if not canTreat(src) then sessions[src] = nil return nil, 'You are not on duty.' end

    local tp, mp = GetPlayerPed(s.target), GetPlayerPed(src)
    if not tp or tp == 0 or not mp or mp == 0 then sessions[src] = nil return nil, 'The patient is gone.' end
    if isDead(mp) then sessions[src] = nil return nil, 'You cannot treat anyone right now.' end
    if #(GetEntityCoords(mp) - GetEntityCoords(tp)) > Config.Treat.Distance + 2.0 then
        sessions[src] = nil
        return nil, 'The patient is too far away.'
    end
    return s
end

-- ---------------------------------------------------------------------------
-- Open / refresh / close
-- ---------------------------------------------------------------------------
Callback('kv-ambulance:treat:open', function(src, cb, target)
    target = tonumber(target)
    if not target then return cb(false, 'No patient.') end
    if not canTreat(src) then return cb(false, 'You must be on duty as a paramedic.') end
    if target == src and not isAdmin(src) then   -- self-checks are admin-only (EMS Test menu), whatever AllowSelf says
        return cb(false, 'There is nobody close enough to treat.')
    end

    local tp, mp = GetPlayerPed(target), GetPlayerPed(src)
    if not tp or tp == 0 then return cb(false, 'Patient not found.') end
    if #(GetEntityCoords(mp) - GetEntityCoords(tp)) > Config.Treat.Distance + 1.0 then
        return cb(false, 'The patient is too far away.')
    end

    local snap = buildSnapshot(src, target)
    if not snap then return cb(false, 'The patient is not loaded.') end
    sessions[src] = { target = target }
    cb(true, snap)
end)

Callback('kv-ambulance:treat:refresh', function(src, cb)
    local s, why = getSession(src)
    if not s then return cb(false, why) end
    local snap = buildSnapshot(src, s.target)
    if not snap then sessions[src] = nil return cb(false, 'The patient is gone.') end
    cb(true, snap)
end)

RegisterNetEvent('kv-ambulance:server:treatClose', function()
    sessions[source] = nil
end)

-- ---------------------------------------------------------------------------
-- Wound steps (minigames)
-- ---------------------------------------------------------------------------
Callback('kv-ambulance:treat:beginStep', function(src, cb, injuryId, index)
    local s, why = getSession(src)
    if not s then return cb(false, why) end

    local list = KVA_GetInjuryList(s.target)
    local inj = list and findInjury(list, tostring(injuryId))
    if not inj then return cb(false, 'That wound is already treated.') end

    local plan = planFor(inj)
    index = tonumber(index)
    if index ~= (inj.done or 0) + 1 then return cb(false, 'That step is not next.') end

    local def = Config.Steps[plan[index]]
    if not def then return cb(false, 'Unknown step.') end

    local MP = KV.Functions.GetPlayer(src)
    if not hasItem(src, MP, def.item) then return cb(false, ('You need: %s.'):format(def.itemLabel)) end

    s.step = { injury = inj.id, index = index, id = plan[index], startedAt = GetGameTimer() }
    cb(true, { game = def.game, variant = def.variant, label = def.label, hint = def.hint, severity = inj.severity })
end)

Callback('kv-ambulance:treat:finishStep', function(src, cb, injuryId, index, success)
    local s, why = getSession(src)
    if not s then return cb(false, why) end

    local st = s.step
    if not st or st.injury ~= tostring(injuryId) or st.index ~= tonumber(index) then
        return cb(false, 'There is no treatment in progress.')
    end
    s.step = nil

    local def = Config.Steps[st.id]
    local MP = KV.Functions.GetPlayer(src)
    -- the materials are used up whether it went well or not
    if not useItem(src, MP, def.item) then return cb(false, ('You need: %s.'):format(def.itemLabel)) end

    local elapsed = GetGameTimer() - st.startedAt
    if success ~= true or elapsed < (def.minMs or 0) then
        if Config.Treat.FailDamage > 0 then toPatient(s.target, 'damage', Config.Treat.FailDamage) end
        return cb(true, {
            result = 'fail',
            msg = success == true and 'Too rushed, that did not hold.' or 'That did not go well. Try again.',
            data = buildSnapshot(src, s.target),
        })
    end

    local list, TP = KVA_GetInjuryList(s.target)
    local inj, pos
    if list then inj, pos = findInjury(list, st.injury) end
    if not inj then
        return cb(true, { result = 'fail', msg = 'That wound is already treated.', data = buildSnapshot(src, s.target) })
    end

    inj.done = st.index
    local msg = def.label .. ': done.'
    if st.index >= #planFor(inj) then
        table.remove(list, pos)
        local heal = Config.Treat.HealPerSeverity[inj.severity] or 0
        if heal > 0 then toPatient(s.target, 'heal', heal) end
        msg = 'Wound fully treated.'
    end
    KVA_SaveInjuries(TP, list)
    pushPain(s.target)

    cb(true, { result = 'ok', msg = msg, data = buildSnapshot(src, s.target) })
end)

-- ---------------------------------------------------------------------------
-- Drugs
-- ---------------------------------------------------------------------------
Callback('kv-ambulance:treat:drug', function(src, cb, drugId)
    local s, why = getSession(src)
    if not s then return cb(false, why) end

    drugId = tostring(drugId)
    local def = Config.Drugs[drugId]
    if not def then return cb(false, 'Unknown drug.') end

    local target = s.target
    local dead = noPulse(target)
    if dead and not def.cpr then
        return cb(true, { result = 'fail', msg = 'No pulse. Start CPR first.', data = buildSnapshot(src, target) })
    end

    local MP = KV.Functions.GetPlayer(src)
    if not hasItem(src, MP, def.item) then return cb(false, ('You need: %s.'):format(def.label)) end
    if not useItem(src, MP, def.item) then return cb(false, ('You need: %s.'):format(def.label)) end

    local before = doseCount(target, drugId)
    doses[target] = doses[target] or {}
    doses[target][drugId] = doses[target][drugId] or {}
    table.insert(doses[target][drugId], os.time())

    local overdose = before >= def.max
    if not dead then applyDrugEffect(target, def, overdose) end

    if overdose then
        if Config.Treat.OverdoseDamage > 0 and not dead then toPatient(target, 'damage', Config.Treat.OverdoseDamage) end
        return cb(true, { result = 'overdose', msg = def.label .. ' overdose! The patient is crashing.', data = buildSnapshot(src, target) })
    end

    if def.cpr then adrenaline[target] = os.time() end
    if (def.heal or 0) > 0 and not dead then toPatient(target, 'heal', def.heal) end
    cb(true, { result = 'ok', msg = def.label .. ' given.', data = buildSnapshot(src, target) })
end)

-- ---------------------------------------------------------------------------
-- Bringing someone back (CPR or defibrillator): pulse back, help-up animation, state wiped
-- ---------------------------------------------------------------------------
local function reviveTarget(medic, target)
    adrenaline[target] = nil
    fakeArrest[target] = nil
    cprFails[target] = nil
    ecgConnected[target] = nil
    rhythms[target] = nil
    shocks[target] = nil
    effects[target] = nil
    toPatient(target, 'revive', Config.Revive.Health)
    TriggerClientEvent('kv-ambulance:client:helpUp', target, 'patient', medic)
    if target ~= medic then TriggerClientEvent('kv-ambulance:client:helpUp', medic, 'medic', target) end
end

-- ---------------------------------------------------------------------------
-- Quick revive (radial -> Ambulance -> Revive): the closest patient with no pulse is brought back straight away.
-- Same result as a successful CPR / shock (pulse back, help-up animation, CPR / ECG state wiped), without the minigames.
-- ---------------------------------------------------------------------------
RegisterNetEvent('kv-ambulance:server:quickRevive', function(target)
    local src = source
    if not Config.Revive.Quick then return end
    if not canTreat(src) then return KV.Functions.Notify(src, 'You must be on duty as a paramedic.', 'error') end

    target = tonumber(target)
    if not target or (target == src and not isAdmin(src)) then return KV.Functions.Notify(src, 'There is nobody to revive.', 'error') end
    local mp, tp = GetPlayerPed(src), GetPlayerPed(target)
    if not tp or tp == 0 or not mp or mp == 0 then return KV.Functions.Notify(src, 'The patient is gone.', 'error') end
    if isDead(mp) then return KV.Functions.Notify(src, 'You cannot do that right now.', 'error') end
    if #(GetEntityCoords(mp) - GetEntityCoords(tp)) > Config.Treat.Distance + 2.0 then
        return KV.Functions.Notify(src, 'The patient is too far away.', 'error')
    end
    if not noPulse(target) then return KV.Functions.Notify(src, 'The patient has a pulse.', 'error') end

    reviveTarget(src, target)
    KV.Functions.Notify(src, 'Patient revived.', 'success')
end)

-- ---------------------------------------------------------------------------
-- CPR
-- ---------------------------------------------------------------------------
Callback('kv-ambulance:treat:cprStart', function(src, cb)
    local s, why = getSession(src)
    if not s then return cb(false, why) end
    if not noPulse(s.target) then return cb(false, 'The patient has a pulse.') end
    if (cprFails[s.target] or 0) >= Config.CPR.MaxFails then
        return cb(false, 'CPR is not working any more. Hook the patient up to the ECG.')
    end

    s.cpr = GetGameTimer()
    cb(true, { game = 'cpr', label = 'CPR', hint = 'Press SPACE (or click) in time with the beat.',
        compressions = Config.CPR.Compressions, bpm = Config.CPR.BPM })
end)

Callback('kv-ambulance:treat:cprFinish', function(src, cb, compressions, accuracy)
    local s, why = getSession(src)
    if not s then return cb(false, why) end

    local startedAt = s.cpr
    s.cpr = nil
    if not startedAt then return cb(false, 'CPR was not started.') end

    local target = s.target
    compressions = tonumber(compressions) or 0
    accuracy = math.max(0.0, math.min(1.0, tonumber(accuracy) or 0.0))
    local need = Config.CPR.Compressions

    if compressions < need or GetGameTimer() - startedAt < need * Config.CPR.MinMsPerCompression then
        -- rushing it counts as a failed attempt (1/3, 2/3 ...)
        local msg = 'Too rushed. Keep to the rhythm.'
        if noPulse(target) then
            cprFails[target] = (cprFails[target] or 0) + 1
            if cprFails[target] >= Config.CPR.MaxFails then msg = 'Too rushed, and CPR is not working. Hook the patient up to the ECG.' end
        end
        return cb(true, { result = 'fail', msg = msg, data = buildSnapshot(src, target) })
    end
    if not noPulse(target) then
        return cb(true, { result = 'ok', msg = 'The patient already has a pulse.', data = buildSnapshot(src, target) })
    end

    local chance = 0.0
    if accuracy >= Config.CPR.MinAccuracy then
        chance = Config.CPR.BaseChance + accuracy * Config.CPR.AccuracyWeight
        if adrenaline[target] and os.time() - adrenaline[target] < 180 then chance = chance + Config.CPR.AdrenalineBonus end
        chance = math.min(chance, 0.95)
    end

    if math.random() < chance then
        reviveTarget(src, target)
        local snap = buildSnapshot(src, target)
        if snap then
            -- the patient's client needs a moment to get up: show them as revived straight away
            snap.vitals.state, snap.vitals.pct, snap.vitals.bpm = 'critical', 0.5, 96
            snap.cpr.available = false
        end
        return cb(true, { result = 'ok', msg = 'You got a pulse back!', data = snap })
    end

    cprFails[target] = (cprFails[target] or 0) + 1
    local msg = 'No pulse yet. Keep going.'
    if cprFails[target] >= Config.CPR.MaxFails then
        msg = 'CPR is not working. Hook the patient up to the ECG.'
    end
    cb(true, { result = 'fail', msg = msg, data = buildSnapshot(src, target) })
end)

-- ---------------------------------------------------------------------------
-- ECG / defibrillator
-- ---------------------------------------------------------------------------
-- the session, plus the patient, once CPR has failed enough for the ECG to be allowed
local function ecgSession(src)
    local s, why = getSession(src)
    if not s then return nil, why end
    if not noPulse(s.target) then return nil, 'The patient has a pulse.' end
    if Config.ECG.RequireFailedCpr and (cprFails[s.target] or 0) < Config.CPR.MaxFails then return nil, 'Keep trying CPR first.' end

    -- the ECG only works at a machine that is on the floor next to the patient
    local m = medicAtMachine(src)
    if not m then return nil, 'Place the ECG machine next to the patient, walk up to it and press E.' end
    if not within(vec3(m.x, m.y, m.z), GetEntityCoords(GetPlayerPed(s.target)), Config.ECG.Machine.MaxFromPatient + 1.0) then
        return nil, 'The ECG machine is too far from the patient. Move it closer.'
    end
    return s, s.target
end

local function rhythmOf(target)
    if not rhythms[target] then
        rhythms[target] = (math.random() < Config.ECG.AsystoleChance) and 'asystole' or 'vf'
    end
    -- adrenaline restarts electrical activity in a flatline: it turns into VF
    if rhythms[target] == 'asystole' and adrenaline[target] and os.time() - adrenaline[target] < 180 then
        rhythms[target] = 'vf'
    end
    return rhythms[target]
end

-- does this patient need the ECG now? (decides if the machine menu offers "Use ECG")
Callback('kv-ambulance:ecg:ready', function(src, cb, target)
    if not canTreat(src) then return cb(false, 'You must be on duty as a paramedic.') end
    target = tonumber(target)
    local tp = target and GetPlayerPed(target)
    if not tp or tp == 0 then return cb(true, false) end
    local ready = noPulse(target)
        and (not Config.ECG.RequireFailedCpr or (cprFails[target] or 0) >= Config.CPR.MaxFails)
    cb(true, ready and true or false)
end)

Callback('kv-ambulance:ecg:begin', function(src, cb)
    local s, target = ecgSession(src)
    if not s then return cb(false, target) end
    s.ecgStart, s.charge = GetGameTimer(), nil
    cb(true, {
        game = 'ecg', connected = ecgConnected[target] and true or false,
        energies = Config.ECG.Energies, chargeMs = Config.ECG.ChargeMs, holdMs = Config.ECG.HoldMs,
        shocks = shocks[target] or 0, maxShocks = Config.ECG.MaxShocks,
    })
end)

-- the client says the 4 leads are on
Callback('kv-ambulance:ecg:leads', function(src, cb)
    local s, target = ecgSession(src)
    if not s then return cb(false, target) end
    if not s.ecgStart or GetGameTimer() - s.ecgStart < Config.ECG.MinLeadMs then
        return cb(true, { result = 'fail', msg = 'The leads did not take. Try again.' })
    end
    ecgConnected[target] = true
    cb(true, { result = 'ok' })
end)

-- read the rhythm (again): used after connecting, and after giving adrenaline
Callback('kv-ambulance:ecg:rhythm', function(src, cb)
    local s, target = ecgSession(src)
    if not s then return cb(false, target) end
    if not ecgConnected[target] then return cb(true, { result = 'fail', msg = 'The leads are not connected.' }) end
    cb(true, {
        result = 'ok', rhythm = rhythmOf(target),
        shocks = shocks[target] or 0, maxShocks = Config.ECG.MaxShocks, data = buildSnapshot(src, target),
    })
end)

local function energyDef(joules)
    for _, e in ipairs(Config.ECG.Energies) do
        if e.joules == joules then return e end
    end
end

Callback('kv-ambulance:ecg:charge', function(src, cb, joules)
    local s, target = ecgSession(src)
    if not s then return cb(false, target) end
    if not ecgConnected[target] then return cb(true, { result = 'fail', msg = 'The leads are not connected.' }) end
    local e = energyDef(tonumber(joules))
    if not e then return cb(false, 'Bad energy setting.') end
    if rhythmOf(target) ~= 'vf' then
        return cb(true, { result = 'fail', msg = 'Flatline: not a shockable rhythm. Give adrenaline, then re-check.' })
    end
    s.charge = { at = GetGameTimer(), joules = e.joules }
    cb(true, { result = 'ok' })
end)

Callback('kv-ambulance:ecg:shock', function(src, cb)
    local s, target = ecgSession(src)
    if not s then return cb(false, target) end

    local ch = s.charge
    s.charge = nil
    local age = ch and (GetGameTimer() - ch.at) or 0
    if not ch or age < Config.ECG.ChargeMs - 300 then
        return cb(true, { result = 'fail', msg = 'The defibrillator is not charged.' })
    end
    if age > Config.ECG.HoldMs + 1500 then
        return cb(true, { result = 'fail', msg = 'The charge dissipated. Charge again.' })
    end
    if rhythmOf(target) ~= 'vf' then
        return cb(true, { result = 'fail', msg = 'Not a shockable rhythm.' })
    end

    TriggerClientEvent('kv-ambulance:client:shock', target)
    if target ~= src then TriggerClientEvent('kv-ambulance:client:shock', src) end

    local chance = energyDef(ch.joules).chance
    if adrenaline[target] and os.time() - adrenaline[target] < 180 then chance = chance + Config.ECG.AdrenalineBonus end
    chance = math.min(chance, 0.95)

    if math.random() < chance then
        reviveTarget(src, target)
        local snap = buildSnapshot(src, target)
        if snap then
            snap.vitals.state, snap.vitals.pct, snap.vitals.bpm = 'critical', 0.5, 96
            snap.cpr.available, snap.cpr.needsEcg, snap.cpr.ecgReady = false, false, false
        end
        return cb(true, { result = 'ok', revived = true, msg = 'Pulse restored!', data = snap })
    end

    shocks[target] = (shocks[target] or 0) + 1
    if shocks[target] >= Config.ECG.MaxShocks then
        -- nothing is working: back to CPR, and the rhythm is read fresh next time
        shocks[target], cprFails[target], rhythms[target] = nil, nil, nil
        return cb(true, { result = 'fail', backToCpr = true, msg = 'No response. Go back to CPR.', data = buildSnapshot(src, target) })
    end
    cb(true, {
        result = 'fail', msg = 'No change. Charge and shock again.',
        shocks = shocks[target], maxShocks = Config.ECG.MaxShocks, data = buildSnapshot(src, target),
    })
end)

-- ---------------------------------------------------------------------------
-- ECG machine: put it down / pick it up / sync
-- ---------------------------------------------------------------------------
RegisterNetEvent('kv-ambulance:server:requestEcgMachines', function()
    broadcastMachines(source)
end)

Callback('kv-ambulance:ecg:place', function(src, cb, x, y, z, h)
    if not canTreat(src) then return cb(false, 'You must be on duty as a paramedic.') end
    local MP = KV.Functions.GetPlayer(src)
    if not hasItem(src, MP, Config.ECG.Item) then return cb(false, ('You need an %s.'):format(Config.ECG.ItemLabel)) end

    x, y, z, h = tonumber(x), tonumber(y), tonumber(z), tonumber(h)
    if not (finite(x) and finite(y) and finite(z) and finite(h)) then return cb(false, 'Bad position.') end

    local M = Config.ECG.Machine
    if not within(GetEntityCoords(GetPlayerPed(src)), vec3(x, y, z), M.PlaceDistance + 3.0) then
        return cb(false, 'That is too far away from you.')
    end

    local now = GetGameTimer()
    if lastPlace[src] and now - lastPlace[src] < 1000 then return cb(false, 'Slow down.') end
    lastPlace[src] = now

    -- one machine each: placing again moves yours
    local others = 0
    for _, m in pairs(machines) do
        if m.owner ~= src then others = others + 1 end
    end
    if others >= (M.MaxTotal or 30) then return cb(false, 'There are too many ECG machines out already.') end
    for id, m in pairs(machines) do
        if m.owner == src then machines[id] = nil end
    end

    local id = nextMachine
    nextMachine = nextMachine + 1
    machines[id] = { id = id, owner = src, x = x, y = y, z = z, w = h % 360.0, at = os.time() }
    broadcastMachines()
    cb(true, { id = id })
end)

Callback('kv-ambulance:ecg:pickup', function(src, cb, id)
    if not canTreat(src) then return cb(false, 'You must be on duty as a paramedic.') end
    local m = machines[tonumber(id)]
    if not m then return cb(false, 'That machine is already gone.') end
    if not within(GetEntityCoords(GetPlayerPed(src)), vec3(m.x, m.y, m.z), Config.ECG.Machine.UseRadius + 3.0) then
        return cb(false, 'You are too far away.')
    end
    machines[m.id] = nil
    broadcastMachines()
    cb(true)
end)

-- a machine nobody picks up does not stay forever
CreateThread(function()
    while true do
        Wait(30000)
        local minutes = Config.ECG.Machine.ExpireMinutes
        if minutes and next(machines) ~= nil then
            local changed, now = false, os.time()
            for id, m in pairs(machines) do
                if now - m.at > minutes * 60 then
                    machines[id] = nil
                    changed = true
                end
            end
            if changed then broadcastMachines() end
        end
    end
end)

-- ---------------------------------------------------------------------------
-- Equipment ped (client/equipment.lua)
-- ---------------------------------------------------------------------------
local lastTake = {}

local function nearEquipmentPed(src)
    local c = Config.Equipment.Ped.coords
    local pc = GetEntityCoords(GetPlayerPed(src))
    return #(pc - vec3(c.x, c.y, c.z)) <= Config.Equipment.Radius + 4.0
end

Callback('kv-ambulance:equip:list', function(src, cb)
    if not canTreat(src) then return cb(false, 'Only on-duty paramedics can use this.') end
    if not nearEquipmentPed(src) then return cb(false, 'You are too far away.') end
    cb(true, { title = Config.Equipment.Prompt, items = Config.Equipment.Items })
end)

Callback('kv-ambulance:equip:take', function(src, cb, item, amount)
    if not canTreat(src) then return cb(false, 'Only on-duty paramedics can use this.') end
    if not nearEquipmentPed(src) then return cb(false, 'You are too far away.') end

    local def
    for _, it in ipairs(Config.Equipment.Items) do
        if it.item == item then def = it break end
    end
    if not def then return cb(false, 'Unknown item.') end

    amount = math.floor(tonumber(amount) or 1)
    if amount < 1 or amount > (def.max or 1) then return cb(false, ('You can take 1 to %d at a time.'):format(def.max or 1)) end

    local now = GetGameTimer()
    if lastTake[src] and now - lastTake[src] < Config.Equipment.TakeCooldownMs then return cb(false, 'Slow down.') end
    lastTake[src] = now

    local Player = KV.Functions.GetPlayer(src)
    if not Player then return cb(false, 'Player not found.') end
    local ok, added = pcall(function() return Player.Functions.AddItem(def.item, amount) end)
    if not ok or not added then
        return cb(false, ('Could not give %s. Check your inventory space and that the item exists in kv-core.'):format(def.label))
    end
    cb(true, { msg = ('Took %dx %s.'):format(amount, def.label) })
end)

-- ---------------------------------------------------------------------------
-- Admin test tools (radial menu -> EMS Test)
-- ---------------------------------------------------------------------------
Callback('kv-ambulance:isAdmin', function(src, cb)
    cb(isAdmin(src))
end)

-- gives the admin a few random wounds to practise on
RegisterNetEvent('kv-ambulance:server:adminWound', function()
    local src = source
    if not isAdmin(src) then return end

    local regions, causes = {}, {}
    for r in pairs(KVA_REGION_LABEL) do regions[#regions + 1] = r end
    for c in pairs(KVA_CAUSE_LABEL) do causes[#causes + 1] = c end

    for i = #regions, 2, -1 do   -- shuffle so the wounds land on different body parts
        local j = math.random(1, i)
        regions[i], regions[j] = regions[j], regions[i]
    end
    for i = 1, 3 do
        KVA_AddInjury(src, regions[i], causes[math.random(1, #causes)], math.random(1, 3))
    end
    pushPain(src)
    KV.Functions.Notify(src, 'Added 3 random wounds to you.', 'success')
end)

-- toggles a simulated cardiac arrest on the admin so CPR can be practised without dying
RegisterNetEvent('kv-ambulance:server:adminArrest', function()
    local src = source
    if not isAdmin(src) then return end
    if fakeArrest[src] then
        fakeArrest[src] = nil
        return KV.Functions.Notify(src, 'Test cardiac arrest cancelled.', 'success')
    end
    fakeArrest[src] = true
    adrenaline[src] = nil
    KV.Functions.Notify(src, 'Test cardiac arrest ON. Use "Examine me" then Start CPR.', 'success', 6000)
end)

RegisterNetEvent('kv-ambulance:server:adminClear', function()
    local src = source
    if not isAdmin(src) then return end
    KVA_ClearInjuries(src)
    pushPain(src)
    KV.Functions.Notify(src, 'Your wounds were cleared.', 'success')
end)

-- ---------------------------------------------------------------------------
-- txAdmin heal (player menu "Heal" / "Heal everyone"): the player is made whole again, so every wound goes and
-- whatever treatment, CPR or ECG they were part of is stopped (for them and for the medic working on them).
-- txAdmin sends { id = <server id> }, or id = -1 for everyone.
-- ---------------------------------------------------------------------------
local function healedByTxAdmin(target)
    -- wounds
    KVA_ClearInjuries(target)

    -- anything running ON this player (test arrest, CPR / ECG state, drug effects)
    fakeArrest[target] = nil
    cprFails[target], ecgConnected[target], rhythms[target], shocks[target] = nil, nil, nil, nil
    effects[target], adrenaline[target], doses[target] = nil, nil, nil

    -- treatments in progress: the patient's own screen, and any medic who has this player open
    local stopped = { [target] = true }
    sessions[target] = nil
    for medic, sess in pairs(sessions) do
        if sess.target == target then
            sessions[medic] = nil
            stopped[medic] = true
        end
    end
    for src in pairs(stopped) do
        TriggerClientEvent('kv-ambulance:client:treatStop', src, src == target and 'You have been healed.' or 'The patient has been healed.')
    end

    if KVA_ReleaseTransport then KVA_ReleaseTransport(target) end   -- out of the boot / vehicle hold, no longer escorted
    pushPain(target)   -- no more limp / pain effects

    -- food and water come back up too (Config.TxAdminHeal, nil = leave that one alone)
    local H = Config.TxAdminHeal or {}
    local Player = KV.Functions.GetPlayer(target)
    if Player then
        if H.Food ~= nil then Player.Functions.SetMetaData('hunger', math.max(0, math.min(100, tonumber(H.Food) or 100))) end
        if H.Water ~= nil then Player.Functions.SetMetaData('thirst', math.max(0, math.min(100, tonumber(H.Water) or 100))) end
    end
end

AddEventHandler('txAdmin:events:healedPlayer', function(data)
    local id = data and tonumber(data.id)
    if not id then return end

    if id == -1 then
        for _, src in ipairs(KV.Functions.GetPlayers()) do
            healedByTxAdmin(tonumber(src))
        end
    elseif GetPlayerPed(id) ~= 0 then
        healedByTxAdmin(id)
    end
end)

-- ---------------------------------------------------------------------------
-- Cleanup
-- ---------------------------------------------------------------------------
AddEventHandler('playerDropped', function()
    local src = source
    sessions[src] = nil
    doses[src] = nil
    adrenaline[src] = nil
    fakeArrest[src] = nil
    cprFails[src], ecgConnected[src], rhythms[src], shocks[src], lastTake[src], effects[src] = nil, nil, nil, nil, nil, nil
    lastPlace[src] = nil

    local removed = false
    for id, m in pairs(machines) do
        if m.owner == src then
            machines[id] = nil
            removed = true
        end
    end
    if removed then broadcastMachines() end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then sessions, doses, adrenaline, fakeArrest = {}, {}, {}, {}
        cprFails, ecgConnected, rhythms, shocks, lastTake, effects = {}, {}, {}, {}, {}, {}
        machines, lastPlace = {}, {}
    end
end)
