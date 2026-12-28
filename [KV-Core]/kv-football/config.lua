Config = {}

Config.Join     = vector3(813.65, -244.89, 66.21)  -- blip + where you press E
-- the person standing at the Join spot with a clipboard (set to nil for no ped)
Config.StarterPed = {
    model = 's_m_m_gentransport',
    scenario = 'WORLD_HUMAN_CLIPBOARD',
    distance = 1.2,        -- metres from the Join spot, towards the pitch
    spawnDistance = 80.0,  -- he appears when you come this close
}
Config.Centre   = vector3(771.28, -233.44, 65.32)  -- kick off spot
Config.RedGoal  = vector3(739.9, -218.2, 65.1)     -- centre of goal line, on the ground
Config.BlueGoal = vector3(802.6, -249.2, 65.1)
Config.GoalWidth  = 7.5
Config.GoalHeight = 2.8
Config.ShowGoals  = false  -- true draws coloured lines at the goal frame so you can line the goals up

Config.MatchMinutes = 5
-- Quick match: AI players fill the empty places on both teams (players in the lobby can change these)
Config.QuickFill = true
Config.QuickSize = 5          -- players per side: 3, 5 or 7
Config.QuickLevel = 'amateur'
Config.InviteSeconds = 30     -- how long an invite stays open
Config.LeaderboardSize = 15   -- rows on the leaderboard
Config.BallModel = 'p_ld_soc_ball_01'
Config.Shoot = { power = 22.0, lift = 4.0 }
Config.Pass  = { power = 10.0, lift = 0.5 }

Config.ShotMin = 12.0      -- power for a tap
Config.ShotMax = 30.0      -- power when fully charged
Config.ShotGravity = 9.8   -- aimed shots: raise if they drop short of the spot, lower if they fly over
Config.BallCircle = true   -- green circle around the ball
Config.Dribble = true      -- the ball sticks to your feet until you kick it or are tackled
-- ball feel
Config.DribbleNear = 0.7       -- how far ahead the ball sits when walking
Config.DribbleFar = 1.25       -- and when sprinting
Config.DribbleTouch = 0.25     -- size of each little touch while running (0 = glued)
Config.PassAssistAngle = 35.0  -- passes find a teammate within this many degrees of the camera (0 = off)
Config.PassMaxPower = 22.0     -- hardest an assisted long pass is hit
Config.KickBufferMs = 350      -- press just before the ball arrives and it still counts
Config.KeeperRush = 7.0
-- goalkeeper catching and throwing
Config.CatchChance = 0.55      -- chance a save is held instead of parried (halved for very hard shots)
Config.HoldSeconds = 6         -- a caught ball is released after this long
Config.ThrowNear = 6.0         -- how far (metres) your throw lands with a tap
Config.ThrowFar = 45.0         -- and at full power
Config.ThrowMax = 24.0         -- fastest the AI keeper throws
Config.ThrowAnim = { dict = 'weapons@projectile@', name = 'throw_m_fb_stand', releaseMs = 500, ms = 1000 }   -- releaseMs = when the ball leaves the hand        -- AI keeper comes out for loose balls this close to his goal

Config.ChargeMs = 1200     -- hold E this long for full power
Config.KeeperRange = 9.0   -- how close to your own goal diving works
Config.Dive = {
    speed = 9.0,       -- sideways speed at full power
    ms = 600,          -- how long the dive carries you
    reach = 3.5,       -- how far from the ball a save still counts
    jumpHeight = 1.2,  -- how high (metres) a full power jump save goes
    floorHeight = 0.5, -- how high your body rests when lying: raise it if you sink, lower it if you float
    minPower = 0.3,    -- power when you just tap
    mouseFull = 3.0,   -- mouse movement needed for full power: raise it if full power comes too easily
    launchMs = 180,    -- time in the dive-start pose before you hit the floor
    floorMs = 1500,    -- time spent on the ground before getting up (set to nil for no floor dive)
}

