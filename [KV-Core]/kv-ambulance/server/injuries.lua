local KV = exports['kv-core']:GetCoreObject()

-- ---------------------------------------------------------------------------
-- Vocabulary
-- ---------------------------------------------------------------------------
local REGION_LABEL = {
    head = 'Head', neck = 'Neck', chest = 'Chest', abdomen = 'Abdomen', pelvis = 'Pelvis',
    left_arm = 'Left arm', right_arm = 'Right arm', left_leg = 'Left leg', right_leg = 'Right leg',
}

-- region -> body class used by the findings tables
local CLASS = {
    head = 'head', neck = 'neck', chest = 'chest', abdomen = 'abdomen', pelvis = 'abdomen',
    left_arm = 'limb', right_arm = 'limb', left_leg = 'limb', right_leg = 'limb',
}

local CAUSE_LABEL = {
    gunshot = 'Gunshot wound', melee = 'Blunt trauma', fall = 'Fall injury',
    vehicle = 'Vehicle collision', explosion = 'Explosion injury', fire = 'Burn injury',
}

-- ---------------------------------------------------------------------------
-- What each machine can see. Index = severity (1 minor, 2 moderate, 3 severe).
-- A cause that is missing for a machine is simply not visible on it.
-- ---------------------------------------------------------------------------
local BLUNT_CT = {
    head    = { 'No skull fracture.', 'Hairline skull fracture.', 'Depressed skull fracture.' },
    neck    = { 'No bony injury.', 'Neck strain, no fracture.', 'Cervical spine fracture.' },
    chest   = { 'No fracture.', 'Cracked rib.', 'Multiple rib fractures.' },
    abdomen = { 'No bony injury.', 'Pelvic bruising, no fracture.', 'Pelvic fracture.' },
    limb    = { 'No fracture.', 'Hairline fracture.', 'Displaced fracture.' },
}

local BLUNT_MRI = {
    head    = { 'No brain injury, mild swelling.', 'Concussion.', 'Brain contusion with swelling.' },
    neck    = { 'Mild muscle strain.', 'Ligament sprain.', 'Spinal cord compression.' },
    chest   = { 'Chest muscle bruising.', 'Lung bruising.', 'Organ bruising and bleeding.' },
    abdomen = { 'Muscle bruising.', 'Organ bruising.', 'Organ rupture risk with internal bleeding.' },
    limb    = { 'Muscle bruising.', 'Ligament sprain.', 'Torn ligament or tendon.' },
}

local FINDINGS = {
    CT = {
        gunshot = {
            head    = { 'Scalp wound, skull intact.', 'Skull fracture with bullet fragments.', 'Penetrating head wound with intracranial bleeding.' },
            neck    = { 'Neck wound, no vessel injury seen.', 'Track near the airway with swelling.', 'Major neck trauma with vessel injury.' },
            chest   = { 'Superficial chest wall track.', 'Rib fracture and lung bruising.', 'Collapsed lung with internal bleeding.' },
            abdomen = { 'Abdominal wall track only.', 'Track with possible internal bleeding.', 'Deep wound with internal bleeding.' },
            limb    = { 'Superficial track, bone intact.', 'Bone chipped by the bullet.', 'Shattered bone with bullet fragments.' },
        },
        melee = BLUNT_CT, fall = BLUNT_CT, vehicle = BLUNT_CT,
        explosion = {
            head    = { 'Minor shrapnel fragments.', 'Embedded shrapnel and skull damage.', 'Severe blast trauma with extensive shrapnel.' },
            neck    = { 'Minor shrapnel fragments.', 'Embedded shrapnel and bone damage.', 'Severe blast trauma with extensive shrapnel.' },
            chest   = { 'Minor shrapnel fragments.', 'Embedded shrapnel and bone damage.', 'Severe blast trauma with extensive shrapnel.' },
            abdomen = { 'Minor shrapnel fragments.', 'Embedded shrapnel and bone damage.', 'Severe blast trauma with extensive shrapnel.' },
            limb    = { 'Minor shrapnel fragments.', 'Embedded shrapnel and bone damage.', 'Severe blast trauma with extensive shrapnel.' },
        },
        -- fire: soft tissue only, nothing for a CT to see
    },
    MRI = {
        gunshot = {
            head    = { 'Mild soft tissue swelling.', 'Brain contusion around the track.', 'Severe brain tissue damage.' },
            neck    = { 'Soft tissue bruising.', 'Muscle and nerve damage.', 'Severe nerve and vessel damage.' },
            chest   = { 'Chest wall muscle bruising.', 'Lung tissue damage.', 'Heart or major vessel involvement likely.' },
            abdomen = { 'Abdominal wall bruising.', 'Organ laceration (liver, spleen or bowel).', 'Severe organ damage.' },
            limb    = { 'Muscle bruising.', 'Muscle and nerve damage.', 'Severe muscle, nerve and vessel damage.' },
        },
        melee = BLUNT_MRI, fall = BLUNT_MRI, vehicle = BLUNT_MRI,
        explosion = {
            head    = { 'Mild soft tissue injury.', 'Concussive brain injury.', 'Severe blast brain injury.' },
            neck    = { 'Mild soft tissue injury.', 'Soft tissue and nerve trauma.', 'Severe soft tissue trauma.' },
            chest   = { 'Mild soft tissue injury.', 'Lung and soft tissue trauma.', 'Severe lung and organ trauma.' },
            abdomen = { 'Mild soft tissue injury.', 'Organ and soft tissue trauma.', 'Severe organ trauma.' },
            limb    = { 'Mild soft tissue injury.', 'Muscle and tendon trauma.', 'Severe soft tissue trauma.' },
        },
        fire = {
            head    = { 'First-degree burn (redness).', 'Second-degree burn (blistering).', 'Third-degree burn (full thickness).' },
            neck    = { 'First-degree burn (redness).', 'Second-degree burn (blistering).', 'Third-degree burn (full thickness).' },
            chest   = { 'First-degree burn (redness).', 'Second-degree burn (blistering).', 'Third-degree burn (full thickness).' },
            abdomen = { 'First-degree burn (redness).', 'Second-degree burn (blistering).', 'Third-degree burn (full thickness).' },
            limb    = { 'First-degree burn (redness).', 'Second-degree burn (blistering).', 'Third-degree burn (full thickness).' },
        },
    },
}

