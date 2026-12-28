fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-clothing'
author 'KV'
description 'KV clothing menu: character creator on first spawn + clothing stores (walk up, press E)'
version '1.0.0'

ui_page 'html/index.html'

shared_scripts { 'config.lua', 'skin.lua' }
client_script 'client.lua'
server_script 'server.lua'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
}

dependencies { 'kv-core', 'kv-notify' }
