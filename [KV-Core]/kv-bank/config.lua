Config = {}

-- Bank ---------------------------------------------------------------------------------------
Config.Bank = {
    Name     = 'KV Bank',
    Currency = '£',            -- symbol shown in the UI (kv-core's own notifications still say $)
    SortCode = '20-45-17',     -- every account shares this sort code; payments must match it
}

-- Interaction ----------------------------------------------------------------------------------
-- Walk up: the small "!" (kv-notify) shows, Config.Key (E) opens a small box with the prompt text,
-- Enter then opens the bank.
Config.Key = 'E'
Config.InteractRadius = 1.8
Config.PromptText = 'Open bank'
Config.ATMPromptText = 'Use ATM'

-- Branches (full online banking: payments, payees, withdraw, deposit, statements). Use /bankpos to copy a spot.
Config.Blips = { enabled = true, sprite = 108, colour = 2, scale = 0.7, label = 'Bank' }
Config.Branches = {
    { id = 'legion',   label = 'Legion Square',  coords = vec3(149.9, -1040.5, 29.4) },
    { id = 'hawick',   label = 'Hawick Avenue',  coords = vec3(314.2, -278.6, 54.2) },
    { id = 'burton',   label = 'Burton',         coords = vec3(-351.5, -49.5, 49.0) },
    { id = 'rockford', label = 'Rockford Plaza', coords = vec3(-1213.0, -330.8, 37.8) },
    { id = 'greatocean', label = 'Great Ocean Highway', coords = vec3(-2962.6, 482.6, 15.7) },
    { id = 'route68',  label = 'Route 68',       coords = vec3(1175.1, 2706.6, 38.1) },
    { id = 'pacific',  label = 'Pacific Standard', coords = vec3(247.6, 223.9, 106.3) },
    { id = 'paleto',   label = 'Paleto Bay',     coords = vec3(-113.2, 6469.0, 31.6) },
}

-- ATMs: found automatically by prop model when you stand next to one. Withdraw, deposit and statement only.
Config.ATM = {
    Enabled      = true,
    Models       = { 'prop_atm_01', 'prop_atm_02', 'prop_atm_03', 'prop_fleeca_atm' },
    Radius       = 1.5,        -- how close to the prop you need to be
    AllowDeposit = true,
    Scenario     = 'PROP_HUMAN_ATM',   -- animation while using it (false = none)
}

-- Limits (whole amounts only) ---------------------------------------------------------------------
Config.Limits = {
    Min         = 1,
    MaxWithdraw = 25000,      -- per withdrawal at a branch
    ATMWithdraw = 2000,       -- per withdrawal at an ATM
    MaxDeposit  = 100000,
    MaxTransfer = 250000,
}

Config.QuickAmounts   = { 20, 50, 100, 250, 500, 1000 }   -- chips on the cash screen
Config.StatementLimit = 100       -- transactions sent to the UI (newest first)
Config.MaxPayees      = 20
Config.ActionCooldown = 700       -- ms between bank actions per player (server side)
Config.KeepTransactions = 500     -- older rows are deleted per player once this is exceeded
