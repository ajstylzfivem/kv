Config = {}

-- Only people with this permission can open the placer. Add to server.cfg:
--   add_ace group.admin kv.props allow
Config.Permission = 'kv.props'
Config.Command = 'props'
Config.DrawDistance = 100.0  -- how close a player must be for a prop to appear

Config.WallCommand = 'walls' -- uses the same permission as the prop placer

-- Textures for /walls. To add your own: put a square PNG in textures/ and add its file name here.
Config.Textures = { 'paint', 'concrete', 'plaster', 'brick', 'blockwork', 'white_tile', 'blue_tile', 'wood', 'metal', 'carpet', 'stone' }
Config.MaxShapes = 600

-- Physical collisions (cars, NPCs, bullets) are OFF while we track down a crash.
-- Collisions still block players on foot. To switch them back on, use this line instead:
-- Config.CollisionModels = { 'prop_barier_conc_05b', 'prop_barier_conc_05c', 'prop_barier_conc_05a', 'prop_mp_conc_barrier_01' }
Config.CollisionModels = {}
