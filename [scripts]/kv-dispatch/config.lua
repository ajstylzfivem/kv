Config = {}
Config.Jobs = { police = true, ambulance = true } -- who receives calls
Config.RequireDuty = true
Config.ShowFor = 30     -- seconds an alert stays on screen (G only works while it is showing)
Config.Expire = 600     -- seconds before a call is removed
Config.Cooldown = 30    -- seconds between calls from the same player

-- map circle for every dispatch: blip colour 3 = blue (police), 2 = green (ambulance)
Config.Marker = { police = 3, ambulance = 2, radius = 150.0, alpha = 120, seconds = 120 } -- seconds = how long the circle stays

-- defaults only: players rebind in Settings > Key Bindings > FiveM
Config.Keys = { respond = 'G', nextcall = 'RIGHT', prevcall = 'LEFT' }

Config.Commands = {
    ['999']  = { jobs = { 'police', 'ambulance' }, title = '999 call' },
    ['999p'] = { jobs = { 'police' },              title = '999 call: police' },
    ['999a'] = { jobs = { 'ambulance' },           title = '999 call: ambulance' },
}
Config.PanicCommand = 'panic' -- emergency button for police and ambulance

-- Automatic alerts. Each service listed gets its own separate call. Remove a line to switch that alert off.
-- crime = on duty police never trigger it. wait = seconds before the same player can trigger it again.
Config.Auto = {
    fight     = { wait = 60, crime = true, police = 'Fight in progress' },
    weapon    = { wait = 60, crime = true, police = 'Attack with a weapon', urgent = true },
    shots     = { wait = 45, crime = true, police = 'Shots fired', urgent = true },
    theft     = { wait = 90, crime = true, police = 'Vehicle being stolen' },
    explosion = { wait = 60, police = 'Explosion', ambulance = 'Explosion: possible casualties', urgent = true },
    crash     = { wait = 90, police = 'Road traffic collision', ambulance = 'Collision: check for injuries' },
    shot      = { wait = 90, ambulance = 'Gunshot wound', urgent = true },
    stabbed   = { wait = 90, ambulance = 'Stab or weapon injury', urgent = true },
    beaten    = { wait = 120, ambulance = 'Injured in a fight' },
    runover   = { wait = 90, ambulance = 'Pedestrian hit by a vehicle', urgent = true },
    down      = { wait = 90, ambulance = 'Person down', urgent = true },
    -- used instead of "down" when the person is on duty. Sent to both services with their name.
    officerdown = { wait = 90, responder = true, police = 'Officer down', ambulance = 'Officer down', urgent = true },
    medicdown   = { wait = 90, responder = true, police = 'Paramedic down', ambulance = 'Paramedic down', urgent = true },
}
Config.TestCommand = 'dispatchtest' -- admin test panel, needs the kvdispatch.admin permission
Config.Debug = true        -- prints each automatic alert in the server console
Config.MergeDistance = 60.0 -- the same alert this close within a minute is only sent once
Config.CrashSpeed = 40      -- mph lost in an instant that counts as a collision
