KV.Commands = { List = {} }

local function reply(src, msg, ntype)
    if src == 0 then print(('[kv-core] %s'):format(msg)) else KV.Functions.Notify(src, msg, ntype or 'info') end
end
KV.Commands.Reply = reply

function KV.Commands.Add(name, help, arguments, argsrequired, callback, permission)
    name = name:lower()
    arguments = arguments or {}
    KV.Commands.List[name] = { name = name, help = help, arguments = arguments, permission = permission or 'user' }

    RegisterCommand(name, function(source, args)
        if permission and permission ~= 'user' and not KV.Functions.HasPermission(source, permission) then
            return reply(source, 'You do not have permission to use this command.', 'error')
        end
        if argsrequired and #args < #arguments then
            return reply(source, ('Missing arguments. Usage: /%s'):format(name), 'error')
        end
        callback(source, args)
    end, false)

    TriggerClientEvent('chat:addSuggestion', -1, '/' .. name, help, arguments)
end

local function num(v) return tonumber((tostring(v):gsub(',', ''))) end

-- Admin: movement -------------------------------------------------------------
KV.Commands.Add('tp', 'Teleport to a player or coords', {
    { name = 'id | x', help = 'Player ID or X coord' }, { name = 'y', help = 'Y coord' }, { name = 'z', help = 'Z coord' },
}, false, function(src, args)
    if #args == 1 then
        local target = tonumber(args[1])
        local ped = target and GetPlayerPed(target)
        if ped and ped ~= 0 then
            local c = GetEntityCoords(ped)
            TriggerClientEvent('KV:Client:TeleportToCoords', src, c.x, c.y, c.z)
        else
            reply(src, 'Player not found.', 'error')
        end
    elseif #args >= 3 and num(args[1]) and num(args[2]) and num(args[3]) then
        TriggerClientEvent('KV:Client:TeleportToCoords', src, num(args[1]) + 0.0, num(args[2]) + 0.0, num(args[3]) + 0.0)
    else
        reply(src, 'Usage: /tp [id] or /tp [x] [y] [z]', 'error')
    end
end, 'admin')

KV.Commands.Add('tpm', 'Teleport to your waypoint', {}, false, function(src)
    TriggerClientEvent('KV:Client:TeleportToWaypoint', src)
end, 'admin')

KV.Commands.Add('bring', 'Bring a player to you', { { name = 'id', help = 'Player ID' } }, true, function(src, args)
    local target = tonumber(args[1])
    if not target or GetPlayerPed(target) == 0 then return reply(src, 'Player not found.', 'error') end
    local c = GetEntityCoords(GetPlayerPed(src))
    TriggerClientEvent('KV:Client:TeleportToCoords', target, c.x, c.y, c.z)
end, 'admin')

-- Admin: vehicles -------------------------------------------------------------
KV.Commands.Add('car', 'Spawn a vehicle', { { name = 'model', help = 'Vehicle model' } }, true, function(src, args)
    TriggerClientEvent('KV:Client:SpawnVehicle', src, args[1])
end, 'admin')

KV.Commands.Add('dv', 'Delete the nearest / current vehicle', {}, false, function(src)
    TriggerClientEvent('KV:Client:DeleteVehicle', src)
end, 'admin')

-- Admin: economy / jobs -------------------------------------------------------
KV.Commands.Add('givemoney', 'Give money to a player', {
    { name = 'id', help = 'Player ID' }, { name = 'type', help = 'cash | bank | crypto' }, { name = 'amount', help = 'Amount' },
}, true, function(src, args)
    local Player = KV.Functions.GetPlayer(tonumber(args[1]))
    if not Player then return reply(src, 'Player not online.', 'error') end
    if Player.Functions.AddMoney(args[2], num(args[3]), 'command-givemoney') then
        reply(src, ('Gave $%s %s.'):format(KV.Shared.CommaValue(num(args[3])), args[2]), 'success')
    else
        reply(src, 'Invalid money type or amount.', 'error')
    end
end, 'admin')

KV.Commands.Add('setmoney', 'Set a player\'s money', {
    { name = 'id', help = 'Player ID' }, { name = 'type', help = 'cash | bank | crypto' }, { name = 'amount', help = 'Amount' },
}, true, function(src, args)
    local Player = KV.Functions.GetPlayer(tonumber(args[1]))
    if not Player then return reply(src, 'Player not online.', 'error') end
    if Player.Functions.SetMoney(args[2], num(args[3]), 'command-setmoney') then
        reply(src, 'Money updated.', 'success')
    else
        reply(src, 'Invalid money type or amount.', 'error')
    end
end, 'admin')

KV.Commands.Add('setjob', 'Set a player\'s job', {
    { name = 'id', help = 'Player ID' }, { name = 'job', help = 'Job name' }, { name = 'grade', help = 'Grade' },
}, true, function(src, args)
    local Player = KV.Functions.GetPlayer(tonumber(args[1]))
    if not Player then return reply(src, 'Player not online.', 'error') end
    if Player.Functions.SetJob(args[2], args[3] or 0) then
        reply(src, 'Job updated.', 'success')
        KV.Functions.Notify(Player.PlayerData.source, ('Your job is now %s.'):format(Player.PlayerData.job.label), 'info')
    else
        reply(src, 'Job or grade does not exist.', 'error')
    end
end, 'admin')

