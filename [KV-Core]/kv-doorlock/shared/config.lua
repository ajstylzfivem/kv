Config = {}

-- ---------------------------------------------------------------------------------------------
-- Keys (players can rebind these any time in  Settings > Key Bindings > FiveM)
-- ---------------------------------------------------------------------------------------------
Config.Key           = 'E'      -- lock / unlock the nearest door (default key)
Config.IconDistance  = 6.0      -- the white padlock shows when you are this close to a door

-- ---------------------------------------------------------------------------------------------
-- Doors
-- ---------------------------------------------------------------------------------------------
Config.DefaultCategory = 'General'
Config.DefaultDistance = 2.5    -- how close you must be to lock / unlock (each door can override it in the manager)
Config.MaxDoors        = 500

-- ---------------------------------------------------------------------------------------------
-- Adding doors: hold a gun, aim at the door, left click
-- ---------------------------------------------------------------------------------------------
Config.RequireWeapon = true     -- true = you must be aiming a gun to pick a door (no bullets are fired while picking)
Config.PickDistance  = 15.0     -- how far away a door can be picked

-- ---------------------------------------------------------------------------------------------
-- Admin manager (add / edit / remove doors, categories)
-- ---------------------------------------------------------------------------------------------
Config.Admin = {
    Command = 'doorlock',                 -- /doorlock opens the manager
    Key     = 'F7',                       -- default key for the manager (rebindable in FiveM key bindings)
    Ace     = 'kv-doorlock.admin',        -- add_ace group.admin kv-doorlock.admin allow
    Groups  = { 'god', 'admin' },         -- kv-core permission groups that can also open it
    Bypass  = true,                       -- admins can lock / unlock every door without a key
}
