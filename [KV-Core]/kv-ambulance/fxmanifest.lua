fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-ambulance'
author 'KV'
description 'KV ambulance job: hospital beds, CT / MRI scans and the paramedic status check (radial menu: CPR, ECG machine you place on the floor + defibrillator, drugs, wounds, sewing, cleaning, gauze minigames) with an equipment ped.'
version '1.4.0'

shared_scripts { 'config.lua' }

server_scripts { 'server/injuries.lua', 'server/scanners.lua', 'server/treat.lua', 'server/transport.lua', 'server/duty.lua', 'server/death.lua', 'server/main.lua' }

client_scripts { 'client/main.lua', 'client/damage.lua', 'client/scan.lua', 'client/treat.lua', 'client/ecgmachine.lua', 'client/equipment.lua', 'client/pain.lua', 'client/transport.lua', 'client/death.lua', 'client/radial.lua' }

ui_page 'html/index.html'

files {
    'stream/ems_props.ytyp',
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/death.css',
    'html/death.js',
}

-- Custom EMS props (everything in stream/ is streamed automatically; the .ytyp registers the prop names)
data_file 'DLC_ITYP_REQUEST' 'stream/ems_props.ytyp'

dependencies { 'kv-core', 'kv-notify' }
-- kv-radial is optional: it is only needed for the Ambulance section of the radial menu.
