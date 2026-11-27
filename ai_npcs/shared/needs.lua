-- ============================================================
--  AI NPCs — Needs System
--  Every persistent NPC has needs that decay over time and
--  generate goals when they cross urgency thresholds.
--
--  Needs are the ENGINE of autonomous behavior.
--  An NPC doesn't go to work because a script says so —
--  it goes because it NEEDS money, and money requires work.
-- ============================================================

AINPC_Needs = {}

-- ===========================
--  NEED DEFINITIONS
--  Each need:
--    value:   0-100 (100 = fully satisfied, 0 = critical)
--    decay:   points lost per in-game hour
--    urgencyThreshold: below this value, the need becomes urgent
--    criticalThreshold: below this, the need overrides almost everything
-- ===========================

AINPC_Needs.definitions = {
    hunger = {
        label = 'Hunger',
        decay = 8,              -- gets hungry over the day
        urgencyThreshold = 35,
        criticalThreshold = 15,
        -- When urgent, generates goal: find_food
        goalWhenUrgent = 'find_food',
        goalWhenCritical = 'find_food',
        -- How much actions restore
        restoration = {
            eat = 60,
            drink = 25,
        },
    },

    energy = {
        label = 'Energy',
        decay = 6,              -- gets tired over the day
        urgencyThreshold = 30,
        criticalThreshold = 10,
        goalWhenUrgent = 'rest',
        goalWhenCritical = 'sleep',
        restoration = {
            sleep = 100,
            rest = 40,
            nap = 60,
        },
    },

    money = {
        label = 'Money',
        decay = 0,              -- money doesn't decay; it's spent by actions
        urgencyThreshold = 20,  -- below $20 equivalent
        criticalThreshold = 5,
        goalWhenUrgent = 'earn_money',
        goalWhenCritical = 'earn_money',
        -- Money is special: it's an absolute value, not 0-100
        -- We track it separately and map to the 0-100 scale
        isAbsolute = true,
        restoration = {
            work_shift = 30,
            crime = 50,
            gift = 100,
        },
    },

    safety = {
        label = 'Safety',
        decay = 0,              -- doesn't decay on its own; drops from events
        urgencyThreshold = 40,
        criticalThreshold = 20,
        goalWhenUrgent = 'find_safety',
        goalWhenCritical = 'flee',
        restoration = {
            flee_to_safe = 80,
            call_police = 50,
            hide = 60,
            threat_removed = 100,
        },
    },

    social = {
        label = 'Social',
        decay = 5,              -- gets lonely over time
        urgencyThreshold = 30,
        criticalThreshold = 10,
        goalWhenUrgent = 'socialize',
        goalWhenCritical = 'socialize',
        restoration = {
            talk = 40,
            meet_friend = 70,
            attend_event = 60,
            drink_with_friends = 80,
        },
    },

    status = {
        label = 'Status/Respect',
        decay = 3,              -- slowly loses status if inactive
        urgencyThreshold = 25,
        criticalThreshold = 10,
        goalWhenUrgent = 'gain_status',
        goalWhenCritical = 'gain_status',
        -- Especially important for gang members, criminals, wealthy
        restoration = {
            commit_crime = 40,
            win_fight = 50,
            impress_someone = 30,
            buy_luxury = 35,
            defend_territory = 60,
        },
    },
}

-- ===========================
--  NEED PROFILES BY PERSONALITY
--  Different personalities weight needs differently.
--  A gang member cares more about status; a nervous civilian
--  cares more about safety; a businessman cares more about money.
-- ===========================

