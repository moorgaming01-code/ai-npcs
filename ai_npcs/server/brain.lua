-- ============================================================
--  AI NPCs — The NPC Brain (Server-Side Simulation Engine)
--
--  This is the CORE of the living world system.
--
--  The Brain runs the simulation loop for each persistent NPC:
--
--    Perception → Beliefs → Memory → Needs → Goals →
--    Emotion → Decision → Action → Consequence → Memory
--
--  CRITICAL DESIGN PRINCIPLE:
--    Game code = reflexes and routine
--    LLM       = reasoning and language
--
--  The brain decides WHICH controller to use:
--    - Gunshot nearby?        → Local reflex (flee)
--    - Walking to work?       → Local scheduler
--    - Player asks a question?→ LLM
--    - Should I betray gang?  → LLM
--    - NPC chooses destination→ Decision engine (local)
--    - NPC speaks             → LLM + TTS
-- ============================================================

AINPC_Brain = {}

local BrainState = {
    -- Per-NPC brain state (stored on the NPC object itself)
    -- npc.brain = {
    --     needs = {},           -- from AINPC_Needs
    --     goals = {},           -- active goals list
    --     beliefs = {},         -- from AINPC_Beliefs
    --     emotions = {},        -- current emotional state
    --     currentGoal = nil,    -- the selected goal
    --     currentAction = nil,  -- the action being executed
    --     lastTick = 0,         -- last brain tick time
    --     decisionMode = 'local', -- 'local' or 'llm'
    -- }
    initialized = false,
    tickInterval = 5000,       -- ms between brain ticks (per NPC, staggered)
    lastGlobalTick = 0,
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    while not AINPC_Manager do Wait(500) end
    BrainState.initialized = true
    AINPC_Utils.log('NPC Brain simulation engine initialized')

    -- Main simulation tick loop
    CreateThread(function()
        while true do
            Wait(1000)  -- check every second
            AINPC_Brain._globalTick()
        end
    end)
end)

-- ===========================
--  LIGHTWEIGHT BRAIN INITIALIZATION (Tier 1)
--  Gives Tier 1 NPCs basic needs and emotions without the full brain
--  This ensures debug text shows real data, not "Goal:- Emotion:neutral"
-- ===========================

