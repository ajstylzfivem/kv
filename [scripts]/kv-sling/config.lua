Config = {}

-- WHO SEES THEIR HOLSTERED WEAPONS ------------------------------------------------
-- Job names from kv-core/shared/jobs.lua.
Config.Jobs = { police = true }
Config.AllJobs = true           -- true = every player's holstered weapons show on the body (ignores Jobs). false = only Config.Jobs
Config.RequireOnDuty = false    -- true = only while the job is on duty

-- Player toggle (hides the weapons on the body for that player, saves nothing). Leave the key
-- empty to have no default key; players can still bind one in Settings > Key Bindings > FiveM.
Config.Command    = 'sling'
Config.DefaultKey = ''

-- ADMIN POSITION EDITOR ----------------------------------------------------------
-- An admin carries the weapon (not drawn), types /slingedit, moves it with the keyboard and presses
-- ENTER. The position is saved to positions.json and applied for every player, permanently. It
-- overrides the defaults below, so config.lua never needs editing. /slingreset <item|all> undoes it.
Config.EditCommand    = 'slingedit'
Config.ResetCommand   = 'slingreset'
Config.EditPermission = 'admin'   -- KV permission needed: 'god' / 'admin' / 'mod' (see kv-core Config.Server.Permissions)

Config.Edit = {
    Move   = 0.15,   -- metres per second while an arrow key is held
    Rotate = 45.0,   -- degrees per second while a rotate key is held
    Fast   = 4.0,    -- SHIFT multiplier
    Slow   = 0.25,   -- ALT multiplier
    -- If an arrow key moves the weapon the wrong way on your server, flip that axis here.
    Invert = { x = false, y = false, z = false },
}

