Config = {}

-- The item (defined in kv-core/shared/items.lua). Nothing to click: while it is in your inventory the tracker is on,
-- drop it / lose it and it is off.
Config.Item = 'gps_tracker'

Config.UpdateInterval = 2500     -- ms between position updates sent to every tracker that is switched on
Config.SeeDistance = 0           -- 0 = see every unit on the map, or a number of metres to only show units that close

-- ONE tracker for everybody: anyone who carries it sees ALL the services on the map.
Config.AnyoneCanUse = true       -- false = only on-duty members of a service below see the map dots
Config.UnitsNeedTracker = true   -- true  = a service member only shows up while they carry a tracker (take it off them and they vanish from the map)
                                 -- false = every ON-DUTY member of a service is shown whether they carry one or not
Config.ShowSelf = true          -- also draw YOUR OWN dot (in your service colour) while you carry a tracker and are on duty in a service
Config.RequireOnDuty = true      -- a service member only counts (is shown) while on duty

-- What the dot is called on the map (the label you see when you hover it): the character's name, the service, or both
Config.BlipName = 'name'         -- 'name' = "John Smith"  |  'service' = "Police"  |  'both' = "Police - John Smith"
Config.NameFormat = 'full'       -- 'full' = first + last name  |  'first'  |  'last'

-- Blip look. Sprite 1 is the plain round dot. Colours: 3 = blue, 2 = green, 1 = red.
Config.Blip = { sprite = 1, scale = 0.85, shortRange = false }

-- ---------------------------------------------------------------------------
-- Services. A player belongs to a service when their job NAME is in `jobs` or their job TYPE is in `types`
-- (types come from KV.Shared.Jobs in kv-core: police = 'leo', ambulance = 'ems').
-- Every on-duty member of these services is a dot on the map for everybody whose tracker is on.
--
-- Adding another service from your own script (no need to edit this file):
--   exports['kv-gps']:RegisterService('sheriff', { label = 'Sheriff', color = 3, jobs = { 'sheriff' } })
--   exports['kv-gps']:RemoveService('sheriff')
-- A service can also have its own check:   check = function(src, Player) return true end
-- ---------------------------------------------------------------------------
Config.Services = {
    police = { label = 'Police', color = 3, jobs = { 'police' },    types = { 'leo' } },   -- blue
    ems    = { label = 'EMS',    color = 2, jobs = { 'ambulance' }, types = { 'ems' }, useKvAmbulance = true },   -- green
    fire   = { label = 'Fire',   color = 1, jobs = { 'fire' },      types = { 'fire' } },  -- red (create a 'fire' job in kv-core/shared/jobs.lua when you make that script)

    -- more jobs on the same tracker: remove the dashes. Colours: 5 = yellow, 47 = orange, 7 = purple, 0 = white
    -- mechanic = { label = 'Mechanic', color = 47, jobs = { 'mechanic' } },
    -- taxi     = { label = 'Taxi',     color = 5,  jobs = { 'taxi' } },
}


