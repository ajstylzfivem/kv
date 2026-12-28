fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-inventory'
author 'KV'
description 'KV inventory: custom NUI, drag & drop, ground drops, use / give / split'
version '1.0.0'

ui_page 'html/index.html'

shared_scripts { 'config.lua' }
server_scripts { 'server.lua' }
client_scripts { 'client.lua' }

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/images/*.png',
    'html/images/*.webp',
    'html/images/*.jpg',
}

dependencies { 'kv-core', 'kv-notify' }