function AINPC_Brain.initLightweight(npc)
    if npc.lightweightBrain then return end  -- already initialized

    -- Give Tier 1 NPCs basic needs (but don't tick them constantly)
    npc.lightweightBrain = {
        needs = AINPC_Needs and AINPC_Needs.initialize(npc.personalityType) or {
            hunger = math.random(20, 60),
            energy = math.random(40, 80),
            safety = math.random(50, 90),
            social = math.random(20, 70),
        },
        emotion = npc.identity and npc.identity.emotion or 'neutral',
        goal = nil,  -- Tier 1 NPCs don't have active goals yet
    }

    -- Set a basic emotion based on personality
    local personalityEmotions = {
        aggressive_civilian = 'angry',
        nervous_civilian = 'fearful',
        friendly_civilian = 'happy',
        homeless = 'sad',
        criminal = 'suspicious',
        gang_member = 'confident',
        police_officer = 'calm',
        businessman = 'confident',
    }

    if personalityEmotions[npc.personalityType] then
        npc.lightweightBrain.emotion = personalityEmotions[npc.personalityType]
    end

    -- Update the NPC state so debug display shows real data
    if npc.state then
        npc.state.emotion = npc.lightweightBrain.emotion
    end

    AINPC_Utils.debug(('Lightweight brain initialized for NPC %s (%s, emotion: %s)'):format(
        npc.id:sub(1, 16), npc.personalityType, npc.lightweightBrain.emotion))
end

-- ===========================
--  FULL BRAIN INITIALIZATION (Tier 2+)
--  Called when an NPC is promoted to Tier 2+
-- ===========================

function AINPC_Brain.initBrain(npc)
    if npc.brain then return end  -- already initialized

    -- If upgrading from lightweight, carry over needs
    local existingNeeds = npc.lightweightBrain and npc.lightweightBrain.needs

    npc.brain = {
        needs = existingNeeds or AINPC_Needs.initialize(npc.personalityType),
        goals = {},
        beliefs = AINPC_Beliefs.initialize(),
        emotions = {
            current = (npc.lightweightBrain and npc.lightweightBrain.emotion)
                or (npc.identity and npc.identity.emotion) or 'neutral',
            intensity = 0.5,        -- 0-1
            cause = nil,
        },
        currentGoal = nil,
        currentAction = nil,
        currentPlan = nil,          -- from AINPC_Planner
        lastTick = GetGameTimer(),
        lastNeedDecay = GetGameTimer(),
        decisionMode = 'local',     -- 'local' or 'llm'
        lifeGoals = AINPC_Goals.lifeGoals[npc.personalityType] or {},
        scheduleGoal = nil,         -- goal from daily schedule
        lastLLMRequest = 0,
        llmCooldown = 30000,        -- min ms between LLM calls per NPC
    }

    -- Clear lightweight brain (full brain takes over)
    npc.lightweightBrain = nil

    AINPC_Utils.debug(('Brain initialized for NPC %s (%s)'):format(
        npc.id:sub(1, 16), npc.personalityType))
end

-- ===========================
--  GLOBAL TICK
--  Iterates over all persistent NPCs and runs their brain tick
--  Staggered to avoid performance spikes
-- ===========================

function AINPC_Brain._globalTick()
    if not AINPC_Manager or not AINPC_Manager.npcs then return end

    local now = GetGameTimer()
    local ticked = 0
    local maxTicksPerSecond = 20  -- limit ticks per second for performance

    for npcId, npc in pairs(AINPC_Manager.npcs) do
        if ticked >= maxTicksPerSecond then break end

        -- Only tick persistent NPCs (Tier 2+)
        if npc.tier >= 2 and npc.brain then
            if now - (npc.brain.lastTick or 0) >= BrainState.tickInterval then
                AINPC_Brain.tick(npc)
                npc.brain.lastTick = now
                ticked = ticked + 1
            end
        end
    end
end

-- ===========================
--  THE BRAIN TICK
--  This is the simulation loop for a single NPC
--
--    1. Decay needs
--    2. Update beliefs from perception
--    3. Generate goals from needs + events + schedule
--    4. Select highest-priority goal
--    5. Decide: local reflex or LLM reasoning?
--    6. Execute decision
--    7. Check for consequences
--    8. Store memories
-- ===========================

function AINPC_Brain.tick(npc)
    if not npc or not npc.brain then return end

    local brain = npc.brain
    local now = GetGameTimer()

    -- 1. DECAY NEEDS using authoritative in-game time (NOT GetGameTimer)
    -- GetGameTimer returns real milliseconds; we need GTA's accelerated clock
    local gameHoursElapsed = 0  -- declared before branch so it's in scope below

    if AINPC_WorldTime then
        gameHoursElapsed = AINPC_WorldTime.hoursSinceLastDecay(npc.id)
        if gameHoursElapsed > 0.01 then
            AINPC_Needs.decay(brain.needs, gameHoursElapsed)
        end
    else
        -- Fallback: approximate using real time (less accurate)
        local realMinutesElapsed = (now - (brain.lastNeedDecay or now)) / 60000
        -- GTA time runs ~30x faster than real time by default
        gameHoursElapsed = realMinutesElapsed * 0.5  -- rough approximation
        if gameHoursElapsed > 0.01 then
            AINPC_Needs.decay(brain.needs, gameHoursElapsed)
        end
        brain.lastNeedDecay = now
    end

    -- 2. UPDATE BELIEFS FROM PERCEPTION
    -- (perception data is sent by the client; stored in npc.perception)
    if npc.perception then
        AINPC_Beliefs.fromPerception(brain.beliefs, npc.perception, npc.id)

        -- Drop safety need if danger detected
        if npc.perception.gunshots_detected or npc.perception.crime_detected then
            AINPC_Needs.drop(brain.needs, 'safety', 40)

            -- Witnessing violence increases anger (riot system)
            if AINPC_Riot and AINPC_Config.riots and AINPC_Config.riots.enabled then
                AINPC_Riot.addAnger(npc.id, AINPC_Config.riots.violenceAngerGain, 'witnessed violence')
            end
        end
    end

    -- 2b. ACCUMULATE ANGER FROM DESPERATION
    -- NPCs with critically low needs get angrier over time
    if AINPC_Riot and AINPC_Config.riots and AINPC_Config.riots.enabled then
        local desperationAnger = 0
        if brain.needs.hunger and brain.needs.hunger.value < 20 then
            desperationAnger = desperationAnger + AINPC_Config.riots.desperationAngerGain
        end
        if brain.needs.money and brain.needs.money.value < 15 then
            desperationAnger = desperationAnger + AINPC_Config.riots.desperationAngerGain
        end
        if brain.needs.safety and brain.needs.safety.value < 25 then
            desperationAnger = desperationAnger + AINPC_Config.riots.desperationAngerGain
        end
        if desperationAnger > 0 then
            -- Personality modifies desperation anger
            local pType = npc.personalityType or 'friendly_civilian'
            local riotProne = AINPC_Config.riots.riotPronePersonalities or {}
            local multiplier = riotProne[pType] or 1.0
            AINPC_Riot.addAnger(npc.id, desperationAnger * multiplier, 'desperation')
        end
    end

    -- 3. DECAY BELIEFS (uses the same gameHoursElapsed from above)
    if gameHoursElapsed > 0.05 then
        AINPC_Beliefs.decay(brain.beliefs, gameHoursElapsed)
    end

    -- 4. UPDATE EMOTIONS from needs and beliefs
    AINPC_Brain._updateEmotions(npc)

    -- 5. GENERATE GOALS
    AINPC_Brain._generateGoals(npc)

    -- 6. SELECT GOAL
    local selectedGoal = AINPC_Goals.selectGoal(brain.goals, npc.identity, {
        inDanger = brain.needs.safety and brain.needs.safety.value < 30,
        emotion = brain.emotions.current,
    })

    -- 7. IF GOAL CHANGED, DECIDE NEW ACTION
    if selectedGoal and (not brain.currentGoal or brain.currentGoal.id ~= selectedGoal.id) then
        -- Goal changed! Need a new decision
        brain.currentGoal = selectedGoal
        brain.currentAction = nil  -- clear old action

        AINPC_Brain._decideAndExecute(npc, selectedGoal)
    elseif not selectedGoal and brain.currentGoal then
        -- No goal — go idle
        brain.currentGoal = nil
        brain.currentAction = 'idle'
        npc.state.action = 'idle'
    end

    -- 8. CHECK IF CURRENT ACTION IS COMPLETE
    -- (client reports action completion via events)
    -- This is handled by AINPC_Brain.onActionComplete

    -- 9. PERIODIC MEMORY STORAGE
    -- Store significant state changes as memories
    if math.random() < 0.1 then  -- 10% chance per tick to evaluate memory
        AINPC_Brain._evaluateMemory(npc)
    end
end

-- ===========================
--  EMOTION UPDATE
--  Emotions are derived from needs, beliefs, and recent events
-- ===========================

function AINPC_Brain._updateEmotions(npc)
    local brain = npc.brain
    if not brain then return end

    local needs = brain.needs
    local currentEmotion = brain.emotions.current
    local newEmotion = currentEmotion

    -- Safety critical → fear/panic
    if needs.safety and needs.safety.value < 20 then
        newEmotion = 'panicked'
        brain.emotions.intensity = 0.9
        brain.emotions.cause = 'safety critical'
    elseif needs.safety and needs.safety.value < 40 then
        newEmotion = 'fearful'
        brain.emotions.intensity = 0.6
        brain.emotions.cause = 'safety low'
    -- Hunger critical → stressed
    elseif needs.hunger and needs.hunger.value < 15 then
        newEmotion = 'stressed'
        brain.emotions.intensity = 0.7
        brain.emotions.cause = 'starving'
    -- Energy critical → tired
    elseif needs.energy and needs.energy.value < 15 then
        newEmotion = 'tired'
        brain.emotions.intensity = 0.5
        brain.emotions.cause = 'exhausted'
    -- Money critical → stressed
    elseif needs.money and needs.money.value < 20 then
        newEmotion = 'stressed'
        brain.emotions.intensity = 0.6
        brain.emotions.cause = 'broke'
    -- Social critical → lonely/sad
    elseif needs.social and needs.social.value < 15 then
        newEmotion = 'sad'
        brain.emotions.intensity = 0.4
        brain.emotions.cause = 'lonely'
    -- Status low for status-driven NPCs → angry
    elseif needs.status and needs.status.value < 20 then
        local statusWeight = needs.status.weight or 1.0
        if statusWeight > 1.5 then  -- status matters a lot to this NPC
            newEmotion = 'angry'
            brain.emotions.intensity = 0.5
            brain.emotions.cause = 'disrespected'
        end
    -- All needs reasonably satisfied → calm/happy
    elseif AINPC_Brain._allNeedsSatisfied(needs) then
        if currentEmotion == 'panicked' or currentEmotion == 'fearful' or currentEmotion == 'stressed' then
            newEmotion = 'calm'
            brain.emotions.intensity = 0.3
            brain.emotions.cause = 'recovered'
        elseif math.random() < 0.1 then
            newEmotion = 'happy'
            brain.emotions.intensity = 0.4
            brain.emotions.cause = 'content'
        end
    end

    if newEmotion ~= currentEmotion then
        brain.emotions.current = newEmotion
        npc.identity.emotion = newEmotion
        npc.state.emotion = newEmotion
        AINPC_Utils.debug(('NPC %s emotion: %s → %s (%s)'):format(
            npc.id, currentEmotion, newEmotion, brain.emotions.cause or ''))
    end
end

function AINPC_Brain._allNeedsSatisfied(needs)
    for _, needState in pairs(needs or {}) do
        if needState.value < 50 then return false end
    end
    return true
end

-- ===========================
--  GOAL GENERATION
--  Collects goals from all sources and manages the active goal list
-- ===========================

function AINPC_Brain._generateGoals(npc)
    local brain = npc.brain
    if not brain then return end

    -- Clear completed/failed goals
    local activeGoals = {}
    for _, goal in ipairs(brain.goals) do
        if goal.status == 'active' or goal.status == 'in_progress' then
            activeGoals[#activeGoals + 1] = goal
        end
    end

    -- Add goals from needs
    local needGoals = AINPC_Goals.fromNeeds(brain.needs)
    for _, goal in ipairs(needGoals) do
        -- Check if this goal already exists
        local exists = false
        for _, existing in ipairs(activeGoals) do
            if existing.id == goal.id and existing.status == 'active' then
                exists = true
                break
            end
        end
        if not exists then
            activeGoals[#activeGoals + 1] = goal
        end
    end

    -- Add schedule goal if no urgent needs
    local mostUrgentNeed = AINPC_Needs.getMostUrgent(brain.needs)
    if not mostUrgentNeed or not mostUrgentNeed.isCritical then
        -- Check schedule (if jobs system is available)
        if AINPC_Jobs then
            local scheduleAction = nil
            local jobInfo = AINPC_Jobs.getCurrentAction(npc.id)
            if jobInfo and jobInfo.current then
                scheduleAction = jobInfo.current.action
            end
            if scheduleAction and scheduleAction ~= 'wander' then
                local scheduleGoal = AINPC_Goals.fromSchedule(scheduleAction)
                if scheduleGoal then
                    -- Don't duplicate
                    local exists = false
                    for _, existing in ipairs(activeGoals) do
                        if existing.id == scheduleGoal.id then
                            exists = true
                            break
                        end
                    end
                    if not exists then
                        activeGoals[#activeGoals + 1] = scheduleGoal
                    end
                end
            end
        end
    end

    -- Add event-driven goals from recent perception
    if npc.perception then
        if npc.perception.gunshots_detected then
            local eventGoal = AINPC_Goals.fromEvent('gunshot', npc.perception)
            if eventGoal then
                activeGoals[#activeGoals + 1] = eventGoal
            end
        end
        if npc.perception.crime_detected then
            local eventGoal = AINPC_Goals.fromEvent('witnessed_crime', npc.perception)
            if eventGoal then
                activeGoals[#activeGoals + 1] = eventGoal
            end
        end

        -- Add NPC-vs-NPC combat goals from nearby hostile NPCs
        if npc.perception.npcs_nearby and #npc.perception.npcs_nearby > 0 then
            local myFaction = AINPC_Personalities.getFaction(npc)
            local closestHostile = nil
            local closestDist = math.huge

            for _, nearbyNpc in ipairs(npc.perception.npcs_nearby) do
                if nearbyNpc.hostile and not nearbyNpc.dead then
                    -- Check faction hostility (double-check server-side)
                    if AINPC_Personalities.areFactionsHostile(myFaction, nearbyNpc.faction) then
                        if nearbyNpc.distance < closestDist then
                            closestHostile = nearbyNpc
                            closestDist = nearbyNpc.distance
                        end
                    end
                end
            end

            if closestHostile then
                -- Create attack goal targeting the hostile NPC
                local goal = AINPC_Goals.create('attack_enemy_npc', 'combat', 95)
                if goal then
                    goal.data.targetNpcId = closestHostile.npcId
                    goal.data.targetFaction = closestHostile.faction
                    goal.data.targetCoords = closestHostile.coords
                    goal.data.distance = closestHostile.distance
                    activeGoals[#activeGoals + 1] = AINPC_Utils.shallowCopy(goal)
                end
            end
        end
    end

    -- Autonomous social life: NPCs notice and choose to speak with other NPCs.
    -- This is intentionally local/rule-based; the LLM is used for the actual conversation.
    if AINPC_Config.autonomy and AINPC_Config.autonomy.enabled and npc.perception and npc.perception.npcs_nearby then
        local socialTarget = nil
        local bestDistance = math.huge
        for _, other in ipairs(npc.perception.npcs_nearby) do
            if other.npcId and not other.hostile and not other.dead and other.distance < (AINPC_Config.autonomy.socialRadius or 12.0) then
                if other.distance < bestDistance then
                    socialTarget = other
                    bestDistance = other.distance
                end
            end
        end
        if socialTarget and math.random() < (AINPC_Config.autonomy.socialChance or 0.35) then
            local goal = AINPC_Goals.create('talk_npc', 'social', 35)
            if goal then
                goal.data = goal.data or {}
                goal.data.targetNpcId = socialTarget.npcId
                goal.data.targetCoords = socialTarget.coords
                goal.data.distance = socialTarget.distance
                activeGoals[#activeGoals + 1] = goal
            end
        end
    end

    -- Give people small human routines instead of endlessly standing at work.
    if AINPC_Config.autonomy and AINPC_Config.autonomy.enabled and math.random() < (AINPC_Config.autonomy.idleDecisionChance or 0.22) then
        if npc.identity and npc.identity.occupation and npc.identity.occupation ~= 'unemployed' then
            if AINPC_Config.autonomy.smokingEnabled and math.random() < (AINPC_Config.autonomy.smokingChance or 0.12) then
                local goal = AINPC_Goals.create('smoke', 'personal', 20)
                if goal then activeGoals[#activeGoals + 1] = goal end
            end
        end
    end

    -- Limit active goals to prevent explosion
    if #activeGoals > 10 then
        -- Sort by priority and keep top 10
        table.sort(activeGoals, function(a, b) return (a.priority or 0) > (b.priority or 0) end)
        local trimmed = {}
        for i = 1, 10 do trimmed[i] = activeGoals[i] end
        activeGoals = trimmed
    end

    brain.goals = activeGoals
end

-- ===========================
--  DECISION AND EXECUTION
--  Decides whether to use local reflexes or LLM reasoning,
--  then executes the chosen action
-- ===========================

function AINPC_Brain._decideAndExecute(npc, goal)
    local brain = npc.brain
    if not brain or not goal then return end

    -- === PLANNER INTEGRATION ===
    -- Check if we already have an active plan for this goal
    if brain.currentPlan and brain.currentPlan.status == 'active' and brain.currentPlan.goalId == goal.id then
        -- Continue executing the existing plan
        AINPC_Brain._executePlanStep(npc, goal)
        return
    end

    -- Try to create a plan for this goal
    if AINPC_Planner then
        local plan = AINPC_Planner.fromGoal(goal)
        if plan then
            -- We have a multi-step plan — start executing it
            brain.currentPlan = plan
            AINPC_Brain._executePlanStep(npc, goal)
            return
        end
    end

    -- No plan needed — this is a simple goal, use direct decision
    -- (original logic below)

    -- Determine decision mode: local or LLM?
    local useLLM = goal.requiresLLM

    -- Even if goal normally needs LLM, check cooldown and availability
    if useLLM then
        local now = GetGameTimer()
        if now - brain.lastLLMRequest < brain.llmCooldown then
            useLLM = false  -- too soon for another LLM call
        end
        if not AINPC_LLM or not exports['ai_npcs']:IsAvailable() then
            useLLM = false  -- LLM not available
        end
    end

    -- Safety override: if safety is critical, ALWAYS use local reflex
    if brain.needs.safety and brain.needs.safety.value < 20 then
        useLLM = false
    end

    brain.decisionMode = useLLM and 'llm' or 'local'

    if useLLM then
        -- Request LLM decision (async)
        brain.lastLLMRequest = GetGameTimer()
        AINPC_Brain._requestLLMDecision(npc, goal)
    else
        -- Local decision (instant)
        local decision = AINPC_Brain._localDecision(npc, goal)
        if decision then
            AINPC_Brain._executeDecision(npc, goal, decision)
        end
    end
end

-- ===========================
--  PLAN STEP EXECUTION
--  Executes the current step of an active plan
-- ===========================

function AINPC_Brain._executePlanStep(npc, goal)
    local brain = npc.brain
    local plan = brain.currentPlan
    if not plan then return end

    -- Check if we should continue the plan
    if AINPC_Planner and not AINPC_Planner.shouldContinue(plan, npc) then
        brain.currentPlan = nil
        return
    end

    -- Get the current step
    local step, stepIdx = AINPC_Planner.getCurrentStep(plan)
    if not step then
        -- Plan is complete
        if plan.status == 'completed' then
            AINPC_Utils.debug(('Plan completed: %s for NPC %s'):format(plan.label, npc.id:sub(1, 12)))
            -- Complete the underlying goal
            if brain.currentGoal then
                AINPC_Goals.complete(brain.currentGoal, true, brain.needs)
            end
        end
        brain.currentPlan = nil
        return
    end

    -- Start the step if not already in progress
    if step.status == 'pending' then
        AINPC_Planner.startStep(plan)

        -- Determine if this step needs LLM
        local useLLM = step.requiresLLM
        if useLLM then
            local now = GetGameTimer()
            if now - brain.lastLLMRequest < brain.llmCooldown then
                useLLM = false
            end
            if not AINPC_LLM or not exports['ai_npcs']:IsAvailable() then
                useLLM = false
            end
        end

        -- Safety override
        if brain.needs.safety and brain.needs.safety.value < 20 then
            useLLM = false
            -- Abandon plan and flee
            AINPC_Planner.abandon(plan, 'safety critical')
            local fleeDecision = AINPC_Brain._localDecision(npc,
                AINPC_Goals.create('flee', 'event', 100))
            if fleeDecision then
                AINPC_Brain._executeDecision(npc, goal, fleeDecision)
            end
            return
        end

        brain.decisionMode = useLLM and 'llm' or 'local'

        -- Create a decision for this step
        local decision = {
            intent = step.action,
            emotion = brain.emotions.current,
            confidence = 0.8,
            goalId = goal.id,
            planStep = stepIdx,
            planLabel = plan.label,
            stepDescription = step.description,
        }

        if useLLM then
            brain.lastLLMRequest = GetGameTimer()
            -- Request LLM for this plan step (with plan context)
            local context = {
                npc = npc,
                goal = goal,
                plan = plan,
                currentStep = step,
                perception = npc.perception,
                needs = brain.needs,
                beliefs = brain.beliefs,
                emotions = brain.emotions,
                isBrainDriven = true,
                isPlanStep = true,
            }
            if AINPC_LLM then
                AINPC_LLM.requestDecision(npc.id, context, function(llmDecision, err)
                    if llmDecision then
                        AINPC_Brain._executeDecision(npc, goal, llmDecision)
                    else
                        -- Fallback to the step's default action
                        AINPC_Brain._executeDecision(npc, goal, decision)
                    end
                end)
            end
        else
            -- Local execution
            AINPC_Brain._executeDecision(npc, goal, decision)
        end
    end
end

-- ===========================
--  LOCAL DECISION ENGINE
--  Rule-based decisions for reflexes, routines, and simple choices
--  This is what runs WITHOUT the LLM
-- ===========================

function AINPC_Brain._localDecision(npc, goal)
    if not goal then return nil end

    local personality = npc.identity or {}
    local brain = npc.brain
    local perception = npc.perception or {}
    local needs = brain.needs

    -- Map goal to action based on personality and context
    local actionMap = {
        -- Survival reflexes (instant, no thinking)
        flee = function()
            return { intent = 'run', emotion = 'fearful', confidence = 0.9,
                     dialogue = AINPC_Brain._reflexDialogue('flee', personality) }
        end,
        find_safety = function()
            -- If police nearby, run to them; otherwise hide
            if perception.police_nearby then
                return { intent = 'call_police', emotion = 'fearful', confidence = 0.8,
                         dialogue = 'Officer! Help me!' }
            end
            return { intent = 'hide', emotion = 'fearful', confidence = 0.8,
                     dialogue = AINPC_Brain._reflexDialogue('hide', personality) }
        end,
        avoid_police = function()
            return { intent = 'walk_away', emotion = 'nervous', confidence = 0.85 }
        end,
        sleep = function()
            return { intent = 'go_home', emotion = 'tired', confidence = 0.9 }
        end,
        rest = function()
            return { intent = 'idle', emotion = 'tired', confidence = 0.7 }
        end,
        find_food = function()
            -- If has money, go to restaurant; if poor, beg or steal
            local money = needs.money and needs.money.value or 50
            if money > 30 then
                return { intent = 'eat', emotion = 'neutral', confidence = 0.8 }
            elseif personality.aggression and personality.aggression > 60 then
                return { intent = 'shop', emotion = 'neutral', confidence = 0.6 }  -- will steal
            else
                return { intent = 'beg', emotion = 'sad', confidence = 0.7,
                         dialogue = 'Spare some change for food?' }
            end
        end,
        earn_money = function()
            -- If has a job, go to work; if criminal, commit crime
            local pType = personality.personalityType or 'friendly_civilian'
            if pType == 'criminal' or pType == 'gang_member' then
                return { intent = 'investigate', emotion = 'calm', confidence = 0.6,
                         dialogue = 'I need to make some money...' }
            elseif pType == 'homeless' then
                return { intent = 'beg', emotion = 'sad', confidence = 0.7 }
            else
                return { intent = 'go_to_work', emotion = 'neutral', confidence = 0.8 }
            end
        end,
        keep_job = function()
            return { intent = 'go_to_work', emotion = 'neutral', confidence = 0.85 }
        end,
        pay_rent = function()
            return { intent = 'go_to_work', emotion = 'stressed', confidence = 0.8 }
        end,
        go_to_work = function()
            return { intent = 'go_to_work', emotion = 'neutral', confidence = 0.85 }
        end,
        go_home = function()
            return { intent = 'go_home', emotion = 'tired', confidence = 0.8 }
        end,
        socialize = function()
            return { intent = 'meet_npc', emotion = 'happy', confidence = 0.6 }
        end,
        meet_friend = function()
            return { intent = 'meet_npc', emotion = 'happy', confidence = 0.7 }
        end,
        defend_territory = function()
            return { intent = 'patrol', emotion = 'angry', confidence = 0.8,
                     dialogue = 'This is our turf.' }
        end,
        protect_loved_one = function()
            return { intent = 'defend', emotion = 'angry', confidence = 0.9,
                     dialogue = 'Don\'t touch them!' }
        end,
        gather_information = function()
            return { intent = 'observe', emotion = 'suspicious', confidence = 0.5 }
        end,
        spread_information = function()
            return { intent = 'talk', emotion = 'excited', confidence = 0.5 }
        end,

        talk_npc = function()
            local targetNpcId = goal.data and goal.data.targetNpcId
            return { intent = 'talk_npc', targetNpcId = targetNpcId, emotion = 'friendly', confidence = 0.75 }
        end,
        smoke = function()
            return { intent = 'smoke', emotion = brain.emotions.current, confidence = 0.8 }
        end,
        work = function()
            return { intent = 'work', emotion = 'focused', confidence = 0.9 }
        end,

        -- NPC-vs-NPC combat goals
        attack_enemy_npc = function()
            -- Get the target NPC ID from the goal data
            local targetNpcId = goal.data and goal.data.targetNpcId
            if targetNpcId then
                return {
                    intent = 'attack_npc',
                    targetNpcId = targetNpcId,
                    emotion = 'angry',
                    confidence = 0.9,
                    dialogue = AINPC_Brain._reflexDialogue('fight', personality),
                }
            end
            return { intent = 'patrol', emotion = 'angry', confidence = 0.5 }
        end,

        defend_from_npc = function()
            local targetNpcId = goal.data and goal.data.targetNpcId
            if targetNpcId then
                return {
                    intent = 'attack_npc',
                    targetNpcId = targetNpcId,
                    emotion = 'angry',
                    confidence = 0.85,
                }
            end
            return { intent = 'defend', emotion = 'angry', confidence = 0.7 }
        end,
    }

    local decisionFn = actionMap[goal.id]
    if decisionFn then
        local decision = decisionFn()
        decision.goalId = goal.id
        return decision
    end

    -- Fallback: idle
    return { intent = 'idle', emotion = brain.emotions.current, confidence = 0.3, goalId = goal.id }
end

-- Generate reflex dialogue (no LLM needed)
function AINPC_Brain._reflexDialogue(situation, personality)
    local pType = personality.personalityType or 'friendly_civilian'
    local lines = {
        flee = {
            nervous_civilian = { 'Oh god oh god oh god!', 'Please don\'t hurt me!', 'I gotta get out of here!' },
            aggressive_civilian = { 'This isn\'t worth it!', 'Screw this, I\'m out!', 'You\'ll regret this!' },
            gang_member = { 'Catch me if you can!', 'This ain\'t over!', 'You got lucky!' },
            default = { 'Run!', 'Get out of here!', 'I\'m not staying for this!' },
        },
        hide = {
            nervous_civilian = { 'Please don\'t find me...', 'I need to hide!', 'They won\'t see me here...' },
            default = { 'I need to hide...', 'Get down!', 'Don\'t let them see me.' },
        },
    }

    local situationLines = lines[situation] or lines.flee
    local personalityLines = situationLines[pType] or situationLines.default or situationLines.flee.default
    return personalityLines[math.random(1, #personalityLines)]
end

-- ===========================
--  LLM DECISION REQUEST
--  For complex reasoning that can't be handled locally
-- ===========================

function AINPC_Brain._requestLLMDecision(npc, goal)
    local brain = npc.brain

    -- Build rich context for the LLM
    local context = {
        npc = npc,
        goal = goal,
        perception = npc.perception,
        needs = brain.needs,
        beliefs = brain.beliefs,
        emotions = brain.emotions,
        playerAction = nil,  -- set when player initiates conversation
        isBrainDriven = true,  -- flag: this is a brain-initiated decision, not player
    }

    -- Get memories relevant to the current goal
    if AINPC_Memory then
        AINPC_Memory.getRelevantMemories(npc.id, nil, function(memories)
            context.memories = memories

            -- Get relationships if goal involves a target
            if goal.targetId and AINPC_Relationships then
                AINPC_Relationships.get(npc.id, goal.targetType or 'player', goal.targetId, function(rel)
                    context.relationships = rel and { rel } or {}
                    AINPC_Brain._sendLLMRequest(npc, goal, context)
                end)
            else
                AINPC_Brain._sendLLMRequest(npc, goal, context)
            end
        end)
    else
        AINPC_Brain._sendLLMRequest(npc, goal, context)
    end
end

function AINPC_Brain._sendLLMRequest(npc, goal, context)
    -- Use the LLM system with brain-enhanced prompt
    if AINPC_LLM then
        AINPC_LLM.requestDecision(npc.id, context, function(decision, err)
            if err or not decision then
                -- Fallback to local
                AINPC_Utils.debug(('LLM failed for %s, falling back to local'):format(npc.id))
                local localDecision = AINPC_Brain._localDecision(npc, goal)
                if localDecision then
                    AINPC_Brain._executeDecision(npc, goal, localDecision)
                end
            else
                AINPC_Brain._executeDecision(npc, goal, decision)
            end
        end)
    end
end

-- ===========================
--  EXECUTE DECISION
--  Sends the decision to the client for execution
-- ===========================

function AINPC_Brain._executeDecision(npc, goal, decision)
    if not npc or not decision then return end

    local brain = npc.brain
    brain.currentAction = decision.intent
    brain.currentGoal = goal
    goal.status = 'in_progress'
    goal.startedAt = GetGameTimer()

    -- Update NPC state
    npc.state.action = decision.intent
    npc.state.emotion = decision.emotion or brain.emotions.current
    npc.state.lastDecision = decision
    npc.state.lastUpdate = GetGameTimer()

    -- Store the goal + decision for the client
    npc.state.currentGoal = {
        id = goal.id,
        label = goal.label,
        priority = goal.priority,
    }

    -- Send to client for execution
    -- Find which client owns this NPC
    if npc.ownerId then
        TriggerClientEvent('ai_npcs:client:executeBrainDecision', npc.ownerId, npc.id, {
            decision = decision,
            goal = {
                id = goal.id,
                label = goal.label,
            },
        })
    end

    AINPC_Utils.debug(('NPC %s executing: %s (goal: %s, mode: %s)'):format(
        npc.id, decision.intent, goal.label, brain.decisionMode))
end

-- ===========================
--  ACTION COMPLETION
--  Called when the client reports that an action is complete
-- ===========================

function AINPC_Brain.onActionComplete(npcId, actionResult)
    local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
    if not npc or not npc.brain then return end

    local brain = npc.brain
    local goal = brain.currentGoal
    local success = actionResult.success ~= false  -- default to true

    -- === PLAN STEP COMPLETION ===
    -- If we have an active plan, complete the current step
    if brain.currentPlan and brain.currentPlan.status == 'active' and AINPC_Planner then
        local plan = brain.currentPlan
        local step = plan.steps[plan.currentStep]

        if step and step.status == 'in_progress' then
            AINPC_Planner.completeStep(plan, success, actionResult.reason or actionResult.action)

            AINPC_Utils.debug(('NPC %s plan step %d (%s): %s'):format(
                npcId:sub(1, 12), plan.currentStep - 1, step.action,
                success and 'SUCCESS' or 'FAILED'))

            -- If plan is still active, the next tick will execute the next step
            -- Don't clear the goal — the plan is still in progress
            brain.currentAction = nil
            return
        end
    end

    -- === GOAL COMPLETION (no plan) ===
    if goal then
        -- Complete the goal
        local consequence = AINPC_Goals.complete(goal, success, brain.needs)

        -- Update emotion from consequence
        if consequence and consequence.emotionChange then
            brain.emotions.current = consequence.emotionChange
            npc.identity.emotion = consequence.emotionChange
        end

        -- Store memory of the consequence
        if AINPC_Memory then
            local memoryEvent = {
                type = 'goal_completion',
                goalId = goal.id,
                goalLabel = goal.label,
                success = success,
                action = brain.currentAction,
                involvedNPC = true,
                consequence = consequence,
            }
            AINPC_Memory.storeEvent(npcId, memoryEvent)
        end

        AINPC_Utils.debug(('NPC %s goal %s: %s'):format(
            npcId, goal.label, success and 'SUCCESS' or 'FAILURE'))

        -- Clear current goal so a new one is selected on next tick
        brain.currentGoal = nil
        brain.currentAction = nil
    end
end

-- ===========================
--  MEMORY EVALUATION
--  Periodically stores significant brain state as memories
-- ===========================

function AINPC_Brain._evaluateMemory(npc)
    if not npc.brain then return end
    local brain = npc.brain

    -- Store memory if NPC has a significant belief
    if AINPC_Memory and brain.beliefs then
        -- Find high-confidence beliefs about players
        local playerBeliefs = AINPC_Beliefs.withPredicate(brain.beliefs, 'committed_crime')
        for _, belief in ipairs(playerBeliefs) do
            if belief.confidence > 0.7 and belief.subjectType == 'player' then
                -- Check if we already stored this
                -- (simplified: just store it, the importance scoring will handle duplicates)
                AINPC_Memory.storeEvent(npc.id, {
                    type = 'witnessed_crime',
                    description = string.format('Believes %s %s (%.0f%% sure)',
                        belief.subjectId,
                        AINPC_Beliefs.predicates.committed_crime.label,
                        belief.confidence * 100),
                    data = {
                        playerIdentifier = belief.subjectId,
                        crimeType = belief.data.crimeType,
                        confidence = belief.confidence,
                    },
                    involvedNPC = true,
                })
            end
        end
    end
end

-- ===========================
--  PLAYER INTERACTION HANDLING
--  When a player talks to an NPC, the brain switches to LLM mode
--  for the conversation, then returns to normal operation
-- ===========================

function AINPC_Brain.handlePlayerInteraction(npcId, playerSrc, interactionType, data)
    local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
    if not npc then return end

    -- Initialize brain if not already
    if not npc.brain then
        AINPC_Brain.initBrain(npc)
    end

    local brain = npc.brain
    local playerIdentifier = GetPlayerIdentifierByType(playerSrc, 'license') or tostring(playerSrc)

    -- Update beliefs from the interaction
    AINPC_Beliefs.fromInteraction(brain.beliefs, playerIdentifier, interactionType, data)

    -- Update needs based on interaction
    if interactionType == 'robbed' then
        AINPC_Needs.drop(brain.needs, 'safety', 60)
        AINPC_Needs.drop(brain.needs, 'money', 30)
    elseif interactionType == 'attacked' then
        AINPC_Needs.drop(brain.needs, 'safety', 70)
    elseif interactionType == 'helped' then
        AINPC_Needs.restore(brain.needs, 'safety', 'threat_removed')
        AINPC_Needs.restore(brain.needs, 'social', 'talk')
    elseif interactionType == 'threatened' then
        AINPC_Needs.drop(brain.needs, 'safety', 40)
        -- Being threatened increases anger (riot system)
        if AINPC_Riot and AINPC_Config.riots and AINPC_Config.riots.enabled then
            AINPC_Riot.addAnger(npc.id, AINPC_Config.riots.threatAngerGain, 'threatened by player')
        end
    elseif interactionType == 'talked_friendly' then
        AINPC_Needs.restore(brain.needs, 'social', 'talk')
    elseif interactionType == 'gifted' then
        AINPC_Needs.restore(brain.needs, 'money', 'gift')
        AINPC_Needs.restore(brain.needs, 'social', 'talk')
    end

    -- Update emotion
    local emotionMap = {
        robbed = 'fearful',
        attacked = 'fearful',
        helped = 'happy',
        threatened = 'fearful',
        talked_friendly = 'happy',
        gifted = 'happy',
        talked_neutral = 'neutral',
    }
    if emotionMap[interactionType] then
        brain.emotions.current = emotionMap[interactionType]
        npc.identity.emotion = brain.emotions.current
    end

    -- For conversation-type interactions, use LLM
    if interactionType == 'talk' or interactionType == 'talked_neutral' or interactionType == 'talked_friendly' then
        -- Force LLM mode for conversations
        brain.decisionMode = 'llm'
        brain.lastLLMRequest = GetGameTimer()

        -- Build context with beliefs about this player
        local playerProfile = AINPC_Beliefs.playerProfile(brain.beliefs, playerIdentifier)
        local context = {
            npc = npc,
            perception = npc.perception,
            needs = brain.needs,
            beliefs = brain.beliefs,
            emotions = brain.emotions,
            playerAction = interactionType,
            playerIdentifier = playerIdentifier,
            playerProfile = playerProfile,
            isConversation = true,
        }

        -- Get memories about this player
        if AINPC_Memory then
            AINPC_Memory.getRelevantMemories(npc.id, playerIdentifier, function(memories)
                context.memories = memories

                -- Get relationship
                if AINPC_Relationships then
                    AINPC_Relationships.get(npc.id, 'player', playerIdentifier, function(rel)
                        context.relationships = rel and { rel } or {}
                        -- Send to LLM
                        if AINPC_LLM then
                            AINPC_LLM.requestConversation(npc.id, context, function(response, err)
                                if response then
                                    -- Send response to client
                                    TriggerClientEvent('ai_npcs:client:conversationResponse', playerSrc, npcId, response)

                                    -- Store memory of conversation
                                    AINPC_Memory.storeEvent(npc.id, {
                                        type = 'player_interaction',
                                        interactionType = 'conversation',
                                        playerSrc = playerSrc,
                                        data = { dialogue = response.dialogue },
                                        involvedNPC = true,
                                    })
                                else
                                    -- Fallback dialogue
                                    local fallback = AINPC_Brain._localDecision(npc, {
                                        id = 'socialize',
                                        label = 'Socialize',
                                    })
                                    TriggerClientEvent('ai_npcs:client:conversationResponse', playerSrc, npcId, fallback)
                                end
                            end)
                        end
                    end)
                end
            end)
        end
    end
end

-- ===========================
--  CLIENT EVENT: ACTION COMPLETE
-- ===========================

RegisterNetEvent('ai_npcs:server:actionComplete', function(npcId, actionResult)
    local src = source
    local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
    if not npc or npc.ownerId ~= src then return end

    AINPC_Brain.onActionComplete(npcId, actionResult or {})
end)

-- ===========================
--  GET BRAIN STATE (for admin/debug)
-- ===========================

function AINPC_Brain.getBrainState(npcId)
    local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
    if not npc or not npc.brain then return nil end

    local brain = npc.brain
    return {
        needs = AINPC_Needs.getSummary(brain.needs),
        emotions = brain.emotions,
        currentGoal = brain.currentGoal and {
            id = brain.currentGoal.id,
            label = brain.currentGoal.label,
            status = brain.currentGoal.status,
        } or nil,
        currentAction = brain.currentAction,
        currentPlan = brain.currentPlan and {
            label = brain.currentPlan.label,
            currentStep = brain.currentPlan.currentStep,
            totalSteps = #(brain.currentPlan.steps or {}),
            status = brain.currentPlan.status,
        } or nil,
        decisionMode = brain.decisionMode,
        activeGoals = #brain.goals,
        beliefCount = AINPC_Beliefs.count(brain.beliefs),
        beliefsSummary = AINPC_Beliefs.getSummary(brain.beliefs),
    }
end

-- ===========================
--  EXPORTS
-- ===========================

exports('InitBrain', function(npc)
    AINPC_Brain.initBrain(npc)
end)

exports('GetBrainState', function(npcId)
    return AINPC_Brain.getBrainState(npcId)
end)

exports('HandlePlayerInteraction', function(npcId, playerSrc, interactionType, data)
    AINPC_Brain.handlePlayerInteraction(npcId, playerSrc, interactionType, data)
end)

_G.AINPC_Brain = AINPC_Brain
