Config = {}

-- Chat -------------------------------------------------------------------------------
Config.OpenKey = 'T'                 -- default key to open the chat (players can rebind it in GTA's key settings)
Config.MaxHistory = 100              -- messages kept in the scroll-back
Config.VisibleLines = 7              -- lines shown while the chat is closed
Config.FadeAfter = 8                 -- seconds before a message fades out while the chat is closed

-- Only commands can be typed (the input always starts with "/"). Anything a command or a resource
-- sends back to the player (results, errors, admin announcements) is still shown.
-- Set to false if you want nothing at all to appear except the Discord prompt.
Config.ShowSystemMessages = true

-- Discord prompt ---------------------------------------------------------------------
Config.Discord = {
    Enabled   = true,
    Link      = 'discord.gg/yourinvite',   -- <- put your invite here
    Title     = 'Join our Discord',
    Command   = 'discord',                 -- players can also type /discord
    FirstDelay = 2,                        -- minutes after joining before the first prompt
    Interval  = 20,                        -- average minutes between prompts (randomised +/- 30%)
    ShowFor   = 14,                        -- seconds the prompt stays on screen
    Messages  = {
        'Come and join the community, we would love to see you there.',
        'Server updates, support and events are all on our Discord.',
        'Need help? Our staff are on Discord.',
        'Want to apply for a job or whitelist? Head over to our Discord.',
    },
}

-- Emojis above heads -------------------------------------------------------------------
Config.EmojiDuration = 6             -- seconds an emoji stays above the head
Config.EmojiCooldown = 3             -- seconds between emojis per player (checked on the server)
Config.EmojiRadius = 60.0            -- only players within this many metres receive the emoji
Config.EmojiViewDistance = 30.0      -- emojis further away than this are not drawn

-- Add / remove emojis freely. The server only accepts emojis listed here.
Config.Emojis = {
    { name = 'Faces', list = {
        '😀', '😂', '🤣', '😊', '😍', '😎', '😘', '😜',
        '😏', '🙄', '😴', '🤔', '😢', '😭', '😡', '😱',
        '🥳', '🤯', '😅', '😇', '🥺', '😬', '🤢', '😈',
    } },
    { name = 'Hands', list = {
        '👍', '👎', '👋', '👏', '🙌', '🙏', '💪', '✌️',
        '🤝', '👌', '🤞', '🖐️', '☝️', '👉', '👈', '🤙',
    } },
    { name = 'Symbols', list = {
        '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '💔',
        '🔥', '⭐', '💯', '✅', '❌', '❓', '❗', '💤',
        '💰', '🎉', '💀', '👀', '🎵', '💬', '🚫', '⚠️',
    } },
    { name = 'Life', list = {
        '🚔', '🚑', '🚒', '🚗', '🏍️', '🍔', '🍕', '🍺',
        '☕', '🏠', '💼', '📞', '🎮', '⚽', '🌴', '☀️',
    } },
}

-- /me ----------------------------------------------------------------------------------
-- White text that floats across the player's torso, e.g. "/me sits down".
Config.Me = {
    Enabled      = true,
    Command      = 'me',
    Duration     = 7,       -- seconds the text stays up
    Cooldown     = 2,       -- seconds between /me per player (checked on the server)
    Radius       = 50.0,    -- only players within this many metres receive it
    ViewDistance = 25.0,    -- not drawn further away than this
    MaxLength    = 100,     -- characters
    LineLength   = 28,      -- characters per line before wrapping
    Font         = 4,       -- GTA font id (4 = Chalet London, readable)
    Scale        = 0.38,
}
