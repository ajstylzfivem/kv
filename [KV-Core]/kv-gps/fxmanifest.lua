fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-gps'
author 'KV'
description 'KV GPS tracker item: one tracker for everybody: every on-duty police (blue), EMS (green) and fire (red) member shows as a dot on the map while it is switched on.'
version '1.0.0'

shared_scripts { 'config.lua' }
server_scripts { 'server.lua' }
client_scripts { 'client.lua' }

dependencies { 'kv-core' }
-- kv-ambulance is optional: when it is running, the EMS dots follow ITS idea of who is on-duty EMS.
