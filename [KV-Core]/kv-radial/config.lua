Config = {}

Config.Key = 'F1'          -- HOLD to open the radial menu, let go to close it (players can rebind it in GTA's key settings)
Config.MaxItems = 8        -- the ring holds up to 8 options

-- Always-on options. Options added by other resources (the ATM / Bank option from kv-bank) only show when
-- they apply, e.g. when you are next to an ATM or in a bank, and are listed before these.
--   icon:    bank | atm | discord | trash | stop | dots | home | car | user | phone | gear | medic
--   command: runs a command as if typed in chat
Config.Items = {
    { id = 'discord',   label = 'Discord',  icon = 'discord', command = 'discord' },
}

-- While a player lies on their side on the kv-ambulance death screen the menu still opens, but only these show:
Config.LockedItems = { 'kv-clothing:general' }   -- ring items (kv-clothing's "General")
Config.LockedChildren = { 'clothing' }           -- entries inside them (General > Clothing). Everything deeper in Clothing works as normal
