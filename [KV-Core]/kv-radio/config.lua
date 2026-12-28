Config = {}

-- Keys (players can rebind them in GTA's key settings -> FiveM). Talking uses pma-voice's own radio key.
Config.NextKey = 'PAGEUP'       -- next channel
Config.PrevKey = 'PAGEDOWN'     -- previous channel
Config.EnterKey = 'HOME'        -- opens the handheld so you can type a community channel number and press Enter

Config.RequireDuty = true       -- must be on duty to use any channel (you get kicked off when you clock off)
Config.RequireRadioItem = false -- true = the player must carry the `radio` item from kv-core's items
Config.RadioItem = 'radio'

Config.Sounds = false           -- connect / disconnect / channel change sound (false = silent)
Config.RosterAlways = true      -- radio list on the right is always shown while you are on a channel
Config.DeviceSeconds = 5        -- how long the handheld stays on screen after a change / while someone talks
Config.ShowWhenTransmitting = false  -- true = the handheld pops up when YOU talk on the radio
Config.ShowWhenReceiving = true      -- true = the handheld pops up when someone else talks (the radio list always shows who is talking)

-- Radio name (/rn) ------------------------------------------------------------------------
Config.NameMaxLength = 24
-- the name starts as  "J. Smith"  (first initial + last name) until the player sets their own with /rn

-- Channels ------------------------------------------------------------------------------
-- id     = the pma-voice radio channel number. Job channels start at 1000 so they never clash with the community channels below.
-- jobs   = job names from kv-core/shared/jobs.lua that may use it
-- group / groupByJob = which radial folder it sits in ('shared' folder or 'general' = directly on the Radio page); groupByJob overrides it for a job, e.g. { police = 'general' }
-- short  = text on the handheld screen, label = text in the radial menu and the radio list
Config.Groups = {
    shared  = { label = 'Shared',    icon = 'dots'  },                      -- folder: channels for several jobs (normal radio)
    pd      = { label = 'Secondary', icon = 'user',  secondary = true },    -- folder: police secondary channels
    ems     = { label = 'Secondary', icon = 'medic', secondary = true },    -- folder: ambulance secondary channels
    fire    = { label = 'Secondary', icon = 'dots',  secondary = true },    -- folder: fire secondary channels
    general = { label = 'Radio',     icon = 'dots'  },                      -- not a folder: sits directly on the Radio page
}
-- secondary = true: channels in that folder use the SECONDARY radio. You stay on your normal channel and hear both.
-- Normal radio is talked on with pma-voice's radio key; the secondary has its own key (below).
Config.SecondaryKey = 'CAPITAL'   -- talk key for the secondary radio (CAPITAL = Caps Lock). Players can rebind it in GTA settings > Key Bindings > FiveM
-- folders appear in this order on the Radio page (a folder is hidden when the player can use nothing in it); 'general' channels follow them
Config.GroupOrder = { 'shared', 'pd', 'ems', 'fire', 'general' }

local PD     = { 'police' }
local EMS    = { 'ambulance' }
local SHARED = { 'police', 'ambulance', 'fire' }        -- add a `fire` job to kv-core/shared/jobs.lua to use Fire Main
local FIRE   = { 'fire' }
local RECOV  = { 'police', 'ambulance', 'fire', 'mechanic' }

-- Community channels --------------------------------------------------------------------
-- Anyone can tune to these with /ch <number> (or Page Up / Page Down when they have no job channels).
-- They are not in the radial menu. Players on one still get the handheld and the radio list.
Config.Community = { Enabled = true, Min = 1, Max = 180 }

Config.Channels = {
    -- Shared folder: PD Main, Search & Rescue, Fire Main, Recovery Main
    { id = 1101, group = 'shared', groupByJob = { police = 'general' }, label = 'PD Main', short = 'PD Main', jobs = SHARED },
    { id = 1115, group = 'shared', label = 'Search & Rescue', short = 'Search & Rescue', jobs = EMS },
    { id = 1122, group = 'shared', label = 'Fire Main',       short = 'Fire Main',       jobs = SHARED },
    { id = 1123, group = 'shared', label = 'Recovery Main',   short = 'Recovery Main',   jobs = RECOV },

    -- Directly on the Radio page
    { id = 1102, group = 'general', label = 'PD Tac 1',  short = 'PD Tac 1',  jobs = PD },
    { id = 1103, group = 'general', label = 'PD Tac 2',  short = 'PD Tac 2',  jobs = PD },
    { id = 1104, group = 'general', label = 'PD Tac 3',  short = 'PD Tac 3',  jobs = PD },
    { id = 1121, group = 'general', groupByJob = { police = 'shared' }, label = 'EMS Main', short = 'EMS Main', jobs = SHARED },
    { id = 1112, group = 'general', label = 'EMS Tac 1', short = 'EMS Tac 1', jobs = EMS },
    { id = 1113, group = 'general', label = 'EMS Tac 2', short = 'EMS Tac 2', jobs = EMS },
    { id = 1114, group = 'general', label = 'EMS Tac 3', short = 'EMS Tac 3', jobs = EMS },

    -- PD secondary folder
    { id = 1131, group = 'pd', label = 'NPAS',     short = 'NPAS',     jobs = PD },
    { id = 1132, group = 'pd', label = 'CID',      short = 'CID',      jobs = PD },
    { id = 1133, group = 'pd', label = 'Response', short = 'Response', jobs = PD },
    { id = 1134, group = 'pd', label = 'Armed',    short = 'Armed',    jobs = PD },

    -- EMS secondary folder
    { id = 1141, group = 'ems', label = 'HEMS',      short = 'HEMS',      jobs = EMS },
    { id = 1142, group = 'ems', label = 'Heart',     short = 'Heart',     jobs = EMS },
    { id = 1143, group = 'ems', label = 'Paramedic', short = 'Paramedic', jobs = EMS },
    { id = 1144, group = 'ems', label = 'Doctors',   short = 'Doctors',   jobs = EMS },

    -- Fire secondary folder (placeholder names, rename them to what you use)
    { id = 1151, group = 'fire', label = 'Command',    short = 'Command',    jobs = FIRE },
    { id = 1152, group = 'fire', label = 'Fire Tac 1', short = 'Fire Tac 1', jobs = FIRE },
    { id = 1153, group = 'fire', label = 'Fire Tac 2', short = 'Fire Tac 2', jobs = FIRE },
    { id = 1154, group = 'fire', label = 'Rescue',     short = 'Rescue',     jobs = FIRE },
}

-- while you hold the talk key
Config.TalkAnim  = { dict = 'random@arrests', clip = 'generic_radio_chatter' }  -- hand to the shoulder radio. false = none
Config.TalkSound = 0.25          -- volume of your own talk click (0 to 1, 0 = off). You never hear other players' clicks
