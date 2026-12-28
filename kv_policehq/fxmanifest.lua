fx_version 'cerulean'
game 'gta5'

this_is_a_map 'yes'

data_file 'DLC_ITYP_REQUEST' 'stream/kv_policehq.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_furniture.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_armoury.ytyp'

data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props01.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props02.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props03.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props04.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props05.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props06.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props07.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props08.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props09.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props10.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props11.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props12.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props13.ytyp'
data_file 'DLC_ITYP_REQUEST' 'stream/kv_hq_props14.ytyp'

client_script 'client.lua'
client_script 'lights.lua'
server_script 'server.lua'

shared_script 'config.lua'
client_script 'props_client.lua'
server_script 'props_server.lua'

ui_page 'html/index.html'
files { 'html/index.html', 'html/mlo_props.txt', 'html/gta_props.txt', 'textures/*.png' }

client_script 'walls_client.lua'
server_script 'walls_server.lua'
