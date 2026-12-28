KV.Shared.Items = {}

--[[
    ITEM FIELDS
      name / label / weight (grams)
      type          'item' (default) or 'weapon'
      unique        true = never stacks, every copy has its own slot + info (phones, weapons, IDs...)
      useable       true  = shows a working "Use" button / can be used with keys 1-6
                    false = the item can be carried, moved, given and dropped but NOT used
      shouldClose   close the inventory after using it (default true)
      image         PNG in kv-inventory/html/images (defaults to '<name>.png'); no file = "No image found"
      description   tooltip text
      effect        what happens when a useable item is used (see server/usables.lua):
                      hunger / thirst / stress  +/- number (0-100 scale)
                      health  number           heals that much
                      armor   number           adds body armor
                      repair  true             repairs the closest vehicle
                      anim    'eat' | 'drink' | 'heal' | 'smoke'
                      remove  false            do not consume the item when used (default: consumes 1)
                      message text shown after using
      hideRemoveNotify  true = no "Removed 5x ..." popup (used for ammo)

    A useable item with no `effect` needs another resource to register it:
      KV.Functions.CreateUseableItem('name', function(source, item) ... end)
    Flip `useable` to true/false on any line below to change whether the item can be used.
]]

local function Item(name, label, weight, extra)
    local t = {
        name = name, label = label, weight = weight, type = 'item',
        image = name .. '.png', unique = false, useable = false,
        shouldClose = true, description = '',
    }
    for k, v in pairs(extra or {}) do t[k] = v end
    KV.Shared.Items[name] = t
end

local function Weapon(name, label, weight, extra)
    local t = { type = 'weapon', unique = true, useable = true }
    for k, v in pairs(extra or {}) do t[k] = v end
    Item(name, label, weight, t)
end

local function Ammo(name, label, extra)
    local t = {
        useable = true, hideRemoveNotify = true,
        description = 'Press R with the matching weapon in your hands to reload from this.',
    }
    for k, v in pairs(extra or {}) do t[k] = v end
    Item(name, label, 10, t)
end

-- Food ------------------------------------------------------------------------
Item('sandwich',    'Sandwich',       200, { useable = true, description = 'A quick bite.',            effect = { hunger = 35, anim = 'eat', message = 'You ate a sandwich.' } })
Item('burger',      'Burger',         250, { useable = true, description = 'Hot and greasy.',          effect = { hunger = 45, anim = 'eat', message = 'You ate a burger.' } })
Item('hotdog',      'Hot Dog',        200, { useable = true, description = 'Street food classic.',     effect = { hunger = 30, anim = 'eat', message = 'You ate a hot dog.' } })
Item('taco',        'Taco',           180, { useable = true, description = 'Crunchy and loaded.',      effect = { hunger = 30, anim = 'eat', message = 'You ate a taco.' } })
Item('pizza_slice', 'Pizza Slice',    250, { useable = true, description = 'Extra cheese.',            effect = { hunger = 35, anim = 'eat', message = 'You ate a slice of pizza.' } })
Item('donut',       'Donut',          100, { useable = true, description = 'Cops love them.',          effect = { hunger = 15, anim = 'eat', message = 'You ate a donut.' } })
Item('chips',       'Bag of Chips',   100, { useable = true, description = 'Salty snack.',             effect = { hunger = 12, anim = 'eat', message = 'You ate some chips.' } })
Item('apple',       'Apple',          150, { useable = true, description = 'One a day.',               effect = { hunger = 10, thirst = 3, anim = 'eat', message = 'You ate an apple.' } })
Item('chocolate',   'Chocolate Bar',  100, { useable = true, description = 'Sweet comfort.',           effect = { hunger = 10, stress = -5, anim = 'eat', message = 'You ate a chocolate bar.' } })


