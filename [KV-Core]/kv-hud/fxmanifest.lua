fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-hud'
author 'KV'
description 'KV HUD: health, shield, food, water and pma-voice level. /hud opens an editor (move, resize, colours, minimap shape)'
version '1.0.0'

ui_page 'html/index.html'

shared_scripts { 'config.lua' }
client_scripts { 'client.lua' }

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
}

dependencies { 'kv-core' }
