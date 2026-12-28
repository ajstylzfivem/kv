KV.Player = {}

local function decode(value, default)
    if type(value) ~= 'string' then return default end
    local ok, result = pcall(json.decode, value)
    if ok and result ~= nil then return result end
    return default
end

local function BuildJob(name, level)
    local job = KV.Shared.Jobs[name]
    if not job then return nil end
    local grade = job.grades[tostring(level)]
    if not grade then return nil end
    return {
        name = name, label = job.label, type = job.type or 'none',
        onduty = job.defaultDuty, payment = grade.payment or 30,
        isboss = grade.isboss or false,
        grade = { name = grade.name, level = tonumber(level) },
    }
end

local function BuildGang(name, level)
    local gang = KV.Shared.Gangs[name]
    if not gang then return nil end
    local grade = gang.grades[tostring(level)]
    if not grade then return nil end
    return {
        name = name, label = gang.label, isboss = grade.isboss or false,
        grade = { name = grade.name, level = tonumber(level) },
    }
end

local function persist(pd, pos)
    return MySQL.insert.await([[
        INSERT INTO players (citizenid, cid, license, name, money, charinfo, job, gang, position, metadata, inventory)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE
            name = VALUES(name), money = VALUES(money), charinfo = VALUES(charinfo), job = VALUES(job),
            gang = VALUES(gang), position = VALUES(position), metadata = VALUES(metadata), inventory = VALUES(inventory)
    ]], {
        pd.citizenid, pd.cid, pd.license, pd.name or 'unknown',
        json.encode(pd.money), json.encode(pd.charinfo), json.encode(pd.job), json.encode(pd.gang),
        json.encode(pos), json.encode(pd.metadata), json.encode(pd.items),
    })
end

-- Login / creation ------------------------------------------------------------
function KV.Player.Login(source, citizenid, newData)
    if not source or source == '' then return false end
    if citizenid then
        local row = MySQL.single.await('SELECT * FROM players WHERE citizenid = ?', { citizenid })
        if not row then return false end
        return KV.Player.CheckPlayerData(source, {
            citizenid = row.citizenid, cid = row.cid, license = row.license, name = row.name,
            money = decode(row.money, {}), charinfo = decode(row.charinfo, {}),
            job = decode(row.job, nil), gang = decode(row.gang, nil),
            position = decode(row.position, nil), metadata = decode(row.metadata, {}),
            items = decode(row.inventory, {}),
        })
    end
    return KV.Player.CheckPlayerData(source, newData)
end

