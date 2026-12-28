local KV = exports['kv-core']:GetCoreObject()

local sessions = {}      -- [source] = { mode = 'branch' | 'atm', label = '...' }
local lastAction = {}    -- [source] = GetGameTimer()

-- ---------------------------------------------------------------------------------------------
-- Database
-- ---------------------------------------------------------------------------------------------
CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_bank_transactions` (
            `id` int(11) NOT NULL AUTO_INCREMENT,
            `citizenid` varchar(50) NOT NULL,
            `type` varchar(20) NOT NULL,
            `amount` bigint(20) NOT NULL,
            `balance` bigint(20) NOT NULL,
            `description` varchar(120) NOT NULL,
            `reference` varchar(60) DEFAULT NULL,
            `created` int(11) NOT NULL,
            PRIMARY KEY (`id`),
            KEY `citizenid` (`citizenid`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kv_bank_payees` (
            `id` int(11) NOT NULL AUTO_INCREMENT,
            `citizenid` varchar(50) NOT NULL,
            `name` varchar(40) NOT NULL,
            `account` varchar(30) NOT NULL,
            PRIMARY KEY (`id`),
            KEY `citizenid` (`citizenid`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    print('^2[kv-bank]^7 database ready')
end)

-- ---------------------------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------------------------
local function clean(value, max)
    value = tostring(value or ''):gsub('%c', ' '):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')
    return value:sub(1, max or 40)
end

local function toAmount(value)
    local n = tonumber(value)
    if not n or n ~= n or n ~= math.floor(n) then return nil, 'Enter a whole amount.' end
    if n < Config.Limits.Min then return nil, 'Enter an amount of at least ' .. Config.Bank.Currency .. Config.Limits.Min .. '.' end
    return math.floor(n)
end

local function normAccount(value)
    return (tostring(value or ''):upper():gsub('[^A-Z0-9]', ''))
end

local function sortDigits(value)
    return (tostring(value or ''):gsub('%D', ''))
end

local function throttled(src)
    local now = GetGameTimer()
    if lastAction[src] and now - lastAction[src] < Config.ActionCooldown then return true end
    lastAction[src] = now
    return false
end

local function fmt(n)
    return Config.Bank.Currency .. KV.Shared.CommaValue(n)
end

local function holderName(ci)
    return ('%s %s'):format(ci.firstname or '', ci.lastname or '')
end

local function shortName(ci)
    return ((ci.firstname or ''):sub(1, 1) .. ' ' .. (ci.lastname or '')):upper()
end

-- Every character gets an account number when they are created; make sure old ones have one too.
local function ensureAccount(Player)
    local ci = Player.PlayerData.charinfo
    if not ci.account or ci.account == '' then
        ci.account = 'KV0' .. math.random(1, 9) .. 'KV' .. KV.Shared.RandomInt(8)
        Player.Functions.SetPlayerData('charinfo', ci)
    end
    return ci.account
end

local function record(citizenid, ttype, amount, balance, description, reference)
    MySQL.insert.await(
        'INSERT INTO kv_bank_transactions (citizenid, type, amount, balance, description, reference, created) VALUES (?, ?, ?, ?, ?, ?, ?)',
        { citizenid, ttype, amount, balance, description, reference, os.time() })
end

local function recordAsync(citizenid, ttype, amount, balance, description, reference)
    MySQL.insert(
        'INSERT INTO kv_bank_transactions (citizenid, type, amount, balance, description, reference, created) VALUES (?, ?, ?, ?, ?, ?, ?)',
        { citizenid, ttype, amount, balance, description, reference, os.time() })
end

local function trimHistory(citizenid)
    local keep = Config.KeepTransactions or 500
    local cutoff = MySQL.scalar.await(
        'SELECT id FROM kv_bank_transactions WHERE citizenid = ? ORDER BY id DESC LIMIT 1 OFFSET ?', { citizenid, keep })
    if cutoff then
        MySQL.query('DELETE FROM kv_bank_transactions WHERE citizenid = ? AND id <= ?', { citizenid, cutoff })
    end
end

local function snapshot(Player)
    local pd = Player.PlayerData
    local ci = pd.charinfo
    local account = ensureAccount(Player)

    local transactions = MySQL.query.await(
        'SELECT id, type, amount, balance, description, reference, created FROM kv_bank_transactions WHERE citizenid = ? ORDER BY id DESC LIMIT ?',
        { pd.citizenid, Config.StatementLimit }) or {}
    local payees = MySQL.query.await(
        'SELECT id, name, account FROM kv_bank_payees WHERE citizenid = ? ORDER BY name', { pd.citizenid }) or {}

    return {
        name = holderName(ci),
        first = ci.firstname or '',
        account = account,
        sortCode = Config.Bank.SortCode,
        balance = pd.money.bank or 0,
        cash = pd.money.cash or 0,
        transactions = transactions,
        payees = payees,
    }
end

-- Finds an account by its number. Online players first, then the database.
local function findAccount(account)
    account = normAccount(account)
    if account == '' or #account > 20 then return nil end

    for src, P in pairs(KV.Players) do
        local ci = P.PlayerData.charinfo
        if ci and ci.account == account then
            return { citizenid = P.PlayerData.citizenid, ci = ci, source = src, player = P }
        end
    end

    local row = MySQL.single.await(
        'SELECT citizenid, charinfo FROM players WHERE charinfo LIKE ? LIMIT 1',
        { '%"account":"' .. account .. '"%' })
    if row then
        local ci = json.decode(row.charinfo or '{}') or {}
        if ci.account == account then
            return { citizenid = row.citizenid, ci = ci }
        end
    end
    return nil
end

-- Confirmation of payee: how well does the typed name match the account holder?
local function letters(s) return (tostring(s or ''):upper():gsub('[^A-Z ]', ''):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')) end
local function matchName(typed, ci)
    typed = letters(typed)
    local first, last = letters(ci.firstname), letters(ci.lastname)
    if typed == '' then return 'none' end
    if typed == first .. ' ' .. last or typed == first:sub(1, 1) .. ' ' .. last or typed == last .. ' ' .. first then
        return 'full'
    end
    if last ~= '' and (typed:find(last, 1, true) or typed == first) then return 'partial' end
    return 'none'
end

local function sessionFor(src)
    return sessions[src]
end

-- Distance check for branches (ATM props are not known to the server, so those are not checked).
local function nearBranch(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return nil end
    local pos = GetEntityCoords(ped)
    for _, b in ipairs(Config.Branches) do
        if #(pos - b.coords) <= Config.InteractRadius + 6.0 then return b end
    end
    return nil
end

local function fail(cb, message) cb({ ok = false, error = message }) end

-- ---------------------------------------------------------------------------------------------
-- Callbacks
-- ---------------------------------------------------------------------------------------------
KV.Functions.CreateCallback('kv-bank:open', function(src, cb, mode)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return fail(cb, 'Your account is not ready yet.') end

    mode = mode == 'atm' and 'atm' or 'branch'
    local label
    if mode == 'atm' then
        if not Config.ATM.Enabled then return fail(cb, 'This ATM is out of service.') end
        label = 'ATM'
    else
        local branch = nearBranch(src)
        if not branch then return fail(cb, 'You are not at a bank.') end
        label = branch.label
    end

    sessions[src] = { mode = mode, label = label }
    cb({ ok = true, mode = mode, data = snapshot(Player) })
end)

-- Collect the waiting paycheck (branches only). Chosen from the small box: "Open bank" / "Collect paycheck".
KV.Functions.CreateCallback('kv-bank:collectPaycheck', function(src, cb)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return fail(cb, 'Your account is not ready yet.') end
    if not nearBranch(src) then return fail(cb, 'You are not at a bank.') end
    if throttled(src) then return fail(cb, 'Please wait a moment.') end

    local waiting = math.floor(tonumber(Player.PlayerData.metadata.paycheck) or 0)
    if waiting <= 0 then return cb({ ok = false, none = true, error = 'You have no paycheck to collect.' }) end

    Player.Functions.SetMetaData('paycheck', 0)                   -- clear first so it can never be collected twice
    Player.Functions.AddMoney('bank', waiting, 'kv-bank:paycheck')
    record(Player.PlayerData.citizenid, 'credit', waiting, Player.PlayerData.money.bank, 'Salary', 'Wages')
    trimHistory(Player.PlayerData.citizenid)
    cb({ ok = true, amount = waiting, message = ('Paycheck collected: %s paid into your account.'):format(fmt(waiting)) })
end)

RegisterNetEvent('kv-bank:server:close', function()
    sessions[source] = nil
end)

KV.Functions.CreateCallback('kv-bank:refresh', function(src, cb)
    local Player = KV.Functions.GetPlayer(src)
    local s = sessionFor(src)
    if not Player or not s then return fail(cb, 'Session expired.') end
    cb({ ok = true, data = snapshot(Player) })
end)

KV.Functions.CreateCallback('kv-bank:withdraw', function(src, cb, d)
    local Player = KV.Functions.GetPlayer(src)
    local s = sessionFor(src)
    if not Player or not s then return fail(cb, 'Session expired.') end
    if throttled(src) then return fail(cb, 'Please wait a moment.') end

    local amount, err = toAmount(type(d) == 'table' and d.amount)
    if not amount then return fail(cb, err) end

    local max = s.mode == 'atm' and Config.Limits.ATMWithdraw or Config.Limits.MaxWithdraw
    if amount > max then return fail(cb, ('The most you can withdraw here is %s.'):format(fmt(max))) end

    local bank = Player.PlayerData.money.bank or 0
    if bank < amount then return fail(cb, 'You do not have enough money in your account.') end

    if not Player.Functions.RemoveMoney('bank', amount, 'kv-bank:withdraw') then
        return fail(cb, 'The withdrawal could not be completed.')
    end
    Player.Functions.AddMoney('cash', amount, 'kv-bank:withdraw')

    record(Player.PlayerData.citizenid, 'withdrawal', -amount, Player.PlayerData.money.bank,
        'Cash withdrawal', s.label)
    trimHistory(Player.PlayerData.citizenid)
    cb({ ok = true, message = ('%s withdrawn. Please take your cash.'):format(fmt(amount)), data = snapshot(Player) })
end)

KV.Functions.CreateCallback('kv-bank:deposit', function(src, cb, d)
    local Player = KV.Functions.GetPlayer(src)
    local s = sessionFor(src)
    if not Player or not s then return fail(cb, 'Session expired.') end
    if s.mode == 'atm' and not Config.ATM.AllowDeposit then return fail(cb, 'This ATM does not accept deposits.') end
    if throttled(src) then return fail(cb, 'Please wait a moment.') end

    local amount, err = toAmount(type(d) == 'table' and d.amount)
    if not amount then return fail(cb, err) end
    if amount > Config.Limits.MaxDeposit then
        return fail(cb, ('The most you can deposit at once is %s.'):format(fmt(Config.Limits.MaxDeposit)))
    end

    local cash = Player.PlayerData.money.cash or 0
    if cash < amount then return fail(cb, 'You do not have that much cash on you.') end

    if not Player.Functions.RemoveMoney('cash', amount, 'kv-bank:deposit') then
        return fail(cb, 'The deposit could not be completed.')
    end
    Player.Functions.AddMoney('bank', amount, 'kv-bank:deposit')

    record(Player.PlayerData.citizenid, 'deposit', amount, Player.PlayerData.money.bank,
        'Cash deposit', s.label)
    trimHistory(Player.PlayerData.citizenid)
    cb({ ok = true, message = ('%s paid into your account.'):format(fmt(amount)), data = snapshot(Player) })
end)

KV.Functions.CreateCallback('kv-bank:lookup', function(src, cb, d)
    local Player = KV.Functions.GetPlayer(src)
    local s = sessionFor(src)
    if not Player or not s or s.mode ~= 'branch' then return fail(cb, 'Session expired.') end
    if type(d) ~= 'table' then return fail(cb, 'Invalid details.') end

    if sortDigits(d.sortCode) ~= sortDigits(Config.Bank.SortCode) then
        return fail(cb, 'We do not recognise that sort code.')
    end
    local target = findAccount(d.account)
    if not target then return fail(cb, 'We could not find an account with those details.') end
    if target.citizenid == Player.PlayerData.citizenid then
        return fail(cb, 'That is your own account.')
    end
    cb({ ok = true, match = matchName(d.name, target.ci) })
end)

KV.Functions.CreateCallback('kv-bank:transfer', function(src, cb, d)
    local Player = KV.Functions.GetPlayer(src)
    local s = sessionFor(src)
    if not Player or not s then return fail(cb, 'Session expired.') end
    if s.mode ~= 'branch' then return fail(cb, 'Payments can only be made inside a branch.') end
    if type(d) ~= 'table' then return fail(cb, 'Invalid payment details.') end
    if throttled(src) then return fail(cb, 'Please wait a moment.') end

    local amount, err = toAmount(d.amount)
    if not amount then return fail(cb, err) end
    if amount > Config.Limits.MaxTransfer then
        return fail(cb, ('The most you can send in one payment is %s.'):format(fmt(Config.Limits.MaxTransfer)))
    end
    if sortDigits(d.sortCode) ~= sortDigits(Config.Bank.SortCode) then
        return fail(cb, 'We do not recognise that sort code.')
    end

    local target = findAccount(d.account)
    if not target then return fail(cb, 'We could not find an account with those details.') end
    local me = Player.PlayerData
    if target.citizenid == me.citizenid then return fail(cb, 'You cannot pay your own account.') end

    local bank = me.money.bank or 0
    if bank < amount then return fail(cb, 'You do not have enough money in your account.') end

    local reference = clean(d.reference, 18)
    local payeeName = clean(d.name, 24)
    local myName = shortName(me.charinfo)
    local theirName = shortName(target.ci)

    if not Player.Functions.RemoveMoney('bank', amount, 'kv-bank:transfer-out') then
        return fail(cb, 'The payment could not be completed.')
    end

    -- credit the recipient: live player object if they are online, otherwise straight in the database
    local theirBalance
    if target.player then
        target.player.Functions.AddMoney('bank', amount, 'kv-bank:transfer-in')
        theirBalance = target.player.PlayerData.money.bank
    else
        local changed = MySQL.update.await(
            "UPDATE players SET money = JSON_SET(money, '$.bank', COALESCE(JSON_EXTRACT(money, '$.bank'), 0) + ?) WHERE citizenid = ?",
            { amount, target.citizenid })
        if not changed or changed < 1 then
            Player.Functions.AddMoney('bank', amount, 'kv-bank:transfer-refund')
            return fail(cb, 'The payment could not be completed. You have not been charged.')
        end
        theirBalance = tonumber(MySQL.scalar.await(
            "SELECT JSON_EXTRACT(money, '$.bank') FROM players WHERE citizenid = ?", { target.citizenid })) or 0
    end

    record(me.citizenid, 'transfer_out', -amount, me.money.bank, 'Payment to ' .. theirName, reference ~= '' and reference or nil)
    record(target.citizenid, 'transfer_in', amount, theirBalance, 'Payment from ' .. myName, reference ~= '' and reference or nil)
    trimHistory(me.citizenid)
    trimHistory(target.citizenid)

    if target.source then
        KV.Functions.Notify(target.source,
            ('You received %s from %s%s.'):format(fmt(amount), myName, reference ~= '' and (' (' .. reference .. ')') or ''),
            'success', 7000)
    end

    -- optionally remember the payee
    if d.save and payeeName ~= '' then
        local acct = target.ci.account
        local exists = MySQL.scalar.await(
            'SELECT 1 FROM kv_bank_payees WHERE citizenid = ? AND account = ?', { me.citizenid, acct })
        local count = MySQL.scalar.await('SELECT COUNT(*) FROM kv_bank_payees WHERE citizenid = ?', { me.citizenid }) or 0
        if not exists and count < Config.MaxPayees then
            MySQL.insert.await('INSERT INTO kv_bank_payees (citizenid, name, account) VALUES (?, ?, ?)',
                { me.citizenid, payeeName, acct })
        end
    end

    TriggerEvent('kv-bank:server:transfer', src, target.source, amount, reference)
    cb({
        ok = true,
        message = ('%s sent to %s.'):format(fmt(amount), payeeName ~= '' and payeeName or theirName),
        data = snapshot(Player),
    })
end)

KV.Functions.CreateCallback('kv-bank:addPayee', function(src, cb, d)
    local Player = KV.Functions.GetPlayer(src)
    local s = sessionFor(src)
    if not Player or not s or s.mode ~= 'branch' then return fail(cb, 'Session expired.') end
    if type(d) ~= 'table' then return fail(cb, 'Invalid details.') end
    if throttled(src) then return fail(cb, 'Please wait a moment.') end

    local name = clean(d.name, 24)
    if name == '' then return fail(cb, 'Enter a name for this payee.') end
    if sortDigits(d.sortCode) ~= sortDigits(Config.Bank.SortCode) then
        return fail(cb, 'We do not recognise that sort code.')
    end
    local target = findAccount(d.account)
    if not target then return fail(cb, 'We could not find an account with those details.') end
    local me = Player.PlayerData
    if target.citizenid == me.citizenid then return fail(cb, 'That is your own account.') end

    local count = MySQL.scalar.await('SELECT COUNT(*) FROM kv_bank_payees WHERE citizenid = ?', { me.citizenid }) or 0
    if count >= Config.MaxPayees then return fail(cb, ('You can save up to %d payees.'):format(Config.MaxPayees)) end
    if MySQL.scalar.await('SELECT 1 FROM kv_bank_payees WHERE citizenid = ? AND account = ?', { me.citizenid, target.ci.account }) then
        return fail(cb, 'You already have this payee saved.')
    end

    MySQL.insert.await('INSERT INTO kv_bank_payees (citizenid, name, account) VALUES (?, ?, ?)',
        { me.citizenid, name, target.ci.account })
    cb({ ok = true, message = name .. ' was added to your payees.', data = snapshot(Player) })
end)

KV.Functions.CreateCallback('kv-bank:removePayee', function(src, cb, d)
    local Player = KV.Functions.GetPlayer(src)
    local s = sessionFor(src)
    if not Player or not s or s.mode ~= 'branch' then return fail(cb, 'Session expired.') end
    local id = type(d) == 'table' and tonumber(d.id)
    if not id then return fail(cb, 'Invalid payee.') end

    MySQL.update.await('DELETE FROM kv_bank_payees WHERE id = ? AND citizenid = ?', { id, Player.PlayerData.citizenid })
    cb({ ok = true, message = 'Payee removed.', data = snapshot(Player) })
end)

-- ---------------------------------------------------------------------------------------------
-- Statement lines for money that moves through the bank from other resources (salary, admin, ...)
-- ---------------------------------------------------------------------------------------------
AddEventHandler('KV:Server:OnMoneyChange', function(src, moneytype, amount, action, reason)
    if moneytype ~= 'bank' then return end
    reason = tostring(reason or '')
    if reason:sub(1, 8) == 'kv-bank:' then return end

    local Player = KV.Functions.GetPlayer(src)
    amount = tonumber(amount) or 0
    if not Player or amount <= 0 then return end

    local credit = action == 'add'
    local description, ref
    if reason == 'paycheck' then
        description, ref = 'Salary', 'Wages'
    elseif reason:sub(1, 8) == 'command-' then
        description, ref = credit and 'Bank credit' or 'Bank debit', 'Adjustment'
    else
        description = credit and 'Bank credit' or 'Bank debit'
        ref = clean(reason, 18)
        if ref == '' or ref == 'unknown' then ref = nil end
    end

    recordAsync(Player.PlayerData.citizenid, credit and 'credit' or 'debit', credit and amount or -amount,
        Player.PlayerData.money.bank or 0, description, ref)
end)

AddEventHandler('playerDropped', function()
    sessions[source] = nil
    lastAction[source] = nil
end)
