-- ============================================================
--  AI NPCs — Goals System
--  Goals are generated from needs, personality, relationships,
--  and world events. They compete for priority and drive
--  the NPC's decision-making.
--
--  A goal is NOT an action. A goal is a desired outcome.
--  The decision engine figures out which action achieves it.
--
--  Example:
--    Need: hunger (critical)
--    Goal: find_food
--    Possible actions: go_to_restaurant, buy_snack, steal_food, beg
--    Chosen action: go_to_restaurant (based on personality + money)
-- ============================================================

AINPC_Goals = {}

-- ===========================
--  GOAL DEFINITIONS
--  Each goal defines:
--    - what need it addresses
--    - base priority
--    - possible actions to achieve it
--    - success/failure consequences
--    - whether it requires LLM reasoning or can be handled locally
-- ===========================

AINPC_Goals.definitions = {
    -- ====================
    --  SURVIVAL GOALS
    -- ====================
    find_food = {
        label = 'Find Food',
        needAddressed = 'hunger',
        basePriority = 80,
        -- Actions sorted by preference (decision engine picks based on context)
        actions = { 'eat', 'drink', 'shop', 'beg', 'steal_food' },
        -- Can be handled locally (no LLM needed)
        requiresLLM = false,
        onSuccess = { needRestored = { hunger = 60 } },
        onFailure = { needDrop = { hunger = 5 }, emotionChange = 'sad' },
    },

    rest = {
        label = 'Rest',
        needAddressed = 'energy',
        basePriority = 70,
        actions = { 'go_home', 'sit_down', 'idle' },
        requiresLLM = false,
        onSuccess = { needRestored = { energy = 40 } },
        onFailure = {},
    },

    sleep = {
        label = 'Sleep',
        needAddressed = 'energy',
        basePriority = 95,       -- very high when energy is critical
        actions = { 'go_home', 'sleep' },
        requiresLLM = false,
        onSuccess = { needRestored = { energy = 100 } },
        onFailure = {},
    },

    -- ====================
    --  SAFETY GOALS
    -- ====================
    find_safety = {
        label = 'Find Safety',
        needAddressed = 'safety',
        basePriority = 85,
        actions = { 'flee', 'hide', 'call_police', 'run' },
        requiresLLM = false,     -- reflex: don't need LLM to run from danger
        onSuccess = { needRestored = { safety = 60 } },
        onFailure = { needDrop = { safety = 20 }, emotionChange = 'panicked' },
    },

    flee = {
        label = 'Flee to Safety',
        needAddressed = 'safety',
        basePriority = 100,      -- highest possible; overrides everything
        actions = { 'run', 'flee', 'drive_away', 'hide' },
        requiresLLM = false,
        onSuccess = { needRestored = { safety = 80 } },
        onFailure = { emotionChange = 'panicked' },
    },

    -- ====================
    --  ECONOMIC GOALS
    -- ====================
    earn_money = {
        label = 'Earn Money',
        needAddressed = 'money',
        basePriority = 65,
        -- Actions depend heavily on personality:
        --   law-abiding: go_to_work
        --   criminal: commit_crime, deal_drugs
        --   homeless: beg
        actions = { 'go_to_work', 'commit_crime', 'beg', 'deal' },
        requiresLLM = false,     -- routine: go to work is local
        onSuccess = { needRestored = { money = 30 } },
        onFailure = { needDrop = { money = 5 }, emotionChange = 'stressed' },
    },

    keep_job = {
        label = 'Keep My Job',
        needAddressed = nil,     -- not tied to a single need; it's a life goal
        basePriority = 60,
        actions = { 'go_to_work', 'work', 'commute' },
        requiresLLM = false,
        onSuccess = { needRestored = { money = 20, status = 5 } },
        onFailure = { needDrop = { money = 30, status = 15 }, emotionChange = 'stressed' },
    },

    pay_rent = {
        label = 'Pay Rent',
        needAddressed = 'money',
        basePriority = 75,
        actions = { 'go_to_work', 'earn_money', 'withdraw_cash' },
        requiresLLM = false,
        onSuccess = { needRestored = { safety = 20 } },  -- having housing = safety
        onFailure = { needDrop = { safety = 30 }, emotionChange = 'fearful' },
    },

    -- ====================
    --  SOCIAL GOALS
    -- ====================
    socialize = {
        label = 'Socialize',
        needAddressed = 'social',
        basePriority = 50,
        actions = { 'meet_npc', 'talk', 'drink', 'attend_event' },
        requiresLLM = false,
        onSuccess = { needRestored = { social = 60 } },
        onFailure = {},
    },

    talk_npc = {
        label = 'Talk to Someone Nearby',
        needAddressed = 'social',
        basePriority = 35,
        actions = { 'talk_npc', 'meet_npc' },
        requiresLLM = false,
        onSuccess = { needRestored = { social = 35 } },
        onFailure = {},
    },

    smoke = {
        label = 'Take a Smoke Break',
        needAddressed = nil,
        basePriority = 20,
        actions = { 'smoke' },
        requiresLLM = false,
        onSuccess = { needRestored = { stress = 8 } },
        onFailure = {},
    },

    meet_friend = {
        label = 'Meet a Friend',
        needAddressed = 'social',
        basePriority = 55,
        actions = { 'meet_npc', 'go_to_bar', 'talk' },
        requiresLLM = false,
        onSuccess = { needRestored = { social = 70 } },
        onFailure = { emotionChange = 'sad' },
    },

    -- ====================
    --  STATUS GOALS
    -- ====================
    gain_status = {
        label = 'Gain Status/Respect',
        needAddressed = 'status',
        basePriority = 55,
        -- Very personality-dependent:
        --   gang member: fight, claim territory
        --   businessman: close deal, impress client
        --   criminal: commit crime
        actions = { 'commit_crime', 'win_fight', 'impress_someone', 'buy_luxury' },
        requiresLLM = true,     -- complex social reasoning: how to gain status?
        onSuccess = { needRestored = { status = 40 } },
        onFailure = { needDrop = { status = 10 }, emotionChange = 'angry' },
    },

    defend_territory = {
        label = 'Defend Territory',
        needAddressed = 'status',
        basePriority = 90,      -- high for gang members
        actions = { 'attack', 'patrol', 'confront', 'call_reinforcements' },
        requiresLLM = false,    -- reflex: defend territory
        onSuccess = { needRestored = { status = 50, safety = 20 } },
        onFailure = { needDrop = { status = 30, safety = 40 }, emotionChange = 'angry' },
    },

    -- ====================
    --  RELATIONSHIP-DRIVEN GOALS
    -- ====================
    protect_loved_one = {
        label = 'Protect Someone',
        needAddressed = nil,
        basePriority = 95,      -- very high; protective instinct
        actions = { 'defend', 'help', 'call_police', 'attack' },
        requiresLLM = false,    -- reflex: protect
        onSuccess = { needRestored = { social = 30, status = 10 } },
        onFailure = { emotionChange = 'sad' },
    },

    get_revenge = {
        label = 'Get Revenge',
        needAddressed = nil,
        basePriority = 70,
        actions = { 'attack', 'threaten', 'report_crime', 'investigate' },
        requiresLLM = true,     -- complex: how to get revenge? direct or indirect?
        onSuccess = { needRestored = { status = 40 } },
        onFailure = { emotionChange = 'angry' },
    },

    avoid_police = {
        label = 'Avoid Police',
        needAddressed = 'safety',
        basePriority = 92,
        actions = { 'hide', 'flee', 'lay_low', 'leave_city' },
        requiresLLM = false,    -- reflex: avoid police
        onSuccess = { needRestored = { safety = 70 } },
        onFailure = { emotionChange = 'panicked' },
    },

    -- ====================
    --  DAILY ROUTINE GOALS
    -- ====================
    go_to_work = {
        label = 'Go to Work',
        needAddressed = nil,
        basePriority = 50,
        actions = { 'commute', 'walk_to_work', 'drive_to_work' },
        requiresLLM = false,
        onSuccess = {},
        onFailure = { needDrop = { money = 20, status = 10 }, emotionChange = 'stressed' },
    },

    go_home = {
        label = 'Go Home',
        needAddressed = nil,
        basePriority = 45,
        actions = { 'walk_home', 'drive_home', 'commute' },
        requiresLLM = false,
        onSuccess = { needRestored = { energy = 20, safety = 30 } },
        onFailure = {},
    },

    -- ====================
    --  INVESTIGATION GOALS (police)
    -- ====================
    investigate_crime = {
        label = 'Investigate Crime',
        needAddressed = nil,
        basePriority = 80,
        actions = { 'investigate', 'question_witness', 'search_area', 'pursue_suspect' },
        requiresLLM = true,     -- police reasoning: who did it?
        onSuccess = { needRestored = { status = 30 } },
        onFailure = { emotionChange = 'frustrated' },
    },

    question_witness = {
        label = 'Question Witness',
        needAddressed = nil,
        basePriority = 70,
        actions = { 'talk', 'investigate' },
        requiresLLM = true,     -- needs to ask the right questions
        onSuccess = {},
        onFailure = {},
    },

    pursue_suspect = {
        label = 'Pursue Suspect',
        needAddressed = nil,
        basePriority = 95,
        actions = { 'chase', 'call_backup', 'attack' },
        requiresLLM = false,    -- reflex: chase
        onSuccess = { needRestored = { status = 40 } },
        onFailure = { emotionChange = 'frustrated' },
    },

    -- ====================
    --  INFORMATION GOALS
    -- ====================
    gather_information = {
        label = 'Gather Information',
        needAddressed = nil,
        basePriority = 40,
        actions = { 'talk', 'observe', 'investigate' },
        requiresLLM = true,     -- who to talk to? what to ask?
        onSuccess = {},
        onFailure = {},
    },

    spread_information = {
        label = 'Share Information',
        needAddressed = 'social',
        basePriority = 35,
        actions = { 'talk', 'meet_npc' },
        requiresLLM = false,
        onSuccess = { needRestored = { social = 20 } },
        onFailure = {},
    },

    -- ====================
    --  RIOT GOALS
    -- ====================
    join_riot = {
        label = 'Join Riot',
        needAddressed = 'status',
        basePriority = 95,           -- very high — overrides most goals
        actions = { 'riot_protest', 'riot_chant', 'riot_throw', 'riot_clash', 'riot_flee' },
        requiresLLM = false,         -- reflex: mob behavior
        onSuccess = { needRestored = { status = 30, social = 40 } },
        onFailure = { needDrop = { safety = 50 }, emotionChange = 'fearful' },
    },

    start_riot = {
        label = 'Start Riot',
        needAddressed = 'status',
        basePriority = 85,
        actions = { 'riot_protest', 'riot_chant', 'riot_incite' },
        requiresLLM = false,
        onSuccess = { needRestored = { status = 40, social = 30 } },
        onFailure = { needDrop = { status = 20 }, emotionChange = 'angry' },
    },

    riot_against_police = {
        label = 'Fight Police',
        needAddressed = 'safety',
        basePriority = 90,
        actions = { 'riot_clash', 'riot_throw', 'attack' },
        requiresLLM = false,
        onSuccess = { needRestored = { status = 50, safety = 30 } },
        onFailure = { needDrop = { safety = 80 }, emotionChange = 'fearful' },
    },

    -- ====================
    --  NPC-VS-NPC COMBAT GOALS
    -- ====================
    attack_enemy_npc = {
        label = 'Attack Enemy NPC',
        needAddressed = 'status',
        basePriority = 95,           -- very high — combat overrides most goals
        actions = { 'attack_npc', 'defend', 'patrol' },
        requiresLLM = false,         -- reflex: fight enemy
        onSuccess = { needRestored = { status = 40, safety = 20 } },
        onFailure = { needDrop = { safety = 50 }, emotionChange = 'fearful' },
    },

    defend_from_npc = {
        label = 'Defend Against NPC',
        needAddressed = 'safety',
        basePriority = 92,
        actions = { 'attack_npc', 'defend', 'flee' },
        requiresLLM = false,
        onSuccess = { needRestored = { safety = 40 } },
        onFailure = { needDrop = { safety = 60 }, emotionChange = 'fearful' },
    },
}

