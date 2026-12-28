fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-vangelico'
author 'KV'
description 'KV Vangelico robbery: hack the front panel, smash the cases with a weapon, hack the back doors, drill the safe. Works with the Falon Rockford, Gigz Paleto and Gigz Grapeseed MLOs.'
version '1.0.0'

ui_page 'html/index.html'

shared_script 'config.lua'
client_script 'client.lua'
server_script 'server.lua'

files {
    'html/index.html',
    'html/style.css',
    'html/admin.css',
    'html/script.js',
    'html/admin.js',
}

dependencies { 'kv-core', 'kv-notify' }
