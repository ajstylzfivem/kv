-- ---------------------------------------------------------------------------
-- Radial menu: "Ambulance" section, only for EMS who are ON DUTY.
-- (Needs kv-radial. If it is not running nothing happens, the rest of the job still works.)
-- ---------------------------------------------------------------------------
local KV = exports['kv-core']:GetCoreObject()

local emsNames = {}
for _, name in ipairs(Config.EMSJobs) do emsNames[name] = true end

-- the player's job, and whether they are on duty. dutyForce = what the server just told us, used until the player data catches up
local dutyForce = nil
local function jobInfo()
    local pd = KV.Functions.GetPlayerData()
    return pd and pd.job
end

local function isOnDuty()
    local job = jobInfo()
    if dutyForce ~= nil then
        if job and (job.onduty and true or false) == dutyForce then dutyForce = nil else return dutyForce end
    end
    return (job and job.onduty) and true or false
end

RegisterNetEvent('kv-ambulance:client:dutyChanged', function(on) dutyForce = on and true or false end)

local function onDutyEMS()
    local job = jobInfo()
    return (job and isOnDuty() and (emsNames[job.name] or job.type == 'ems')) and true or false
end

-- do they have an ambulance job right now (on duty or not)? Used to hide the Ambulance and EMS Test entries after switching jobs.
-- Config.Radial.HideOtherJobs = false brings the old behaviour back (admins / public vehicle users still see them).
local function hasEMSJob()
    if Config.Radial and Config.Radial.HideOtherJobs == false then return true end
    local job = jobInfo()
    return (job and (emsNames[job.name] or job.type == 'ems')) and true or false
end

-- clock on / off duty entry (Config.Duty): shown for every job except the ones in Config.Duty.IgnoreJobs
local function dutyShown()
    local D = Config.Duty
    if not (D and D.Enabled) then return false end
    local job = jobInfo()
    -- no job data yet: still show it, the server decides what happens
    if job and job.name then
        for _, name in ipairs(D.IgnoreJobs or {}) do
            if job.name == name then return false end
        end
    end
    return true
end

-- admins (asked from the server, which decides): a separate "EMS Test" section
local isAdminCached, adminAsked = false, 0

local function refreshAdmin()
    adminAsked = GetGameTimer()
    KV.Functions.TriggerCallback('kv-ambulance:isAdmin', function(ok)
        isAdminCached = ok and true or false
    end)
end

local function adminNow()
    if GetGameTimer() - adminAsked > 5000 then refreshAdmin() end
    return isAdminCached
end

-- may this player see the Vehicles sub menu? (onDuty = they already count as EMS / admin)
local function vehiclesFor(onDuty)
    local V = Config.Vehicles
    if not (V and V.Enabled) then return false end
    return (not V.RequireDuty) or onDuty
end

-- ---------------------------------------------------------------------------
-- Vehicles menu. kv-radial shows at most 8 options per ring, so the stretcher / ambulance entries sit one level down.
-- Entries with branch = true open another level; every other entry calls onChild with its id.
-- ---------------------------------------------------------------------------
-- Escort and Carry sit on the main Ambulance page
local function escortCarry()
    local st = KVA_TransportState and KVA_TransportState() or {}
    return {
        { id = 'veh_escort', label = st.escort and 'Let go' or 'Escort', icon = 'user', hint = 'Walk the closest patient with you' },
        { id = 'veh_carry',  label = st.carry and 'Put down' or 'Carry',         icon = 'user', hint = 'Pick up the closest patient' },
    }
end

local function vehicleTop()
    local st = KVA_TransportState and KVA_TransportState() or {}
    return {
        { id = 'veh_in_vehicle',  label = 'Seat in',      icon = 'car', hint = 'Any vehicle or ambulance. Stand at the boot to put them in the boot' },
        { id = 'veh_out_vehicle', label = 'Seat out', icon = 'car', hint = 'Any vehicle, ambulance or boot. Stand at the boot to take them out of it' },
        { id = 'veh_medic_bag',   label = 'Medic bag',  icon = 'medic', hint = 'Stand at the back of an ambulance' },
        { id = 'ambulance',       label = 'Stretcher',        icon = 'medic', branch = true, hint = 'Pull out, push and load the stretcher' },
    }
end

