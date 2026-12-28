fx_version 'cerulean'
game 'gta5'
lua54 'yes'

shared_script 'config.lua'
client_scripts { 'client/anims.lua', 'client/main.lua', 'client/dummy.lua', 'client/cuffs.lua', 'client/stations.lua', 'client/radial.lua', 'client/blips.lua', 'client/evidence.lua' }
server_scripts { 'server/bridge.lua', 'server/main.lua', 'server/admin.lua', 'server/evidence.lua' }

ui_page 'html/index.html'
files { 'html/index.html', 'html/style.css', 'html/app.js', 'html/img/*.png' }

dependencies { 'kv-core', 'kv-notify' }