-- ===========================
--  GOAL TEMPLATES BY PERSONALITY
--  Personalities have default life goals that persist
-- ===========================

AINPC_Goals.lifeGoals = {
    friendly_civilian = {
        'keep_job', 'pay_rent', 'socialize',
    },
    nervous_civilian = {
        'keep_job', 'pay_rent', 'avoid_trouble',
    },
    aggressive_civilian = {
        'gain_status', 'keep_job', 'prove_dominance',
    },
    businessman = {
        'earn_money', 'gain_status', 'expand_business',
    },
    criminal = {
        'earn_money', 'gain_status', 'avoid_police',
    },
    gang_member = {
        'defend_territory', 'gain_status', 'earn_money', 'avoid_police',
    },
    police_officer = {
        'investigate_crime', 'keep_job', 'protect_citizens',
    },
    corrupt_officer = {
        'earn_money', 'avoid_ia', 'keep_job',
    },
    paramedic = {
        'help_people', 'keep_job',
    },
    firefighter = {
        'put_out_fires', 'save_people', 'keep_job',
    },
    homeless = {
        'find_food', 'find_shelter', 'beg',
    },
    wealthy_resident = {
        'maintain_status', 'socialize', 'enjoy_life',
    },
    journalist = {
        'gather_information', 'break_story', 'gain_status',
    },
    informant = {
        'earn_money', 'avoid_exposure', 'gather_information',
    },
}

