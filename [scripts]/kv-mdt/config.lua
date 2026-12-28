Config = {}
Config.Key = 'F6' -- also /mdt and the radial menu
Config.RequireDuty = true
Config.Currency = '£'

-- job name = what that service can see
-- criminal = true unlocks person profiles (warrants, charges, markers), the penal code, charging and jailing
-- logo = optional PNG shown at the top of the MDT instead of the title text.
-- Put the file in html/logos/ and use just the file name, e.g. logo = 'police.png'. Leave it out to show the title.
Config.Departments = {
    police    = { title = 'Police',    logo = 'police.png', types = { 'incident', 'warrant', 'bolo' }, criminal = true, dispatch = true },
    ambulance = { title = 'Ambulance', logo = 'ambulance.png', dispatch = true, types = { 'incident' } },
}

-- Dispatch page: live map with a dot for every on duty member of the department (dispatch = true above).
-- map    = image file in html/map/ (e.g. 'map.png') or a full https:// link to a map image. Without one you get a plain grid.
-- bounds = the GTA world coordinates the image covers: left / right edge (x) and bottom / top edge (y).
--          If dots land in the wrong place, tweak these until a known spot (e.g. Legion Square) lines up.
-- refresh = how often positions update, in milliseconds.
Config.Dispatch = {
    map     = 'map.webp',
    bounds  = { minX = -3592.0, maxX = 5388.0, minY = -4214.0, maxY = 7805.0 }, -- matches the bundled map.png
    refresh = 3000,
}

-- Bodycams. Officers switch theirs on with /bodycam. To let a certification watch live feeds, a boss opens
-- Certifications in the MDT and ticks "View live bodycams" on it. Bosses can always watch.
Config.Bodycam = {
    Command = 'bodycam',
    Key = '',            -- optional default keybind for switching your camera on / off
    ShowViewers = true,  -- tell the wearer when someone is watching
}

-- who can be attached to an incident (first one is the default)
Config.Roles = {
    police = {
        { id = 'suspect',  label = 'Suspect' },
        { id = 'officer',  label = 'Officer' },
        { id = 'civilian', label = 'Civilian' },
    },
    ambulance = {
        { id = 'patient',  label = 'Patient' },
        { id = 'officer',  label = 'Medic' },
        { id = 'civilian', label = 'Civilian' },
    },
}

Config.Categories = {
    police    = { 'Assault', 'Theft', 'Robbery', 'Burglary', 'Road traffic', 'Drugs', 'Firearms', 'Public order', 'Kidnap', 'Missing person', 'Warrant arrest', 'Other' },
    ambulance = { 'Road collision', 'Medical', 'Trauma', 'Overdose', 'Other' },
}

-- tags shown on a person's profile (any officer can toggle them)
Config.Markers = { 'Armed', 'Violent', 'Escape risk', 'Mental health', 'Drug user', 'Gang affiliated', 'Known to police', 'Vulnerable', 'Missing' }

-- Jailing and fines from the MDT. Jailing is done by kv-police (exports['kv-police']:Jail).
-- kv-police also caps time at its own Config.MaxMinutes, raise that too if you raise this.
Config.Jail = {
    MaxMinutes   = 60,
    Distance     = 15.0,     -- the suspect must be this close to you
    CollectFines = true,     -- take fines from the suspect's account
    Account      = 'bank',
    CloseWarrants = true,    -- jailing someone closes their open warrants
}

-- Table used to list a person's vehicles on their profile. Set to nil to hide vehicles.
Config.VehiclesTable = 'player_vehicles'

