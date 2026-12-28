fx_version 'cerulean'
game 'gta5'

name 'kv-loadscreen'
author 'KV'
description 'UKRP loading screen with video, music and logo'
version '1.0.0'

loadscreen 'html/index.html'
loadscreen_cursor 'yes'
-- stays up until kv-multicharacter closes it (it already calls ShutdownLoadingScreenNui)
loadscreen_manual_shutdown 'yes'

files { 'html/*' }