-- Drinks ----------------------------------------------------------------------
Item('water',        'Water Bottle',  500, { useable = true, description = 'Stay hydrated.',           effect = { thirst = 35, anim = 'drink', message = 'You drank some water.' } })
Item('cola',         'Soda',          350, { useable = true, description = 'Fizzy and sweet.',         effect = { thirst = 25, anim = 'drink', message = 'You drank a soda.' } })
Item('orange_juice', 'Orange Juice',  400, { useable = true, description = 'Fresh squeezed.',          effect = { thirst = 30, hunger = 5, anim = 'drink', message = 'You drank some orange juice.' } })
Item('coffee',       'Coffee',        300, { useable = true, description = 'Wakes you right up.',      effect = { thirst = 15, stress = -3, anim = 'drink', message = 'You drank a coffee.' } })
Item('energy_drink', 'Energy Drink',  330, { useable = true, description = 'Wings not included.',      effect = { thirst = 20, anim = 'drink', message = 'You drank an energy drink.' } })
Item('beer',         'Beer',          400, { useable = true, description = 'Cold one.',                effect = { thirst = 10, stress = -10, anim = 'drink', message = 'You drank a beer.' } })
Item('whiskey',      'Whiskey',       700, { useable = true, description = 'Smooth and strong.',       effect = { thirst = -5, stress = -15, anim = 'drink', message = 'You took a swig of whiskey.' } })

-- Medical ---------------------------------------------------------------------
Item('bandage',      'Bandage',       100,  { useable = true, description = 'Patch yourself up.',      effect = { health = 25, anim = 'heal', message = 'You applied a bandage.' } })
Item('painkillers',  'Painkillers',   80,   { useable = true, description = 'Takes the edge off.',     effect = { health = 15, stress = -5, anim = 'drink', message = 'You took some painkillers.' } })
Item('firstaid',     'First Aid Kit', 600,  { useable = true, description = 'Proper medical supplies.', effect = { health = 60, anim = 'heal', message = 'You used a first aid kit.' } })
Item('medkit',       'Medkit',        1500, { useable = true, description = 'Heals you right up.',     effect = { health = 100, anim = 'heal', message = 'You used a medkit.' } })
Item('lightarmor',   'Light Armor',   2000, { useable = true, description = 'Light protection.',       effect = { armor = 50, message = 'You put on a light armor vest.' } })
Item('armor',        'Body Armor',    3000, { useable = true, description = 'Heavy protection.',       effect = { armor = 100, message = 'You put on body armor.' } })

-- Paramedic equipment ---------------------------------------------------------
-- Not useable from the inventory: kv-ambulance uses them from the paramedic status screen
-- (each wound step / drug uses one; the ECG kit is reusable). Take them from the ambulance equipment ped.
Item('ecg_kit',    'ECG Kit',       3500, { useable = true,  description = 'ECG leads and a defibrillator. Needed when CPR fails.' })
Item('adrenaline', 'Adrenaline',    50,   { description = 'Kick-starts the heart. Given from the paramedic screen.' })
Item('morphine',   'Morphine',      50,   { description = 'Strong painkiller. Dulls pain but makes the patient woozy.' })
Item('saline',     'Saline Drip',   500,  { description = 'Restores blood volume after bleeding.' })
Item('antiseptic', 'Antiseptic',    150,  { description = 'For cleaning wounds.' })
Item('burn_gel',   'Burn Gel',      150,  { description = 'Cools and treats burns.' })
Item('forceps',    'Forceps',       200,  { description = 'Removes bullets and shrapnel.' })
Item('suture_kit', 'Suture Kit',    250,  { description = 'Closes wounds with stitches.' })
Item('gauze',      'Gauze',         100,  { description = 'Clean wound dressing.' })
Item('splint',     'Splint',        400,  { description = 'Immobilises a broken bone.' })


-- Tools -----------------------------------------------------------------------
Item('repairkit',        'Repair Kit',        2500, { useable = true, description = 'Fixes the closest vehicle.', effect = { repair = true, message = 'You repaired the vehicle.' } })
Item('lockpick',         'Lockpick',          300,  { description = 'Opens locks. Other scripts handle using it.' })
Item('advancedlockpick', 'Advanced Lockpick', 400,  { description = 'A better lockpick.' })
Item('screwdriverset',   'Screwdriver Set',   500,  { description = 'Assorted screwdrivers.' })
Item('handcuffs',        'Handcuffs',         400,  { description = 'Restrains a suspect.' })
Item('phone',            'Phone',             700,  { unique = true, description = 'Calls and messages.' })
Item('radio',            'Radio',             1000, { unique = true, useable = true, description = 'Use it to open the radio and tune a channel.' })
Item('arv_handbook',            'arv_handbook',             1000, { unique = true, useable = true, description = 'ARV Taser training handbook.' })
Item('blank_book',            'blank_book',             1000, { unique = true, useable = true, description = 'ARV Taser training handbook.' })
Item('gps_tracker',      'GPS Tracker',       400,  { useable = true, description = 'Use it to switch on: shows on-duty police (blue), EMS (green) and fire (red) on your map. Registered by kv-gps.' })
Item('laptop',           'Laptop',            2500, { unique = true, useable = true, description = 'Portable computer.' })
Item('gang_vpn',           'gang vpn',            1, { unique = true, useable = true, description = 'Portable computer.' })
Item('usb_drive',        'USB Drive',         20,   { description = 'Might hold something useful.' })
Item('cigarette',        'Cigarette Pack', 100,     { useable = true, description = 'Bad for you.',    effect = { stress = -5, anim = 'smoke', message = 'You smoked a cigarette.' } })