local SEV_WORD = { 'Minor', 'Moderate', 'Severe' }

-- ---------------------------------------------------------------------------
-- Pure analysis: (scan kind, injury list) -> report
-- ---------------------------------------------------------------------------
function KVA_Analyse(kind, injuries)
    local table_ = FINDINGS[kind]
    local findings, regions = {}, {}

    for _, inj in ipairs(injuries or {}) do
        local byCause = table_ and table_[inj.cause]
        local byClass = byCause and byCause[CLASS[inj.region]]
        local text = byClass and byClass[inj.severity]
        if text then
            findings[#findings + 1] = {
                region = inj.region,
                regionLabel = REGION_LABEL[inj.region],
                title = CAUSE_LABEL[inj.cause],
                text = text,
                severity = inj.severity,
                severityLabel = SEV_WORD[inj.severity],
                count = inj.count or 1,
            }
            if (regions[inj.region] or 0) < inj.severity then regions[inj.region] = inj.severity end
        end
    end

    table.sort(findings, function(a, b)
        if a.severity ~= b.severity then return a.severity > b.severity end
        return a.regionLabel < b.regionLabel
    end)

    local worst = 0
    for _, f in ipairs(findings) do if f.severity > worst then worst = f.severity end end

    local summary
    if worst == 0 then
        summary = 'No abnormality detected.'
    elseif worst == 1 then
        summary = 'Minor findings. Rest and observation advised.'
    elseif worst == 2 then
        summary = 'Moderate injuries found. Medical treatment recommended.'
    else
        summary = 'Severe injuries found. Urgent treatment required.'
    end

    return { kind = kind, findings = findings, regions = regions, worst = worst, summary = summary }
end

-- ---------------------------------------------------------------------------
-- Storage (character metadata: 'injuries')
-- ---------------------------------------------------------------------------
local function expired(inj, now)
    local minutes = Config.Injuries.ExpireMinutes[inj.severity]
    if not minutes then return false end
    return (now - (inj.time or now)) > minutes * 60
end

local idCounter = 0
local function newInjuryId()
    idCounter = idCounter + 1
    return ('%x%x%x'):format(os.time(), idCounter, math.random(0, 4095))
end

