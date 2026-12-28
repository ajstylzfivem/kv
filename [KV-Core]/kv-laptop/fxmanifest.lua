fx_version 'cerulean'
game 'gta5'
lua54 'yes'
shared_script 'config.lua'
client_script 'client.lua'
server_scripts { '@oxmysql/lib/MySQL.lua', 'bridge.lua', 'gang.lua', 'server.lua', 'darkchat.lua' }
ui_page 'html/index.html'
files { 'html/index.html', 'html/map.webp', 'html/desktop.css', 'html/desktop.js', 'html/games.js', 'html/lock.js', 'html/chat.js', 'html/invite.js' }
dependencies { 'oxmysql' }
