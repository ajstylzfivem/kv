# kv-chat

Commands-only chat for the KV framework. Replaces the default `chat` resource.

- **Commands only.** The input opens empty; whatever you type is run as a command (a leading `/` is added if you leave it out). There is no player chat, and GTA's built-in `[ALL]` text chat is disabled.
- Anything a command or resource sends back (results, errors, admin announcements) still shows up. Turn that off with `Config.ShowSystemMessages = false`.
- **Discord prompt.** Every so often (randomised around `Config.Discord.Interval` minutes) a Discord card appears. `/discord` shows it on demand. With the chat open, click the card to copy the invite.
- **Emoji.** Click the smiley next to the input, pick an emoji, and it appears above your head for a few seconds for everyone nearby. Emojis are checked and rate-limited on the server.
- **/me.** `/me sits down` shows white text floating across your torso for nearby players. Length, duration, range and cooldown are in `Config.Me`; the server cleans and rate-limits it.
- Tab completes a command, Up / Down browse your history, Esc closes. `/clear` clears the chat.

## Install

1. Drop `kv-chat` into your resources folder.
2. In `server.cfg`, **replace `ensure chat` with `ensure kv-chat`** (do not start both):
```
ensure kv-chat
ensure spawnmanager
...
```
3. Open `config.lua` and set `Config.Discord.Link` to your invite.

`kv-chat` provides `chat`, so resources that depend on `chat` or call `chat:addMessage` / `chat:addSuggestion` keep working.

## Config

`config.lua`: open key, number of lines and fade time, Discord text / timing, emoji duration, cooldown, range and the emoji list itself (the server only accepts emojis in that list).
