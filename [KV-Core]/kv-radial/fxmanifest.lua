fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-radial'
author 'KV'
description 'KV radial menu: white ring on a transparent background. Other resources add context options (ATM, bank, ...) that only show when they apply.'
version '1.1.1'

ui_page 'html/index.html'

shared_script 'config.lua'
client_script 'client.lua'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
}
