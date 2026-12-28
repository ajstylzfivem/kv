fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-multicharacter'
author 'KV'
description 'KV character select, creator and cinematic spawn'
version '1.0.0'

ui_page 'html/index.html'

shared_script 'config.lua'
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }
client_script 'client.lua'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
}

dependencies { 'oxmysql', 'spawnmanager', 'kv-core', 'kv-notify' }
