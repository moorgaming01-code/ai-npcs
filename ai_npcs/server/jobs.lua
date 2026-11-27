-- ============================================================
--  AI NPCs — Jobs & Occupations System
--  Manages NPC employment, income, and workplace behavior
-- ============================================================

AINPC_Jobs = {}

local JobsState = {
    occupations = {},         -- [npcId] = { type, workplace, schedule, income, faction }
    businesses = {},          -- [businessId] = { name, coords, type, employees, revenue }
    initialized = false,
}

-- ===========================
--  OCCUPATION DEFINITIONS
-- ===========================

AINPC_Jobs.occupations = {
    -- Service jobs
    { id = 'taxi_driver',    label = 'Taxi Driver',     income = 'working', schedule = 'day',    workplace = 'taxi_stand' },
    { id = 'mechanic',       label = 'Mechanic',        income = 'working', schedule = 'day',    workplace = 'auto_shop' },
    { id = 'shopkeeper',     label = 'Shopkeeper',      income = 'working', schedule = 'day',    workplace = 'convenience_store' },
    { id = 'bartender',      label = 'Bartender',       income = 'working', schedule = 'night',  workplace = 'bar' },
    { id = 'security_guard', label = 'Security Guard',  income = 'working', schedule = 'flex',   workplace = 'assigned' },

    -- Professional jobs
    { id = 'police_officer', label = 'Police Officer',  income = 'middle',  schedule = 'shift',  workplace = 'police_station' },
    { id = 'paramedic',      label = 'Paramedic',       income = 'middle',  schedule = 'shift',  workplace = 'hospital' },
    { id = 'firefighter',    label = 'Firefighter',     income = 'middle',  schedule = 'shift',  workplace = 'fire_station' },

    -- Business
    { id = 'businessman',    label = 'Businessman',     income = 'wealthy', schedule = 'day',    workplace = 'office' },

    -- Marginalized
    { id = 'homeless',       label = 'Homeless',        income = 'poor',    schedule = 'none',   workplace = nil },

    -- Criminal
    { id = 'criminal',       label = 'Street Criminal', income = 'poor',    schedule = 'night',  workplace = nil },
    { id = 'gang_member',    label = 'Gang Member',     income = 'poor',    schedule = 'flex',   workplace = 'gang_hq' },

    -- Other
    { id = 'journalist',     label = 'Journalist',      income = 'middle',  schedule = 'flex',   workplace = 'news_office' },
    { id = 'informant',      label = 'Informant',       income = 'working', schedule = 'flex',   workplace = nil },
}

-- Workplace locations (major Los Santos locations)
AINPC_Jobs.workplaces = {
    taxi_stand = {
        { name = 'Downtown Taxi Stand', coords = vector3(903.0, -171.0, 74.0) },
        { name = 'Vinewood Taxi Stand', coords = vector3(638.0, 27.0, 81.0) },
    },
    auto_shop = {
        { name = 'LS Customs', coords = vector3(-362.0, -131.0, 38.0) },
        { name = 'Hayes Auto', coords = vector3(473.0, -1311.0, 29.0) },
    },
    convenience_store = {
        { name = 'Limited Ltd', coords = vector3(-47.0, -1757.0, 29.0) },
        { name = '247 Supermarket', coords = vector3(24.0, -1347.0, 29.0) },
        { name = 'Rob\'s Liquor', coords = vector3(1135.0, -982.0, 47.0) },
    },
    bar = {
        { name = 'Bahama Mamas', coords = vector3(-818.0, -1023.0, 14.0) },
        { name = 'Vanilla Unicorn', coords = vector3(128.0, -1293.0, 29.0) },
        { name = 'Tequi-la-la', coords = vector3(-559.0, 287.0, 82.0) },
    },
    police_station = {
        { name = 'Mission Row PD', coords = vector3(428.0, -984.0, 30.0) },
        { name = 'Vinewood PD', coords = vector3(639.0, 6.0, 82.0) },
        { name = 'Sandy Shores SD', coords = vector3(1853.0, 3680.0, 34.0) },
    },
    hospital = {
        { name = 'Pillbox Hospital', coords = vector3(307.0, -1432.0, 30.0) },
        { name = 'Sandy Shores Medical', coords = vector3(1820.0, 3682.0, 34.0) },
    },
    fire_station = {
        { name = 'LS Fire Station', coords = vector3(1174.0, -1463.0, 35.0) },
    },
    office = {
        { name = 'Maze Bank Tower', coords = vector3(-75.0, -826.0, 243.0) },
        { name = 'FIB Building', coords = vector3(136.0, -762.0, 246.0) },
    },
    news_office = {
        { name = 'Weazel News', coords = vector3(-583.0, -929.0, 24.0) },
    },
    gang_hq = {
        { name = 'Ballas HQ', coords = vector3(105.0, -1950.0, 20.0) },
        { name = 'Families HQ', coords = vector3(-180.0, -1600.0, 30.0) },
        { name = 'Vagos HQ', coords = vector3(340.0, -2100.0, 20.0) },
    },
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    while not AINPC_Manager do Wait(500) end
    JobsState.initialized = true

    -- Economy update loop
    if AINPC_Config.economy.enabled then
        CreateThread(function()
            while true do
                Wait(AINPC_Config.economy.updateInterval * 1000)
                AINPC_Jobs.processEconomy()
            end
        end)
    end

    AINPC_Utils.log('Jobs system initialized')
end)