-- starter certifications. Bosses add, delete and award more in the MDT.
-- New ids you add here appear automatically on the next restart (unless a boss deleted them).
-- Used by kv-police: arv = firearms + ARV vehicles, tsg = TSG vehicles, bike = motorbikes, k9 = dog vehicles
Config.Certs = {
    police = {
        driving    = 'Response Driver',
        advdriver  = 'Advanced Driver',
        pursuit    = 'Pursuit & Containment (TPAC)',
        roads      = 'Roads Policing (RPU)',
        bike       = 'Police Motorcyclist',
        taser      = 'Taser',
        arv        = 'Authorised Firearms Officer (ARV)',
        firearmscmd= 'Firearms Commander',
        tsg        = 'Tactical Support Group (TSG)',
        po         = 'Public Order (PSU)',
        negotiator = 'Hostage Negotiator',
        k9         = 'Dog Handler (K9)',
        cid        = 'CID Detective',
        sio        = 'Senior Investigating Officer (SIO)',
        forensics  = 'Forensics / SOCO',
        custody    = 'Custody Officer',
        air        = 'Air Support Observer',
        firstaid   = 'Enhanced First Aid',
        dispatch   = 'Control Room Dispatcher',
        fto        = 'Tutor Constable',
    },
    ambulance = {
        driving     = 'Blue Light Driver',
        paramedic   = 'Advanced Life Support',
        criticalcare= 'Critical Care Paramedic',
        hart        = 'HART (Hazardous Area Response)',
        cycle       = 'Cycle Response',
        dispatch    = 'Control Room Dispatcher',
        fto         = 'Mentor',
    },
}

-- starter penal code, loaded once into the database. Bosses edit it in the MDT (Penal code).
-- { label, category, fine, jail minutes }   0 minutes = fine only
Config.Charges = {
    { 'Speeding',                               'Road traffic', 250,   0 },
    { 'Driving without a licence',              'Road traffic', 400,   0 },
    { 'Failing to stop for police',             'Road traffic', 600,   5 },
    { 'Dangerous driving',                      'Road traffic', 900,  10 },
    { 'Drink or drug driving',                  'Road traffic', 1200, 15 },
    { 'Taking a vehicle without consent',       'Road traffic', 1000, 15 },
    { 'Theft',                                  'Theft', 500,   10 },
    { 'Handling stolen goods',                  'Theft', 900,   15 },
    { 'Burglary',                               'Theft', 1500,  25 },
    { 'Robbery',                                'Theft', 2000,  30 },
    { 'Armed robbery',                          'Theft', 3500,  45 },
    { 'Fraud',                                  'Theft', 1500,  20 },
    { 'Common assault',                         'Violence', 500,   10 },
    { 'Actual bodily harm',                     'Violence', 1200,  20 },
    { 'Grievous bodily harm',                   'Violence', 2500,  40 },
    { 'GBH with intent',                        'Violence', 4000,  55 },
    { 'Threats to kill',                        'Violence', 1500,  25 },
    { 'Kidnapping',                             'Violence', 4000,  50 },
    { 'Attempted murder',                       'Violence', 6000,  60 },
    { 'Murder',                                 'Violence', 8000,  60 },
    { 'Possession of a controlled drug',        'Drugs', 600,   10 },
    { 'Possession with intent to supply',       'Drugs', 2000,  30 },
    { 'Supplying a controlled drug',            'Drugs', 3000,  40 },
    { 'Production of a controlled drug',        'Drugs', 4000,  45 },
    { 'Possession of an offensive weapon',      'Firearms & weapons', 1000, 20 },
    { 'Possession of a firearm',                'Firearms & weapons', 2500, 35 },
    { 'Discharging a firearm',                  'Firearms & weapons', 2500, 35 },
    { 'Possession of a firearm with intent',    'Firearms & weapons', 4000, 50 },
    { 'Public order offence',                   'Public order', 300,   0 },
    { 'Affray',                                 'Public order', 800,  15 },
    { 'Criminal damage',                        'Public order', 600,  10 },
    { 'Harassment',                             'Public order', 500,  10 },
    { 'Obstructing police',                     'Public order', 600,  10 },
    { 'Resisting arrest',                       'Public order', 700,  10 },
    { 'Failing to provide ID',                  'Public order', 200,   0 },
    { 'Wasting police time',                    'Public order', 300,   0 },
    { 'Escaping custody',                       'Other', 1500, 25 },
    { 'Perverting the course of justice',       'Other', 2500, 30 },
    { 'Bribery',                                'Other', 2000, 25 },
    { 'Impersonating a police officer',         'Other', 1500, 20 },
}
