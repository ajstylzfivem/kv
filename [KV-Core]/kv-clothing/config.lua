Config = {}

Config.Key = 'E'                 -- key that shows the prompt at a clothing store (then press Enter to open the menu)
Config.InteractRadius = 2.0      -- how close you have to stand to a store spot

-- Price charged when SAVING at a store (the first-spawn creator is always free). 0 = free.
Config.ShopPrice = 0
Config.PayWith = { 'cash', 'bank' }   -- tried in this order

-- At a store kv-notify shows the small "!"; Config.Key (E) opens a small box with PromptText; Enter then opens the menu.
Config.PromptText = 'Open clothing menu'

-- The "!" alert is drawn by kv-notify (small box above the heart). Move it with ALERT_POS in kv-notify/client.lua.

-- Hairdressers: same flow as the clothing stores (E shows the box, Enter opens a Hair-only menu).
Config.BarberPrice = 0
Config.BarberPromptText = 'Open hairdresser menu'
Config.BarberBlips = { enabled = true, sprite = 71, colour = 4, scale = 0.7, label = 'Hairdresser' }
-- Use /clothingpos to copy a new spot.
Config.Barbers = {
    { id = 'barber_hawick',      label = 'Hair on Hawick',     coords = vec3(-814.3, -183.8, 37.6) },
    { id = 'barber_strawberry',  label = 'Herr Kutz Barber',   coords = vec3(136.8, -1708.4, 29.3) },
    { id = 'barber_delperro',    label = 'Beach Combover',     coords = vec3(-1282.6, -1116.8, 7.0) },
    { id = 'barber_sandy',       label = "O'Sheas Barbers",    coords = vec3(1931.5, 3729.7, 32.8) },
    { id = 'barber_mirrorpark',  label = 'Herr Kutz Barber',   coords = vec3(1212.8, -472.9, 66.2) },
    { id = 'barber_vinewood',    label = 'Bob Mulet Hair',     coords = vec3(-32.9, -152.3, 57.1) },
    { id = 'barber_paleto',      label = 'Hair Hut',           coords = vec3(-278.1, 6228.5, 31.7) },
}

Config.Blips = { enabled = true, sprite = 73, colour = 47, scale = 0.7, label = 'Clothing Store' }
Config.Marker = false            -- floor ring when you are close (turned off)

-- What a character wears before they have picked anything.
-- [component] = { drawable, texture }   (3 arms, 4 pants, 6 shoes, 8 undershirt, 11 top)
Config.DefaultOutfit = {
    [0] = { [3] = { 15, 0 }, [4] = { 21, 0 }, [6] = { 34, 0 }, [8] = { 15, 0 }, [11] = { 15, 0 } },
    [1] = { [3] = { 15, 0 }, [4] = { 15, 0 }, [6] = { 35, 0 }, [8] = { 15, 0 }, [11] = { 15, 0 } },
}

-- Camera for each part of the body. z = height relative to the ped, dist = metres from the ped.
Config.Camera = {
    full  = { z = 0.00,  dist = 2.70, fov = 40.0 },
    head  = { z = 0.68,  dist = 0.85, fov = 38.0 },
    torso = { z = 0.30,  dist = 1.45, fov = 40.0 },
    legs  = { z = -0.45, dist = 1.80, fov = 40.0 },
    feet  = { z = -0.85, dist = 1.30, fov = 40.0 },
}

-- Clothing stores. Coordinates are the spot you stand on. Use /clothingpos to copy a new one.
Config.Shops = {
    { id = 'binco_pillbox',     label = 'Binco',      coords = vec3(425.4, -806.3, 29.5) },
    { id = 'suburban_hawick',   label = 'Suburban',   coords = vec3(125.8, -224.5, 54.6) },
    { id = 'ponsonbys_rockford',label = 'Ponsonbys',  coords = vec3(-163.3, -302.8, 39.7) },
    { id = 'discount_strawberry',label = 'Discount Store', coords = vec3(75.4, -1392.9, 29.4) },
    { id = 'suburban_delperro', label = 'Suburban',   coords = vec3(-1193.4, -768.4, 17.3) },
    { id = 'ponsonbys_morningwood', label = 'Ponsonbys', coords = vec3(-1450.7, -236.9, 49.8) },
    { id = 'suburban_chumash',  label = 'Suburban',   coords = vec3(-3172.5, 1048.1, 20.9) },
    { id = 'suburban_harmony',  label = 'Suburban',   coords = vec3(618.1, 2759.6, 42.1) },
    { id = 'discount_sandy',    label = 'Discount Store', coords = vec3(1196.5, 2710.2, 38.2) },
    { id = 'clothes_paleto',    label = 'Clothes Store', coords = vec3(4.4, 6511.4, 31.9) },
}