-- ===========================
--  ASSIGN OCCUPATION
-- ===========================

function AINPC_Jobs.assignOccupation(npcId, occupationId, customWorkplace)
    local npc = AINPC_Manager.getNPC(npcId)
    if not npc then return false end

    local occupation = nil
    for _, occ in ipairs(AINPC_Jobs.occupations) do
        if occ.id == occupationId then
            occupation = occ
            break
        end
    end

    if not occupation then
        AINPC_Utils.warn('Unknown occupation: ' .. tostring(occupationId))
        return false
    end

    -- Determine workplace
    local workplace = nil
    if customWorkplace then
        workplace = customWorkplace
    elseif occupation.workplace then
        local locations = AINPC_Jobs.workplaces[occupation.workplace]
        if locations and #locations > 0 then
            local loc = locations[math.random(1, #locations)]
            workplace = { name = loc.name, coords = loc.coords }
        end
    end

    -- Determine income bracket
    local incomeBracket = AINPC_Config.economy.incomeBrackets[occupation.income] or AINPC_Config.economy.incomeBrackets.working
    local income = math.random(incomeBracket.min, incomeBracket.max)

    -- Determine home location (random residential area, away from workplace)
    local homeCoords = AINPC_Jobs._generateHomeLocation(workplace)

    -- Build schedule
    local schedule = AINPC_Jobs.buildSchedule(occupation.schedule, workplace, homeCoords)

    JobsState.occupations[npcId] = {
        type = occupation.id,
        label = occupation.label,
        workplace = workplace,
        home = homeCoords,
        schedule = schedule,
        income = income,
        incomeBracket = occupation.income,
        faction = npc.faction,
    }

    -- Update NPC identity
    npc.occupation = occupation.label
    npc.home = homeCoords
    npc.work = workplace and workplace.coords or nil
    npc.identity.financial = occupation.income

    AINPC_Utils.debug(('Assigned occupation %s to NPC %s'):format(occupation.label, npcId))
    return true
end

-- Generate a home location in a residential area
function AINPC_Jobs._generateHomeLocation(workplace)
    -- Major residential areas in Los Santos
    local residentialAreas = {
        vector3(-195.0, -840.0, 30.0),    -- Legion Square area
        vector3(220.0, -860.0, 30.0),     -- Mirror Park area
        vector3(-1050.0, -470.0, 36.0),   -- Vinewood Hills
        vector3(-1500.0, 500.0, 54.0),    -- Richman
        vector3(900.0, -2200.0, 30.0),    -- Davis
        vector3(-300.0, -1500.0, 30.0),   -- Little Seoul
    }

    -- Pick a random residential area, with some offset
    local base = residentialAreas[math.random(1, #residentialAreas)]
    local offsetX = math.random(-100, 100)
    local offsetY = math.random(-100, 100)
    return vector3(base.x + offsetX, base.y + offsetY, base.z)
end

-- ===========================
--  SCHEDULE GENERATION
-- ===========================

function AINPC_Jobs.buildSchedule(scheduleType, workplace, home)
    if scheduleType == 'none' or not workplace then
        -- No schedule (homeless, unemployed criminal)
        return {
            { time = 8,  action = 'wander',  location = 'random' },
            { time = 12, action = 'wander',  location = 'random' },
            { time = 18, action = 'wander',  location = 'random' },
            { time = 22, action = 'rest',    location = 'current' },
        }
    end

    local baseSchedule = AINPC_Config.schedules.defaultSchedule
    local schedule = {}

    for _, entry in ipairs(baseSchedule) do
        local time = entry.time
        -- Add variation
        local variation = math.random(-AINPC_Config.schedules.timeVariation, AINPC_Config.schedules.timeVariation) / 60
        time = math.max(0, math.min(23, math.floor(time + variation)))

        local location = entry.location
        local coords = nil

        if location == 'home' then
            coords = home
        elseif location == 'work' then
            coords = workplace.coords
        elseif location == 'nearby' then
            -- Pick a location near workplace
            if workplace.coords then
                coords = vector3(
                    workplace.coords.x + math.random(-50, 50),
                    workplace.coords.y + math.random(-50, 50),
                    workplace.coords.z
                )
            end
        elseif location == 'transit' then
            -- Midpoint between home and work
            if home and workplace.coords then
                coords = vector3(
                    (home.x + workplace.coords.x) / 2,
                    (home.y + workplace.coords.y) / 2,
                    (home.z + workplace.coords.z) / 2
                )
            end
        end

        schedule[#schedule + 1] = {
            time = time,
            action = entry.action,
            location = location,
            coords = coords,
        }
    end

    -- Night shift adjustments
    if scheduleType == 'night' then
        for _, entry in ipairs(schedule) do
            entry.time = (entry.time + 12) % 24
        end
    end

    return schedule
end

-- ===========================
--  GET CURRENT SCHEDULE ACTION
-- ===========================

function AINPC_Jobs.getCurrentAction(npcId)
    local job = JobsState.occupations[npcId]
    if not job or not job.schedule then return nil end

    local currentHour = AINPC_WorldTime and AINPC_WorldTime.getHours() or 12
    local currentAction = nil
    local nextAction = nil

    for i, entry in ipairs(job.schedule) do
        if entry.time <= currentHour then
            currentAction = entry
        end
        if entry.time > currentHour and not nextAction then
            nextAction = entry
        end
    end

    -- If no next action found, wrap to first of tomorrow
    if not nextAction then
        nextAction = job.schedule[1]
    end

    return {
        current = currentAction,
        next = nextAction,
        occupation = job.label,
        workplace = job.workplace,
        home = job.home,
    }
end

-- ===========================
--  ECONOMY PROCESSING
-- ===========================

function AINPC_Jobs.processEconomy()
    if not AINPC_Config.economy.enabled then return end

    local totalIncome = 0
    local count = 0

    for npcId, job in pairs(JobsState.occupations) do
        -- NPCs earn income
        job.balance = (job.balance or 0) + job.income
        totalIncome = totalIncome + job.income
        count = count + 1

        -- NPCs spend money (simplified)
        local spendCategories = AINPC_Config.economy.spendingCategories
        local spending = math.floor(job.income * 0.7)  -- 70% goes to spending
        job.balance = job.balance - spending

        -- Criminal NPCs may gain extra from crime
        if job.type == 'criminal' or job.type == 'gang_member' then
            if math.random() < 0.3 then
                local crimeIncome = math.random(50, 500)
                job.balance = job.balance + crimeIncome
            end
        end
    end

    AINPC_Utils.debug(('Economy processed: %d NPCs, total income $%d'):format(count, totalIncome))
end

-- ===========================
--  BUSINESS SYSTEM (lightweight)
-- ===========================

function AINPC_Jobs.registerBusiness(businessId, data)
    JobsState.businesses[businessId] = {
        id = businessId,
        name = data.name,
        coords = data.coords,
        type = data.type,
        employees = data.employees or {},
        revenue = data.revenue or 0,
        expenses = data.expenses or 0,
    }
end

function AINPC_Jobs.getBusiness(businessId)
    return JobsState.businesses[businessId]
end

function AINPC_Jobs.getBusinessesNear(coords, radius)
    local results = {}
    for _, business in pairs(JobsState.businesses) do
        if business.coords and AINPC_Utils.distance(coords, business.coords) <= radius then
            results[#results + 1] = business
        end
    end
    return results
end

-- ===========================
--  HELPERS
-- ===========================

function AINPC_Jobs.getOccupation(npcId)
    return JobsState.occupations[npcId]
end

function AINPC_Jobs.getStats()
    local stats = { totalEmployed = 0, byType = {} }
    for _, job in pairs(JobsState.occupations) do
        stats.totalEmployed = stats.totalEmployed + 1
        stats.byType[job.type] = (stats.byType[job.type] or 0) + 1
    end
    return stats
end

-- ===========================
--  EXPORTS
-- ===========================

exports('AssignOccupation', function(npcId, occupationId, workplace)
    return AINPC_Jobs.assignOccupation(npcId, occupationId, workplace)
end)

exports('GetCurrentAction', function(npcId)
    return AINPC_Jobs.getCurrentAction(npcId)
end)

exports('GetOccupation', function(npcId)
    return AINPC_Jobs.getOccupation(npcId)
end)

exports('GetBusinessesNear', function(coords, radius)
    return AINPC_Jobs.getBusinessesNear(coords, radius)
end)

_G.AINPC_Jobs = AINPC_Jobs
