fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-radio'
author 'KV'
description 'KV radio: pma-voice channels (PD / EMS / Shared) from the radial menu, channel up / down keys, a handheld radio screen, a radio list on the right and /rn to set your call sign.'
version '1.0.0'

shared_scripts { 'config.lua' }
server_script 'server.lua'
client_script 'client.lua'

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/*.ogg',
}

-- start order in server.cfg:  ensure pma-voice  >  kv-core  >  kv-notify  >  kv-radial  >  kv-radio
dependencies { 'pma-voice', 'kv-core' }
-- kv-radial is optional: without it you can still use the channel keys and /rn