KV.Commands.Add('setgang', 'Set a player\'s gang', {
    { name = 'id', help = 'Player ID' }, { name = 'gang', help = 'Gang name' }, { name = 'grade', help = 'Grade' },
}, true, function(src, args)
    local Player = KV.Functions.GetPlayer(tonumber(args[1]))
    if not Player then return reply(src, 'Player not online.', 'error') end
    if Player.Functions.SetGang(args[2], args[3] or 0) then
        reply(src, 'Gang updated.', 'success')
    else
        reply(src, 'Gang or grade does not exist.', 'error')
    end
end, 'admin')

KV.Commands.Add('giveitem', 'Give an item to a player', {
    { name = 'id', help = 'Player ID' }, { name = 'item', help = 'Item name' }, { name = 'amount', help = 'Amount' },
}, true, function(src, args)
    local Player = KV.Functions.GetPlayer(tonumber(args[1]))
    if not Player then return reply(src, 'Player not online.', 'error') end
    if Player.Functions.AddItem(args[2], tonumber(args[3]) or 1) then
        reply(src, 'Item given.', 'success')
    else
        reply(src, 'Could not add item (unknown item, no space or too heavy).', 'error')
    end
end, 'admin')

KV.Commands.Add('clearinv', 'Clear a player\'s inventory', { { name = 'id', help = 'Player ID (blank = you)' } }, false, function(src, args)
    local Player = KV.Functions.GetPlayer(tonumber(args[1]) or src)
    if not Player then return reply(src, 'Player not online.', 'error') end
    Player.Functions.ClearInventory()
    reply(src, 'Inventory cleared.', 'success')
end, 'admin')

-- Moderation ------------------------------------------------------------------
KV.Commands.Add('kick', 'Kick a player', {
    { name = 'id', help = 'Player ID' }, { name = 'reason', help = 'Reason' },
}, true, function(src, args)
    local target = tonumber(args[1])
    if not target or GetPlayerName(target) == nil then return reply(src, 'Player not found.', 'error') end
    table.remove(args, 1)
    KV.Functions.Kick(target, 'You were kicked: ' .. table.concat(args, ' '))
end, 'mod')

KV.Commands.Add('ban', 'Ban a player', {
    { name = 'id', help = 'Player ID' }, { name = 'hours', help = 'Hours (0 = permanent)' }, { name = 'reason', help = 'Reason' },
}, true, function(src, args)
    local target = tonumber(args[1])
    if not target or GetPlayerName(target) == nil then return reply(src, 'Player not found.', 'error') end
    local hours = tonumber(args[2]) or 0
    local expire = hours > 0 and (os.time() + hours * 3600) or 2147483647
    table.remove(args, 1); table.remove(args, 1)
    local reason = #args > 0 and table.concat(args, ' ') or 'No reason given'
    MySQL.insert('INSERT INTO bans (name, license, discord, ip, reason, expire, bannedby) VALUES (?, ?, ?, ?, ?, ?, ?)', {
        GetPlayerName(target),
        KV.Functions.GetIdentifier(target, 'license') or '',
        KV.Functions.GetIdentifier(target, 'discord') or '',
        KV.Functions.GetIdentifier(target, 'ip') or '',
        reason, expire, src == 0 and 'console' or GetPlayerName(src),
    })
    KV.Functions.Kick(target, 'You were banned: ' .. reason)
    reply(src, 'Player banned.', 'success')
end, 'admin')

-- Everyone --------------------------------------------------------------------
KV.Commands.Add('cash', 'Check your cash', {}, false, function(src)
    local Player = KV.Functions.GetPlayer(src)
    if Player then reply(src, ('Cash: $%s'):format(KV.Shared.CommaValue(Player.PlayerData.money.cash)), 'info') end
end)

KV.Commands.Add('bank', 'Check your bank balance', {}, false, function(src)
    local Player = KV.Functions.GetPlayer(src)
    if Player then reply(src, ('Bank: $%s'):format(KV.Shared.CommaValue(Player.PlayerData.money.bank)), 'info') end
end)

KV.Commands.Add('job', 'Check your job', {}, false, function(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local j = Player.PlayerData.job
    reply(src, ('%s - %s (%s)'):format(j.label, j.grade.name, j.onduty and 'on duty' or 'off duty'), 'info')
end)

KV.Commands.Add('gang', 'Check your gang', {}, false, function(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local g = Player.PlayerData.gang
    reply(src, ('%s - %s'):format(g.label, g.grade.name), 'info')
end)

KV.Commands.Add('duty', 'Toggle your job duty', {}, false, function(src)
    local Player = KV.Functions.GetPlayer(src)
    if not Player then return end
    local on = not Player.PlayerData.job.onduty
    Player.Functions.SetJobDuty(on)
    reply(src, on and 'You are now on duty.' or 'You are now off duty.', on and 'success' or 'warning')
end)

KV.Commands.Add('ooc', 'Out of character chat', { { name = 'message', help = 'Message' } }, true, function(src, args)
    TriggerClientEvent('chat:addMessage', -1, {
        color = { 160, 160, 160 }, multiline = true,
        args = { 'OOC | ' .. GetPlayerName(src), table.concat(args, ' ') },
    })
end)