-- Radial menu (kv-radial) "Clothing" option: what each component looks like with nothing on, so the menu knows
-- what you are really wearing. [gender][component] = drawable. 3 arms, 4 pants, 6 shoes, 8 undershirt, 11 top.
Config.Naked = {
    [0] = { [1] = 0, [3] = 15, [4] = 21, [5] = 0, [6] = 34, [7] = 0, [8] = 15, [9] = 0, [11] = 15 },
    [1] = { [1] = 0, [3] = 15, [4] = 15, [5] = 0, [6] = 35, [7] = 0, [8] = 15, [9] = 0, [11] = 15 },
}

-- Animation played when you take something off / put it back on with the radial menu (upper body only, you can keep
-- walking). dict / clip = the animation, dur = how long it plays (ms), at = when the clothes change (ms).
-- Set Config.ClothingAnimations = false to skip them. Keys: p = prop (0 hat, 1 glasses, 2 ear piece, 6 watch,
-- 7 bracelet), c = component (1 mask, 3 gloves, 4 pants, 5 bag, 6 shoes, 7 accessory, 8 undershirt, 9 vest, 11 top).
Config.ClothingAnimations = true

-- Gloves are arm drawables (component 3) above this number. Lower ones are bare arms.
Config.BareArmsMax = 15

local hatAnim     = { dict = 'mp_masks@standard_car@ds@', clip = 'put_on_mask',        dur = 1200, at = 600 }
local glassesAnim = { dict = 'clothingspecs',              clip = 'take_off',           dur = 1400, at = 700 }
local topAnim     = { dict = 'clothingtie',                clip = 'try_tie_positive_a', dur = 2000, at = 1000 }
local itemAnim    = { dict = 'clothingtie',                clip = 'try_tie_neutral_a',  dur = 1800, at = 900 }
local handAnim    = { dict = 'nmt_3_rcm-10',               clip = 'cs_nigel_dual-10',   dur = 1200, at = 600 }

Config.ClothingAnims = {
    p0 = hatAnim, c1 = hatAnim,
    p1 = glassesAnim, p2 = glassesAnim,
    c11 = topAnim, c8 = topAnim, c9 = topAnim,
    c7 = itemAnim, c5 = itemAnim,
    c4 = { dict = 're@construction', clip = 'out_of_breath', dur = 1300, at = 800 },
    c6 = { dict = 'random@domestic', clip = 'pickup_low',    dur = 1400, at = 800 },
    c3 = handAnim, p6 = handAnim, p7 = handAnim,
}

-- Side panel of the clothing menu (left of the screen).
-- Rotate buttons: deg = how far the character turns (positive = anticlockwise seen from above).
Config.Turns = {
    { label = '\u{21BA} Rotate 40\u{00B0}',  deg = 40 },
    { label = '\u{21BB} Rotate 40\u{00B0}',  deg = -40 },
    { label = 'Rotate 180\u{00B0}',           deg = 180 },
}

-- Poses: click one to hold it while you look at your clothes, click it again (or Relax) to stop.
-- dict / clip = the animation, flag = TaskPlayAnim flag (49 = loop, keep the upper body pose).
-- Add your own lines here; id has to be unique.
Config.Poses = {
    { id = 'handsup', label = 'Hands up',    dict = 'missminuteman_1ig_2',                                         clip = 'handsup_base', flag = 49 },
    { id = 'crossed', label = 'Arms crossed', dict = 'amb@world_human_hang_out_street@female_arms_crossed@idle_a', clip = 'idle_a',       flag = 49 },
    { id = 'flex',    label = 'Flex',        dict = 'amb@world_human_muscle_flex@arms_at_side@base',               clip = 'base',         flag = 49 },
    { id = 'guard',   label = 'Guard stance', dict = 'amb@world_human_stand_guard@male@base',                      clip = 'base',         flag = 49 },
    { id = 'wave',    label = 'Wave',        dict = 'friends@frj@ig_1',                                            clip = 'wave_a',       flag = 49 },
    { id = 'salute',  label = 'Salute',      dict = 'anim@mp_player_intcelebrationmale@salute',                    clip = 'salute',       flag = 49 },
}