-- Documents -------------------------------------------------------------------
Item('id_card',         'ID Card',        0, { unique = true, description = 'Proof of identity.' })
Item('driver_license',  'Driver License', 0, { unique = true, description = 'Allowed to drive.' })
Item('weapon_license',  'Weapon License', 0, { unique = true, description = 'Allowed to carry.' })
Item('mech_receipt_mods', 'Mods Receipt', 5, { unique = true, description = 'Proof of a vehicle customisation order. Pay it at the till.' })
Item('mech_receipt_respray', 'Respray Receipt', 5, { unique = true, description = 'Proof of a vehicle respray order.' })
Item('mech_spray_can', 'mech_spray_can', 5, { unique = true, useable = true, description = 'spraycan for mechanics' })

-- Valuables -------------------------------------------------------------------
Item('markedbills', 'Marked Bills', 1000, { unique = true, description = 'Dirty money.' })
Item('goldbar',     'Gold Bar',     2000, { description = 'Worth a fortune.' })
Item('diamond',     'Diamond',      50,   { description = 'Sparkly.' })
Item('goldchain',   'Gold Chain',   80,   { description = 'Bling.' })
Item('rolex',       'Gold Watch',   100,  { description = 'Fancy timepiece.' })

-- Jewelry (kv-jewelry) ----------------------------------------------------------
-- Materials for crafting / repairing. The four jewelry pieces are unique items (each has its own serial, quality,
-- traits and condition, shown in the tooltip) and are useable: Use = put on / take off (same as the radial Jewelry pouch).
Item('silver_ingot',    'Silver Ingot',    300, { description = 'Refined silver. Used for jewelry.' })
Item('gold_ingot',      'Gold Ingot',      400, { description = 'Refined gold. Used for jewelry.' })
Item('platinum_ingot',  'Platinum Ingot',  400, { description = 'Refined platinum. Used for jewelry.' })
Item('ruby',            'Ruby',            20,  { description = 'A cut ruby.' })
Item('sapphire',        'Sapphire',        20,  { description = 'A cut sapphire.' })
Item('emerald',         'Emerald',         20,  { description = 'A cut emerald.' })
Item('polishing_cloth', 'Polishing Cloth', 50,  { description = 'Used to repair jewelry.' })
Item('jewelry_ring',     'Ring',     30, { unique = true, useable = true, description = 'Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_necklace', 'Necklace', 60, { unique = true, useable = true, description = 'Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_bracelet', 'Bracelet', 50, { unique = true, useable = true, description = 'Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_earrings', 'Earrings', 30, { unique = true, useable = true, description = 'Use it to put it on / take it off. Appraise it at the jeweller.' })

Item('steel', 'Steel', 30, { useable = false, image = 'steel.png', description = 'Steel' })
Item('scrap_metal', 'Scrap Metal', 30, { useable = false, image = 'scrap_metal.png', description = 'scrap metal' })
Item('iron', 'Iron', 30, { useable = false, image = 'iron.png', description = 'Iron' })
Item('rusty_blade', 'Rusty blade', 30, { useable = false, image = 'rusty_blade.png', description = 'rusty blade' })
Item('copper', 'Copper', 30, { useable = false, image = 'copper.png', description = 'copper ' })
Item('aluminum', 'Aluminum', 30, { useable = false, image = 'aluminum.png', description = 'Aluminum' })


-- Every kind + metal (+ gem) is its own item: jewelry_<metal>_<kind> / jewelry_<metal>_<gem>_<kind> (generated, 80 items).
-- They share the picture of their kind (jewelry_ring.png ...). The generic jewelry_ring ... items above are kept for pieces that already exist.
Item('jewelry_rusty_ring', 'Rusty Ring', 30, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A rusty ring. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_ruby_ring', 'Rusty Ruby Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A rusty ring set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_sapphire_ring', 'Rusty Sapphire Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A rusty ring set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_emerald_ring', 'Rusty Emerald Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A rusty ring set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_diamond_ring', 'Rusty Diamond Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A rusty ring set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_ring', 'Silver Ring', 30, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A silver ring. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_ruby_ring', 'Silver Ruby Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A silver ring set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_sapphire_ring', 'Silver Sapphire Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A silver ring set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_emerald_ring', 'Silver Emerald Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A silver ring set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_diamond_ring', 'Silver Diamond Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A silver ring set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_ring', 'Gold Ring', 30, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A gold ring. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_ruby_ring', 'Gold Ruby Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A gold ring set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_sapphire_ring', 'Gold Sapphire Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A gold ring set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_emerald_ring', 'Gold Emerald Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A gold ring set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_diamond_ring', 'Gold Diamond Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A gold ring set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_ring', 'Platinum Ring', 30, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A platinum ring. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_ruby_ring', 'Platinum Ruby Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A platinum ring set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_sapphire_ring', 'Platinum Sapphire Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A platinum ring set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_emerald_ring', 'Platinum Emerald Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A platinum ring set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_diamond_ring', 'Platinum Diamond Ring', 35, { unique = true, useable = true, image = 'jewelry_ring.png', description = 'A platinum ring set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_necklace', 'Rusty Necklace', 60, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A rusty necklace. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_ruby_necklace', 'Rusty Ruby Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A rusty necklace set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_sapphire_necklace', 'Rusty Sapphire Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A rusty necklace set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_emerald_necklace', 'Rusty Emerald Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A rusty necklace set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_diamond_necklace', 'Rusty Diamond Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A rusty necklace set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_necklace', 'Silver Necklace', 60, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A silver necklace. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_ruby_necklace', 'Silver Ruby Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A silver necklace set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_sapphire_necklace', 'Silver Sapphire Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A silver necklace set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_emerald_necklace', 'Silver Emerald Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A silver necklace set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_diamond_necklace', 'Silver Diamond Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A silver necklace set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_necklace', 'Gold Necklace', 60, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A gold necklace. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_ruby_necklace', 'Gold Ruby Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A gold necklace set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_sapphire_necklace', 'Gold Sapphire Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A gold necklace set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_emerald_necklace', 'Gold Emerald Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A gold necklace set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_diamond_necklace', 'Gold Diamond Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A gold necklace set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_necklace', 'Platinum Necklace', 60, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A platinum necklace. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_ruby_necklace', 'Platinum Ruby Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A platinum necklace set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_sapphire_necklace', 'Platinum Sapphire Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A platinum necklace set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_emerald_necklace', 'Platinum Emerald Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A platinum necklace set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_diamond_necklace', 'Platinum Diamond Necklace', 65, { unique = true, useable = true, image = 'jewelry_necklace.png', description = 'A platinum necklace set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_bracelet', 'Rusty Bracelet', 50, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A rusty bracelet. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_ruby_bracelet', 'Rusty Ruby Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A rusty bracelet set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_sapphire_bracelet', 'Rusty Sapphire Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A rusty bracelet set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_emerald_bracelet', 'Rusty Emerald Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A rusty bracelet set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_diamond_bracelet', 'Rusty Diamond Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A rusty bracelet set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_bracelet', 'Silver Bracelet', 50, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A silver bracelet. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_ruby_bracelet', 'Silver Ruby Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A silver bracelet set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_sapphire_bracelet', 'Silver Sapphire Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A silver bracelet set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_emerald_bracelet', 'Silver Emerald Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A silver bracelet set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_diamond_bracelet', 'Silver Diamond Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A silver bracelet set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_bracelet', 'Gold Bracelet', 50, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A gold bracelet. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_ruby_bracelet', 'Gold Ruby Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A gold bracelet set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_sapphire_bracelet', 'Gold Sapphire Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A gold bracelet set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_emerald_bracelet', 'Gold Emerald Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A gold bracelet set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_diamond_bracelet', 'Gold Diamond Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A gold bracelet set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_bracelet', 'Platinum Bracelet', 50, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A platinum bracelet. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_ruby_bracelet', 'Platinum Ruby Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A platinum bracelet set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_sapphire_bracelet', 'Platinum Sapphire Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A platinum bracelet set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_emerald_bracelet', 'Platinum Emerald Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A platinum bracelet set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_diamond_bracelet', 'Platinum Diamond Bracelet', 55, { unique = true, useable = true, image = 'jewelry_bracelet.png', description = 'A platinum bracelet set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_earrings', 'Rusty Earrings', 30, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A rusty earrings. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_ruby_earrings', 'Rusty Ruby Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A rusty earrings set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_sapphire_earrings', 'Rusty Sapphire Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A rusty earrings set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_emerald_earrings', 'Rusty Emerald Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A rusty earrings set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_rusty_diamond_earrings', 'Rusty Diamond Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A rusty earrings set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_earrings', 'Silver Earrings', 30, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A silver earrings. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_ruby_earrings', 'Silver Ruby Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A silver earrings set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_sapphire_earrings', 'Silver Sapphire Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A silver earrings set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_emerald_earrings', 'Silver Emerald Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A silver earrings set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_silver_diamond_earrings', 'Silver Diamond Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A silver earrings set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_earrings', 'Gold Earrings', 30, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A gold earrings. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_ruby_earrings', 'Gold Ruby Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A gold earrings set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_sapphire_earrings', 'Gold Sapphire Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A gold earrings set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_emerald_earrings', 'Gold Emerald Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A gold earrings set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_gold_diamond_earrings', 'Gold Diamond Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A gold earrings set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_earrings', 'Platinum Earrings', 30, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A platinum earrings. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_ruby_earrings', 'Platinum Ruby Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A platinum earrings set with a ruby. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_sapphire_earrings', 'Platinum Sapphire Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A platinum earrings set with a sapphire. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_emerald_earrings', 'Platinum Emerald Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A platinum earrings set with a emerald. Use it to put it on / take it off. Appraise it at the jeweller.' })
Item('jewelry_platinum_diamond_earrings', 'Platinum Diamond Earrings', 35, { unique = true, useable = true, image = 'jewelry_earrings.png', description = 'A platinum earrings set with a diamond. Use it to put it on / take it off. Appraise it at the jeweller.' })

-- Ammo (1 item = 1 round; press R in game to reload from these) -------------------
Ammo('pistol_ammo',  'Pistol Ammo')
Ammo('smg_ammo',     'SMG Ammo')
Ammo('rifle_ammo',   'Rifle Ammo')
Ammo('shotgun_ammo', 'Shotgun Shells')
Ammo('sniper_ammo',  'Sniper Ammo', { weight = 20 })

-- Weapons ---------------------------------------------------------------------
-- Which ammo item each gun takes is set in kv-inventory/config.lua (Config.WeaponAmmo).
-- Set `useable = false` on a weapon to stop players from equipping it.
Weapon('weapon_pistol',         'Pistol',             1000)
Weapon('weapon_combatpistol',   'Combat Pistol',      1100)
Weapon('weapon_appistol',       'AP Pistol',          1500)
Weapon('weapon_pistol50',       'Pistol .50',         2000)
Weapon('weapon_snspistol',      'SNS Pistol',         600)
Weapon('weapon_heavypistol',    'Heavy Pistol',       1300)
Weapon('weapon_revolver',       'Heavy Revolver',     1500)
Weapon('weapon_microsmg',       'Micro SMG',          2500)
Weapon('weapon_smg',            'SMG',                3000)
Weapon('weapon_assaultrifle',   'Assault Rifle',      4000)
Weapon('weapon_carbinerifle',   'Carbine Rifle',      3600)
Weapon('weapon_advancedrifle',  'Advanced Rifle',     3500)
Weapon('weapon_pumpshotgun',    'Pump Shotgun',       3500)
Weapon('weapon_sawnoffshotgun', 'Sawed-Off Shotgun',  2200)
Weapon('weapon_sniperrifle',    'Sniper Rifle',       5000)
Weapon('weapon_knife',          'Knife',              400)
Weapon('weapon_machete',        'Machete',            700)
Weapon('weapon_bat',            'Baseball Bat',       1500)
Weapon('weapon_crowbar',        'Crowbar',            1800)
Weapon('weapon_hammer',         'Hammer',             1000)
Weapon('weapon_golfclub',       'Golf Club',          1200)
Weapon('weapon_nightstick',     'Nightstick',         800)
Weapon('weapon_flashlight',     'Flashlight',         500)