-- Team kits (freemode characters only). Each entry: [component] = { drawable, texture }
-- 3 = arms, 8 = undershirt, 11 = top, 4 = shorts, 6 = shoes
-- Check these numbers in your clothing menu and change them to the kit you want.
Config.Kits = {
    male = {
        red  = { [3] = {0,0},  [8] = {15,0}, [11] = {0,2}, [4] = {14,0}, [6] = {1,0} },
        blue = { [3] = {0,0},  [8] = {15,0}, [11] = {0,5}, [4] = {14,0}, [6] = {1,0} },
    },
    female = {
        red  = { [3] = {14,0}, [8] = {15,0}, [11] = {14,2}, [4] = {14,0}, [6] = {1,0} },
        blue = { [3] = {14,0}, [8] = {15,0}, [11] = {14,5}, [4] = {14,0}, [6] = {1,0} },
    },
}
-- AI difficulty.
-- bots: AI players including the keeper. chasers: how many go for the ball at once.
-- speed: 1 walk, 3 sprint. boost: extra run speed (1.0 = none). think: ms between decisions.
-- aimError: degrees off target. power: shot strength (20 max). steal: chance to take the ball off a dribbler.
-- Keeper: react = delay before diving (ms), dive = how far (m), save = chance he reads the shot,
-- reach = how close his dive must get to the ball (m), recover = time on the ground (ms).
Config.DefaultDifficulty = 'amateur'
Config.Difficulty = {
    beginner = { bots = 3, chasers = 1, speed = 1.8, boost = 1.0,  think = 550, aimError = 24, power = 13.0, steal = 0.25,
                 react = 400, dive = 1.8, save = 0.45, reach = 1.4, recover = 700 },
    amateur  = { bots = 5, chasers = 1, speed = 2.6, boost = 1.0,  think = 350, aimError = 12, power = 17.0, steal = 0.55,
                 react = 220, dive = 2.7, save = 0.70, reach = 1.7, recover = 550 },
    semipro  = { bots = 6, chasers = 2, speed = 3.0, boost = 1.08, think = 220, aimError = 6,  power = 19.0, steal = 0.80,
                 react = 100, dive = 3.6, save = 0.87, reach = 2.0, recover = 400 },
    pro      = { bots = 8, chasers = 2, speed = 3.0, boost = 1.15, think = 120, aimError = 2,  power = 20.0, steal = 0.95,
                 react = 0,   dive = 4.3, save = 0.98, reach = 2.4, recover = 250 },
}
-- Tournament ladder: win one to unlock the next. size = players per side, level = AI difficulty.
-- titles above players' heads (shown in every game mode: matches, tournaments, vs AI, practice and free play)
Config.ShowTitles = true
Config.TitlesEveryone = false  -- false: only players who have joined a team wear them. true: anyone you can see
Config.TitleDistance = 20.0    -- how close you must be to read them
Config.MaxTitlesShown = 4      -- most lines over one head (leaderboard place first, then given titles, then champion titles)
Config.TopTitles = { 'Top 1 Footballer', 'Top 2 Footballer', 'Top 3 Footballer' }   -- leaderboard places
Config.ChampionIcon = '👑⚽'
Config.TopIcons = { '🥇', '🥈', '🥉' }
Config.AdminIcons = { '👑', '⚽', '🏆', '⭐', '🔥', '🧤', '🥅', '🎯', '🐐' }   -- icons for a title an admin types themselves

-- Champion titles: winning the FINAL of a tournament earns "<competition name> Champion" for good,
-- for everyone on the winning team (5-a-side Champion, 8-a-side Champion and so on, one per entry in Config.Competitions).
-- Admins can also hand these out from the admin menu.
Config.AutoChampionTitles = true

-- Ready-made titles admins can pick from a list (no typing). id must be unique, with no spaces.
-- The champion titles above are added to the list automatically.
Config.TitlePresets = {
    { id = 'mvp',        text = 'MVP',              icon = '⭐' },
    { id = 'goldenboot', text = 'Golden Boot',      icon = '🥇' },
    { id = 'goldenglove',text = 'Golden Glove',     icon = '🧤' },
    { id = 'topscorer',  text = 'Top Scorer',       icon = '🎯' },
    { id = 'playmaker',  text = 'Playmaker',        icon = '🔥' },
    { id = 'legend',     text = 'Football Legend',  icon = '🐐' },
    { id = 'captain',    text = 'Captain',          icon = '🏆' },
    { id = 'referee',    text = 'Referee',          icon = '🟨' },
    { id = 'staff',      text = 'Football Staff',   icon = '👑' },
}
Config.MaxGivenTitles = 5      -- most titles an admin can hand to one player

