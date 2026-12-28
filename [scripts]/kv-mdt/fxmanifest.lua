fx_version 'cerulean'
game 'gta5'
lua54 'yes'
shared_script 'config.lua'
client_script 'client.lua'
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }
ui_page 'html/index.html'
files { 'html/index.html', 'html/style.css', 'html/app.js', 'html/logos/*.png', 'html/map/*.png', 'html/map/*.jpg', 'html/map/*.jpeg', 'html/map/*.webp' }
dependencies { 'kv-core', 'oxmysql' }
