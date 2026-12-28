fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-bank'
author 'KV'
description 'KV Bank: bank branches + ATMs (walk up, "!" then E), UK style online banking UI with payments, withdraw, deposit and statements'
version '1.0.0'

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

dependencies { 'oxmysql', 'kv-core', 'kv-notify' }
