Config = {}

Config.OpenKey = 'TAB'              -- default key (players can rebind it in GTA's key bindings)

Config.PickupRadius = 2.0           -- items on the floor within this distance show up in the Ground panel when you open the inventory
Config.BagPromptRadius = 1.8        -- walk this close to a bag and the "press E" prompt shows; if several bags are this close you pick which one to open
Config.GiveDistance = 3.0           -- max distance to give an item to another player
Config.SpawnDistance = 30.0         -- dropped props are only spawned when you are this close

Config.GroundSlots = 30             -- boxes shown in the Ground panel (grows automatically if more items are on the floor)
Config.GroundColumns = 5            -- boxes per row in the Ground panel

Config.DropLifetime = 30            -- minutes before an item on the floor disappears (0 = never)
Config.MaxDrops = 300               -- oldest drops are removed when this is exceeded

Config.DefaultDropModel = 'prop_paper_bag_small'

-- true = EVERY dropped item (any item, any weapon) shows up on the floor as a backpack. Each drop is its own backpack.
-- false = use the per item props in Config.DropModels below.
Config.AllDropsAreBackpacks = true
-- The first model that exists on your game build is used; if none exist it falls back to DefaultDropModel.
Config.BackpackModels = { 'prop_michael_backpack', 'p_michael_backpack_s', 'prop_cs_heist_bag_01' }
-- Per item prop. Unknown models fall back to DefaultDropModel automatically.
Config.DropModels = {
    water         = 'prop_ld_flow_bottle',
    sandwich      = 'prop_sandwich_01',
    bandage       = 'prop_ld_health_pack',
    phone         = 'prop_npc_phone_02',
    radio         = 'prop_cs_hand_radio',
    markedbills   = 'prop_money_bag_01',
    weapon_pistol = 'w_pi_pistol',
    weapon_combatpistol = 'w_pi_combatpistol',
    weapon_appistol = 'w_pi_appistol',
    weapon_pistol50 = 'w_pi_pistol50',
    weapon_microsmg = 'w_sb_microsmg',
    weapon_smg = 'w_sb_smg',
    weapon_assaultrifle = 'w_ar_assaultrifle',
    weapon_carbinerifle = 'w_ar_carbinerifle',
    weapon_pumpshotgun = 'w_sg_pumpshotgun',
    weapon_sniperrifle = 'w_sr_sniperrifle',
    weapon_knife = 'w_me_knife_01',
    weapon_bat = 'w_me_bat',
    weapon_crowbar = 'w_me_crowbar',
    weapon_hammer = 'w_me_hammer',
    weapon_nightstick = 'w_me_nightstick',
    weapon_flashlight = 'w_me_flashlight',
    burger = 'prop_cs_burger_01',
    cola = 'prop_ecola_can',
    beer = 'prop_beer_bottle',
    pistol_ammo = 'prop_box_ammo03a',
    smg_ammo = 'prop_box_ammo03a',
    rifle_ammo = 'prop_box_ammo03a',
    shotgun_ammo = 'prop_box_ammo03a',
    sniper_ammo = 'prop_box_ammo03a',
}

-- Where item PNGs are loaded from. Each item uses its `image` field (e.g. 'water.png'),
-- falling back to '<item name>.png'. Items with no image file show "No image found".
-- You can point this at another resource, e.g. 'nui://my-images/html/images/'
-- (that resource must list the PNGs in its fxmanifest `files`).
Config.ImagePath = 'nui://kv-inventory/html/images/'

-- WEAPONS & AMMO ---------------------------------------------------------------
-- Weapons (type = 'weapon') are equipped / holstered with Use (or keys 1-6).
-- Guns keep their own loaded rounds. Press R in game to reload: the rounds are taken from the
-- matching ammo item in your inventory (1 ammo item = 1 round). Weapons not listed here (knife,
-- bat, flashlight...) are melee and use no ammo.
Config.WeaponAmmo = {            -- weapon item -> ammo item it takes
    weapon_pistol         = 'pistol_ammo',
    weapon_combatpistol   = 'pistol_ammo',
    weapon_appistol       = 'pistol_ammo',
    weapon_pistol50       = 'pistol_ammo',
    weapon_snspistol      = 'pistol_ammo',
    weapon_heavypistol    = 'pistol_ammo',
    weapon_revolver       = 'pistol_ammo',
    weapon_microsmg       = 'smg_ammo',
    weapon_smg            = 'smg_ammo',
    weapon_assaultrifle   = 'rifle_ammo',
    weapon_carbinerifle   = 'rifle_ammo',
    weapon_advancedrifle  = 'rifle_ammo',
    weapon_pumpshotgun    = 'shotgun_ammo',
    weapon_sawnoffshotgun = 'shotgun_ammo',
    weapon_sniperrifle    = 'sniper_ammo',
}

-- Every ammo item (using one from the inventory = same as pressing R)
Config.AmmoItems = {
    pistol_ammo  = true,
    smg_ammo     = true,
    rifle_ammo   = true,
    shotgun_ammo = true,
    sniper_ammo  = true,
}

Config.ReloadKey = 45               -- control id for reload (45 = R). Change it if you remap reload.
Config.MaxAmmo = 250                -- most rounds a single weapon can hold / be reloaded at once

-- DRAWING WEAPONS ----------------------------------------------------------------
-- true = equipping a weapon plays a reach-for-the-back-pocket animation, then the weapon is in your
-- hand. Holstering plays the reverse. No weapon or prop is ever shown on your back.
-- false = weapon appears in your hand instantly.
Config.DrawFromBack = true
Config.DrawAnim    = { dict = 'reaction@intimidation@1h', clip = 'intro', time = 900, giveAt = 450 }  -- giveAt = ms until the weapon is in hand
Config.HolsterAnim = { dict = 'reaction@intimidation@1h', clip = 'outro', time = 700, removeAt = 350 }