-- every title an admin can pick: { id = '@something', text = '👑 shown text', label = 'name in the list' }
function Config.TitleList()
    local list = {}
    for _, c in ipairs(Config.Competitions) do
        list[#list + 1] = { id = '@champ_' .. c.id, label = c.name .. ' Champion', text = Config.ChampionIcon .. ' ' .. c.name .. ' Champion' }
    end
    for _, p in ipairs(Config.TitlePresets) do
        list[#list + 1] = { id = '@' .. p.id, label = p.text, text = (p.icon and (p.icon .. ' ') or '') .. p.text }
    end
    return list
end

-- Goal effects, played for everyone near the pitch in every mode (match, vs AI, tournament, practice, free play).
-- { particle asset, effect, where, height (m), scale, delay (ms) }
-- where: 'post' = at both goal posts, 'centre' = middle of the goal, 'front' = a few metres out in front of the goal
Config.GoalFireworks = true
Config.GoalFxRange = 150.0     -- players this close to the goal see the effects, even if they are not on a team
Config.GoalEffects = {
    { 'scr_indep_fireworks',     'scr_indep_firework_fountain',          'post',   0.0, 1.0,    0 },   -- fountains right at the posts
    { 'proj_indep_firework_v2',  'scr_firework_indep_repeat_burst_rwb',  'centre', 1.0, 1.0,    0 },   -- the original burst in the goal
    { 'scr_indep_fireworks',     'scr_indep_firework_starburst',         'post',   3.5, 1.0,  300 },
    { 'proj_indep_firework_v2',  'scr_firework_indep_repeat_burst_rwb',  'front',  6.0, 1.3,  700 },
    { 'scr_indep_fireworks',     'scr_indep_firework_trailburst',        'centre', 5.0, 1.0, 1100 },
}
Config.GoalResetMs = 4000      -- practice / free play: how long after a goal until the ball goes back to the centre

Config.Competitions = {
    { id = 'five',      name = '5-a-side',         size = 5,  level = 'beginner', slots = { GK = 1, DEF = 2, MID = 1, FWD = 1 } },
    { id = 'eight',     name = '8-a-side',         size = 8,  level = 'amateur',  slots = { GK = 1, DEF = 3, MID = 3, FWD = 1 } },
    { id = 'eleven',    name = '11-a-side',        size = 11, level = 'semipro',  slots = { GK = 1, DEF = 4, MID = 4, FWD = 2 } },
    { id = 'sunday',    name = 'Sunday League',    size = 11, level = 'semipro',  slots = { GK = 1, DEF = 4, MID = 4, FWD = 2 } },
    { id = 'champions', name = 'Champions League', size = 11, level = 'pro',      slots = { GK = 1, DEF = 4, MID = 4, FWD = 2 } },
}
Config.MateModel = 'a_m_y_runner_02'   -- your AI teammates
Config.BotModel = 'a_m_y_runner_01'
Config.CircleRadius = 6.0     -- size of the centre circle in the admin debug view
Config.Slide = { dict = 'missheistfbi3b_ig6_v2', name = 'rubble_slide_franklin', speed = 7.0, ms = 900 }

-- Positions players pick after clicking Join. slots = how many players per team can take it,
-- depth = how far from the centre spot towards their own goal they line up (0 = centre, 1 = goal line).
-- Only the Goalkeeper (id 'GK') can dive.
Config.Positions = {
    { id = 'GK',  name = 'Goalkeeper',  slots = 1, depth = 0.88 },
    { id = 'DEF', name = 'Defenders',   slots = 2, depth = 0.60 },
    { id = 'MID', name = 'Midfielders', slots = 2, depth = 0.33 },
    { id = 'FWD', name = 'Strikers',    slots = 2, depth = 0.14 },
}

-- Admin menu (/fbadmin). Give yourself permission in server.cfg, for example:
--   add_ace group.admin kvfootball.admin allow
Config.AdminAce = 'kvfootball.admin'