AINPC_Needs.profiles = {
    friendly_civilian = {
        weights = { hunger = 1.0, energy = 1.0, money = 1.0, safety = 1.2, social = 1.3, status = 0.5 },
        startingValues = { hunger = 70, energy = 80, money = 60, safety = 90, social = 65, status = 50 },
    },
    nervous_civilian = {
        weights = { hunger = 0.8, energy = 0.9, money = 0.8, safety = 2.0, social = 0.6, status = 0.3 },
        startingValues = { hunger = 60, energy = 70, money = 50, safety = 60, social = 40, status = 40 },
    },
    aggressive_civilian = {
        weights = { hunger = 1.0, energy = 1.0, money = 1.0, safety = 0.7, social = 0.8, status = 1.8 },
        startingValues = { hunger = 65, energy = 75, money = 50, safety = 80, social = 55, status = 60 },
    },
    businessman = {
        weights = { hunger = 0.7, energy = 0.9, money = 2.0, safety = 1.0, social = 1.0, status = 1.5 },
        startingValues = { hunger = 70, energy = 70, money = 80, safety = 85, social = 60, status = 75 },
    },
    criminal = {
        weights = { hunger = 1.0, energy = 1.0, money = 1.8, safety = 1.3, social = 0.8, status = 1.4 },
        startingValues = { hunger = 55, energy = 65, money = 40, safety = 60, social = 50, status = 55 },
    },
    gang_member = {
        weights = { hunger = 1.0, energy = 1.0, money = 1.2, safety = 0.8, social = 1.2, status = 2.2 },
        startingValues = { hunger = 55, energy = 70, money = 35, safety = 65, social = 70, status = 65 },
    },
    police_officer = {
        weights = { hunger = 0.8, energy = 1.0, money = 1.0, safety = 1.5, social = 0.7, status = 1.2 },
        startingValues = { hunger = 70, energy = 75, money = 65, safety = 80, social = 50, status = 60 },
    },
    corrupt_officer = {
        weights = { hunger = 0.8, energy = 0.9, money = 2.2, safety = 1.3, social = 0.8, status = 1.3 },
        startingValues = { hunger = 65, energy = 70, money = 70, safety = 75, social = 45, status = 60 },
    },
    paramedic = {
        weights = { hunger = 0.9, energy = 1.2, money = 0.9, safety = 1.4, social = 1.0, status = 0.8 },
        startingValues = { hunger = 65, energy = 60, money = 60, safety = 75, social = 55, status = 55 },
    },
    firefighter = {
        weights = { hunger = 1.0, energy = 1.3, money = 0.9, safety = 1.6, social = 1.0, status = 1.0 },
        startingValues = { hunger = 65, energy = 55, money = 55, safety = 80, social = 55, status = 60 },
    },
    taxi_driver = {
        weights = { hunger = 1.0, energy = 1.1, money = 1.5, safety = 1.0, social = 1.3, status = 0.6 },
        startingValues = { hunger = 60, energy = 65, money = 45, safety = 80, social = 60, status = 45 },
    },
    mechanic = {
        weights = { hunger = 1.0, energy = 1.1, money = 1.4, safety = 1.0, social = 1.0, status = 0.7 },
        startingValues = { hunger = 65, energy = 70, money = 50, safety = 80, social = 55, status = 50 },
    },
    shopkeeper = {
        weights = { hunger = 0.9, energy = 0.9, money = 1.6, safety = 1.3, social = 1.1, status = 0.8 },
        startingValues = { hunger = 70, energy = 75, money = 60, safety = 75, social = 60, status = 55 },
    },
    bartender = {
        weights = { hunger = 0.9, energy = 1.2, money = 1.3, safety = 1.0, social = 1.5, status = 0.9 },
        startingValues = { hunger = 65, energy = 60, money = 55, safety = 75, social = 70, status = 55 },
    },
    security_guard = {
        weights = { hunger = 1.0, energy = 1.1, money = 1.2, safety = 1.4, social = 0.8, status = 1.0 },
        startingValues = { hunger = 65, energy = 70, money = 50, safety = 80, social = 45, status = 50 },
    },
    homeless = {
        weights = { hunger = 2.0, energy = 1.5, money = 1.8, safety = 1.6, social = 1.0, status = 0.2 },
        startingValues = { hunger = 25, energy = 30, money = 10, safety = 30, social = 35, status = 20 },
    },
    wealthy_resident = {
        weights = { hunger = 0.6, energy = 0.7, money = 1.0, safety = 1.8, social = 1.2, status = 1.8 },
        startingValues = { hunger = 80, energy = 85, money = 95, safety = 90, social = 65, status = 85 },
    },
    journalist = {
        weights = { hunger = 0.8, energy = 1.0, money = 1.0, safety = 1.1, social = 1.3, status = 1.4 },
        startingValues = { hunger = 65, energy = 70, money = 55, safety = 70, social = 65, status = 60 },
    },
    informant = {
        weights = { hunger = 1.0, energy = 1.0, money = 2.0, safety = 2.0, social = 0.5, status = 0.4 },
        startingValues = { hunger = 60, energy = 65, money = 50, safety = 50, social = 35, status = 40 },
    },
}

