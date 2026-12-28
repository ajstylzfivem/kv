fx_version 'cerulean'
game 'gta5'

author 'Gustavera Mods discord.gg/vR9XebukrG'
description 'San Viera Medical Center'
version '1.0.0'

this_is_a_map "yes"

ui_page 'html/index.html'

files {
    'stream/*',
    'html/index.html',
    'html/style.css',
    'html/script.js'
}

data_file 'DLC_ITYP_REQUEST' 'stream/m25_2_prop_m25_2_interiors.ytyp'

shared_script 'config.lua'
client_script 'client.lua'

dependency '/assetpacks'