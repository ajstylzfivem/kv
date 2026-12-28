Config = {}

Config.Ranks = { [0]='Student Officer', [1]='Police Constable', [2]='Sergeant', [3]='Inspector', [4]='Chief Inspector' } -- kv-core grades 0-4
Config.Units = { response='No certification', arv='ARV certified', cid='CID' } -- old /pdadmin setting, still works. Certifications now come from the MDT (kv-mdt)

-- Names shown in the armoury for items that need a certification (ids match the MDT certification ids)
Config.CertNames = { arv='ARV certification', taser='Taser certification', tsg='TSG certification', k9='Dog handler certification' }

Config.PoliceJobs = { 'police' } -- kv-core job name(s). Job grade 0-4 matches the ranks above


Config.Keys = { cuff = 'G', escort = 'H', vehicle = 'J', panic = 'F9' } -- players can rebind in GTA settings

-- First-run locations only. After that, manage them in game with /pdadmin.
Config.Points = {
    duty    = { { label='Front desk',          coords=vec4(441.20, -981.90, 30.69, 90.0) } },
    armoury = { { id='mrpd', label='Armoury',  coords=vec4(452.30, -980.00, 30.69, 0.0) } },
    scanner = { { label='Fingerprint scanner', coords=vec4(473.10, -1007.50, 26.27, 0.0) } },
    garage  = { { label='Police garage',       coords=vec4(454.60, -1017.40, 28.40, 90.0) } },
    cell    = { { label='Cell 1',              coords=vec4(459.90, -994.30, 24.91, 270.0) } },
    release = { { label='Release point',       coords=vec4(432.80, -981.90, 30.71, 90.0) } },
}
Config.MaxMinutes = 60

-- Evidence lockers. Add the "Evidence lockers" point(s) in /pdadmin (Locations > Evidence lockers > Add here).
-- Officers on duty press E at the point, type a locker number and that numbered stash opens.
-- The same number opens the same stash from any evidence point.
Config.Evidence = {
    maxNumber = 200,     -- locker numbers go from 1 to this
    minGrade  = 0,       -- lowest kv-core grade allowed in (0 = every officer, 2 = Sergeant and above)
    slots     = 40,      -- slots in a locker
    weight    = 500000,  -- weight limit of a locker, in the same units as the item weights in kv-core (0 = no limit)
    -- kv-inventory, ox_inventory and qb-inventory are detected automatically. Only needed for any other inventory. Open your inventory's stash here:
    -- open = function(src, stashId, label, slots, weight) exports['my-inventory']:OpenStash(src, stashId, label, slots, weight) return true end,
}

Config.Vehicles = {
    { model='police',  label='Response car',  minGrade=0 },
    { model='police3', label='Response Interceptor', minGrade=0 },
    { model='policet', label='Custody van',   minGrade=0 },
    { model='police2', label='ARV',           minGrade=0, cert='arv' },
    { model='fbi2',    label='Unmarked 4x4',  minGrade=2 },
    { model='police4', label='Unmarked CID car', minGrade=0, cert='cid' },
    { model='riot',    label='TSG carrier',   minGrade=0, cert='tsg' },
    { model='policeb', label='Police motorbike', minGrade=0, cert='bike' },
    { model='sheriff2', label='Dog unit',     minGrade=0, cert='k9' },
}

-- cert = 'arv' means only officers holding that MDT certification see it. No cert = everyone.
-- Any certification id from the MDT works here, e.g. add cert='taser' to the Taser to make it certified-only.
Config.Items = {
    { id='baton',   label='Baton',           weapon='WEAPON_NIGHTSTICK' },
    { id='torch',   label='Torch',           weapon='WEAPON_FLASHLIGHT' },
    { id='taser',   label='Taser',           weapon='WEAPON_STUNGUN', },
    { id='glock',   label='Glock 17',        weapon='WEAPON_COMBATPISTOL', ammo=51, cert='armed' },
    { id='mp5',     label='MP5',             weapon='WEAPON_SMG',          ammo=90, cert='armed' },
    { id='g36',     label='G36C',            weapon='WEAPON_CARBINERIFLE', ammo=120, cert='armed' },
    { id='shotgun', label='Baton round gun', weapon='WEAPON_PUMPSHOTGUN',  ammo=20, cert='armed' },
}

-- where the prisoner stands while escorted, from the officer's hips:
-- x = right (smaller = closer in), y = forward (smaller = closer), z = up
Config.EscortOffset = vec3(0.27, 0.36, 0.0)

-- cuffing: 'rear' (hands behind the back) or 'front' (officer faces them)
Config.CuffStyle = 'rear'
-- the handcuffs on their wrists. offset/rot are relative to the left hand, tune in game with /cuffprop
Config.CuffProp = {
    model = 'p_cs_cuffs_02_s',
    front = { offset = vec3(-0.058, 0.005, 0.09), rot = vec3(290.0, 95.0, 120.0) },
    rear  = { offset = vec3(-0.055, 0.06, 0.04),  rot = vec3(265.0, 155.0, 80.0) },
}

-- the pose held while cuffed. To use a custom UK rear stack animation, stream its .ycd
-- (put it in a 'stream' folder) and put its dictionary and clip name in 'rear'
Config.CuffAnim = {
    rear  = { dict = 'mp_arresting', name = 'idle' },
    front = { dict = 'anim@move_m@prisoner_cuffed', name = 'idle' },
}

-- extra buttons for Police > More (8 at most). Each one just runs a command
-- e.g. { id = 'speedgun', label = 'Speed gun', icon = 'gear', command = 'speedgun' },
Config.MoreItems = {
}
