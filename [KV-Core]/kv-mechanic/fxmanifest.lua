fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-mechanic'
author 'KV'
description 'KV mechanic: multi-shop bays, tills, respray booths and mechanic bags with an in-game admin panel. Mods receipts are paid at the till, respray receipts at the booth, then the spray cans paint the car.'
version '2.1.0'

ui_page 'html/index.html'

shared_scripts {
    'shared/config.lua',
    'shared/colours.lua',
}

client_scripts {
    'client/main.lua',
    'client/boss.lua',
    'client/service.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
    'server/boss.lua',
    'server/service.lua',
}

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/extra.css',
    'html/extra.js',
    'html/boss.css',
    'html/boss.js',
    'html/service.css',
    'html/service.js',
}

dependencies { 'oxmysql', 'kv-core', 'kv-notify', 'kv-inventory' }
