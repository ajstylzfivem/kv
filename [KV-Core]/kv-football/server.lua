local teams, lastKick, scorers = {}, {}, {}
local posOf, slotOf = {}, {}
local matchId, lastReset = 0, 0
local caught, botHeld, holdId = nil, nil, 0   -- keeper with the ball in his hands (player id, or AI ped net id)
local holder, noClaim = nil, {}   -- who has the ball at their feet, and who cannot take it yet
local ball, endsAt, pauseUntil, lastTouch = nil, 0, 0, nil
local state = { active = false, red = 0, blue = 0, time = 0, ball = 0, redPlayers = 0, bluePlayers = 0 }

local RES = GetCurrentResourceName()
local stats = json.decode(LoadResourceFile(RES, 'stats.json') or '{}') or {}
local host, aiHost, botKicks = nil, nil, {}
state.redName, state.blueName, state.golden, state.cup, state.board, state.opens = 'Red', 'Blue', false, false, {}, {}

local function clean(n)
    n = tostring(n or ''):gsub('[~<>%c]', ''):sub(1, 20):match('^%s*(.-)%s*$')
    return n ~= '' and n or nil
end

local custom = {}   -- team names picked by players
local function teamName(t) return custom[t] or (t == 'red' and 'Red' or 'Blue') end
state.fill, state.fillSize, state.fillLevel = Config.QuickFill ~= false, Config.QuickSize or 5, Config.QuickLevel or Config.DefaultDifficulty
local botIds = {}   -- AI peds made by the host, so they can be removed if he leaves

