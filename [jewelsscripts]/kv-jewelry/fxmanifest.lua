fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-jewelry'
author 'KV'
description 'KV Jewelry: craft jewelry at the jeweller (30+ min timers), repair it, appraise it for traits, wear it from the radial menu'
version '1.1.0'

ui_page 'html/index.html'

shared_script 'config.lua'
client_script 'client.lua'
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua',
}

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
}

dependencies { 'kv-core', 'kv-notify', 'kv-radial', 'kv-inventory', 'oxmysql' }