local function vehicleAmbulance()
    local st = KVA_TransportState and KVA_TransportState() or {}
    local c = {}
    if st.stretcher then
        c[#c + 1] = { id = 'veh_stretcher_push',  label = st.pushing and 'Stop push' or 'Push', icon = 'medic', hint = 'Wheel the stretcher along' }
        c[#c + 1] = { id = 'veh_stretcher_place', label = 'Place on',   icon = 'medic', hint = 'Lay the closest patient on it' }
        c[#c + 1] = { id = 'veh_stretcher_take',  label = 'Take off', icon = 'medic', hint = 'Lift the patient off it' }
        c[#c + 1] = { id = 'veh_stretcher_away',  label = 'Put away',         icon = 'medic', hint = 'Load it into the ambulance (a patient on it is seated like Put in vehicle)' }
    else
        c[#c + 1] = { id = 'veh_stretcher_out', label = 'Pull out', icon = 'medic', hint = 'Stand at the back of an ambulance' }
    end
    return c
end

-- `rel` = the ids opened below the Vehicles entry
local function vehicleLevel(rel)
    if rel[1] == 'ambulance' then return vehicleAmbulance() end
    return vehicleTop()
end

-- Config.Vehicles.Menu: 'nested'   = a "Vehicles" sub menu inside Ambulance
--                       'separate' = its own "Vehicles" entry on the main ring
local function nested() return not (Config.Vehicles and Config.Vehicles.Menu == 'separate') end

local function onVehicleChild(id)
    CreateThread(function()
        Wait(0)
        exports['kv-radial']:Close()
        if type(id) == 'string' and id:sub(1, 4) == 'veh_' and KVA_Transport then
            KVA_Transport(id:sub(5))
        end
    end)
end

-- PUBLIC "Move person" entry (Config.Public): everybody, on the main ring.
-- First page: Escort, Carry and a "Vehicles" category. Vehicles: put in / take out of a seat, put in / take out of the boot.
local function publicMenu(path)
    local st = KVA_TransportState and KVA_TransportState() or {}
    if path and path[1] == 'vehicles' then
        return {
            { id = 'veh_in_vehicle',  label = 'Seat in',      icon = 'car', hint = 'Put the closest person (or the one you are holding) in a free seat' },
            { id = 'veh_out_vehicle', label = 'Seat out', icon = 'car', hint = 'Take someone out of the closest vehicle' },
            { id = 'veh_in_boot',     label = 'Boot in',         icon = 'car', hint = 'Stand at the boot of a vehicle' },
            { id = 'veh_out_boot',    label = 'Boot out',    icon = 'car', hint = 'Stand at the boot of a vehicle' },
        }
    end
    return {
        { id = 'veh_escort', label = st.escort and 'Let go' or 'Escort', icon = 'user', hint = 'Walk the closest person with you' },
        { id = 'veh_carry',  label = st.carry and 'Put down' or 'Carry',         icon = 'user', hint = 'Pick up the closest person' },
        { id = 'vehicles',   label = 'Vehicles', icon = Config.Vehicles.Icon or 'car', branch = true, hint = 'Put in / take out of a vehicle or the boot' },
    }
end

local function publicOn()
    return Config.Vehicles and Config.Vehicles.Enabled and Config.Public and Config.Public.Enabled
end

local function rest(path, from)
    local out = {}
    for i = from, #path do out[#out + 1] = path[i] end
    return out
end

-- Escort / Carry / Vehicles directly on the main ring (Config.Public.OnMainRing).
-- kv-radial accepts a function as the label (so it can switch to "Let go" / "Put down") and onSelect for a direct click.
local function addMainRing()
    local function leaf(key, order, id, label)
        exports['kv-radial']:AddItem(key, { label = label, icon = 'user', order = order, canShow = publicOn, onSelect = function() onVehicleChild(id) end })
    end
    leaf('kv_escort', 6, 'veh_escort', function()
        local st = KVA_TransportState and KVA_TransportState() or {}
        return st.escort and 'Let go' or 'Escort'
    end)
    leaf('kv_carry', 7, 'veh_carry', function()
        local st = KVA_TransportState and KVA_TransportState() or {}
        return st.carry and 'Put down' or 'Carry'
    end)
    exports['kv-radial']:AddItem('kv_move_vehicles', {
        label = 'Vehicles',
        icon = Config.Vehicles.Icon or 'car',
        order = 8,
        canShow = publicOn,
        children = function() return publicMenu({ 'vehicles' }) end,
        onChild = function(_, id) onVehicleChild(id) end,
    })
end

local function mainRingOn()
    return publicOn() and Config.Public.OnMainRing ~= false
end

local function register()
    if GetResourceState('kv-radial') ~= 'started' then return end
    exports['kv-radial']:AddItem('kv_ambulance_admin', {
        label = 'EMS Test',
        icon = 'gear',
        order = 11,
        canShow = function()
            if not hasEMSJob() then return false end                        -- switched away from the ambulance job: hidden
            if GetGameTimer() - adminAsked > 5000 then refreshAdmin() end   -- the answer is ready by the next time it opens
            return isAdminCached
        end,
        children = function()
            return {
                { id = 'self',  label = 'Examine',   icon = 'user',  hint = 'Open the status screen on yourself' },
                { id = 'arrest', label = 'Test CPR',    icon = 'medic', hint = 'Fake a cardiac arrest on yourself, then Examine me' },
                { id = 'wound', label = 'Wounds',   icon = 'medic', hint = 'Give yourself 3 random wounds' },
                { id = 'clear', label = 'Clear', icon = 'trash', hint = 'Remove all your wounds' },
            }
        end,
        onChild = function(_, id)
            if id == 'self' then
                CreateThread(function()
                    Wait(0)
                    exports['kv-radial']:Close()
                    KVA_CheckStatus(true)
                end)
            elseif id == 'arrest' then
                TriggerServerEvent('kv-ambulance:server:adminArrest')
            elseif id == 'wound' then
                TriggerServerEvent('kv-ambulance:server:adminWound')
            elseif id == 'clear' then
                TriggerServerEvent('kv-ambulance:server:adminClear')
            end
        end,
    })
    if Config.Duty and Config.Duty.Enabled then
        local duty = {
            label = function() return isOnDuty() and 'Clock off' or 'Clock on' end,
            icon = 'gear',
            order = 12,
            canShow = dutyShown,
            onSelect = function() TriggerServerEvent('kv-ambulance:server:toggleDuty') end,
        }
        local placed = false
        if Config.Duty.Parent then   -- inside an existing menu (General); needs the updated kv-radial
            placed = pcall(function() exports['kv-radial']:AddChild(Config.Duty.Parent, 'kv_duty', duty) end)
        end
        if placed then
            exports['kv-radial']:RemoveItem('kv_duty')
        else
            exports['kv-radial']:AddItem('kv_duty', duty)   -- its own slot on the main ring
            if Config.Duty.Parent then
                print(('[kv-ambulance] Clock on / off is on the main ring: kv-radial has no AddChild export (install kv-radial 1.1.0 and restart it), so it could not go into "%s"'):format(tostring(Config.Duty.Parent)))
            end
        end
    else
        exports['kv-radial']:RemoveItem('kv_duty')
        if Config.Duty and Config.Duty.Parent then pcall(function() exports['kv-radial']:RemoveChild(Config.Duty.Parent, 'kv_duty') end) end
    end

    if publicOn() and mainRingOn() then
        exports['kv-radial']:RemoveItem('kv_move')
        addMainRing()
    elseif publicOn() then
        for _, k in ipairs({ 'kv_escort', 'kv_carry', 'kv_move_vehicles' }) do exports['kv-radial']:RemoveItem(k) end
        exports['kv-radial']:AddItem('kv_move', {
            label = Config.Public.Label or 'Move',
            icon = Config.Public.Icon or 'user',
            order = 8,
            canShow = publicOn,
            children = function(path) return publicMenu(type(path) == 'table' and path or {}) end,
            onChild = function(_, id) onVehicleChild(id) end,
        })
    else
        for _, k in ipairs({ 'kv_move', 'kv_escort', 'kv_carry', 'kv_move_vehicles' }) do exports['kv-radial']:RemoveItem(k) end
    end
    exports['kv-radial']:AddItem('kv_ambulance', {
        label = 'Ambulance',
        icon = 'medic',
        order = 10,
        canShow = function()
            if not hasEMSJob() then return false end                        -- switched away from the ambulance job: hidden
            if onDutyEMS() or adminNow() then return true end
            return vehiclesFor(false)
        end,
        children = function(path)
            path = type(path) == 'table' and path or {}
            -- one level into Vehicles (or deeper)
            if path[1] == 'vehicles' then
                if not (nested() and vehiclesFor(onDutyEMS() or adminNow())) then return {} end
                return vehicleLevel(rest(path, 2))
            end
            -- Radio (from kv-radio) sits inside Ambulance, at the top
            if path[1] == 'radio' then
                local ok, items = pcall(function() return exports['kv-radio']:RadialChildren(rest(path, 2)) end)
                return ok and items or {}
            end
            local list = {}
            do
                local ok, has = pcall(function()
                    return GetResourceState('kv-radio') == 'started' and exports['kv-radio']:InAmbulanceMenu() and exports['kv-radio']:HasRadio()
                end)
                if ok and has then
                    list[#list + 1] = { id = 'radio', label = 'Radio', icon = 'phone', branch = true, hint = 'Channels' }
                end
            end
            if onDutyEMS() or adminNow() then
                list[#list + 1] = { id = 'check', label = 'Check status', icon = 'medic', hint = 'Examine the closest patient' }
                if Config.Revive and Config.Revive.Quick then
                    list[#list + 1] = { id = 'revive', label = 'Revive', icon = 'medic', hint = 'Bring the closest patient (no pulse) back straight away' }
                end
            end
            if vehiclesFor(onDutyEMS() or adminNow()) then
                for _, e in ipairs(escortCarry()) do list[#list + 1] = e end
            end
            if nested() and vehiclesFor(onDutyEMS() or adminNow()) then
                list[#list + 1] = { id = 'vehicles', label = 'Vehicles', icon = Config.Vehicles.Icon or 'car', branch = true, hint = 'Move patients' }
            end
            return list
        end,
        onChild = function(_, id)
            if type(id) == 'string' and id:sub(1, 6) == 'radio_' then
                local ok, handled = pcall(function() return exports['kv-radio']:RadialSelect(id) end)
                if ok and handled then
                    CreateThread(function() Wait(0) exports['kv-radial']:Close() end)
                end
                return
            end
            if id == 'check' then
                CreateThread(function()
                    Wait(0)
                    exports['kv-radial']:Close()
                    KVA_CheckStatus()
                end)
            elseif id == 'revive' then
                CreateThread(function()
                    Wait(0)
                    exports['kv-radial']:Close()
                    KVA_QuickRevive()
                end)
            else
                onVehicleChild(id)
            end
        end,
    })
    if Config.Vehicles and Config.Vehicles.Enabled and not nested() then
        exports['kv-radial']:AddItem('kv_vehicles', {
            label = 'Vehicles',
            icon = Config.Vehicles.Icon or 'car',
            order = 9,
            canShow = function()
                return vehiclesFor(onDutyEMS() or adminNow())
            end,
            children = function(path) return vehicleLevel(type(path) == 'table' and path or {}) end,
            onChild = function(_, id) onVehicleChild(id) end,
        })
    else
        exports['kv-radial']:RemoveItem('kv_vehicles')
    end
end

CreateThread(function()
    while GetResourceState('kv-radial') ~= 'started' do Wait(500) end
    register()
    refreshAdmin()
end)

-- kv-radial restarted: it forgot our entry
AddEventHandler('onClientResourceStart', function(res)
    if res == 'kv-radial' then
        Wait(500)
        register()
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and GetResourceState('kv-radial') == 'started' then
        exports['kv-radial']:RemoveItem('kv_ambulance')
        exports['kv-radial']:RemoveItem('kv_ambulance_admin')
        exports['kv-radial']:RemoveItem('kv_vehicles')
        for _, k in ipairs({ 'kv_move', 'kv_escort', 'kv_carry', 'kv_move_vehicles', 'kv_duty' }) do exports['kv-radial']:RemoveItem(k) end
    end
end)

-- /ambradial: prints why the Ambulance section is (not) showing on the radial menu. Check F8.
RegisterCommand('ambradial', function()
    local pd = KV.Functions.GetPlayerData()
    local job = pd and pd.job
    local lines = {
        ('kv-radial state: %s'):format(GetResourceState('kv-radial')),
        ('job: name=%s type=%s onduty=%s'):format(tostring(job and job.name), tostring(job and job.type), tostring(job and job.onduty)),
        ('Config.EMSJobs: %s'):format(table.concat(Config.EMSJobs, ', ')),
        ('counts as on-duty EMS: %s'):format(tostring(onDutyEMS())),
    }
    for _, l in ipairs(lines) do print('[kv-ambulance] ' .. l) end
    KVA.notify(table.concat(lines, '<br>'), 'info', 12000)
    register()   -- also (re)adds the radial entry
end, false)

-- /testcpr (admins): toggles a simulated cardiac arrest on yourself, then opens the status screen so you can press Start CPR
RegisterCommand('testcpr', function()
    TriggerServerEvent('kv-ambulance:server:adminArrest')
    Wait(400)
    KVA_CheckStatus(true)
end, false)
