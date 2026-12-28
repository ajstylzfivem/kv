Config = {}

Config.MaxCharacters = 3
Config.AllowDelete = true
Config.AllowLogoutCommand = true   -- /logout returns a player to character select

-- Given the first time a NEW character reaches the airport
Config.StarterItems = { { 'phone', 1 }, { 'id_card', 1 }, { 'water', 2 }, { 'sandwich', 2 } }

-- Where new characters appear on foot after the flight (LSIA terminal front)
Config.Airport = {
    spawn = vec4(-1037.2, -2737.6, 20.2, 329.0),
}

-- Character select scene: rooftop with the city behind the passenger.
-- Stand where you want the passenger and run /mcpos to copy new values.
Config.Preview = {
    ped = vec4(-75.0, -818.5, 326.2, 160.0),  -- x, y, z, heading (heading = direction the passenger faces, towards the camera)
    camDistance = 3.2,
    time = { 18, 40 },
}

-- true = returning characters pick where to land with kv-spawn (last location is the default)
Config.UseSpawnSelector = true

-- Plane cinematic (new characters only). Window-seat view, scripted flight path.
-- If the plane passes through buildings, move `from` / `to` with /mcpos.
Config.Landing = {
    from = vec3(-3400.0, -4000.0, 260.0),   -- out over the sea, south-west of LSIA
    to = vec3(-1300.0, -2900.0, 20.0),      -- just over the airfield
    duration = 13000,
}

-- Bird's-eye loading screen
Config.Cinematic = {
    cityCenter = vec3(215.0, -900.0, 0.0),  -- where the satellite view starts for new characters
    cityAlt = 1000.0,
    lastAlt = 750.0,                         -- start altitude above a returning character
    finalAlt = 320.0,
    hold = 6500,                             -- ms of spinning city view (minimum loading time)
    holdAfterSelect = 1500,                  -- shorter hold after the player picked a spawn in kv-spawn
    swoop = 3600,                            -- ms for the fly-down to the spawn point
    time = { 18, 50 },
}
