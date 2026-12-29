fx_version 'cerulean'
game 'gta5'

this_is_a_map 'yes'

data_file 'DLC_ITYP_REQUEST' 'stream/kv_policehq.ytyp'

data_file 'DLC_ITYP_REQUEST' 'stream/kv_props.ytyp'

client_scripts { 'client.lua', 'props_client.lua' }
server_scripts { 'server.lua', 'props_server.lua' }

ui_page 'html/index.html'
files { 'html/index.html', 'html/props.txt', 'html/kvprops.txt', 'html/img/*.png' }
