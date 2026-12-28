fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'kv-chat'
author 'KV'
description 'KV Chat: commands-only chat, Discord prompts and emoji above players\' heads. Replaces the default chat resource.'
version '1.0.0'

-- Lets other resources that depend on / call exports of "chat" keep working.
-- Do NOT also start the default chat resource.
provide 'chat'

ui_page 'html/index.html'

shared_scripts { 'config.lua' }
client_scripts { 'client.lua' }
server_scripts { 'server.lua' }

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
}