local function getInjuries(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return nil end
    local list = Player.PlayerData.metadata and Player.PlayerData.metadata.injuries or {}
    local now, kept, changed = os.time(), {}, false
    for _, inj in ipairs(list) do
        if expired(inj, now) then
            changed = true
        else
            if not inj.id then inj.id = newInjuryId() changed = true end
            kept[#kept + 1] = inj
        end
    end
    if changed then Player.Functions.SetMetaData('injuries', kept) end
    return kept, Player
end

function KVA_ClearInjuries(src)
    local Player = KV.Functions.GetPlayer(src)
    if Player then Player.Functions.SetMetaData('injuries', {}) end
end
exports('ClearInjuries', KVA_ClearInjuries)

exports('GetInjuries', function(src) return (getInjuries(src)) end)

local function severityFor(damage)
    local s = Config.Injuries.Severity
    if damage < s[1] then return 1 end
    if damage < s[2] then return 2 end
    return 3
end

local function addInjury(src, region, cause, severity)
    local list, Player = getInjuries(src)
    if not list then return end

    local now = os.time()
    for _, inj in ipairs(list) do
        -- the same kind of injury to the same place within 10 minutes stacks up
        if inj.region == region and inj.cause == cause and now - inj.time < 600 then
            inj.count = (inj.count or 1) + 1
            inj.severity = math.max(inj.severity, severity)
            if inj.count >= 3 and inj.severity < 3 then inj.severity = inj.severity + 1 end
            inj.time = now
            inj.done = 0   -- hurt again: any treatment progress on this wound starts over
            return Player.Functions.SetMetaData('injuries', list)
        end
    end

    list[#list + 1] = { id = newInjuryId(), region = region, cause = cause, severity = severity, count = 1, time = now, done = 0 }
    while #list > Config.Injuries.MaxStored do table.remove(list, 1) end
    Player.Functions.SetMetaData('injuries', list)
end

local lastReport = {}

RegisterNetEvent('kv-ambulance:server:addInjury', function(region, cause, damage)
    local src = source
    if not REGION_LABEL[region] or not CAUSE_LABEL[cause] then return end
    damage = tonumber(damage)
    if not damage or damage <= 0 or damage > 1000 then return end

    -- stop a modified client flooding the metadata
    local now = GetGameTimer()
    if lastReport[src] and now - lastReport[src] < 250 then return end
    lastReport[src] = now

    addInjury(src, region, cause, severityFor(damage))
end)

AddEventHandler('playerDropped', function() lastReport[source] = nil end)

-- ---------------------------------------------------------------------------
-- Scan callback: the report is built here from the stored injuries
-- ---------------------------------------------------------------------------
-- The report of a CT / MRI scan for `target` (a server id), built from THEIR recorded injuries.
-- Used by the scanner console (server/scanners.lua): the doctor runs it, the patient is the one lying on the bed.
function KVA_ScanReport(kind, target)
    local def = Config.Scan[kind]
    if not def then return nil, 'Unknown scan.' end

    local list, Player = getInjuries(target)
    if not list then return nil, 'The patient is not loaded.' end

    local report = KVA_Analyse(kind, list)
    local ci = Player.PlayerData.charinfo or {}
    report.label = def.label
    report.blurb = def.blurb
    report.patient = ('%s %s'):format(ci.firstname or '', ci.lastname or '')
    report.date = os.date('%d/%m/%Y %H:%M')
    return report
end

-- ---------------------------------------------------------------------------
-- Test command (console / admins only): /testinjury <region> <cause> <damage>
--   e.g. /testinjury left_arm gunshot 30        /testinjury clear
-- ---------------------------------------------------------------------------
RegisterCommand('testinjury', function(src, args)
    if src == 0 then return print('[kv-ambulance] run this in game') end
    if args[1] == 'clear' then
        KVA_ClearInjuries(src)
        return KV.Functions.Notify(src, 'Injuries cleared.', 'info')
    end
    local region, cause, dmg = args[1], args[2], tonumber(args[3]) or 20
    if not REGION_LABEL[region] or not CAUSE_LABEL[cause] then
        return KV.Functions.Notify(src, 'Usage: /testinjury <region> <cause> <damage>', 'error', 7000)
    end
    addInjury(src, region, cause, severityFor(dmg))
    KV.Functions.Notify(src, ('Added %s to %s.'):format(cause, region), 'success')
end, true)


-- ---------------------------------------------------------------------------
-- Shared with server/treat.lua (the paramedic status check)
-- ---------------------------------------------------------------------------
KVA_REGION_LABEL = REGION_LABEL
KVA_CAUSE_LABEL = CAUSE_LABEL
KVA_SEV_WORD = SEV_WORD

-- returns list, Player (or nil when the player is not loaded)
function KVA_GetInjuryList(src) return getInjuries(src) end

function KVA_SaveInjuries(Player, list) Player.Functions.SetMetaData('injuries', list) end

function KVA_AddInjury(src, region, cause, severity) return addInjury(src, region, cause, severity) end
