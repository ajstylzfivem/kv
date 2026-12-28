Config = {}

Config.ServerName = 'KV Roleplay'
Config.DefaultJob = 'unemployed'
Config.DefaultGang = 'none'

-- true  = first join auto-creates a character (name taken from the player's FiveM name)
-- false = kv-multicharacter (or your own multicharacter resource) handles character select + spawn
Config.AutoCreateCharacter = false

Config.StatusInterval = 60000   -- hunger / thirst tick (ms). Each tick removes HungerRate / ThirstRate below
Config.AutoSaveInterval = 5     -- minutes
Config.MoneyNotify = true       -- show +$ / -$ notifications
Config.ItemNotify = false       -- show "Received 1x ..." / "Removed 4x ..." popups when items are added or removed
Config.PaycheckNotify = false   -- show the "Your paycheck is ready" popup (the pay is still added, collect it at the bank)

Config.DefaultSpawn = { x = -269.4, y = -955.3, z = 31.2, w = 205.8 }

Config.Money = {
    Types = { cash = 500, bank = 5000, crypto = 0 },  -- starting amounts
    DontAllowMinus = { 'cash', 'crypto' },
    PayCheckTimeOut = 120,                              -- minutes between paychecks. Pay is held until collected at a bank branch (kv-bank)
}

Config.Player = {
    MaxWeight = 0,        -- grams. 0 = NO weight limit (stacks grow without end). Set e.g. 120000 to bring the 120 kg limit back
    MaxInvSlots = 41,
    HungerRate = 0.2,     -- lost per tick (per minute): 100 -> 0 in about 8h 20m (was 0.5 = 3h 20m)
    ThirstRate = 0.28,    -- lost per tick (per minute): 100 -> 0 in about 6h (was 0.7 = 2h 20m)
    Bloodtypes = { 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-' },
}

Config.Server = {
    PVP = true,
    -- highest -> lowest. Ace names are kv.god / kv.admin / kv.mod (see README)
    Permissions = { 'god', 'admin', 'mod' },
}