-- Default profile for personalities without a specific one
AINPC_Needs.defaultProfile = {
    weights = { hunger = 1.0, energy = 1.0, money = 1.0, safety = 1.0, social = 1.0, status = 1.0 },
    startingValues = { hunger = 65, energy = 70, money = 55, safety = 80, social = 55, status = 50 },
}

-- ===========================
--  NEED STATE MANAGEMENT
-- ===========================

-- Initialize needs for an NPC based on personality
function AINPC_Needs.initialize(personalityType)
    local profile = AINPC_Needs.profiles[personalityType] or AINPC_Needs.defaultProfile
    local needs = {}

    for needName, def in pairs(AINPC_Needs.definitions) do
        needs[needName] = {
            value = profile.startingValues[needName] or 50,
            weight = profile.weights[needName] or 1.0,
            lastUpdate = GetGameTimer(),
        }
    end

    return needs
end

-- Decay needs over time (called by brain tick)
function AINPC_Needs.decay(needs, gameHoursElapsed)
    if not needs then return end
    local now = GetGameTimer()

    for needName, needState in pairs(needs) do
        local def = AINPC_Needs.definitions[needName]
        if def and def.decay > 0 then
            -- Decay proportional to time elapsed
            local decayAmount = def.decay * gameHoursElapsed * (needState.weight or 1.0)
            needState.value = math.max(0, needState.value - decayAmount)
        end
        needState.lastUpdate = now
    end
end

-- Restore a need by an action
function AINPC_Needs.restore(needs, needName, action)
    local def = AINPC_Needs.definitions[needName]
    local needState = needs and needs[needName]
    if not def or not needState then return end

    local amount = def.restoration and def.restoration[action] or 0
    if amount > 0 then
        needState.value = math.min(100, needState.value + amount)
    end
end

-- Drop a need by an event (e.g., safety drops when gunshot heard)
function AINPC_Needs.drop(needs, needName, amount)
    local needState = needs and needs[needName]
    if not needState then return end
    needState.value = math.max(0, needState.value - amount)
end

-- ===========================
--  URGENCY SCORING
--  Returns the most urgent need and its urgency score
--  Urgency = (100 - value) * weight, amplified if below critical
-- ===========================

function AINPC_Needs.getUrgentNeeds(needs)
    local urgent = {}

    for needName, needState in pairs(needs or {}) do
        local def = AINPC_Needs.definitions[needName]
        if def then
            local value = needState.value or 100
            local weight = needState.weight or 1.0
            local deficit = 100 - value
            local urgency = deficit * weight

            -- Amplify if below critical
            if value < def.criticalThreshold then
                urgency = urgency * 3.0
            elseif value < def.urgencyThreshold then
                urgency = urgency * 1.5
            end

            if urgency > 30 then  -- only include if meaningfully urgent
                urgent[#urgent + 1] = {
                    name = needName,
                    value = value,
                    weight = weight,
                    urgency = urgency,
                    isCritical = value < def.criticalThreshold,
                    isUrgent = value < def.urgencyThreshold,
                    goal = def.goalWhenUrgent,
                    criticalGoal = def.goalWhenCritical,
                }
            end
        end
    end

    -- Sort by urgency (highest first)
    table.sort(urgent, function(a, b) return a.urgency > b.urgency end)

    return urgent
end

-- Get the single most urgent need
function AINPC_Needs.getMostUrgent(needs)
    local urgent = AINPC_Needs.getUrgentNeeds(needs)
    return urgent[1] or nil
end

-- Get a summary of all needs for AI context
function AINPC_Needs.getSummary(needs)
    if not needs then return 'No needs data' end
    local parts = {}
    for needName, needState in pairs(needs) do
        local def = AINPC_Needs.definitions[needName]
        if def then
            local status = 'satisfied'
            if needState.value < def.criticalThreshold then
                status = 'CRITICAL'
            elseif needState.value < def.urgencyThreshold then
                status = 'urgent'
            end
            parts[#parts + 1] = string.format('%s: %d (%s)', def.label, math.floor(needState.value), status)
        end
    end
    return table.concat(parts, ', ')
end

-- ===========================
--  EXPORTS
-- ===========================

exports('InitializeNeeds', function(personalityType)
    return AINPC_Needs.initialize(personalityType)
end)

exports('GetUrgentNeeds', function(needs)
    return AINPC_Needs.getUrgentNeeds(needs)
end)

exports('GetMostUrgentNeed', function(needs)
    return AINPC_Needs.getMostUrgent(needs)
end)

_G.AINPC_Needs = AINPC_Needs
