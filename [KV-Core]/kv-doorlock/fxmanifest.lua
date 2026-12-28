fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-doorlock'
author 'KV'
description 'KV doorlock: aim a pistol at any door and click to lock it. In-game manager with categories, access by job / key item / citizen ID, works on single, double, sliding and garage doors.'
version '1.0.0'

ui_page 'html/index.html'

shared_scripts {
    'shared/config.lua',
}

client_scripts {
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
}

dependencies { 'oxmysql', 'kv-core' }
