fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-core'
author 'KV'
description 'KV Framework - core (players, jobs, gangs, items, money, commands, callbacks, permissions)'
version '1.0.0'

shared_scripts {
    'config.lua',
    'shared/main.lua',
    'shared/items.lua',
    'shared/jobs.lua',
    'shared/gangs.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/database.lua',
    'server/functions.lua',
    'server/player.lua',
    'server/commands.lua',
    'server/usables.lua',
    'server/events.lua',
}

client_scripts {
    'client/functions.lua',
    'client/events.lua',
    'client/main.lua',
}

dependencies { 'oxmysql', 'spawnmanager' }
