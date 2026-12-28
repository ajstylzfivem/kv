fx_version 'cerulean'
game 'gta5'
lua54 'yes'

-- loaded in this order on both client and server
shared_scripts { 'config/config.lua', 'shared/shared.lua' }
server_script 'server/server.lua'
client_script 'client/client.lua'

-- not loaded as scripts:
--   config/weapons.lua         read and saved by server/server.lua
--   config/weapons.backup.lua  copy made before each save
--   old/                       old copies. Loading them would run things twice
ui_page 'html/index.html'
files { 'html/index.html' }

-- meta files: the ending of the file name decides how it is loaded
files { 'meta/*.meta' }
data_file 'WEAPONINFO_FILE' 'meta/*.weapon.meta'
data_file 'WEAPONCOMPONENTSINFO_FILE' 'meta/*.comp.meta'
data_file 'WEAPON_METADATA_FILE' 'meta/*.arch.meta'
data_file 'WEAPON_ANIMATIONS_FILE' 'meta/*.anim.meta'