-- ===========================
--  GOAL STATE MANAGEMENT
-- ===========================

-- Create a goal instance from a definition
function AINPC_Goals.create(goalId, source, priority)
    local def = AINPC_Goals.definitions[goalId]
    if not def then return nil end

    return {
        id = goalId,
        label = def.label,
        source = source or 'need',           -- 'need', 'event', 'relationship', 'schedule', 'manual'
        priority = priority or def.basePriority,
        actions = def.actions,
        requiresLLM = def.requiresLLM,
        onSuccess = def.onSuccess,
        onFailure = def.onFailure,
        status = 'active',                   -- 'active', 'in_progress', 'completed', 'failed', 'abandoned'
        createdAt = GetGameTimer(),
        startedAt = nil,
        completedAt = nil,
        targetId = nil,                      -- who/what is the goal about
        targetCoords = nil,                  -- where to go
        data = {},                            -- extra context
    }
end

-- Generate goals from urgent needs
function AINPC_Goals.fromNeeds(needs)
    local goals = {}
    local urgentNeeds = AINPC_Needs.getUrgentNeeds(needs)
    local seen = {}

    for _, urgent in ipairs(urgentNeeds) do
        local goalId = urgent.isCritical and (urgent.criticalGoal or urgent.goal) or urgent.goal
        if goalId and not seen[goalId] then
            seen[goalId] = true
            local goal = AINPC_Goals.create(goalId, 'need', urgent.urgency)
            if goal then
                goal.data.needValue = urgent.value
                goal.data.isCritical = urgent.isCritical
                goals[#goals + 1] = goal
            end
        end
    end

    return goals
end

-- Generate goals from a schedule (daily routine)
function AINPC_Goals.fromSchedule(scheduleAction)
    local scheduleToGoal = {
        wake_up = 'go_home',           -- just woke up, still at home
        commute = 'go_to_work',
        work = 'keep_job',
        lunch = 'find_food',
        leave_work = 'go_home',
        social = 'socialize',
        go_home = 'go_home',
        sleep = 'sleep',
        wander = nil,                  -- no specific goal
        rest = 'rest',
    }

    local goalId = scheduleToGoal[scheduleAction]
    if goalId then
        return AINPC_Goals.create(goalId, 'schedule', 50)
    end
    return nil
end

-- Generate goals from an event (e.g., witnessed crime)
function AINPC_Goals.fromEvent(eventType, eventData)
    local eventToGoal = {
        gunshot = 'find_safety',
        explosion = 'flee',
        attacked = 'flee',
        robbed = 'find_safety',
        witnessed_crime = 'find_safety',
        police_activity = nil,         -- depends on personality
        gang_violence = 'find_safety',
        friend_attacked = 'protect_loved_one',
        police_called = 'avoid_police', -- if criminal
    }

    local goalId = eventToGoal[eventType]
    if goalId then
        local goal = AINPC_Goals.create(goalId, 'event', 90)
        if goal then
            goal.data.eventType = eventType
            goal.data.eventData = eventData
        end
        return goal
    end
    return nil
end

-- Generate goals from relationships (e.g., enemy nearby)
function AINPC_Goals.fromRelationship(relationship, targetType, targetId)
    if not relationship then return nil end

    -- If hatred is high and NPC is aggressive, might want revenge
    if (relationship.hatred or 0) > 50 then
        local goal = AINPC_Goals.create('get_revenge', 'relationship', 70)
        if goal then
            goal.targetId = targetId
            goal.targetType = targetType
        end
        return goal
    end

    -- If fear is high, might want to avoid
    if (relationship.fear or 0) > 60 then
        local goal = AINPC_Goals.create('find_safety', 'relationship', 75)
        if goal then
            goal.targetId = targetId
            goal.targetType = targetType
        end
        return goal
    end

    -- If friendship is high, might want to meet
    if (relationship.friendship or 0) > 50 then
        local goal = AINPC_Goals.create('meet_friend', 'relationship', 45)
        if goal then
            goal.targetId = targetId
            goal.targetType = targetType
        end
        return goal
    end

    return nil
end

-- ===========================
--  GOAL SELECTION
--  Picks the highest-priority goal from all active goals
--  Considers: priority, personality modifiers, current context
-- ===========================

function AINPC_Goals.selectGoal(activeGoals, personality, context)
    if not activeGoals or #activeGoals == 0 then return nil end

    -- Score each goal
    local scored = {}
    for i, goal in ipairs(activeGoals) do
        if goal.status == 'active' then
            local score = goal.priority or 50

            -- Personality modifier: aggressive NPCs prioritize status/combat goals
            if personality then
                local aggression = personality.aggression or 30
                if goal.id == 'gain_status' or goal.id == 'defend_territory' or goal.id == 'get_revenge' then
                    score = score * (0.5 + aggression / 100)
                end

                -- NPC-vs-NPC combat goals: boosted by aggression, reduced by low courage
                if goal.id == 'attack_enemy_npc' or goal.id == 'defend_from_npc' then
                    local courage = personality.traits and personality.traits.courage or 40
                    score = score * (0.5 + aggression / 100) * (0.5 + courage / 100)
                end

                -- Nervous NPCs prioritize safety goals
                local courage = personality.traits and personality.traits.courage or 40
                if goal.id == 'find_safety' or goal.id == 'flee' or goal.id == 'avoid_police' then
                    score = score * (0.5 + (100 - courage) / 100)
                end
            end

            -- Context modifier: if currently in danger, safety goals dominate
            if context and context.inDanger then
                if goal.id == 'flee' or goal.id == 'find_safety' or goal.id == 'hide' then
                    score = score * 2.0
                end
            end

            scored[#scored + 1] = { goal = goal, score = score, index = i }
        end
    end

    -- Sort by score (highest first)
    table.sort(scored, function(a, b) return a.score > b.score end)

    return scored[1] and scored[1].goal or nil
end

-- ===========================
--  GOAL COMPLETION
-- ===========================

function AINPC_Goals.complete(goal, success, needs)
    goal.status = success and 'completed' or 'failed'
    goal.completedAt = GetGameTimer()

    if success and goal.onSuccess then
        if goal.onSuccess.needRestored and needs then
            for needName, amount in pairs(goal.onSuccess.needRestored) do
                AINPC_Needs.restore(needs, needName, 'goal_completion')
                needs[needName].value = math.min(100, (needs[needName].value or 0) + amount)
            end
        end
    elseif not success and goal.onFailure then
        if goal.onFailure.needDrop and needs then
            for needName, amount in pairs(goal.onFailure.needDrop) do
                AINPC_Needs.drop(needs, needName, amount)
            end
        end
    end

    return goal.onSuccess or goal.onFailure
end

-- Get the consequence (for memory storage)
function AINPC_Goals.getConsequence(goal, success)
    local def = AINPC_Goals.definitions[goal.id]
    if not def then return nil end

    return {
        goalId = goal.id,
        goalLabel = goal.label,
        success = success,
        source = goal.source,
        targetId = goal.targetId,
        consequence = success and def.onSuccess or def.onFailure,
    }
end

-- ===========================
--  EXPORTS
-- ===========================

exports('CreateGoal', function(goalId, source, priority)
    return AINPC_Goals.create(goalId, source, priority)
end)

exports('GoalsFromNeeds', function(needs)
    return AINPC_Goals.fromNeeds(needs)
end)

exports('SelectGoal', function(goals, personality, context)
    return AINPC_Goals.selectGoal(goals, personality, context)
end)

exports('CompleteGoal', function(goal, success, needs)
    return AINPC_Goals.complete(goal, success, needs)
end)

_G.AINPC_Goals = AINPC_Goals
