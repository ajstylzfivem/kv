Config = {}

-- true = skip the menu and always land at the last location
Config.SkipSelector = false

Config.CameraAlt = 650.0   -- height of the bird's-eye camera above the highlighted spot
Config.GlideTime = 2200    -- ms the camera takes to fly between spots

-- "Last location" is always the first entry and is added automatically.
-- `job = 'police'` makes a spawn visible only to that job.
-- Stand on a spot and run /mcpos (kv-multicharacter) to copy coordinates.
Config.Spawns = {
    { id = 'lsia',    label = 'Los Santos International', sub = 'Airport terminal', code = 'LSX', coords = vec4(-1037.2, -2737.6, 20.2, 329.0) },
    { id = 'legion',  label = 'Legion Square',            sub = 'Downtown',          code = 'LEG', coords = vec4(195.2, -934.0, 30.7, 144.0) },
    { id = 'pier',    label = 'Del Perro Pier',           sub = 'Beachfront',        code = 'DEL', coords = vec4(-1850.0, -1236.0, 13.0, 330.0) },
    { id = 'sandy',   label = 'Sandy Shores',             sub = 'Blaine County',     code = 'SDY', coords = vec4(1961.0, 3740.0, 32.3, 300.0) },
    { id = 'paleto',  label = 'Paleto Bay',               sub = 'Northern coast',    code = 'PLT', coords = vec4(-142.0, 6285.0, 31.5, 45.0) },
    { id = 'mrpd',    label = 'Mission Row PD',           sub = 'Police only',       code = 'MRP', coords = vec4(441.0, -982.0, 30.7, 90.0),  job = 'police' },
    { id = 'pillbox', label = 'Pillbox Medical',          sub = 'EMS only',          code = 'PBX', coords = vec4(298.0, -584.0, 43.3, 70.0), job = 'ambulance' },
}
