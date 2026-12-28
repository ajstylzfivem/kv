Config = {}

-- Wanted level --------------------------------------------------------------------------
Config.NoWantedLevel = true      -- wanted level is always 0, stars hidden, cops ignore the player

-- PvP -----------------------------------------------------------------------------------
Config.PvPAlwaysOn = true        -- friendly fire on, players can always hurt each other

-- Idle camera ---------------------------------------------------------------------------
-- GTA switches to a cinematic / first-person style camera after ~30s of no input (on foot and in
-- vehicles). Turn this on to stop that happening.
Config.NoIdleCam = true

-- Default GTA HUD bits ---------------------------------------------------------------------------
Config.HideAreaName = true       -- the district name that pops up in script writing ("Legion Square")
Config.HideAmmo     = true       -- the default weapon icon + ammo counter at the top right

-- Dispatch (the services GTA sends after a crime / incident) ------------------------------
-- 1 Police cars        2 Police helicopter   3 Fire department     4 SWAT cars
-- 5 Ambulance          6 Police riders       7 Police vehicle req.  8 Roadblocks
-- 9 Police wait pulled over  10 Police wait cruising  11 Gang attacks  12 SWAT helicopter
-- 13 Police boat       14 Army vehicles      15 Biker backup
Config.DisabledDispatch = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 }

-- Ambient spawns --------------------------------------------------------------------------
Config.NoAmbientEmergency = true    -- stops random cops, military, ambulances, fire trucks etc. spawning

-- Anything in these lists is suppressed (never spawns) and, if Config.Clean is on, deleted when found.
-- Add or remove models freely.
Config.BlockedVehicles = {
    -- police
    'police', 'police2', 'police3', 'police4', 'policeb', 'policet', 'policeold1', 'policeold2',
    'pranger', 'sheriff', 'sheriff2', 'fbi', 'fbi2', 'riot', 'riot2', 'pbus', 'polgauntlet', 'polmav',
    -- military
    'barracks', 'barracks2', 'barracks3', 'crusader', 'rhino', 'insurgent', 'insurgent2', 'insurgent3',
    'technical', 'apc', 'scarab', 'khanjali', 'thruster', 'hunter', 'valkyrie', 'valkyrie2', 'savage',
    'annihilator', 'annihilator2', 'buzzard', 'buzzard2', 'cargobob', 'cargobob2', 'cargobob3', 'cargobob4',
    'lazer', 'hydra', 'besra', 'titan', 'cargoplane', 'jet', 'molotok', 'starling', 'strikeforce',
    -- ambulance / fire / lifeguard
    'ambulance', 'firetruk', 'lguard', 'predator',
    -- helicopters (ambient)
    'maverick', 'frogger', 'frogger2', 'swift', 'swift2', 'supervolito', 'supervolito2', 'skylift', 'havok', 'seasparrow',
}

Config.BlockedPeds = {
    -- police / sheriff / swat / rangers
    's_m_y_cop_01', 's_f_y_cop_01', 's_m_y_sheriff_01', 's_f_y_sheriff_01', 's_m_y_hwaycop_01',
    's_m_y_swat_01', 's_m_y_ranger_01', 's_f_y_ranger_01', 's_m_m_ciasec_01', 's_m_m_fibsec_01',
    's_m_y_blackops_01', 's_m_y_blackops_02', 's_m_y_blackops_03',
    -- military
    's_m_y_marine_01', 's_m_y_marine_02', 's_m_y_marine_03', 's_m_m_marine_01', 's_m_m_marine_02',
    's_m_y_armymech_01', 's_m_m_armoured_01', 's_m_m_armoured_02', 's_m_y_pilot_01',
    -- prison guards
    's_m_m_prisguard_01', 's_m_y_prisoner_01', 's_m_y_prismuscl_01',
    -- ambulance / fire
    's_m_m_paramedic_01', 's_m_m_doctor_01', 's_m_y_fireman_01', 's_f_y_scrubs_01', 's_m_m_scientist_01',
}

-- Scenarios that place parked police cars, ambulances, military planes etc. around the map
Config.BlockedScenarios = {
    'WORLD_VEHICLE_POLICE_CAR', 'WORLD_VEHICLE_POLICE_BIKE', 'WORLD_VEHICLE_POLICE_NEXT_TO_CAR',
    'WORLD_VEHICLE_AMBULANCE', 'WORLD_VEHICLE_SECURITY_CAR', 'WORLD_VEHICLE_MILITARY_PLANES_SMALL',
    'WORLD_VEHICLE_MILITARY_PLANES_BIG', 'WORLD_VEHICLE_BIKE_OFF_ROAD_RACE',
    'CODE_HUMAN_POLICE_CROWD_CONTROL', 'CODE_HUMAN_POLICE_INVESTIGATE', 'WORLD_HUMAN_COP_IDLES',
    'WORLD_HUMAN_GUARD_STAND', 'WORLD_HUMAN_GUARD_STAND_ARMY', 'WORLD_HUMAN_GUARD_PATROL',
    'WORLD_HUMAN_CAR_PARK_ATTENDANT',
}

-- Clean up emergency / military vehicles and peds that are already in the world (also removes ones
-- spawned by other scripts). Vehicles with a real player inside are never touched.
Config.Clean = {
    Enabled  = true,
    Interval = 2000,     -- ms between sweeps
}