function KV.Player.CheckPlayerData(source, pd)
    pd = pd or {}
    local offline = true
    if source then
        pd.source = source
        pd.license = pd.license or KV.Functions.GetIdentifier(source, 'license')
        pd.name = GetPlayerName(source)
        offline = false
    end

    pd.citizenid = pd.citizenid or KV.Player.GenerateCitizenId()
    pd.cid = pd.cid or 1

    pd.money = pd.money or {}
    for moneytype, start in pairs(Config.Money.Types) do
        pd.money[moneytype] = pd.money[moneytype] or start
    end

    pd.charinfo = pd.charinfo or {}
    local ci = pd.charinfo
    ci.firstname = ci.firstname or 'Firstname'
    ci.lastname = ci.lastname or 'Lastname'
    ci.birthdate = ci.birthdate or '1990-01-01'
    ci.gender = ci.gender or 0
    ci.nationality = ci.nationality or 'USA'
    ci.phone = ci.phone or ('555' .. KV.Shared.RandomInt(7))
    ci.account = ci.account or ('KV0' .. math.random(1, 9) .. 'KV' .. KV.Shared.RandomInt(8))

    pd.metadata = pd.metadata or {}
    local md = pd.metadata
    md.hunger = md.hunger or 100
    md.thirst = md.thirst or 100
    md.stress = md.stress or 0
    md.armor = md.armor or 0
    md.isdead = md.isdead or false
    md.inlaststand = md.inlaststand or false
    md.ishandcuffed = md.ishandcuffed or false
    md.injail = md.injail or 0
    md.bloodtype = md.bloodtype or Config.Player.Bloodtypes[math.random(1, #Config.Player.Bloodtypes)]
    md.fingerprint = md.fingerprint or (KV.Shared.RandomStr(2) .. KV.Shared.RandomInt(3) .. KV.Shared.RandomStr(1) .. KV.Shared.RandomInt(2) .. KV.Shared.RandomStr(3) .. KV.Shared.RandomInt(4))
    md.walletid = md.walletid or ('KV-' .. math.random(11111111, 99999999))
    md.callsign = md.callsign or 'NO CALLSIGN'

    -- job (falls back to default if the job/grade no longer exists)
    local jname = pd.job and pd.job.name or Config.DefaultJob
    local jlevel = pd.job and pd.job.grade and pd.job.grade.level or 0
    local job = BuildJob(jname, jlevel) or BuildJob(Config.DefaultJob, 0)
    if pd.job and pd.job.onduty ~= nil and job.name == pd.job.name then job.onduty = pd.job.onduty end
    pd.job = job

    local gname = pd.gang and pd.gang.name or Config.DefaultGang
    local glevel = pd.gang and pd.gang.grade and pd.gang.grade.level or 0
    pd.gang = BuildGang(gname, glevel) or BuildGang(Config.DefaultGang, 0)

    pd.position = pd.position or Config.DefaultSpawn
    pd.items = pd.items or {}

    -- Saved items remember `unique` from when they were made. Bring it up to date with the item list and join separate stacks of the
    -- same stackable item (e.g. scrap metal that was unique before) into ONE stack. Pieces that carry their own info stay apart.
    do
        local merged, firstOf = {}, {}
        for _, it in ipairs(pd.items) do
            local def = KV.Shared.Items[it.name]
            if def then it.unique = def.unique end
            local plain = type(it.info) ~= 'table' or next(it.info) == nil
            if def and not def.unique and plain and firstOf[it.name] then
                firstOf[it.name].amount = (firstOf[it.name].amount or 1) + (it.amount or 1)
            else
                merged[#merged + 1] = it
                if def and not def.unique and plain then firstOf[it.name] = it end
            end
        end
        pd.items = merged
    end

    return KV.Player.CreatePlayer(pd, offline)
end

function KV.Player.GenerateCitizenId()
    local id
    repeat
        id = (KV.Shared.RandomStr(3) .. KV.Shared.RandomInt(5)):upper()
    until not MySQL.scalar.await('SELECT 1 FROM players WHERE citizenid = ?', { id })
    return id
end

function KV.Player.DeleteCharacter(source, citizenid)
    local license = KV.Functions.GetIdentifier(source, 'license')
    local row = MySQL.single.await('SELECT license FROM players WHERE citizenid = ?', { citizenid })
    if row and row.license == license then
        MySQL.query.await('DELETE FROM players WHERE citizenid = ?', { citizenid })
        return true
    end
    return false
end

-- Persistence -----------------------------------------------------------------
function KV.Player.Save(source)
    local Player = KV.Players[source]
    if not Player then return end
    local pd = Player.PlayerData
    local ped = GetPlayerPed(source)
    -- only trust the live ped position once the client has spawned in the world;
    -- before that the ped is parked in the character-select scene
    if Player.InWorld and ped and ped ~= 0 then
        local c = GetEntityCoords(ped)
        if c.x ~= 0.0 or c.y ~= 0.0 then
            pd.position = { x = c.x, y = c.y, z = c.z, w = GetEntityHeading(ped) }
        end
    end
    persist(pd, pd.position)
end

function KV.Player.SaveOffline(pd)
    if pd and pd.citizenid then persist(pd, pd.position) end
end

function KV.Player.Logout(source)
    TriggerClientEvent('KV:Client:OnPlayerUnload', source)
    TriggerEvent('KV:Server:OnPlayerUnload', source)
    KV.Player.Save(source)
    Wait(200)
    KV.Players[source] = nil
end

-- Player object ---------------------------------------------------------------
function KV.Player.CreatePlayer(PlayerData, Offline)
    local self = {}
    self.Functions = {}
    self.PlayerData = PlayerData
    self.Offline = Offline

    local function src() return self.PlayerData.source end

    function self.Functions.UpdatePlayerData()
        if self.Offline then return end
        TriggerEvent('KV:Player:SetPlayerData', self.PlayerData)
        TriggerClientEvent('KV:Player:SetPlayerData', src(), self.PlayerData)
    end

    function self.Functions.SetPlayerData(key, val)
        if not key or type(key) ~= 'string' then return end
        self.PlayerData[key] = val
        self.Functions.UpdatePlayerData()
    end

    function self.Functions.SetMetaData(meta, val)
        if not meta or type(meta) ~= 'string' then return end
        self.PlayerData.metadata[meta] = val
        self.Functions.UpdatePlayerData()
    end

    function self.Functions.GetMetaData(meta)
        return self.PlayerData.metadata[meta]
    end

    -- Job / gang --------------------------------------------------------------
    function self.Functions.SetJob(job, grade)
        local newJob = BuildJob(tostring(job):lower(), grade or 0)
        if not newJob then return false end
        self.PlayerData.job = newJob
        if not self.Offline then
            self.Functions.UpdatePlayerData()
            TriggerEvent('KV:Server:OnJobUpdate', src(), newJob)
            TriggerClientEvent('KV:Client:OnJobUpdate', src(), newJob)
        end
        return true
    end

    function self.Functions.SetJobDuty(onDuty)
        self.PlayerData.job.onduty = onDuty and true or false
        self.Functions.UpdatePlayerData()
    end

    function self.Functions.SetGang(gang, grade)
        local newGang = BuildGang(tostring(gang):lower(), grade or 0)
        if not newGang then return false end
        self.PlayerData.gang = newGang
        if not self.Offline then
            self.Functions.UpdatePlayerData()
            TriggerEvent('KV:Server:OnGangUpdate', src(), newGang)
            TriggerClientEvent('KV:Client:OnGangUpdate', src(), newGang)
        end
        return true
    end

    -- Money -------------------------------------------------------------------
    function self.Functions.GetMoney(moneytype)
        return self.PlayerData.money[tostring(moneytype):lower()]
    end

    local function moneyChanged(moneytype, amount, action, reason)
        if self.Offline then return end
        self.Functions.UpdatePlayerData()
        TriggerClientEvent('KV:Client:OnMoneyChange', src(), moneytype, amount, action, reason)
        TriggerEvent('KV:Server:OnMoneyChange', src(), moneytype, amount, action, reason)
    end

    function self.Functions.AddMoney(moneytype, amount, reason)
        moneytype = tostring(moneytype):lower()
        amount = tonumber(amount)
        if not amount or amount < 0 or self.PlayerData.money[moneytype] == nil then return false end
        self.PlayerData.money[moneytype] = self.PlayerData.money[moneytype] + amount
        moneyChanged(moneytype, amount, 'add', reason or 'unknown')
        return true
    end

    function self.Functions.RemoveMoney(moneytype, amount, reason)
        moneytype = tostring(moneytype):lower()
        amount = tonumber(amount)
        if not amount or amount < 0 or self.PlayerData.money[moneytype] == nil then return false end
        for _, t in ipairs(Config.Money.DontAllowMinus) do
            if t == moneytype and self.PlayerData.money[moneytype] - amount < 0 then return false end
        end
        self.PlayerData.money[moneytype] = self.PlayerData.money[moneytype] - amount
        moneyChanged(moneytype, amount, 'remove', reason or 'unknown')
        return true
    end

    function self.Functions.SetMoney(moneytype, amount, reason)
        moneytype = tostring(moneytype):lower()
        amount = tonumber(amount)
        if not amount or amount < 0 or self.PlayerData.money[moneytype] == nil then return false end
        local diff = amount - self.PlayerData.money[moneytype]
        self.PlayerData.money[moneytype] = amount
        moneyChanged(moneytype, math.abs(diff), diff < 0 and 'remove' or 'add', reason or 'unknown')
        return true
    end

    -- Inventory ---------------------------------------------------------------
    function self.Functions.GetItemBySlot(slot)
        slot = tonumber(slot)
        for _, it in ipairs(self.PlayerData.items) do
            if it.slot == slot then return it end
        end
        return nil
    end

    function self.Functions.GetItemByName(name)
        name = tostring(name):lower()
        for _, it in ipairs(self.PlayerData.items) do
            if it.name == name then return it end
        end
        return nil
    end

    function self.Functions.GetItemsByName(name)
        name = tostring(name):lower()
        local list = {}
        for _, it in ipairs(self.PlayerData.items) do
            if it.name == name then list[#list + 1] = it end
        end
        return list
    end

    function self.Functions.GetItemCount(name)
        local total = 0
        for _, it in ipairs(self.Functions.GetItemsByName(name)) do total = total + it.amount end
        return total
    end

    function self.Functions.HasItem(name, amount)
        return self.Functions.GetItemCount(name) >= (amount or 1)
    end

    function self.Functions.GetTotalWeight()
        local total = 0
        for _, it in ipairs(self.PlayerData.items) do
            total = total + ((KV.Shared.Items[it.name] and KV.Shared.Items[it.name].weight or 0) * it.amount)
        end
        return total
    end

    local function freeSlot()
        for s = 1, Config.Player.MaxInvSlots do
            if not self.Functions.GetItemBySlot(s) then return s end
        end
        return nil
    end

    local function newEntry(data, name, amount, slot, info)
        return {
            name = name, amount = amount, info = info or {}, slot = slot,
            label = data.label, weight = data.weight, type = data.type,
            unique = data.unique, useable = data.useable, image = data.image,
            shouldClose = data.shouldClose, description = data.description,
        }
    end

    -- AddItem(name, amount, slot, info, noOverflow)
    -- Whatever does not fit in the pockets (no free slot / too heavy) is dropped on the floor at the player's feet, in a bag
    -- (kv-inventory). Pass noOverflow = true to get the old behaviour instead (false when it does not fit, nothing dropped).
    function self.Functions.AddItem(name, amount, slot, info, noOverflow)
        name = tostring(name):lower()
        local data = KV.Shared.Items[name]
        amount = math.floor(tonumber(amount) or 1)
        if not data or amount < 1 then return false end

        -- puts `n` of it in a bag on the floor; true when that worked
        local function overflow(n)
            if noOverflow or self.Offline or n < 1 then return false end
            local ok, res = pcall(function() return exports['kv-inventory']:DropOverflow(src(), name, n, info) end)
            return ok and res and true or false
        end
        -- MaxWeight 0 (or nil) = no weight limit, so stacks (and the inventory) can grow without end
        local maxW = tonumber(Config.Player.MaxWeight) or 0
        if maxW > 0 and self.Functions.GetTotalWeight() + data.weight * amount > maxW then return overflow(amount) end

        local items = self.PlayerData.items
        local added = 0
        if data.unique then
            for _ = 1, amount do
                local s = freeSlot()
                if not s then break end
                items[#items + 1] = newEntry(data, name, 1, s, info)
                added = added + 1
            end
        else
            local stack = slot and self.Functions.GetItemBySlot(slot)
            if not stack or stack.name ~= name then stack = self.Functions.GetItemByName(name) end
            if stack then
                stack.amount = stack.amount + amount
                added = amount
            else
                local s = (slot and not self.Functions.GetItemBySlot(slot) and tonumber(slot)) or freeSlot()
                if s then
                    items[#items + 1] = newEntry(data, name, amount, s, info)
                    added = amount
                end
            end
        end

        if added == 0 then return overflow(amount) end
        if not self.Offline then
            self.Functions.UpdatePlayerData()
            TriggerClientEvent('KV:Client:ItemBox', src(), data, 'add', added)
            TriggerEvent('KV:Server:OnItemChange', src(), name, added, 'add')
        end
        if added < amount then overflow(amount - added) end   -- a few unique pieces fitted, the rest goes in a bag
        return true
    end

    function self.Functions.RemoveItem(name, amount, slot)
        name = tostring(name):lower()
        amount = math.floor(tonumber(amount) or 1)
        slot = slot and tonumber(slot) or nil
        if amount < 1 then return false end

        local items = self.PlayerData.items
        local available = 0
        for _, it in ipairs(items) do
            if it.name == name and (not slot or it.slot == slot) then available = available + it.amount end
        end
        if available < amount then return false end

        local left = amount
        for i = #items, 1, -1 do
            local it = items[i]
            if left > 0 and it.name == name and (not slot or it.slot == slot) then
                if it.amount > left then
                    it.amount = it.amount - left
                    left = 0
                else
                    left = left - it.amount
                    table.remove(items, i)
                end
            end
        end

        if not self.Offline then
            self.Functions.UpdatePlayerData()
            local data = KV.Shared.Items[name]
            if data then TriggerClientEvent('KV:Client:ItemBox', src(), data, 'remove', amount) end
            TriggerEvent('KV:Server:OnItemChange', src(), name, amount, 'remove')
        end
        return true
    end

    function self.Functions.SetInventory(items)
        self.PlayerData.items = items or {}
        self.Functions.UpdatePlayerData()
    end

    function self.Functions.ClearInventory()
        self.Functions.SetInventory({})
    end

    -- Persistence -------------------------------------------------------------
    function self.Functions.Save()
        if self.Offline then KV.Player.SaveOffline(self.PlayerData) else KV.Player.Save(src()) end
    end

    function self.Functions.Logout()
        if not self.Offline then KV.Player.Logout(src()) end
    end

    if not self.Offline then
        KV.Players[src()] = self
        self.Functions.Save()
        self.Functions.UpdatePlayerData()
        TriggerClientEvent('KV:Client:OnPlayerLoaded', src(), self.PlayerData)
        TriggerEvent('KV:Server:PlayerLoaded', self)
        for name, cmd in pairs(KV.Commands and KV.Commands.List or {}) do
            TriggerClientEvent('chat:addSuggestion', src(), '/' .. name, cmd.help, cmd.arguments)
        end
    end

    return self
end