local boardKeys = {}   -- license of each leaderboard row (kept on the server, never sent to players)
local function buildBoard()
    local all = {}
    for key, s in pairs(stats) do
        all[#all + 1] = { key = key, name = s.name, wins = s.wins or 0, goals = s.goals or 0, played = s.played or 0 }
    end
    table.sort(all, function(a, b)
        if a.wins ~= b.wins then return a.wins > b.wins end
        if a.goals ~= b.goals then return a.goals > b.goals end
        return tostring(a.name) < tostring(b.name)
    end)
    state.board, boardKeys = {}, {}
    for i = 1, math.min(#all, Config.LeaderboardSize or 15) do
        local e = all[i]
        boardKeys[i] = e.key
        state.board[i] = { name = e.name, wins = e.wins, goals = e.goals, played = e.played }
    end
end
-- fake players from the admin menu's "Add test players" are cleared whenever the resource starts
do
    local removed = false
    for k in pairs(stats) do
        if tostring(k):sub(1, 5) == 'test:' then stats[k], removed = nil, true end
    end
    if removed then SaveResourceFile(RES, 'stats.json', json.encode(stats), -1) end
end
buildBoard()

-- counts in quick play, vs AI and tournaments (a running match), never in practice or free play
-- finished = true when the match has just ended (it is no longer marked active by then)
local function record(src, field, finished)
    local id = GetPlayerIdentifierByType(src, 'license')
    if not id or state.practice or not (state.active or finished) then return end
    local s = stats[id] or { goals = 0, wins = 0, played = 0 }
    s.name, s[field] = GetPlayerName(src), s[field] + 1
    stats[id] = s
    SaveResourceFile(RES, 'stats.json', json.encode(stats), -1)
    buildBoard()
end

local progress = json.decode(LoadResourceFile(RES, 'progress.json') or '{}') or {}

local function compBy(id)
    for i, c in ipairs(Config.Competitions) do if c.id == id then return c, i end end
end

local function unlocked(src)
    local id = GetPlayerIdentifierByType(src, 'license')
    return id and progress[id] or 1
end

local promoteClub, refreshCup, crownChampion, earnTitle, tellEarned   -- defined below, once clubs are loaded

local function nextFixture()
    local cup = state.cup
    if not cup or cup.champion then return end
    local round = cup.rounds[#cup.rounds]
    for _, m in ipairs(round) do
        if not m.winner then
            if cup.solo and m.a ~= cup.mine and m.b ~= cup.mine then
                m.winner = math.random(2) == 1 and m.a or m.b   -- playing solo: the other ties are decided for you
            else
                state.redName, state.blueName = m.a, m.b
                cup.ready = cup.ready or {}
                return
            end
        end
    end
    if #round == 1 then
        cup.champion = round[1].winner
        if not cup.solo then crownChampion(cup.champion, cup.comp) promoteClub(cup.champion, cup.comp) refreshCup(cup) end
        return
    end
    local nextRound = {}
    for i = 1, #round, 2 do
        nextRound[#nextRound + 1] = { a = round[i].winner, b = round[i + 1].winner, winner = false }
    end
    cup.rounds[#cup.rounds + 1] = nextRound
    nextFixture()
end

local function push()
    state.redPlayers, state.bluePlayers = 0, 0
    for _, t in pairs(teams) do state[t .. 'Players'] = state[t .. 'Players'] + 1 end
    state.teams = {}
    if holder ~= caught then caught = nil end
    if holder ~= -2 then botHeld = nil end
    state.holder = holder or false
    -- the scoreboard's Backspace can end quick play, AI games and practice, but never a tournament match
    local cupOn = state.cup and not state.cup.champion
    state.endable = (state.active and not cupOn) or (state.practice and not state.active) or false
    state.caught, state.botHeld = holder and (holder == caught or holder == -2) or false, botHeld or false
    local comp = state.cup and not state.cup.champion and compBy(state.cup.comp)
    state.slots = comp and comp.slots or false
    state.progress = {}
    for id in pairs(teams) do state.progress[tostring(id)] = unlocked(id) end
    for id, t in pairs(teams) do state.teams[tostring(id)] = t end
    state.redNames, state.blueNames = {}, {}
    state.pos, state.roster = {}, {}
    for id, t in pairs(teams) do
        local list, name = state[t .. 'Names'], GetPlayerName(id) or 'Player'
        list[#list + 1] = posOf[id] and (posOf[id] .. ' · ' .. name) or name
        state.pos[tostring(id)] = posOf[id]
        state.roster[#state.roster + 1] = { id = tostring(id), name = name, team = t, pos = posOf[id], slot = slotOf[id] }
    end
    GlobalState.kvFootball = state
end
local function say(src, msg) TriggerClientEvent('kv-football:msg', src, msg) end
local function sayAll(msg) for id in pairs(teams) do say(id, msg) end end

local function removeBall()
    if ball and DoesEntityExist(ball) then DeleteEntity(ball) end
    ball, state.ball, holder, state.holder = nil, 0, nil, false
end

local function spawnBall()
    removeBall()
    lastTouch = nil
    local c = Config.Centre
    ball = CreateObjectNoOffset(joaat(Config.BallModel), c.x, c.y, c.z + 0.3, true, true, false)
    local tries = 0
    while not DoesEntityExist(ball) and tries < 100 do Wait(20) tries = tries + 1 end
    if not DoesEntityExist(ball) then ball = nil return end
    SetEntityDistanceCullingRadius(ball, 424.0)   -- keep the ball synced to players who are far from it
    state.ball = NetworkGetNetworkIdFromEntity(ball)
    push()
end

local function toAll(event, ...) for id in pairs(teams) do TriggerClientEvent(event, id, ...) end end

local function posDef(id)
    for _, p in ipairs(Config.Positions) do if p.id == id then return p end end
end

-- first free slot of a position on a team (ignoring src, so you can re-pick your own spot)
local function freeSlot(team, pos, src)
    local def = posDef(pos)
    if not def then return nil end
    local used = {}
    for id, t in pairs(teams) do
        if id ~= src and t == team and posOf[id] == pos then used[slotOf[id]] = true end
    end
    for k = 1, state.slots and state.slots[pos] or def.slots do if not used[k] then return k end end
end

RegisterNetEvent('kv-football:join', function(data)
    local src = source
    if type(data) ~= 'table' then return end
    local team, pos = data.team, data.pos
    if state.ai and not state.mixed and team == 'blue' then return say(src, 'Blue is the AI team right now.') end
    if team ~= 'red' and team ~= 'blue' then return end
    if not teams[src] and #(GetEntityCoords(GetPlayerPed(src)) - Config.Join) > 10.0 then
        return say(src, 'Join at the Football blip.')
    end
    if teams[src] and teams[src] ~= team and state.active then return say(src, 'You cannot switch during a match.') end
    local slot = freeSlot(team, pos, src)
    if not slot then return say(src, 'That position is taken.') end
    local was = teams[src]
    teams[src], posOf[src], slotOf[src] = team, pos, slot
    if was == team then
        TriggerClientEvent('kv-football:position', src, pos, slot)
    else
        TriggerClientEvent('kv-football:joined', src, team, pos, slot)
    end
    if not ball or not DoesEntityExist(ball) then spawnBall() end
    push()
end)

local function leave(src)
    if holder == src then holder = nil end
    teams[src], lastKick[src], posOf[src], slotOf[src] = nil, nil, nil, nil
    state.kickoff = false
    if state.ai and src == aiHost then
        for _, n in ipairs(botIds) do
            local e = NetworkGetEntityFromNetworkId(n)
            if e ~= 0 and DoesEntityExist(e) and GetEntityType(e) == 1 and not IsPedAPlayer(e) then DeleteEntity(e) end
        end
        botIds = {}
        if botHeld then holder, botHeld = nil, nil end
    end
    if state.ai and src == aiHost and state.mixed and next(teams) then
        aiHost = next(teams)
        state.aiHost = aiHost
        TriggerClientEvent('kv-football:bots', aiHost)
    elseif state.ai and src == aiHost then
        matchId = matchId + 1
        state.ai, state.active, state.golden, state.time, state.blueName, pauseUntil, state.halfTime = false, false, false, 0, teamName('blue'), 0, false
        nextFixture()
    end
    if not next(teams) then state.practice = false end
    if not next(teams) then
        matchId, pauseUntil = matchId + 1, 0
        state.active, state.golden, state.red, state.blue, state.time, state.halfTime = false, false, 0, 0, 0, false
        removeBall()
        if not (state.cup and not state.cup.champion) then custom, state.redName, state.blueName = {}, 'Red', 'Blue' end
    end
    push()
end

local function quit(src)
    if not teams[src] then return end
    leave(src)
    TriggerClientEvent('kv-football:left', src)
end

local function kickOff(side)
    local has, taker = false, nil
    local rank = { FWD = 1, MID = 2, DEF = 3, GK = 4 }
    for id, t in pairs(teams) do
        if t == side then
            has = true
            if not taker or (rank[posOf[id]] or 9) < (rank[posOf[taker]] or 9) then taker = id end
        end
    end
    if state.ai and (side == 'blue' or state.mixed or state.aiSize) then has = true end
    state.botTaker = state.ai and not taker or false
    spawnBall()
    pauseUntil = GetGameTimer() + 3000
    state.kickoff = has and side or false
    push()
    for id in pairs(teams) do
        TriggerClientEvent('kv-football:kickoff', id, id == taker, slotOf[id] or 1, teams[id] == side and posOf[id] == 'FWD')
    end
    local thisMatch, thisPause = matchId, pauseUntil
    SetTimeout(13000, function()   -- nobody took it: open play
        if thisMatch == matchId and thisPause == pauseUntil and state.kickoff then state.kickoff = false push() end
    end)
end

local halfLen, firstKick = 150, 'red'
local BREAK_MS = 10000

local function halfTime()
    state.halfTime, state.kickoff, state.time, holder = true, false, halfLen, nil
    pauseUntil = GetGameTimer() + BREAK_MS + 1000   -- no goals or kicks during the break
    push()
    sayAll(('Half time: %s %d - %d %s'):format(state.redName, state.red, state.blue, state.blueName))
    local thisMatch = matchId
    SetTimeout(BREAK_MS, function()
        if thisMatch ~= matchId or not state.active then return end
        state.half, state.halfTime = 2, false
        endsAt = os.time() + halfLen + 3
        sayAll('Second half!')
        kickOff(firstKick == 'red' and 'blue' or 'red')
    end)
end

local function start(src, minutes, force)
    if not teams[src] and not force then return say(src, 'Join a team first.') end
    if state.active then return say(src, 'A match is already running.') end
    matchId = matchId + 1
    minutes = (minutes == 3 or minutes == 10) and minutes or Config.MatchMinutes
    state.active, state.red, state.blue = true, 0, 0
    scorers = {}
    state.golden, state.practice = false, false
    state.half, state.halfTime = 1, false
    halfLen = minutes * 30
    state.time = halfLen
    endsAt = os.time() + state.time + 3
    pauseUntil = GetGameTimer() + 3000
    firstKick = math.random(2) == 1 and 'red' or 'blue'
    local fill = false
    if not state.ai and not force and not (state.cup and not state.cup.champion) then
        state.redName, state.blueName = teamName('red'), teamName('blue')
        if state.fill then
            fill = true
            state.ai, state.mixed, state.aiSize, state.aiLevel = true, true, state.fillSize, state.fillLevel
            aiHost, state.aiHost, botIds = src, src, {}
        end
    end
    kickOff(firstKick)
    if fill then TriggerClientEvent('kv-football:bots', src) end
end

local function finish()
    local wasAi = state.ai
    state.kickoff = false
    state.active, state.golden, state.time, state.halfTime = false, false, 0, false
    matchId = matchId + 1
    local winner = state.red > state.blue and 'red' or (state.blue > state.red and 'blue')
    for id, t in pairs(teams) do
        record(id, 'played', true)
        if t == winner then record(id, 'wins', true) end
    end
    sayAll(('Full time: %s %d - %d %s'):format(state.redName, state.red, state.blue, state.blueName))
    for name, n in pairs(scorers) do sayAll(('%s: %d goal(s)'):format(name, n)) end
    local cup = state.cup
    if cup and not cup.champion and winner then
        for _, m in ipairs(cup.rounds[#cup.rounds]) do
            if not m.winner then m.winner = winner == 'red' and m.a or m.b break end
        end
        cup.ready = {}
        nextFixture()
        if cup.champion then
            sayAll(cup.champion .. ' win the tournament!')
            local comp, n = compBy(cup.comp)
            for id, t in pairs(cup.solo and teams or {}) do
                local key = GetPlayerIdentifierByType(id, 'license')
                if comp and key and (t == 'red' and state.redName or state.blueName) == cup.champion then
                    -- won the final: earns the champion title for good (club tournaments do this in crownChampion)
                    if earnTitle(key, comp.id) then tellEarned(id, comp.id) end
                    if unlocked(id) == n and Config.Competitions[n + 1] then
                        progress[key] = n + 1
                        SaveResourceFile(RES, 'progress.json', json.encode(progress), -1)
                        say(id, ('Promoted! %s is now unlocked.'):format(Config.Competitions[n + 1].name))
                    end
                end
            end
        else sayAll(('Next up: %s v %s. Pick your sides.'):format(state.redName, state.blueName)) end
    end
    if wasAi then
        state.ai = false
        if not (cup and not cup.champion) then state.blueName = teamName('blue') end
    end
    push()
    -- after the whistle the ball goes back to the centre (leaves time for the goal effects)
    local thisMatch = matchId
    SetTimeout(5000, function()
        if thisMatch == matchId and not state.active and next(teams) then spawnBall() end
    end)
end

RegisterNetEvent('kv-football:rename', function(data)
    local src = source
    if type(data) ~= 'table' or (data.team ~= 'red' and data.team ~= 'blue') then return end
    local n = clean(data.name)
    if teams[src] ~= data.team then return say(src, 'Join that team before you rename it.') end
    if not n or state.active or (state.cup and not state.cup.champion) then
        return say(src, 'You cannot rename a team right now.')
    end
    custom[data.team] = n
    state[data.team .. 'Name'] = n
    push()
end)

RegisterNetEvent('kv-football:cancel', function()
    local src = source
    if not teams[src] or state.active or not state.cup then return end
    if host ~= src and teams[host] then return say(src, 'Only the tournament host can cancel it.') end
    state.cup, state.redName, state.blueName = false, teamName('red'), teamName('blue')
    push()
end)

local function solo(src, pos, force)
    if state.active then say(src, 'A match is already running.') return false end
    if not posDef(pos) then pos = 'FWD' end
    if not teams[src] then
        if not force and #(GetEntityCoords(GetPlayerPed(src)) - Config.Join) > 10.0 then say(src, 'Start this at the Football blip.') return false end
        local slot = freeSlot('red', pos, src)
        if not slot then say(src, 'That position is taken.') return false end
        teams[src], posOf[src], slotOf[src] = 'red', pos, slot
        TriggerClientEvent('kv-football:joined', src, 'red', pos, slot)
    elseif posOf[src] ~= pos then
        local slot = freeSlot(teams[src], pos, src)
        if not slot then say(src, 'That position is taken.') return false end
        posOf[src], slotOf[src] = pos, slot
        TriggerClientEvent('kv-football:position', src, pos, slot)
    end
    return true
end

local function practiceStart(src, pos, force)
    if not solo(src, pos, force) then return end
    state.practice, state.ai = true, false
    spawnBall()
    push()
end
RegisterNetEvent('kv-football:practice', function(data)
    practiceStart(source, type(data) == 'table' and data.pos or nil)
end)

local function aiStart(src, pos, force, level)
    for _, t in pairs(teams) do if t == 'blue' then return say(src, 'AI needs the Blue side to be empty.') end end
    if teams[src] == 'blue' or not solo(src, pos, force) then return end
    state.aiLevel = Config.Difficulty[level] and level or Config.DefaultDifficulty
    local cup = state.cup and not state.cup.champion and state.cup
    local comp = cup and compBy(cup.comp)
    if cup then
        cup.solo = true
        nextFixture()
        if cup.champion then return push() end
        for _, m in ipairs(cup.rounds[#cup.rounds]) do
            if not m.winner and m.b == cup.mine then m.a, m.b = m.b, m.a end   -- you are always red against the AI
        end
        nextFixture()
        if comp then state.aiLevel = comp.level end
    else
        state.redName, state.blueName = teamName('red'), custom.blue or 'AI'
    end
    state.ai, aiHost = true, src
    state.mixed, state.aiHost, botIds = false, src, {}
    state.aiSize = comp and comp.size or false
    start(src, Config.MatchMinutes)
    TriggerClientEvent('kv-football:bots', src)
end
RegisterNetEvent('kv-football:ai', function(data)
    data = type(data) == 'table' and data or {}
    aiStart(source, data.pos, nil, data.level)
end)

-- ================= clubs =================
local clubs = json.decode(LoadResourceFile(RES, 'clubs.json') or '{}') or {}   -- keyed by the owner's license
local invites = {}   -- [license of invited player] = owner's license
local POS = { GK = true, DEF = true, MID = true, FWD = true }

local function lic(src) return GetPlayerIdentifierByType(src, 'license') end
local function clubOf(key)
    for owner, c in pairs(clubs) do if c.members[key] then return c, owner end end
end
local function online()
    local map = {}
    for _, p in ipairs(GetPlayers()) do local k = lic(p) if k then map[k] = tonumber(p) end end
    return map
end

-- a team's place on the ladder (older teams start from what their owner had unlocked)
local function clubLevel(c, owner) return c.level or progress[owner] or 1 end

local function sendClub(src)
    local key = lic(src)
    if not key then return end
    local c, owner = clubOf(key)
    local on = online()
    local out = { unlocked = unlocked(src), club = false, invite = false, players = {}, level = 1 }
    if c then
        out.level = clubLevel(c, owner)
        out.club = { name = c.name, badge = c.badge, owner = owner == key, members = {} }
        for k, m in pairs(c.members) do
            out.club.members[#out.club.members + 1] = { key = k, name = m.name, pos = m.pos, online = on[k] ~= nil, owner = k == owner }
        end
        table.sort(out.club.members, function(a, b) if a.owner ~= b.owner then return a.owner end return a.name < b.name end)
        if owner == key then
            for k, id in pairs(on) do
                if not clubOf(k) then out.players[#out.players + 1] = { id = id, name = GetPlayerName(id) } end
            end
        end
    elseif invites[key] and clubs[invites[key]] then
        out.invite = clubs[invites[key]].name
    end
    TriggerClientEvent('kv-football:clubdata', src, out)
end

local function saveClubs()
    SaveResourceFile(RES, 'clubs.json', json.encode(clubs), -1)
    for _, id in pairs(online()) do if clubOf(lic(id)) then sendClub(id) end end
end

-- ================= tournaments between real teams =================
local MAXTEAMS = 16
-- every competition always has sign-ups open: comp id -> list of { key, name, badge }, in joining order
local signups = {}
for _, comp in ipairs(Config.Competitions) do signups[comp.id] = {} end
local cupKeys, cupHostKey = {}, nil   -- once running: team name -> owner's license (kept on the server only)

local function entered(key)
    for id, list in pairs(signups) do
        for i, e in ipairs(list) do if e.key == key then return id, i end end
    end
end

local function syncOpen()
    local opens = {}
    for _, comp in ipairs(Config.Competitions) do
        local list = {}
        for i, e in ipairs(signups[comp.id]) do list[i] = { name = e.name, badge = e.badge } end
        opens[comp.id] = { title = comp.name, max = MAXTEAMS, entrants = list }
    end
    state.opens = opens
    push()
end
syncOpen()

local function currentFixture()
    local cup = state.cup
    if not cup or cup.champion then return end
    for _, m in ipairs(cup.rounds[#cup.rounds]) do if not m.winner then return m end end
end

local function runningCup() return state.cup and not state.cup.champion end

-- the champions move up a rung, if they won at the top of what they had unlocked
promoteClub = function(name, compId)
    local owner = cupKeys[name]
    local c = owner and clubs[owner]
    local _, n = compBy(compId)
    if not c or not n or n ~= clubLevel(c, owner) then return end
    local nextComp = Config.Competitions[n + 1]
    if not nextComp then return end
    c.level = n + 1
    local on = online()
    for k in pairs(c.members) do
        progress[k] = math.max(progress[k] or 1, n + 1)
        if on[k] then say(on[k], ('Promoted! %s can now play in the %s.'):format(c.name, nextComp.name)) end
    end
    SaveResourceFile(RES, 'progress.json', json.encode(progress), -1)
    saveClubs()
end

-- puts a player on a side in their club position, or the first position with room
local function place(id, side, pos)
    for _, p in ipairs({ pos, 'FWD', 'MID', 'DEF', 'GK' }) do
        local slot = freeSlot(side, p, id)
        if slot then
            local was = teams[id]
            teams[id], posOf[id], slotOf[id] = side, p, slot
            if was == side then TriggerClientEvent('kv-football:position', id, p, slot)
            else TriggerClientEvent('kv-football:joined', id, side, p, slot) end
            return true
        end
    end
    return false
end

local function buildCup(compId)
    local list = {}
    for _, e in ipairs(signups[compId]) do list[#list + 1] = e end
    local first = list[1]   -- the first team in can cancel the tournament
    for i = #list, 2, -1 do local j = math.random(i) list[i], list[j] = list[j], list[i] end   -- random draw
    local n, size = #list, 2
    while size < n do size = size * 2 end
    local half = size // 2
    local round, badges = {}, {}
    cupKeys = {}
    for _, e in ipairs(list) do cupKeys[e.name], badges[e.name] = e.key, e.badge end
    for p = 1, half do   -- every tie has a team in it; spare places become byes
        local a, b = list[p], list[half + p]
        round[p] = { a = a.name, b = b and b.name or false, winner = (not b) and a.name or false, bye = (not b) or nil }
    end
    local comp = compBy(compId)
    cupHostKey = first.key
    state.cup = { rounds = { round }, champion = false, comp = comp.id, title = comp.name, host = first.name, badges = badges, ready = {} }
    state.redName, state.blueName = 'Red', 'Blue'
    signups[compId] = {}
    nextFixture()
    syncOpen()
end

-- ================= titles =================
-- every ready-made title: '@id' -> text shown above the head
local PRESET = {}
for _, t in ipairs(Config.TitleList()) do PRESET[t.id] = t.text end

-- titles handed out by admins: license -> list of entries. An entry is '@id' (a ready-made title) or plain text an admin typed
local custom = json.decode(LoadResourceFile(RES, 'titles.json') or '{}') or {}

-- champion titles won by winning a tournament final: license -> { [competition id] = true }
local earnedRaw = LoadResourceFile(RES, 'earned.json')
local earned = json.decode(earnedRaw or '{}') or {}
local function saveEarned() SaveResourceFile(RES, 'earned.json', json.encode(earned), -1) end

local function titleText(entry)
    if type(entry) ~= 'string' then return nil end
    if entry:sub(1, 1) == '@' then return PRESET[entry] end
    return entry
end

-- true if this was a new title
earnTitle = function(key, compId)
    if not Config.AutoChampionTitles or not key or not compBy(compId) then return false end
    local e = earned[key] or {}
    if e[compId] then return false end
    e[compId] = true
    earned[key] = e
    saveEarned()
    return true
end

tellEarned = function(id, compId)
    say(id, 'You earned the title ' .. (PRESET['@champ_' .. compId] or 'Champion') .. '!')
end

-- winning the final of a tournament: everyone in the winning team earns the champion title
crownChampion = function(name, compId)
    local owner = cupKeys[name]
    if not owner then return end
    local club = clubs[owner]
    if not club then return end
    local on = online()
    for k in pairs(club.members) do
        if earnTitle(k, compId) and on[k] then tellEarned(on[k], compId) end
    end
end

-- servers from before earned titles: the reigning champions keep theirs
if earnedRaw == nil then
    local old = json.decode(LoadResourceFile(RES, 'champions.json') or '{}') or {}
    for compId, owner in pairs(old) do
        local club = clubs[owner]
        if club then for k in pairs(club.members) do earnTitle(k, compId) end end
    end
    saveEarned()
end

local function earnedCount(key)
    local n = 0
    for _ in pairs(earned[key] or {}) do n = n + 1 end
    return n
end

-- what each online player wears above their head
local function titlesFor(key, top)
    local list, seen = {}, {}
    local function add(text, place)
        if not text or seen[text] or #list >= (Config.MaxTitlesShown or 4) then return end
        seen[text] = true
        list[#list + 1] = { text = text, place = place }
    end
    if top[key] then add(Config.TopIcons[top[key]] .. ' ' .. Config.TopTitles[top[key]], top[key]) end
    for _, entry in ipairs(custom[key] or {}) do add(titleText(entry)) end
    if Config.AutoChampionTitles and earned[key] then
        for i = #Config.Competitions, 1, -1 do   -- the biggest competition first
            local c = Config.Competitions[i]
            if earned[key][c.id] then add(PRESET['@champ_' .. c.id]) end
        end
    end
    return list
end

local function refreshTitles()
        local ranked = {}
        for key, s in pairs(stats) do
            if s.wins > 0 then ranked[#ranked + 1] = { key = key, wins = s.wins, goals = s.goals } end
        end
        table.sort(ranked, function(a, b)
            if a.wins ~= b.wins then return a.wins > b.wins end
            if a.goals ~= b.goals then return a.goals > b.goals end
            return a.key < b.key
        end)
        local top, out, players = {}, {}, {}
        for i = 1, math.min(#ranked, #Config.TopTitles) do top[ranked[i].key] = i end
        for key, id in pairs(online()) do
            local list = titlesFor(key, top)
            if #list > 0 then out[tostring(id)] = list end
            players[#players + 1] = { id = id, name = GetPlayerName(id), given = #(custom[key] or {}), earned = earnedCount(key) }
        end
        -- leaderboard: who is online, and who is playing right now
        local on, changed = online(), false
        for i, e in ipairs(state.board) do
            local pid = on[boardKeys[i] or '']
            local isOn, isLive = pid ~= nil, pid ~= nil and teams[pid] ~= nil
            if e.online ~= isOn or e.live ~= isLive then e.online, e.live, changed = isOn, isLive, true end
        end
        if changed then push() end
        table.sort(players, function(a, b) return a.id < b.id end)
        GlobalState.kvTitles, GlobalState.kvPlayers = out, players
end

CreateThread(function()
    while true do
        refreshTitles()
        Wait(3000)
    end
end)

local function saveCustom()
    SaveResourceFile(RES, 'titles.json', json.encode(custom), -1)
    refreshTitles()
end

-- admin menu only (checked before any admin action runs)
local function giveTitle(src, v)
    local id = tonumber(v.id)
    local key = id and GetPlayerName(id) and lic(id)
    if not key then return say(src, 'Pick a player who is online.') end
    local entry, shown
    if type(v.preset) == 'string' and v.preset ~= '' then
        -- picked from the ready-made list
        entry, shown = v.preset, PRESET[v.preset]
        if not shown then return say(src, 'That title does not exist.') end
    else
        local text = tostring(v.text or ''):gsub('[~<>%c]', ''):gsub('^@+', ''):match('^%s*(.-)%s*$')
        if text == '' or not utf8.len(text) then return say(src, 'Pick a title from the list, or type one.') end
        if utf8.len(text) > 30 then text = text:sub(1, utf8.offset(text, 31) - 1) end
        for _, icon in ipairs(Config.AdminIcons) do
            if v.icon == icon then text = icon .. ' ' .. text break end
        end
        entry, shown = text, text
    end
    local list = custom[key] or {}
    local max = Config.MaxGivenTitles or 5
    if #list >= max then return say(src, ('They already have %d titles. Remove them first.'):format(max)) end
    for _, e in ipairs(list) do
        if e == entry then return say(src, GetPlayerName(id) .. ' already has that title.') end
    end
    list[#list + 1] = entry
    custom[key] = list
    saveCustom()
    say(src, ('Gave %s the title %s'):format(GetPlayerName(id), shown))
    if id ~= src then say(id, 'You were given the title ' .. shown) end
end

-- which = 'given' (titles an admin gave), 'earned' (champion titles won), or nothing for both
local function removeTitles(src, v)
    local id = tonumber(v.id)
    local key = id and GetPlayerName(id) and lic(id)
    if not key then return say(src, 'Pick a player who is online.') end
    if v.which ~= 'earned' then custom[key] = nil saveCustom() end
    if v.which ~= 'given' then earned[key] = nil saveEarned() refreshTitles() end
    say(src, ('Removed %s titles from %s.'):format(v.which or 'all', GetPlayerName(id)))
end

-- leave the champions on screen for a bit, then clear the bracket for the next tournament
refreshCup = function(cup)
    SetTimeout(30000, function()
        if state.cup ~= cup then return end
        state.cup, cupKeys = false, {}
        if not state.active then state.redName, state.blueName = 'Red', 'Blue' end
        push()
    end)
end

local function startFixture(m)
    for id in pairs(teams) do quit(id) end
    local on = online()
    state.cup.ready = {}
    for side, name in pairs({ red = m.a, blue = m.b }) do
        local club = clubs[cupKeys[name] or '']
        if club then
            for k, mem in pairs(club.members) do
                local id = on[k]
                if id and #(GetEntityCoords(GetPlayerPed(id)) - Config.Join) < 60.0 then place(id, side, mem.pos) end
            end
        end
    end
    state.redName, state.blueName = m.a, m.b
    push()
    start(on[cupKeys[m.a] or ''] or 0, Config.MatchMinutes, true)
end

-- take a team out of sign-ups (also when its owner leaves the server)
local function dropFromOpen(key)
    local id, i = entered(key)
    if not id then return end
    table.remove(signups[id], i)
    syncOpen()
end

RegisterNetEvent('kv-football:club', function(d)
    local src = source
    local key = lic(src)
    if not key or type(d) ~= 'table' then return end
    local c, owner = clubOf(key)
    local mine = owner == key
    local a = d.a
    if a == 'create' and not c then
        local name = clean(d.name)
        if not name then return say(src, 'Give your team a name.') end
        clubs[key] = { name = name, badge = '', members = { [key] = { name = GetPlayerName(src), pos = 'FWD' } } }
        invites[key] = nil
        saveClubs()
    elseif a == 'edit' and mine then
        local badge = tostring(d.badge or '')
        if badge ~= '' and (#badge > 300 or not badge:match('^https://[^%s"\'<>]+$')) then
            return say(src, 'The picture must be an https:// image link.')
        end
        local newName = clean(d.name) or c.name
        local inCup = runningCup() and cupKeys[c.name] == key
        if inCup and newName ~= c.name then return say(src, 'You cannot rename your team during a tournament.') end
        local id, i = entered(key)
        for _, list in pairs(signups) do
            for _, e in ipairs(list) do
                if e.key ~= key and e.name == newName then return say(src, 'Another team in a tournament already has that name.') end
            end
        end
        c.name, c.badge = newName, badge
        if id then signups[id][i].name, signups[id][i].badge = newName, badge syncOpen() end
        if inCup then state.cup.badges[newName] = badge push() end
        saveClubs()
    elseif a == 'invite' and mine then
        local id = tonumber(d.id)
        local k = id and GetPlayerName(id) and lic(id)
        if not k or clubOf(k) then return end
        invites[k] = key
        say(id, ('%s invited you to %s. Open the Tournament screen to answer.'):format(GetPlayerName(src), c.name))
        say(src, 'Invite sent.')
    elseif (a == 'accept' or a == 'decline') and not c then
        local from = clubs[invites[key] or '']
        invites[key] = nil
        if a == 'accept' and from then
            from.members[key] = { name = GetPlayerName(src), pos = 'MID' }
            saveClubs()
        end
    elseif a == 'pos' and mine and c.members[d.key] and POS[d.pos] then
        c.members[d.key].pos = d.pos
        saveClubs()
    elseif a == 'remove' and mine and d.key ~= key and c.members[d.key] then
        c.members[d.key] = nil
        saveClubs()
    elseif a == 'leave' and c and not mine then
        c.members[key] = nil
        saveClubs()
    elseif a == 'disband' and mine then
        if runningCup() and cupKeys[c.name] == key then return say(src, 'Leave the tournament before you disband.') end
        dropFromOpen(key)
        clubs[key] = nil
        saveClubs()
    elseif a == 'tjoin' and mine then
        local comp, n = compBy(d.comp)
        if not comp or entered(key) then return end
        if runningCup() then return say(src, 'Wait for the current tournament to finish.') end
        if n > clubLevel(c, owner) then return say(src, ('Win the %s first.'):format(Config.Competitions[n - 1].name)) end
        local list = signups[comp.id]
        if #list >= MAXTEAMS then return say(src, 'That tournament is full.') end
        for _, other in pairs(signups) do
            for _, e in ipairs(other) do
                if e.name == c.name then return say(src, 'A team with that name is already in. Rename your team first.') end
            end
        end
        list[#list + 1] = { key = key, name = c.name, badge = c.badge }
        syncOpen()
        say(src, 'You are in. Press Start once at least 2 teams have joined.')
        for k, id in pairs(online()) do
            local cc, o = clubOf(k)
            if cc and o == k and k ~= key then say(id, ('%s joined the %s tournament.'):format(c.name, comp.name)) end
        end
    elseif a == 'tleave' and mine then
        dropFromOpen(key)
    elseif a == 'tstop' and mine then
        if state.active then return say(src, 'Finish the current match first.') end
        local stuck = not online()[cupHostKey or ''] and cupKeys[c.name] == key
        if runningCup() and (cupHostKey == key or stuck) then
            state.cup, cupKeys = false, {}
            state.redName, state.blueName = 'Red', 'Blue'
            push()
        end
    elseif a == 'tstart' and mine then
        local compId = entered(key)
        if not compId then return end
        if runningCup() or state.active then return say(src, 'Finish the current match or tournament first.') end
        if #signups[compId] < 2 then return say(src, 'You need at least 2 teams to start.') end
        buildCup(compId)
        for k, id in pairs(online()) do
            local cc, o = clubOf(k)
            if cc and cupKeys[cc.name] == o then say(id, 'The tournament has started. Check the bracket.') end
        end
    elseif a == 'play' and mine then
        local cup, m = state.cup, currentFixture()
        if not m or state.active then return say(src, 'There is no match to play right now.') end
        if m.a ~= c.name and m.b ~= c.name then return say(src, 'Your team is not in the next match.') end
        if #(GetEntityCoords(GetPlayerPed(src)) - Config.Join) > 60.0 then return say(src, 'Go to the Football blip first.') end
        cup.ready[c.name] = true
        if cup.ready[m.a] and cup.ready[m.b] then
            startFixture(m)
        else
            local other = m.a == c.name and m.b or m.a
            local oid = online()[cupKeys[other] or '']
            if oid then say(oid, ('%s are ready to play. Open the Tournament screen and press Ready.'):format(c.name)) end
            push()
        end
    end
    sendClub(src)
end)

RegisterNetEvent('kv-football:botsave', function(netId, sx, sy, side)
    local goal = side == 'red' and Config.RedGoal or Config.BlueGoal
    if source ~= aiHost or not state.ai or not state.active or not ball or GetGameTimer() <= pauseUntil then return end
    local bot = NetworkGetEntityFromNetworkId(tonumber(netId) or 0)
    if bot == 0 or not DoesEntityExist(bot) or GetEntityType(bot) ~= 1 then return end
    if #(GetEntityCoords(bot) - GetEntityCoords(ball)) > 6.0 or state.caught then return end
    local level = Config.Difficulty[state.aiLevel or Config.DefaultDifficulty] or {}
    if not holder and catches(level.catch or Config.CatchChance) then
        lastTouch = nil
        catchBall(-2, netId, side)
        return
    end
    if holder then noClaim[holder], holder = GetGameTimer() + 900, nil push() end
    lastTouch = nil
    local f = Config.Centre - goal
    f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
    local owner = NetworkGetEntityOwner(ball)
    if not owner or owner < 1 then owner = aiHost end
    -- parry it back up the pitch and out to the side he dived
    TriggerClientEvent('kv-football:push', owner, state.ball,
        vector3(f.x * 10.0 + (tonumber(sx) or 0.0) * 6.0, f.y * 10.0 + (tonumber(sy) or 0.0) * 6.0, 4.0))
end)

RegisterNetEvent('kv-football:botkick', function(netId, x, y, power, side)
    side = side == 'red' and 'red' or 'blue'
    if source ~= aiHost or not state.ai or not state.active or not ball or GetGameTimer() < pauseUntil then return end
    local bot = NetworkGetEntityFromNetworkId(tonumber(netId) or 0)
    if state.caught or bot == 0 or not DoesEntityExist(bot) or GetEntityType(bot) ~= 1 then return end
    if GetGameTimer() - (botKicks[netId] or 0) < 700 then return end
    if #(GetEntityCoords(bot) - GetEntityCoords(ball)) > 3.0 then return end
    if state.kickoff and state.kickoff ~= side then return end
    if state.kickoff then state.kickoff = false push() end
    botKicks[netId], lastTouch = GetGameTimer(), nil
    if holder then noClaim[holder], holder = GetGameTimer() + 1500, nil push() end
    local v = vector2(tonumber(x) or 0.0, tonumber(y) or 0.0)
    if #v < 0.1 then return end
    v = v / #v * math.min(tonumber(power) or 10.0, 20.0)
    local owner = NetworkGetEntityOwner(ball)
    if not owner or owner < 1 then owner = aiHost end
    TriggerClientEvent('kv-football:push', owner, state.ball, vector3(v.x, v.y, 1.5))
end)

local function reset(src)
    local now = GetGameTimer()
    if not teams[src] or now < pauseUntil or (not state.practice and now - lastReset < 10000) then
        return say(src, 'You cannot reset the ball right now.')
    end
    lastReset = now
    spawnBall()
    sayAll(GetPlayerName(src) .. ' reset the ball.')
end

local function stop(src, force)
    if (not teams[src] and not force) or not state.active then return say(src, 'There is no match to stop.') end
    matchId = matchId + 1
    state.kickoff = false
    state.active, state.golden, state.time, pauseUntil, state.halfTime = false, false, 0, 0, false
    if state.ai then state.ai, state.blueName = false, teamName('blue') nextFixture() end
    spawnBall()
    push()
    sayAll(GetPlayerName(src) .. ' stopped the match.')
end

-- scoreboard Backspace: ends a quick play / AI match, or practice. Tournament matches are left alone
local function endSession(src)
    if not teams[src] then return say(src, 'You are not in a game.') end
    if state.active then
        if state.cup and not state.cup.champion then return say(src, 'A tournament match cannot be ended from the scoreboard.') end
        return stop(src)
    end
    if state.practice then
        state.practice = false
        for id in pairs(teams) do quit(id) end
        push()
        return
    end
    say(src, 'There is no match to end.')
end

RegisterNetEvent('kv-football:stop', function() endSession(source) end)
RegisterCommand('fbstop', function(src) stop(src) end, false)

RegisterNetEvent('kv-football:leave', function() quit(source) end)
RegisterNetEvent('kv-football:start', function(m) start(source, tonumber(m)) end)
RegisterNetEvent('kv-football:ball', function() reset(source) end)
RegisterCommand('fbleave', function(src) quit(src) end, false)
RegisterCommand('fbstart', function(src) start(src) end, false)
RegisterCommand('fbball', function(src) reset(src) end, false)
AddEventHandler('playerDropped', function()
    local src = source
    local k = lic(src)
    if k then dropFromOpen(k) end
    if teams[src] then leave(src) end
end)

-- the keeper holds on to it; if he never throws it, it drops in front of goal
local function catchBall(who, bot, side)
    holdId = holdId + 1
    local this = holdId
    holder, caught, botHeld = who, who > 0 and who or nil, bot
    push()
    SetTimeout((Config.HoldSeconds or 6) * 1000, function()
        if this ~= holdId or holder ~= who or not ball or not DoesEntityExist(ball) then return end
        noClaim[who], holder = GetGameTimer() + 900, nil
        push()
        local goal = side == 'red' and Config.RedGoal or Config.BlueGoal
        local f = Config.Centre - goal
        f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
        local owner = NetworkGetEntityOwner(ball)
        if owner and owner > 0 then TriggerClientEvent('kv-football:push', owner, state.ball, vector3(f.x * 8.0, f.y * 8.0, 2.0)) end
    end)
end

local forceCatch = nil   -- admin test: decides the next save
local function catches(chance)
    if forceCatch ~= nil then
        local result = forceCatch
        forceCatch = nil
        return result
    end
    local hard = #GetEntityVelocity(ball) > 22.0
    return math.random() < (chance or 0.5) * (hard and 0.5 or 1.0)
end

RegisterNetEvent('kv-football:botthrow', function(netId, x, y, power)
    if source ~= aiHost or holder ~= -2 or netId ~= botHeld or not ball or not DoesEntityExist(ball) then return end
    holder = nil
    push()
    local v = vector2(tonumber(x) or 0.0, tonumber(y) or 0.0)
    if #v < 0.1 then return end
    v = v / #v * math.min(math.max(tonumber(power) or 12.0, 6.0), Config.ThrowMax or 24.0)
    local owner = NetworkGetEntityOwner(ball)
    if not owner or owner < 1 then owner = aiHost end
    TriggerClientEvent('kv-football:push', owner, state.ball, vector3(v.x, v.y, 3.5))
end)

RegisterNetEvent('kv-football:claim', function()
    local src = source
    local now = GetGameTimer()
    if holder or not teams[src] or not ball or not DoesEntityExist(ball) then return end
    if state.halfTime or state.kickoff or now < pauseUntil or now < (noClaim[src] or 0) then return end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(ball)) > 2.0 then return end
    holder, lastTouch = src, src
    push()
end)

RegisterNetEvent('kv-football:drop', function()
    if holder ~= source then return end
    noClaim[source], holder = GetGameTimer() + 600, nil
    push()
end)

RegisterNetEvent('kv-football:kick', function(kind, charge, dx, dy, aimX, aimY)
    local src = source
    if not teams[src] or not ball or not DoesEntityExist(ball) then return end
    local now = GetGameTimer()
    if now < pauseUntil or now - (lastKick[src] or 0) < 400 then return end
    local ped = GetPlayerPed(src)
    if #(GetEntityCoords(ped) - GetEntityCoords(ball)) > (kind == 'save' and 4.0 or 3.0) then return end
    if kind == 'save' then
        if posOf[src] ~= 'GK' then return end
        local goal = teams[src] == 'red' and Config.RedGoal or Config.BlueGoal
        if #(GetEntityCoords(ped) - goal) > Config.KeeperRange then return end
    end
    if state.kickoff and teams[src] ~= state.kickoff then return say(src, 'Wait for the other team to kick off.') end
    -- a ball in a keeper's hands can only be thrown, and only by him
    if state.caught then
        if holder ~= src or kind ~= 'throw' then return end
    elseif kind == 'throw' then return end
    if kind == 'save' and (not holder or holder == src) and catches(Config.CatchChance) then
        lastKick[src], lastTouch = now, src
        catchBall(src, nil, teams[src])
        return
    end
    if state.kickoff then state.kickoff = false push() end
    if holder and holder ~= src then
        if kind ~= 'tackle' and kind ~= 'save' then return end   -- it can only be taken with a tackle
        noClaim[holder] = now + 1500
    end
    noClaim[src] = now + (kind == 'tackle' and 250 or 900)
    lastKick[src], lastTouch = now, src
    -- a tackle on whoever has the ball puts it straight at the tackler's feet
    if kind == 'tackle' and Config.Dribble and holder and holder ~= src then
        holder = src
        push()
        return
    end
    if holder then holder = nil push() end
    local power, lift = Config.Pass.power, Config.Pass.lift
    if kind == 'pass' then   -- charge is the distance to the teammate being passed to (0 = nobody)
        local far = math.min(math.max(tonumber(charge) or 0.0, 0.0), 40.0)
        if far > 0.0 then power = math.min(math.max(far * 0.8 + 5.0, power), Config.PassMaxPower or 22.0) end
    end
    if kind == 'shoot' then
        local c = math.min(math.max(tonumber(charge) or 0.0, 0.0), 1.0)
        power = Config.ShotMin + (Config.ShotMax - Config.ShotMin) * c
        lift = 1.0 + 5.0 * c
    end
    if kind == 'save' then power, lift = 12.0 + 10.0 * math.min(math.max(tonumber(charge) or 0.5, 0.0), 1.0), 5.0 end
    if kind == 'tackle' then power, lift = 8.0, 0.5 end
    local throwTime = nil
    if kind == 'throw' then
        -- the charge sets where it lands: pick a flight time, then the speeds that cover that distance
        local c = math.min(math.max(tonumber(charge) or 0.0, 0.0), 1.0)
        local near, far = Config.ThrowNear or 6.0, Config.ThrowFar or 45.0
        throwTime = 0.5 + 1.2 * c
        local height = math.max(GetEntityCoords(ball).z - (GetEntityCoords(ped).z - 1.0), 0.0)   -- hand above the pitch
        power = (near + (far - near) * c) / throwTime
        lift = 0.5 * (Config.ShotGravity or 9.8) * throwTime - height / throwTime
    end
    local h = math.rad(GetEntityHeading(ped))
    local vel = vector3(-math.sin(h) * power, math.cos(h) * power, lift)
    local flight = throwTime   -- throws are held on their path too, so drag cannot cut them short
    local ax, ay = tonumber(aimX), tonumber(aimY)
    if (kind == 'pass' or kind == 'shoot' or kind == 'throw') and ax and ay then   -- go where the camera points
        local len = math.sqrt(ax * ax + ay * ay)
        if len > 0.1 then vel = vector3(ax / len * power, ay / len * power, lift) end
    end
    if kind == 'shoot' and tonumber(dx) and tonumber(dy) then
        -- aimed shot: work out the velocity that carries the ball to the chosen spot on the other goal
        local goal = teams[src] == 'red' and Config.BlueGoal or Config.RedGoal
        local f = Config.Centre - goal
        f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
        local across = math.min(math.max(tonumber(dx), -Config.GoalWidth / 2 + 0.3), Config.GoalWidth / 2 - 0.3)
        local height = math.min(math.max(tonumber(dy), 0.2), Config.GoalHeight - 0.35)
        local b = GetEntityCoords(ball)
        local to = vector3(goal.x - f.y * across - b.x, goal.y + f.x * across - b.y, goal.z + height - b.z)
        local dist = #vector2(to.x, to.y)
        if dist > 1.0 then
            local t = dist / power
            local up = math.min(math.max(to.z / t + 0.5 * (Config.ShotGravity or 9.8) * t, 0.0), 14.0)
            vel = vector3(to.x / t, to.y / t, up)
            flight = t
        end
    end
    if kind == 'save' then
        -- deflect back up the pitch, sideways in the direction the keeper dived
        local goal = teams[src] == 'red' and Config.RedGoal or Config.BlueGoal
        local f = Config.Centre - goal
        local fl = #vector2(f.x, f.y)
        local vx, vy = f.x / fl, f.y / fl
        local sx, sy = tonumber(dx) or 0.0, tonumber(dy) or 0.0
        local sl = math.sqrt(sx * sx + sy * sy)
        if sl > 0.01 then
            local ax, ay = vx * 0.7 + sx / sl * 0.7, vy * 0.7 + sy / sl * 0.7
            local l = math.sqrt(ax * ax + ay * ay)
            if l > 0.3 then vx, vy = ax / l, ay / l end   -- a dive straight back just clears it up the pitch
        end
        vel = vector3(vx * power, vy * power, lift)
    end
    local owner = NetworkGetEntityOwner(ball)
    if not owner or owner < 1 then owner = src end
    TriggerClientEvent('kv-football:push', owner, state.ball, vel, flight)
end)

local axis = Config.BlueGoal - Config.Centre
axis = vector3(axis.x, axis.y, 0.0) / #vector2(axis.x, axis.y)
local half = #(Config.BlueGoal.xy - Config.Centre.xy)

-- goal effects for everyone on a team and anyone standing near the pitch (extra = a player who must see it)
local function goalFx(goal, extra)
    local range = Config.GoalFxRange or 150.0
    local sent = {}
    for _, p in ipairs(GetPlayers()) do
        local id = tonumber(p)
        local ped = GetPlayerPed(id)
        if teams[id] or id == extra or (ped and ped ~= 0 and #(GetEntityCoords(ped) - goal) < range) then
            sent[id] = true
            TriggerClientEvent('kv-football:goal', id, goal)
        end
    end
    for id in pairs(teams) do   -- anyone on a team sees it, even if they are somehow out of range
        if not sent[id] then TriggerClientEvent('kv-football:goal', id, goal) end
    end
end

-- team = the side that scored
local function scoreGoal(team)
    if state.caught then return end   -- safely in the keeper's hands
    if not next(teams) or GetGameTimer() <= pauseUntil then return end   -- also stops one goal counting twice
    if holder then holder = nil push() end
    local into = team == 'red' and Config.BlueGoal or Config.RedGoal
    if not state.active then
        -- practice, kickabout or anything without a running match: no score, but the same effects,
        -- then the ball goes back to the centre
        local who = lastTouch and teams[lastTouch] and GetPlayerName(lastTouch)
        sayAll(who and ('GOAL by %s!'):format(who) or 'GOAL!')
        goalFx(into)
        local wait = Config.GoalResetMs or 4000
        pauseUntil = GetGameTimer() + wait
        local thisMatch = matchId
        SetTimeout(wait, function()
            if thisMatch == matchId and not state.active and next(teams) then spawnBall() end
        end)
        return
    end
    state[team] = state[team] + 1
    push()
    if lastTouch and teams[lastTouch] == team then
        local n = GetPlayerName(lastTouch)
        scorers[n] = (scorers[n] or 0) + 1
        record(lastTouch, 'goals')
    end
    local who = lastTouch and GetPlayerName(lastTouch) or (state.ai and 'the AI') or 'Unknown'
    if lastTouch and teams[lastTouch] and teams[lastTouch] ~= team then who = who .. ' (own goal)' end
    sayAll(('GOAL by %s! %s %d - %d %s'):format(who, state.redName, state.red, state.blue, state.blueName))
    goalFx(into)
    pauseUntil = GetGameTimer() + 8000
    endsAt = endsAt + 8
    if state.golden then finish() end
    local thisMatch = matchId
    SetTimeout(5000, function()
        if thisMatch ~= matchId or not state.active or not next(teams) then return end
        kickOff(team == 'red' and 'blue' or 'red')   -- conceding side restarts
    end)
end

-- the player simulating the ball saw it cross a line: they see it sooner than the server does
RegisterNetEvent('kv-football:goalline', function(team)
    local src = source
    if (team ~= 'red' and team ~= 'blue') or not ball or not DoesEntityExist(ball) then return end
    if NetworkGetEntityOwner(ball) ~= src then return end
    local goal = team == 'red' and Config.BlueGoal or Config.RedGoal
    if #(GetEntityCoords(ball) - goal) > 12.0 then return end
    scoreGoal(team)
end)

-- how far a point is behind a goal line (positive = in the goal) and how far off its middle
local function goalSpace(goal, p)
    local f = Config.Centre - goal
    f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
    local d = p - goal
    return -(d.x * f.x + d.y * f.y), math.abs(d.x * -f.y + d.y * f.x)
end

CreateThread(function()
    local last = {}
    while true do
        Wait(50)
        if ball and DoesEntityExist(ball) then
            local p = GetEntityCoords(ball)
            -- kick off rules: nobody may touch the ball during the countdown, and only the kicking team after it.
            -- the first second is skipped so players have time to be moved to their spots
            local left = pauseUntil - GetGameTimer()
            if state.kickoff and left < 2000 then
                for id, t in pairs(teams) do
                    local at = GetEntityCoords(GetPlayerPed(id))
                    if (left > 0 or t ~= state.kickoff) and #(at.xy - p.xy) < 0.8 and math.abs(at.z - p.z) < 1.5 then
                        sayAll(GetPlayerName(id) .. ' touched the ball. Kick off again.')
                        if state.active then endsAt = endsAt + 3 end   -- give back the countdown time
                        kickOff(state.kickoff)
                        if ball then p = GetEntityCoords(ball) end
                        break
                    elseif left <= 0 and t == state.kickoff and #(at.xy - p.xy) < 0.8 and math.abs(at.z - p.z) < 1.5 then
                        -- your own kick off: touching the ball starts play, and it goes to your feet
                        state.kickoff, lastTouch = false, id
                        if Config.Dribble then holder = id end
                        push()
                        break
                    end
                end
            end
            -- backup check on the server, measured from each goal's own line so it matches the posts
            for team, goal in pairs({ red = Config.BlueGoal, blue = Config.RedGoal }) do
                local depth, off = goalSpace(goal, p)
                if last[team] and last[team] <= 0.0 and depth > 0.0 and depth < 3.0
                    and off < Config.GoalWidth / 2 and p.z < goal.z + Config.GoalHeight then
                    scoreGoal(team)
                end
                last[team] = depth
            end
            local d = p - Config.Centre
            if #(d.xy) > #(Config.BlueGoal.xy - Config.Centre.xy) + 20.0 or d.z < -5.0 then spawnBall() end
        else
            last = {}
        end
        if state.active and not state.halfTime then
            local left = (state.golden or GetGameTimer() < pauseUntil) and state.time or math.max(0, endsAt - os.time())
            if left ~= state.time then state.time = left push() end
            if left == 0 and not state.golden then
                if state.half == 1 then
                    halfTime()
                elseif state.cup and not state.cup.champion and state.red == state.blue then
                    state.golden = true
                    push()
                    sayAll('Golden goal: next goal wins!')
                else
                    finish()
                end
            end
        end
    end
end)


-- ================= quick play setup and invites =================
RegisterNetEvent('kv-football:setup', function(d)
    local src = source
    if not teams[src] or state.active or type(d) ~= 'table' then return end
    if type(d.fill) == 'boolean' then state.fill = d.fill end
    if d.size == 3 or d.size == 5 or d.size == 7 then state.fillSize = d.size end
    if Config.Difficulty[d.level] then state.fillLevel = d.level end
    push()
end)

RegisterNetEvent('kv-football:botlist', function(list)
    if source ~= aiHost or type(list) ~= 'table' then return end
    botIds = {}
    for i = 1, math.min(#list, 30) do botIds[i] = tonumber(list[i]) end
end)

local pending = {}   -- invited player id -> { from, team, at }

RegisterNetEvent('kv-football:players', function()
    local src = source
    if not teams[src] then return end
    local list = {}
    for _, p in ipairs(GetPlayers()) do
        local id = tonumber(p)
        if not teams[id] then list[#list + 1] = { id = id, name = GetPlayerName(id) } end
    end
    TriggerClientEvent('kv-football:playerlist', src, list)
end)

RegisterNetEvent('kv-football:invite', function(d)
    local src = source
    if not teams[src] or type(d) ~= 'table' or (d.team ~= 'red' and d.team ~= 'blue') then return end
    if state.cup and not state.cup.champion then return say(src, 'Use your tournament team for invites during a tournament.') end
    local id = tonumber(d.id)
    if not id or not GetPlayerName(id) or teams[id] then return say(src, 'That player cannot be invited.') end
    local ms = (Config.InviteSeconds or 30) * 1000
    local old = pending[id]
    if old and GetGameTimer() - old.at < ms then return say(src, 'That player already has an invite open.') end
    pending[id] = { from = src, team = d.team, at = GetGameTimer() }
    TriggerClientEvent('kv-football:invited', id, { from = GetPlayerName(src), team = d.team, name = state[d.team .. 'Name'], ms = ms })
    say(src, ('Invite sent to %s.'):format(GetPlayerName(id)))
end)

RegisterNetEvent('kv-football:answer', function(choice)
    local src = source
    local inv = pending[src]
    pending[src] = nil
    if not inv or GetGameTimer() - inv.at > (Config.InviteSeconds or 30) * 1000 then return end
    local host = teams[inv.from] and inv.from
    if choice == 'decline' then
        if host then say(host, ('%s declined your invite.'):format(GetPlayerName(src))) end
        return
    end
    if not host or teams[src] or (state.cup and not state.cup.champion) then return say(src, 'That invite is no longer open.') end
    local team = inv.team
    if choice == 'other' then team = team == 'red' and 'blue' or 'red' end
    if state.ai and not state.mixed then team = 'red' end
    if not place(src, team, 'FWD') then return say(src, 'That team is full.') end
    if not ball or not DoesEntityExist(ball) then spawnBall() end
    push()
    sayAll(('%s joined %s.'):format(GetPlayerName(src), state[team .. 'Name']))
end)

AddEventHandler('playerDropped', function() pending[source] = nil end)

-- ================= admin menu =================
local function isAdmin(src) return src == 0 or IsPlayerAceAllowed(src, Config.AdminAce) end

RegisterCommand('fbadmin', function(src)
    if src == 0 then return end
    if not isAdmin(src) then return say(src, 'You do not have permission for the football admin menu.') end
    TriggerClientEvent('kv-football:adminopen', src)
end, false)

local function adminJoin(src, team, pos)
    if team ~= 'red' and team ~= 'blue' then return end
    local slot = freeSlot(team, pos, src)
    if not slot then return say(src, 'That position is taken.') end
    local was = teams[src]
    teams[src], posOf[src], slotOf[src] = team, pos, slot
    if was == team then TriggerClientEvent('kv-football:position', src, pos, slot)
    else TriggerClientEvent('kv-football:joined', src, team, pos, slot) end
    if not ball or not DoesEntityExist(ball) then spawnBall() end
    push()
end

local function saveStats()
    SaveResourceFile(RES, 'stats.json', json.encode(stats), -1)
    buildBoard()
    push()
end

local function ballPush(src, vel)
    if holder then noClaim[holder], holder = GetGameTimer() + 900, nil push() end
    if not ball or not DoesEntityExist(ball) then return end
    local owner = NetworkGetEntityOwner(ball)
    if not owner or owner < 1 then owner = src end
    TriggerClientEvent('kv-football:push', owner, state.ball, vel)
end

local function ballTo(src, c)
    if holder then holder = nil push() end
    if not ball or not DoesEntityExist(ball) then spawnBall() Wait(300) end
    if ball and DoesEntityExist(ball) then SetEntityCoords(ball, c.x, c.y, c.z, false, false, false, false) end
end

local A = {}
local testing = false

A.ball_spawn  = function() spawnBall() end
A.ball_remove = function() removeBall() push() end
A.ball_to_me = function(src) local p = GetEntityCoords(GetPlayerPed(src)) ballTo(src, vector3(p.x, p.y, p.z + 0.5)) end
A.ball_to_centre = function(src) ballTo(src, Config.Centre + vector3(0.0, 0.0, 0.4)) end
A.ball_feet = function(src)
    local ped = GetPlayerPed(src)
    local p, h = GetEntityCoords(ped), math.rad(GetEntityHeading(ped))
    ballTo(src, vector3(p.x - math.sin(h), p.y + math.cos(h), p.z - 0.8))
end
-- the dummy in the tackle test reached you: like a real tackle, the ball goes to the tackler
-- the dummy is not a player, so it holds the ball as -1
A.test_tackle = function(src)
    if holder ~= src then return end
    noClaim[src], holder = GetGameTimer() + 1500, -1
    push()
    SetTimeout(30000, function()   -- never leave the ball stuck if the test stops early
        if holder == -1 then holder = nil push() end
    end)
end
A.ball_launch = function(src)
    local h = math.rad(GetEntityHeading(GetPlayerPed(src)))
    ballPush(src, vector3(-math.sin(h) * 22.0, math.cos(h) * 22.0, 3.0))
end
A.ball_up = function(src) ballPush(src, vector3(0.0, 0.0, 14.0)) end

-- a shot at a goal so you can test saves: team = whose goal, power, lift, corner = aim for a top corner
A.ball_shot = function(src, v)
    local team = v.team or teams[src] or 'red'
    local goal = team == 'red' and Config.RedGoal or Config.BlueGoal
    local f = Config.Centre - goal
    f = vector3(f.x, f.y, 0.0) / #vector2(f.x, f.y)
    local side = vector3(-f.y, f.x, 0.0)
    local lateral = math.random(-30, 30) / 10
    if v.corner then lateral = (Config.GoalWidth / 2 - 0.5) * (math.random(2) == 1 and 1 or -1) end
    local from = goal + f * 14.0 + side * (math.random(-40, 40) / 10)
    ballTo(src, vector3(from.x, from.y, from.z + 0.3))
    Wait(250)
    local dir = goal + side * lateral - from
    dir = vector3(dir.x, dir.y, 0.0) / #vector2(dir.x, dir.y)
    local power = tonumber(v.power) or 20.0
    ballPush(src, vector3(dir.x * power, dir.y * power, tonumber(v.lift) or 1.5))
end

-- catching and throwing tests
A.test_catch = function(src, v) forceCatch = true A.ball_shot(src, { power = 16 }) end
A.test_parry = function(src, v) forceCatch = false A.ball_shot(src, { power = 16 }) end
A.test_hands = function(src)
    if not teams[src] or not ball or not DoesEntityExist(ball) then return say(src, 'Join as a goalkeeper and start practice first.') end
    catchBall(src, nil, teams[src])
end

A.title_give, A.title_remove = function(src, v) giveTitle(src, v) end, function(src, v) removeTitles(src, v) end

A.start = function(src, v, raw) start(src, tonumber(raw), true) end
A.stop = function(src) stop(src, true) end
A.practice = function(src) practiceStart(src, 'FWD', true) end
A.ai = function(src) aiStart(src, 'FWD', true) end
A.score = function(src, v)
    if v.team ~= 'red' and v.team ~= 'blue' then return end
    state[v.team] = math.max(0, state[v.team] + (tonumber(v.d) or 0))
    push()
end
A.time = function(src, v)
    if not state.active then return say(src, 'No match is running.') end
    if v.set then endsAt = os.time() + tonumber(v.set) else endsAt = endsAt + (tonumber(v.d) or 0) end
    state.time = math.max(0, endsAt - os.time())
    push()
end
A.golden = function(src)
    if not state.active then return say(src, 'No match is running.') end
    state.golden = not state.golden
    push()
    sayAll(state.golden and 'Golden goal: next goal wins!' or 'Golden goal off.')
end
A.kickoff = function(src, v)
    if not state.active then return say(src, 'Start a match first.') end
    if state.halfTime then return say(src, 'Wait for half time to finish.') end
    kickOff(v.side == 'blue' and 'blue' or 'red')
end
A.fx = function(src, v)
    local pos = v.side == 'blue' and Config.BlueGoal or Config.RedGoal
    goalFx(pos, src)
end

-- put the ball over the line as if a team scored (needs a running match or practice)
A.test_goal = function(src, v)
    if not (state.active or state.practice) then return say(src, 'Start a match or practice first.') end
    local side = v.team == 'blue' and 'blue' or 'red'
    local into = side == 'red' and (Config.BlueGoal + axis * 1.5) or (Config.RedGoal - axis * 1.5)
    lastTouch = src
    ballTo(src, vector3(into.x, into.y, into.z + 0.5))
end
A.test_out = function(src)
    ballTo(src, Config.Centre + axis * (half + 100.0))
end

local formation = json.decode(LoadResourceFile(RES, 'formation.json') or '{}') or {}
GlobalState.kvFormation = formation

local function clamp(n, lo, hi) return math.min(math.max(n, lo), hi) end

local function formationFor(pos)
    local def = posDef(pos)
    if not def then return nil end
    formation[pos] = formation[pos] or { depth = def.depth, side = 0.0, spread = 8.0 }
    return formation[pos]
end

local function saveFormation(pos)
    SaveResourceFile(RES, 'formation.json', json.encode(formation), -1)
    GlobalState.kvFormation = formation
    if state.active then return end
    SetTimeout(500, function()   -- move waiting players so the change can be seen
        for id in pairs(teams) do
            if not pos or posOf[id] == pos then TriggerClientEvent('kv-football:position', id, posOf[id], slotOf[id]) end
        end
    end)
end

A.form_move = function(src, v)
    local f = formationFor(v.pos)
    if not f then return end
    f.depth = clamp(f.depth + (tonumber(v.depth) or 0), 0.02, 0.98)
    f.side = clamp(f.side + (tonumber(v.side) or 0), -30.0, 30.0)
    f.spread = clamp(f.spread + (tonumber(v.spread) or 0), 1.0, 25.0)
    saveFormation(v.pos)
end
-- the admin's own spot becomes the middle of that line (either half works, both teams mirror it)
A.form_here = function(src, v)
    local f = formationFor(v.pos)
    if not f then return end
    local p = GetEntityCoords(GetPlayerPed(src))
    local rel = p - Config.Centre
    local sign = (rel.x * axis.x + rel.y * axis.y) >= 0 and 1.0 or -1.0   -- which half you are in
    local ux, uy = axis.x * sign, axis.y * sign
    f.depth = clamp((rel.x * ux + rel.y * uy) / half, 0.02, 0.98)
    f.side = clamp(rel.x * -uy + rel.y * ux, -30.0, 30.0)
    saveFormation(v.pos)
end
A.form_reset = function(src, v)
    if v.pos then formation[v.pos] = nil
    else for k in pairs(formation) do formation[k] = nil end end
    saveFormation(v.pos)
end

A.join_as = function(src, v) adminJoin(src, v.team, v.pos) end
A.leave = function(src) quit(src) end
A.leave_all = function() for id in pairs(teams) do quit(id) end end
A.kick = function(src, v)
    local id = tonumber(v.id)
    if id and teams[id] then
        quit(id)
        say(id, 'An admin removed you from the match.')
    end
end
A.setpos = function(src, v)
    local id = tonumber(v.id)
    if not id or not teams[id] then return end
    local slot = freeSlot(teams[id], v.pos, id)
    if not slot then return say(src, 'That position is taken.') end
    posOf[id], slotOf[id] = v.pos, slot
    TriggerClientEvent('kv-football:position', id, v.pos, slot)
    push()
end

A.cup_test = function(src, v, raw)
    local n = tonumber(raw) == 8 and 8 or 4
    local names = { 'Alpha', 'Bravo', 'Charlie', 'Delta', 'Echo', 'Foxtrot', 'Golf', 'Hotel' }
    local round = {}
    for i = 1, n, 2 do round[#round + 1] = { a = names[i], b = names[i + 1], winner = false } end
    state.cup, host = { rounds = { round }, champion = false, mine = names[1] }, src
    nextFixture()
    push()
end
A.cup_win = function(src, v)
    local cup = state.cup
    if not cup or cup.champion then return say(src, 'No tournament is running.') end
    for _, m in ipairs(cup.rounds[#cup.rounds]) do
        if not m.winner then m.winner = v.side == 'blue' and m.b or m.a break end
    end
    nextFixture()
    push()
end
A.cup_cancel = function()
    state.cup, state.redName, state.blueName = false, teamName('red'), teamName('blue')
    push()
end

A.stats_fake = function()
    for i = 1, 6 do
        stats['test:' .. i] = { name = '[TEST] Player ' .. i, goals = math.random(0, 12), wins = math.random(0, 6), played = math.random(3, 12) }
    end
    saveStats()
end
A.stats_clear_test = function()
    for k in pairs(stats) do if k:sub(1, 5) == 'test:' then stats[k] = nil end end
    saveStats()
end
A.stats_clear = function()
    for k in pairs(stats) do stats[k] = nil end
    saveStats()
end

A.diag = function(src)
    local list = {}
    local function add(name, ok, info) list[#list + 1] = { name = name, ok = ok and true or false, info = info or '' } end
    local onesync = GetConvar('onesync', 'off')
    add('OneSync enabled (server-side ball)', onesync ~= 'off', onesync)
    add('Ball entity exists', ball ~= nil and DoesEntityExist(ball), ball and 'yes' or 'join a team or start practice to spawn it')
    local hasGK, okPos = false, true
    for _, p in ipairs(Config.Positions) do
        if p.id == 'GK' then hasGK = true end
        if p.slots < 1 or p.depth <= 0 or p.depth >= 1 then okPos = false end
    end
    add('Positions config valid and has a GK', hasGK and okPos)
    local seen, clash, missing = {}, false, false
    for id, t in pairs(teams) do
        if not posOf[id] or not slotOf[id] then missing = true
        else
            local key = t .. posOf[id] .. slotOf[id]
            if seen[key] then clash = true end
            seen[key] = true
        end
    end
    add('Every player on a team has a position', not missing)
    add('No two players share a position slot', not clash)
    local dr, db = #(Config.RedGoal.xy - Config.Centre.xy), #(Config.BlueGoal.xy - Config.Centre.xy)
    add('Goals are the same distance from the centre', math.abs(dr - db) < 3.0, ('red %.1fm, blue %.1fm'):format(dr, db))
    add('Join point is near the pitch', #(Config.Join.xy - Config.Centre.xy) < 200.0, ('%.0fm from centre'):format(#(Config.Join.xy - Config.Centre.xy)))
    local K = Config.Kits
    add('Kits defined for male and female, red and blue', K and K.male and K.male.red and K.male.blue and K.female and K.female.red and K.female.blue)
    local n = 0
    for _ in pairs(stats) do n = n + 1 end
    add('Leaderboard file readable', LoadResourceFile(RES, 'stats.json') ~= nil or n == 0, n .. ' entries')
    add('State synced to clients', GlobalState.kvFootball ~= nil)
    TriggerClientEvent('kv-football:admindiag', src, list)
end

-- scripted end-to-end run: join, start, score a goal, ball out of play, stop
A.live_test = function(src)
    if testing then return end
    testing = true
    local list = {}
    local function check(name, ok, info)
        list[#list + 1] = { name = name, ok = ok and true or false, info = info or '' }
        TriggerClientEvent('kv-football:adminresult', src, 'live', list)
    end
    local joined = false
    local ok, err = pcall(function()
        if state.active then stop(src, true) Wait(300) end
        if not teams[src] then adminJoin(src, 'red', 'FWD') joined = true Wait(300) end
        local side = teams[src]
        check('Join a team with a position', side ~= nil and posOf[src] ~= nil, ('%s / %s'):format(tostring(side), tostring(posOf[src])))
        start(src, 3, true)
        Wait(500)
        check('Match starts', state.active == true)
        Wait(3600)
        check('Ball spawns', ball ~= nil and DoesEntityExist(ball))
        local before = state[side]
        local into = side == 'red' and (Config.BlueGoal + axis * 1.5) or (Config.RedGoal - axis * 1.5)
        lastTouch = src
        ballTo(src, vector3(into.x, into.y, into.z + 0.5))
        Wait(1500)
        check('Goal detected and score counted', state[side] == before + 1, ('Red %d - %d Blue'):format(state.red, state.blue))
        check('Scorer credited', scorers[GetPlayerName(src)] ~= nil)
        ballTo(src, Config.Centre + axis * (half + 100.0))
        Wait(1500)
        check('Ball out of play is respawned', ball ~= nil and DoesEntityExist(ball) and #(GetEntityCoords(ball) - Config.Centre) < 8.0)
        stop(src, true)
        Wait(400)
        check('Match stops', not state.active)
        if joined then
            quit(src)
            Wait(200)
            check('Leave team', teams[src] == nil)
        end
    end)
    if not ok then check('Test crashed', false, tostring(err)) end
    testing = false
end

RegisterNetEvent('kv-football:adminact', function(action, v)
    local src = source
    if not isAdmin(src) then return end
    local f = A[action]
    if f then f(src, type(v) == 'table' and v or {}, v) end
end)

AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then removeBall() end end)
push()