-- WEAPONS -----------------------------------------------------------------------
-- item = the kv-core weapon item name (kv-core/shared/items.lua)
-- slot = 'chest', 'back', 'thigh' or 'belt'. One weapon per slot is shown: the FIRST one in this
--        list that the player is carrying and not holding in their hands.
-- bone = optional per-weapon bone. Defaults to Config.Bone below.
-- wire = true gives the weapon a lanyard while drawn (meant for pistols). false or left out = no lanyard.
-- pos / rot = offset and rotation from the bone. On the spine bone: x = up/down, y = forward/back,
--        z = left/right (negative = the player's right side). ry rolls the gun in the frontal plane:
--        180 = hanging muzzle-down, and the further from 180, the more it leans out to the side.
--
-- UK firearms officers carry the carbine / MP5 across the front, muzzle down, on a two-point sling,
-- stock up under the right arm, barrel hanging by the right hip.
Config.Weapons = {
    -- MP5 equivalent
    { item = 'weapon_smg',          slot = 'chest', pos = vec3(-0.04, 0.17, -0.14), rot = vec3(0.0, 150.0, 5.0) },
    { item = 'weapon_microsmg',     slot = 'chest', pos = vec3(-0.04, 0.17, -0.14), rot = vec3(0.0, 150.0, 5.0) },
    -- G36C / carbine equivalents
    { item = 'weapon_carbinerifle', slot = 'chest', pos = vec3(-0.08, 0.18, -0.14), rot = vec3(0.0, 150.0, 5.0) },
    { item = 'weapon_advancedrifle',slot = 'chest', pos = vec3(-0.08, 0.18, -0.14), rot = vec3(0.0, 150.0, 5.0) },
    { item = 'weapon_assaultrifle', slot = 'chest', pos = vec3(-0.08, 0.18, -0.14), rot = vec3(0.0, 150.0, 5.0) },

    -- Hatton / breaching shotgun and marksman rifle go on the back
    { item = 'weapon_pumpshotgun',  slot = 'back',  pos = vec3(0.06, -0.17, 0.02),  rot = vec3(0.0, 165.0, 0.0) },
    { item = 'weapon_sniperrifle',  slot = 'back',  pos = vec3(0.00, -0.17, 0.02),  rot = vec3(0.0, 165.0, 0.0) },

    -- SIDEARMS: right thigh holster (UK firearms officers wear the pistol on the thigh)
    { item = 'weapon_combatpistol', slot = 'thigh', bone = 51826, wire = true,  pos = vec3(0.02, 0.06, 0.10),  rot = vec3(-100.0, 0.0, 0.0) },
    { item = 'weapon_pistol',       slot = 'thigh', bone = 51826, wire = true,  pos = vec3(0.02, 0.06, 0.10),  rot = vec3(-100.0, 0.0, 0.0) },
    { item = 'weapon_heavypistol',  slot = 'thigh', bone = 51826, wire = true,  pos = vec3(0.02, 0.06, 0.10),  rot = vec3(-100.0, 0.0, 0.0) },
    { item = 'weapon_appistol',     slot = 'thigh', bone = 51826, wire = true,  pos = vec3(0.02, 0.06, 0.10),  rot = vec3(-100.0, 0.0, 0.0) },
    { item = 'weapon_pistol50',     slot = 'thigh', bone = 51826, wire = true,  pos = vec3(0.02, 0.06, 0.10),  rot = vec3(-100.0, 0.0, 0.0) },
    { item = 'weapon_snspistol',    slot = 'thigh', bone = 51826, wire = true,  pos = vec3(0.02, 0.06, 0.10),  rot = vec3(-100.0, 0.0, 0.0) },
    { item = 'weapon_revolver',     slot = 'thigh', bone = 51826, wire = true,  pos = vec3(0.02, 0.06, 0.10),  rot = vec3(-100.0, 0.0, 0.0) },

    -- BELT: baton / torch / melee on the left hip (bone 11816 = pelvis)
    { item = 'weapon_nightstick',   slot = 'belt',  bone = 11816, pos = vec3(-0.16, 0.0, -0.05), rot = vec3(0.0, 0.0, 90.0) },
    { item = 'weapon_flashlight',   slot = 'belt',  bone = 11816, pos = vec3(-0.16, 0.0, -0.05), rot = vec3(0.0, 0.0, 90.0) },
    { item = 'weapon_knife',        slot = 'belt',  bone = 11816, pos = vec3(-0.16, 0.0, -0.05), rot = vec3(0.0, 0.0, 90.0) },
    { item = 'weapon_crowbar',      slot = 'belt',  bone = 11816, pos = vec3(-0.16, 0.0, -0.05), rot = vec3(0.0, 0.0, 90.0) },
    { item = 'weapon_hammer',       slot = 'belt',  bone = 11816, pos = vec3(-0.16, 0.0, -0.05), rot = vec3(0.0, 0.0, 90.0) },

    -- Adding a new pistol? Copy this line, change the item name, and set wire to true or false:
    -- { item = 'weapon_vintagepistol', slot = 'thigh', bone = 51826, wire = true, pos = vec3(0.02, 0.06, 0.10), rot = vec3(-100.0, 0.0, 0.0) },

    -- Not in kv-core by default. If you add these items, uncomment:
    -- { item = 'weapon_combatpdw',     slot = 'chest', pos = vec3(-0.04, 0.17, -0.14), rot = vec3(0.0, 150.0, 5.0) },
    -- { item = 'weapon_specialcarbine',slot = 'chest', pos = vec3(-0.08, 0.18, -0.14), rot = vec3(0.0, 150.0, 5.0) },
    -- { item = 'weapon_assaultshotgun',slot = 'back',  pos = vec3(0.06, -0.17, 0.02),  rot = vec3(0.0, 165.0, 0.0) },
}

Config.Bone = 24818  -- SKEL_Spine3 (chest / upper back)

-- VISIBILITY --------------------------------------------------------------------
Config.HideInVehicle   = false  -- UK officers keep the weapon slung in vehicles
Config.HideWhenRagdoll = false
Config.CheckInterval   = 500    -- ms between checks (lower = snappier, higher = cheaper)

-- PISTOL LANYARD ----------------------------------------------------------------
-- Coiled cord from the thigh holster to the pistol grip while drawn. Covers the weapons above that have wire = true.
-- Players pick their colour with /wire black | yellow | off (remembered on their PC).
Config.Wire = {
    Enabled       = true,
    Command       = 'wire',
    Default       = 'black',       -- 'black', 'yellow' or 'off'
    Colours       = { black = { 45, 45, 48 }, yellow = { 240, 200, 0 } },

    Jobs          = { police = true },
    JobTypes      = { leo = true },   -- also allow any job of this type
    AllJobs       = false,         -- true = everyone gets a lanyard
    RequireOnDuty = false,

    Holster       = vec3(0.03, 0.0, 0.0),      -- nudge from the holstered pistol: right, forward, up
    Grip          = vec3(-0.04, 0.0, -0.07),   -- from the gun: along barrel, side, up

    Length        = 0.9,           -- metres; controls how much it sags
    Bulge         = 0.07,          -- how far the cord bows out to the right
    Turns         = 24,            -- number of coils
    CoilRadius    = 0.011,
    Width         = 0.007,         -- thickness of the cord in metres
    CoilDistance  = 8.0,           -- beyond this (from the camera) a plain curve is drawn
    DrawDistance  = 30.0,
}
