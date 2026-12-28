Config = {}

-- ---------------------------------------------------------------------------
-- Who counts as "an ambulance worker"
-- A player counts when their job NAME is in this list, or their job TYPE is 'ems'
-- (kv-core's default 'ambulance' job has type = 'ems'). They only count while ON DUTY (/duty).
-- ---------------------------------------------------------------------------
Config.EMSJobs = { 'ambulance' }

-- If this many (or more) EMS are on duty, the Local Doctor option is blocked for everyone.
Config.BlockLocalDoctorAt = 1

-- ---------------------------------------------------------------------------
-- Local doctor
-- ---------------------------------------------------------------------------
Config.LocalDoctor = {
    Price = 500,            -- charged from cash first, then bank if cash is too low
    Duration = 10000,       -- ms the treatment takes
    AutoLeaveBed = true,    -- get up automatically once you are patched up
    HealsInjuries = true,   -- also clears the recorded injuries that CT / MRI scans show
}

-- ---------------------------------------------------------------------------
-- Beds
-- Each entry is vec4(x, y, z, heading): where the player LIES (the bed's centre) and the bed's heading.
-- Stand next to a bed in game and type /bedpos to print the coords to add a new one.
-- NOTE: the defaults below are the Pillbox Medical Center ward. Check them in game and nudge if one is off.
-- ---------------------------------------------------------------------------
Config.Beds = {
    vec4(-462.6920, -281.3905, 34.8351, 24.3911),
    vec4(-466.4272, -282.9224, 34.8351, 22.8851),
    vec4(-469.8245, -284.3730, 34.8351, 21.2178),
    vec4(-467.0241, -291.2509, 34.8351, 199.0952),
    vec4(-463.7642, -289.8546, 34.8332, 202.2743),
    vec4(-460.4305, -288.3015, 34.8333, 200.8387),
    vec4(-455.0660, -286.1212, 34.8333, 197.5608),
    vec4(-451.5507, -284.7555, 34.8332, 200.5157),
    vec4(-448.4857, -283.5381, 34.8332, 202.0064),
    vec4(-455.0678, -278.4094, 34.8359, 22.2917),
    vec4(-458.9162, -280.0137, 34.8351, 19.3390),
}

Config.BedRadius = 1.8        -- how close you must stand to a bed to get the prompt
Config.LayZOffset = 0.3       -- lift applied when lying down (as the standard hospital bed setups do)
Config.GetOutSideOffset = 1.1 -- how far to the side of the bed you land when getting out

-- Map blip
Config.Blip = {
    enabled = true,
    coords = vec3(-449.5283, -340.3379, 34.5016),
    sprite = 61, colour = 2, scale = 0.8, label = 'Hospital',
}

-- Animations
Config.Anim = {
    lay    = { dict = 'anim@gangops@morgue@table@', clip = 'body_search' },
    getUp  = { dict = 'switch@franklin@bed', clip = 'sleep_getup_rubeyes', time = 2800 },
}

-- Text shown to players
Config.Text = {
    layPrompt = 'Lay on bed',
}

-- ---------------------------------------------------------------------------
-- Injury tracking (what the scans read)
-- The client watches for damage and reports WHERE (bone -> body region) and HOW (cause).
-- Injuries are saved in the character's metadata ('injuries') so they survive relogs.
-- ---------------------------------------------------------------------------
Config.Injuries = {
    MinDamage = 3,                         -- ignore hits smaller than this (health + armour/2)
    Severity = { 15, 40 },                 -- damage below 15 = minor (1), below 40 = moderate (2), else severe (3)
    ExpireMinutes = { [1] = 20, [2] = 120, [3] = false },  -- real minutes until a minor/moderate injury fades. false = stays until treated
    MaxStored = 30,                        -- cap per character
}

-- ---------------------------------------------------------------------------
-- Scanners (CT / MRI)
-- How a scan works: the PATIENT lies on the scanner bed, a paramedic walks to the scanner CONSOLE (the control room /
-- computer), opens it, sees who is on the bed, starts the scan and gets the report on screen.
--   coords  = vec4(x, y, z, heading): where the patient LIES on the scanner bed
--   control = vec4(x, y, z, heading): where the doctor STANDS to use the scanner (the console / computer)
-- !! The default coordinates below are PLACEHOLDERS next to the ward. Set them in game instead:
-- !!   /setscanner <ct|mri> [number]          stand next to the scanner bed (head end where the head goes)
-- !!   /setscannerconsole <ct|mri> [number]   stand at the computer / console
-- !! They are saved to scanners.json and replace these defaults. Add as many scanners as you like.
-- ---------------------------------------------------------------------------
Config.Scanners = {
    { id = 'ct_1',  type = 'CT',  coords = vec4(-441.2109, -303.3798, 34.7799, 293.1676), control = vec4(-442.1869, -299.0525, 34.9108, 200.7391) },
    { id = 'mri_1', type = 'MRI', coords = vec4(-446.7669, -291.1387, 34.8119, 294.3552), control = vec4(-443.6991, -296.5173, 34.9108, 13.4871) },
}

Config.Scan = {
    CT  = { label = 'CT scan', duration = 8000,  blurb = 'Shows bones, fractures, bullets and internal bleeding.' },
    MRI = { label = 'MRI scan', duration = 12000, blurb = 'Shows soft tissue: muscle, ligaments, organs, brain and burns.' },
}

Config.ScannerRadius = 1.6         -- how close to the scanner BED you must be to lie on it
Config.ScanControlRadius = 1.4     -- how close to the CONSOLE you must be to use it
Config.ScanRequireMedic = true     -- true = only on-duty EMS (and admins) can start a scan from the console.


-- ===========================================================================
-- PARAMEDIC STATUS CHECK  (radial menu -> Ambulance -> Check status)
-- Only shows on the radial menu for players with an EMS job who are ON DUTY.
-- ===========================================================================
Config.Treat = {
    Distance = 3.0,            -- how close the medic must stay to the patient
    AllowSelf = false,         -- no longer used: self-checks are admin-only (radial -> EMS Test -> Examine me)
    AdminTest = true,          -- admins can always open the screen (on duty or not), examine themselves when nobody is
                               --   close, and they never need items. Use /testinjury to give yourself wounds to treat.
    DeadHealth = 0,            -- a patient with this much health or less counts as having no pulse (CPR). 0 = dead. If your
                               --   death system keeps people 'downed' at some health (e.g. 105), put that number here.
    RefreshMs = 1500,          -- how often the vitals refresh while the screen is open
    RequireItems = true,      -- true = every step / drug uses one item from the MEDIC's inventory (names below).
                               --   Add those items to your kv-core item list first, otherwise nothing can be done.
    AdminBypassItems = false,  -- true = admins testing never need items. false = admins need them too (take them from the equipment ped).
    FailDamage = 4,            -- health the patient loses when a minigame is failed (never kills)
    HealPerSeverity = { 10, 20, 30 },   -- health given when a wound is fully treated (minor / moderate / severe)
    DoseWindow = 600,          -- seconds a drug dose counts towards the overdose limit
    OverdoseDamage = 60,       -- health lost on an overdose (never kills)
}

-- The treatment steps. game = which minigame runs. minMs = fastest a human could finish (anti cheat).
Config.Steps = {
    clean   = { label = 'Clean the wound',     desc = 'Scrub away dirt and blood.',                        game = 'scrub',  item = 'antiseptic',  itemLabel = 'Antiseptic', icon = 'clean',   minMs = 2500, hint = 'Hold the left mouse button and scrub over every dirty patch.' },
    burngel = { label = 'Apply burn gel',      desc = 'Cool the burn and clear the damaged skin.',         game = 'scrub',  variant = 'burn', item = 'burn_gel', itemLabel = 'Burn gel', icon = 'burngel', minMs = 2500, hint = 'Hold the left mouse button and spread the gel over the burn.' },
    extract = { label = 'Remove fragments',    desc = 'Pull out bullets and shrapnel with forceps.',       game = 'steady', item = 'forceps',     itemLabel = 'Forceps',    icon = 'extract', minMs = 3000, hint = 'Press on the green dot, then guide the forceps along the channel. Touching the walls hurts.' },
    suture  = { label = 'Sew the wound',       desc = 'Close the wound with stitches.',                    game = 'suture', item = 'suture_kit',  itemLabel = 'Suture kit', icon = 'suture',  minMs = 4000, hint = 'Click when the shrinking ring reaches the target ring. Three misses and the stitches fail.' },
    gauze   = { label = 'Dress with gauze',    desc = 'Wrap the wound with a clean bandage.',              game = 'wrap',   item = 'gauze',       itemLabel = 'Gauze',      icon = 'gauze',   minMs = 3000, hint = 'Hold the left mouse button and follow the dots to wrap the bandage.' },
    splint  = { label = 'Splint the limb',     desc = 'Immobilise a broken bone.',                         game = 'wrap',   variant = 'splint', item = 'splint', itemLabel = 'Splint', icon = 'splint',  minMs = 3000, hint = 'Hold the left mouse button and follow the dots to strap the splint.' },
}

-- What each wound needs, in order. Plans[cause][severity] = list of steps (severity 1 minor, 2 moderate, 3 severe).
-- Causes: gunshot, melee, fall, vehicle, explosion, fire  (the same ones the CT / MRI scans read)
Config.Plans = {
    gunshot   = { { 'clean', 'gauze' },   { 'clean', 'extract', 'suture', 'gauze' }, { 'clean', 'extract', 'suture', 'gauze' } },
    melee     = { { 'gauze' },            { 'clean', 'gauze' },                      { 'splint', 'gauze' } },
    fall      = { { 'gauze' },            { 'splint' },                              { 'splint', 'gauze' } },
    vehicle   = { { 'gauze' },            { 'clean', 'suture', 'gauze' },            { 'splint', 'clean', 'suture', 'gauze' } },
    explosion = { { 'clean', 'gauze' },   { 'clean', 'extract', 'gauze' },           { 'clean', 'extract', 'suture', 'gauze' } },
    fire      = { { 'burngel' },          { 'burngel', 'gauze' },                    { 'burngel', 'gauze' } },
}

-- Drugs. max = doses within Config.Treat.DoseWindow before the next one is an overdose.
-- cpr = true: also allowed on a patient without a pulse and it improves the CPR odds.
Config.Drugs = {
    morphine   = { order = 1, label = 'Morphine',     desc = 'Strong painkiller. Kills pain but makes the patient woozy.', item = 'morphine', heal = 15, max = 2, effect = 'analgesic' },
    saline     = { order = 2, label = 'Saline drip',  desc = 'Restores blood volume after bleeding.',            item = 'saline',     heal = 30, max = 3 },
    adrenaline = { order = 3, label = 'Adrenaline',   desc = 'Kick-starts the heart. Improves CPR odds. Brief rush.',  item = 'adrenaline', heal = 0,  max = 2, cpr = true, effect = 'stimulant' },
}

-- CPR minigame: press SPACE (or click) in time with the beat.
Config.CPR = {
    Compressions = 25,         -- compressions per round
    BPM = 105,                 -- the beat to follow (higher = faster, harder)
    MinMsPerCompression = 380, -- anti cheat: a round can't finish faster than this
    MinAccuracy = 0.30,        -- below this the round can't bring them back
    BaseChance = 0.05,         -- chance of a pulse after a round ...
    AccuracyWeight = 0.40,     -- ... plus accuracy (0-1) times this
    MaxFails = 3,              -- failed rounds in a row before CPR stops working and the patient needs the ECG / defibrillator
    AdrenalineBonus = 0.15,    -- ... plus this if adrenaline was given in the last 3 minutes
}

-- Radial menu: the Ambulance and EMS Test entries only show while the player's job is one of Config.EMSJobs.
-- Switch to another job (police, mechanic...) and both disappear, even for admins. false = show them to admins / everyone as before.
Config.Radial = {
    HideOtherJobs = true,
}

-- What happens to the patient when CPR works.
-- KV can't know your death system: if you have one (laststand / isdead flag), put its client revive event in Event.
Config.Revive = {
    Health = 150,              -- 100 = nothing, 200 = full
    Event = 'kv-ambulance:client:revived',   -- triggered on the patient's client after they are brought back (the death screen listens to it; add your own death system's revive event with another TriggerEvent if you have one)
    Quick = true,              -- radial -> Ambulance -> Revive: on-duty EMS (and admins) bring the closest patient with no pulse back straight away, no CPR / ECG needed
}

-- ===========================================================================
-- DEATH SCREEN
-- When a player dies they are NOT left as a dead body: they are brought back "downed" (health held at DownedHealth, can't be killed again),
-- lie on their SIDE for SideMinutes, then on their BACK for BackMinutes, with a custom "YOU ARE DEAD" screen.
-- While downed they have no pulse for the ambulance scripts (CPR / ECG / quick revive all work, see Config.Treat.DeadHealth below).
-- /111 sends a call to every on-duty ambulance crew member (GPS blip). When both timers are over the player can respawn at the hospital.
-- Being revived by the crew, or healed (e.g. txAdmin "Heal Yourself"), ends it straight away.
-- ===========================================================================
Config.Death = {
    Enabled = true,
    SideMinutes = 10,          -- lying on their side
    BackMinutes = 5,           -- then lying on their back
    DownedHealth = 105,        -- health while downed. Must stay above 100 (below that a player is dead for real).
    LockSide = true,           -- while lying on their SIDE the player can't use anything (inventory, radial menu, radio...), only chat and looking around. Other scripts can check exports['kv-ambulance']:IsLocked()
    AllowRespawn = true,       -- once the timers are over: press the key below to wake up at the hospital
    RespawnKey = 'E',          -- default key (players can rebind it in GTA settings > Key Bindings > FiveM)
    RespawnCoords = vec4(-450.8045, -322.3200, 34.9108, 356.8831),   -- nil = the hospital blip (Config.Blip.coords). Or vec4(x, y, z, heading)
    RespawnHealth = 150,       -- health after respawning (100 = nothing, 200 = full)
    RespawnFood = 100,         -- hunger after respawning at the hospital (0-100, nil = leave it alone)
    RespawnWater = 100,        -- thirst after respawning at the hospital (0-100, nil = leave it alone)
    RechargeMultiplier = 0.1,  -- how fast health regenerates by itself for EVERYONE (1.0 = GTA default, 0.1 = ten times slower, 0 = never). Switched off completely while downed, this is the value it goes back to

    Command = '111',           -- /111: alert the ambulance crew
    CallWhenAlive = true,      -- true = /111 also works when you are NOT dead / on your side (injured, stuck, etc.). false = only while downed
    AlertCooldown = 60,        -- seconds before the same player can call again
    BlipSeconds = 180,         -- how long the 111 blip stays on the crew's map
    Blip = { sprite = 61, colour = 1, scale = 1.0, label = '111 call' },

    -- The two lying animations (loop). Swap them if you prefer others: { dict = '...', clip = '...' }
    SideAnim = { dict = 'amb@world_human_bum_slumped@male@laying_on_left_side@base', clip = 'base' },   -- curled up on their left side
    BackAnim = { dict = 'dead', clip = 'dead_a' },                                                          -- flat on their back, face up
    -- other side poses to try: 'amb@world_human_bum_slumped@male@laying_on_right_side@base' / 'base'
}
-- Everyone at or below this health counts as "no pulse" for the status check. The downed health must be under it.
if Config.Death.Enabled then
    Config.Treat.DeadHealth = math.max(Config.Treat.DeadHealth or 0, Config.Death.DownedHealth + 5)
end

-- Animations used while treating
Config.Anim.treat = { dict = 'amb@medic@standing@kneel@base', clip = 'base' }
Config.Anim.cpr   = { dict = 'mini@cpr@char_a@cpr_str',       clip = 'cpr_pumpchest' }

-- After a successful CPR the medic helps the patient up. Medic = reaching a hand out, patient = getting to their feet.
Config.Anim.helpMedic   = { dict = 'mp_common',              clip = 'givetake1_a',          time = 2500 }
Config.Anim.helpPatient = { dict = 'switch@franklin@bed',    clip = 'sleep_getup_rubeyes',  time = 2800 }

-- ===========================================================================
-- ECG / DEFIBRILLATOR  (needed once CPR has failed Config.CPR.MaxFails times)
-- Flow: Place the ECG machine on the floor next to the patient (status screen -> Place ECG machine)
-- -> walk up to it and press E -> connect the 4 leads -> the monitor reads the rhythm -> charge -> shock.
--   VF (fibrillation)  = shockable.
--   Asystole (flatline) = NOT shockable: give adrenaline, then re-check the rhythm (it turns into VF).
-- After MaxShocks failed shocks the patient goes back to CPR (the fail counter resets).
-- The item below is needed to PLACE the machine when Config.Treat.RequireItems = true (add it to your kv-core
-- item list). It is not used up. The server only lets the ECG work while you stand at a placed machine.
-- ===========================================================================
Config.ECG = {
    Item = 'ecg_kit',
    ItemLabel = 'ECG kit',
    MinLeadMs = 2500,          -- anti cheat: the leads can't be connected faster than this
    RequireFailedCpr = true,   -- true = "Use ECG" only shows once CPR failed MaxFails times. false = any patient without a pulse
    AsystoleChance = 0.30,     -- chance the rhythm starts as a flatline instead of VF
    ChargeMs = 2500,           -- how long the defibrillator takes to charge
    HoldMs = 15000,            -- the charge is lost if you wait longer than this to shock
    MaxShocks = 3,             -- failed shocks before the patient is back to CPR
    AdrenalineBonus = 0.10,    -- extra shock chance if adrenaline was given in the last 3 minutes
    Energies = {               -- selectable energy (joules) and the chance the shock restarts the heart
        { joules = 100, chance = 0.45 },
        { joules = 150, chance = 0.60 },
        { joules = 200, chance = 0.72 },
    },

    -- The machine you put on the floor.
    Machine = {
        -- The first model that exists in your game is used. prop_ecg_01 is the hospital ECG machine.
        Models = { 'lifepak15', 'prop_ecg_01', 'prop_monitor_01a', 'prop_ld_health_pack' },   -- lifepak15 = custom prop in stream/
        Prompt = 'Use ECG machine',
        PlaceDistance = 3.0,    -- how far from you the machine can be put down
        MaxFromPatient = 2.0,   -- the machine has to be this close to the patient (placing AND using it)
        UseRadius = 1.5,        -- how close you must be to the machine for the E prompt
        RotateStep = 8.0,       -- degrees per scroll wheel click while placing (the arrow keys turn it smoothly)
        ExpireMinutes = 15,     -- a machine nobody picks up is removed after this long. false = never
        MaxTotal = 30,          -- machines on the server at once (everyone gets one, placing again moves yours)
    },
}

-- ===========================================================================
-- EQUIPMENT POINT  (no ped, just the "!" spot: walk up, press E: take the ECG kit and the other equipment)
-- Only on-duty EMS (and admins when Config.Treat.AdminTest is on) can use it.
-- !! The coordinates are a PLACEHOLDER inside the Pillbox ward. Stand where you want the ped, type /bedpos
-- !! and paste the numbers here. The items must exist in your kv-core item list.
-- ===========================================================================
Config.Equipment = {
    Ped = {
        coords = vec4(-456.8260, -309.4949, 34.9108, 216.9819),
    },
    Prompt = 'Medical equipment',
    Radius = 2.0,              -- how close you must be for the E prompt
    TakeCooldownMs = 800,
    Items = {
        { item = 'ecg_kit',    label = 'ECG kit',     desc = 'Portable ECG and defibrillator. Place it next to the patient when CPR fails.', icon = 'ecg',     max = 1 },
        { item = 'adrenaline', label = 'Adrenaline',  desc = 'Kick-starts the heart. Improves CPR and shock odds.',  icon = 'pill',    max = 5 },
        { item = 'morphine',   label = 'Morphine',    desc = 'Strong painkiller.',                                   icon = 'pill',    max = 5 },
        { item = 'saline',     label = 'Saline drip', desc = 'Restores blood volume.',                               icon = 'pill',    max = 5 },
        { item = 'antiseptic', label = 'Antiseptic',  desc = 'For cleaning wounds.',                                 icon = 'clean',   max = 10 },
        { item = 'burn_gel',   label = 'Burn gel',    desc = 'For burns.',                                           icon = 'burngel', max = 10 },
        { item = 'forceps',    label = 'Forceps',     desc = 'Removes bullets and shrapnel.',                        icon = 'extract', max = 5 },
        { item = 'suture_kit', label = 'Suture kit',  desc = 'Closes wounds.',                                       icon = 'suture',  max = 10 },
        { item = 'gauze',      label = 'Gauze',       desc = 'Wound dressing.',                                      icon = 'gauze',   max = 10 },
        { item = 'splint',     label = 'Splint',      desc = 'Immobilises a broken bone.',                           icon = 'splint',  max = 5 },
        { item = 'gps_tracker', label = 'GPS tracker', desc = 'Use it to see on-duty police (blue), EMS (green) and fire (red) on the map.', icon = 'gps', max = 1 },
    },
}

-- ===========================================================================
-- PAIN  (what untreated wounds feel like, and what morphine / adrenaline do about it)
-- Pain comes from the wounds on record, and fades as each wound is treated.
--   Pain: a limp from the first untreated wound (Config.Pain.LimpAt), no sprinting at very high pain. No red screen, no camera flinch.
--   Morphine (effect = 'analgesic'): takes most of the pain away, but the screen goes woozy and the walk goes drunk.
--     An overdose is much worse.
--   Adrenaline (effect = 'stimulant'): a short rush. Dulls pain, faster sprint, shaky hands.
-- ===========================================================================
Config.Pain = {
    Enabled = true,
    PollMs = 30000,                     -- safety-net poll for the pain state (new wounds are fetched right after they are reported, so this can stay slow)
    PerSeverity = { 12, 25, 40 },       -- pain from one untreated wound (minor / moderate / severe); all wounds add up
    Threshold = 15,                     -- below this you don't feel it (no sprinting at very high pain)
    LimpAt = 1,                         -- you limp from this much pain up, so any untreated wound makes you limp

    MorphineSeconds = 300,              -- how long one dose lasts (doses stack)
    MorphineRelief = 0.90,              -- fraction of the pain it removes
    Woozy = 0.55,                       -- how woozy one dose makes you (0 - 1)
    OverdoseWoozy = 1.0,                -- ... and an overdose
    WoozyScreen = 0.85,                 -- strength of the blur / colour wobble on screen (0 - 1)

    AdrenalineSeconds = 90,
    AdrenalineRelief = 0.5,
    SprintBoost = 1.15,                 -- run speed multiplier during the rush (1.0 = none)
}

-- ===========================================================================
-- VEHICLES  (radial menu -> Ambulance -> Vehicles): escort, carry, put in / take out of a vehicle, the boot or an ambulance
-- ===========================================================================
Config.Vehicles = {
    Enabled = true,
    RequireDuty = true,        -- true = only on-duty EMS (and admins) get the Vehicles section. false = everybody
    RequireDowned = true,      -- true = you can only move someone who is down (no pulse). Admins can move anyone to test.
    Distance = 3.0,            -- how close the patient / vehicle must be
    Menu = 'nested',           -- 'nested' = a "Vehicles" sub menu inside Ambulance. 'separate' = its own "Vehicles" entry on the main ring
    Icon = 'car',              -- radial icon name (change it if your kv-radial has no 'car' icon)

    -- TEST MODE (admins only): set TestPed = true and Escort / Carry work on a local dummy ped when nobody is close enough,
    -- so you can test the grab / lift / walk animations on your own. Client side only, nothing is sent to other players.
    -- The server still decides who is an admin. Put it back to false for live use.
    TestPed = false,
    TestPedModel = 'a_m_m_business_01',

    -- boot: the patient is hidden inside. Not possible on these vehicle classes (bikes, bicycles, boats, helis, planes, trains)
    BootBlockedClasses = { 8, 13, 14, 15, 16, 21 },
    BootOnePerVehicle = true,
    BootReach = 1.8,           -- standing this close behind a vehicle (not an ambulance) counts as being at its boot

    -- ambulance: the patient lies in the back with the rear doors open.
    -- These offsets are a starting point, tune them to your ambulance model (x = left/right, y = forward/back, z = up/down).
    AmbulanceModels = { 'ambulance' },
    Ambulance = { bone = 'chassis', x = 0.0, y = -1.3, z = 0.35, rotX = 0.0, rotY = 0.0, rotZ = 90.0, doors = { 2, 3 } },
}
-- PUBLIC "Move person" entry on the main radial menu: ANYONE (not only EMS) can escort / carry someone, put them in a vehicle
-- seat or the boot and take them out again. It uses the same system as the Ambulance > Vehicles menu above.
-- The stretcher and the back of an ambulance stay EMS only.
Config.Public = {
    Enabled = true,
    Label = 'Move',
    Icon = 'user',             -- radial icon name
    OnMainRing = true,         -- true = Escort, Carry and Vehicles sit directly on the main ring. false = one "Move person" entry that opens a page
    RequireDowned = true,      -- true = civilians can only move someone who is down (no pulse). false = anyone close by (griefing risk!)
}
-- CLOCK ON / OFF DUTY (radial menu, for every job: ems, police, ...). The label shows what pressing it does.
-- It flips the on-duty flag of the player's current job through kv-core (Player.Functions.SetJobDuty).
Config.Duty = {
    Enabled = true,
    IgnoreJobs = {},                 -- jobs the entry is hidden for, e.g. { 'unemployed' }. Empty = everybody sees it (a character with no job too)
    Parent = 'General',              -- radial menu it goes into (its id or label). nil / false = its own slot on the main ring.
                                     -- Needs the updated kv-radial (AddChild); with the old one it falls back to the main ring.
}
Config.Anim.carryMedic   = { dict = 'missfinale_c2mcs_1', clip = 'fin_c2_mcs_1_camman' }
Config.Anim.carryPatient = { dict = 'nm',                 clip = 'firemans_carry' }
-- Escort: the medic takes the patient by the arm, then they walk side by side (patient's arm over the medic's shoulders).
-- The patient plays Walk while the medic moves and Idle while the medic stands still.
Config.Anim.escortWalk   = { dict = 'move_m@generic_variations@walk', clip = 'walk_a' }
Config.Anim.escortGrip   = { dict = 'amb@world_human_drinking@coffee@male@base', clip = 'base' }  -- holding arm, same as the police escort
Config.Anim.escortIdle   = { dict = 'move_m@injured',      clip = 'idle' }
Config.Anim.escortPatient = Config.Anim.escortIdle         -- kept for compatibility
Config.Anim.grabMedic    = false   -- optional medic animation when taking the arm, e.g. { dict = 'mp_common', clip = 'givetake1_a' } (reaches forward). false = none
Config.Escort = {
    GrabTime  = 0,      -- escort only: ms to wait before the patient is attached (0 = straight away, carry is always instant)
    -- where the patient stands next to the medic (x = left/right, y = forward/back, z = up/down) and their rotation.
    -- x = 0.40 puts the patient on the medic's right (use -0.40 for the left). Tune to taste.
    Offset    = { x = 0.27, y = 0.36, z = 0.0, rotZ = 0.0 },
    -- where the patient sits on the medic's shoulders for Carry. y = forward/back: lower = further back. Tune x / y / z to taste.
    CarryOffset = { x = 0.27, y = 0.0, z = 0.63, rotX = 0.5, rotY = 0.5, rotZ = 180.0 },
    -- when you let go (Stop escorting / Put down) the patient is put on the ground here, standing and free to move.
    -- x = left/right, y = forward/back of the medic
    DropOffset = { x = 0.9, y = 0.3 },
    MoveSpeed = 0.6,    -- medic speed above this = patient walks, below = patient stands
}
Config.Anim.lying        = { dict = 'timetable@floyd@cryingonbed@base', clip = 'base' }

-- Stretcher (radial -> Ambulance -> Vehicles -> Pull out stretcher): pulled from the back of an ambulance.
-- Push it, lay a patient on it, then load it back into the ambulance (the patient goes into the ambulance with it).
-- !! model: change it if your server uses a custom stretcher prop. The offsets are a starting point, tune them to the model.
-- Custom props streamed by this resource (stream/ems_props.ytyp): lifepak15, strykergurney, fernocot, loweredstrykergurney,
-- loweredfernocot, sittingstrykergurney, sittingfernocot, lucas2, lucas3, combicarrier2 (textures: strykertexture, fernotexture)
Config.Vehicles.Stretcher = {
    model = 'strykergurney',   -- custom prop in stream/. Other streamed variants: fernocot, loweredstrykergurney, loweredfernocot,
                               -- sittingstrykergurney, sittingfernocot. Old default: 'v_med_bed2'
    pushX = 0.0, pushY = 1.35, pushZ = -0.95, pushRotZ = 0.0,        -- where it sits in front of you while you push it
    patientX = 0.0, patientY = 0.0, patientZ = 0.95, patientRotZ = 0.0,   -- where the patient lies on it
}
Config.Anim.push = { dict = 'anim@heists@box_carry@', clip = 'idle' }

-- Medic bag (radial -> Ambulance -> Vehicles -> Grab medic bags): stand at the back of an ambulance.
-- Gives the items below (they must exist in your kv-core item list). One bag per player every Cooldown seconds.
Config.Vehicles.MedicBag = {
    Cooldown = 600,
    Items = {
        { item = 'adrenaline', amount = 2 },
        { item = 'morphine',   amount = 2 },
        { item = 'saline',     amount = 2 },
        { item = 'antiseptic', amount = 3 },
        { item = 'burn_gel',   amount = 2 },
        { item = 'forceps',    amount = 1 },
        { item = 'suture_kit', amount = 3 },
        { item = 'gauze',      amount = 5 },
        { item = 'splint',     amount = 2 },
    },
}

-- txAdmin player menu "Heal" / "Heal everyone": besides health and wounds, hunger and thirst are set to these values (0-100, nil = leave it alone).
Config.TxAdminHeal = { Food = 100, Water = 100 }
