Config = {}
Config.ChatMessages = false     -- true puts the laptop's notifications back in chat
Config.Framework = 'auto'          -- 'auto', 'esx', 'qb', 'qbx' or 'kv'
Config.Item = 'laptop'             -- item players use to open the laptop
Config.HeistResource = 'stg-robberypack' -- folder name of the STG Robbery Pack (Heist app)
Config.PoliceJobs = { police = true } -- jobs that see the MDT app
Config.MdtResource = 'kv-mdt'     -- folder name of the MDT
Config.VpnItem = 'gang_vpn'        -- use it and type a name to unlock the gang app
Config.Command = false             -- e.g. 'laptop' to also allow a chat command (still needs the item)
Config.UpdateSeconds = 3           -- how often an open laptop updates (minimum 1)
-- prop and animation while the laptop is open. Offsets are from the middle of the player:
-- x = right, y = forward, z = up
Config.Prop = {
    Enabled = true,
    Model = 'prop_laptop_01a',
    Dict = 'missheistdockssetup1clipboard@base', -- standing upright, left hand holds
    Anim = 'base',
    FollowHands = true,                -- keep the laptop on your left hand (on foot)
    HandOffset = vec3(0.10, 0.12, -0.05), -- from the left hand to the middle of the laptop's base
    Offset = vec3(0.0, 0.38, 0.05),    -- only used when FollowHands = false
    Rotation = vec3(0.0, 0.0, 0.0),    -- z turns it (180.0 flips it round), x tilts it
    Typing = vec3(0.03, -0.09, 0.06), -- where the right hand types, from the laptop's base. false = off
    Vehicle = { Offset = vec3(0.0, 0.32, 0.0), Rotation = vec3(0.0, 0.0, 0.0) }, -- on your lap
}
Config.HexSize = 60.0             -- metres from hex centre to corner
Config.SalesToFull = 20            -- sales in one hex to reach 100% (each sale = 5%)
Config.AdminAce = 'kvmdt.admin'  -- who gets the Admin tab in the gang app (ACE permission name)
-- the on-screen gang invite. {name} = who invited, {gang} = gang name
Config.Invite = { Title = 'Gang invite', Text = '{name} wants you to join {gang}.', Seconds = 30 }
-- used only if the framework has no ranks for a gang (lowest first)
Config.GangRanks = { { name = 'Recruit' }, { name = 'Member' }, { name = 'Enforcer' }, { name = 'Underboss' }, { name = 'Boss', isboss = true } }
Config.TestCommand = 'hexsale'     -- admin only, fakes one sale to test with. false to remove

Config.DecayEveryMinutes = 309     -- default until an admin changes it in the laptop; 5% this often, 309 = about 3 days from 70% to 0. 0 = no decay
Config.Upkeep = {
    At = 75,               -- % where a hex counts as owned and needs upkeep
    PayWith = 'cash',      -- 'cash', 'bank' or 'dirty'
    Cost = 5000,           -- per hex, per payment
    EveryHours = 24,       -- how long one payment lasts (admins can change this in the laptop's Admin tab)
    GraceHours = 12,       -- time to pay once it's due
    DropTo = 50,           -- % the hex falls to if nobody pays (0 = empty, but stays on the map)
}

-- Only used when PayWith = 'dirty'
Config.Dirty = {
    -- 'auto'        kv/esx: money account, qbx: black_money item, qb: markedbills
    -- 'account'     a money account (on ESX usually 'black_money')
    -- 'item'        a stackable item where 1 item = $1
    -- 'markedbills' bag items that each carry their own value (info.worth / metadata.worth)
    Type = 'auto',
    Name = nil,      -- account or item name; nil = the usual name for the type
}
-- the world area the map image covers, before calibration
Config.Bounds = { minX = -3592.0, maxX = 5388.0, minY = -4214.0, maxY = 7805.0 }
Config.Colors = {}                 -- filled from the gang list at the top of gang.lua
