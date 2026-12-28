fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-spawn'
author 'KV'
description 'KV spawn selector: last location + preset spawn points, with a bird\'s-eye map camera'
version '1.0.0'

ui_page 'html/index.html'

shared_script 'config.lua'
client_script 'client.lua'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
}
