Config = {}

-- true = job-locked weapons also need the player to be on duty
Config.RequireDuty = false

-- weapons are put away inside these. Remove the -- to switch one on
Config.SafeZones = {
    -- { name = 'Pillbox Hospital', coords = vector3(307.0, -590.0, 43.3), radius = 40.0 },
}

-- these jobs keep their weapons inside safe zones
Config.SafeZoneJobs = { police = true }
