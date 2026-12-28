fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-sling'
author 'KV'
description 'KV weapon slings - shows weapons from your kv-inventory on your body, with an admin position editor'
version '1.8.1'

shared_scripts { 'config.lua' }
client_scripts { 'client.lua', 'wire.lua' }
server_scripts { 'server.lua' }

dependencies { 'kv-core', 'kv-inventory' }
