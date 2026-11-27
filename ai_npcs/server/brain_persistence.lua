-- ============================================================
--  AI NPCs — Brain Persistence
--  Saves and loads the full brain state of persistent NPCs
--  so they survive server restarts.
--
--  On save: needs, beliefs, goals, emotions → JSON → database
--  On load: database → JSON → needs, beliefs, goals, emotions → brain
--
--  A Tier 3+ NPC should wake up after a restart knowing:
--    - Who they are (identity — already persisted)
--    - What they need (needs)
--    - What they believe (beliefs)
--    - What they want (goals)
--    - How they feel (emotions)
--    - Who they know (relationships — already persisted)
--    - What they remember (memories — already persisted)
-- ============================================================

AINPC_BrainPersistence = {}

-- ===========================
--  SAVE BRAIN STATE
--  Serializes the brain state to a JSON string for database storage
-- ===========================

function AINPC_BrainPersistence.serialize(npc)
    if not npc or not npc.brain then return nil end

    local brain = npc.brain
    local state = {
        version = 1,
        npcId = npc.id,
        needs = {},
        beliefs = {},
        goals = {},
        emotions = brain.emotions,
        lifeGoals = brain.lifeGoals,
        savedAt = AINPC_WorldTime and AINPC_WorldTime.getDecimalHour() or 12,
        savedDay = AINPC_WorldTime and AINPC_WorldTime.getDay() or 1,
    }

    -- Serialize needs (simple values)
    for needName, needState in pairs(brain.needs or {}) do
        state.needs[needName] = {
            value = needState.value,
            weight = needState.weight,
        }
    end

    -- Serialize beliefs (flatten the key-value structure)
    local beliefs = brain.beliefs and brain.beliefs.beliefs or {}
    local beliefList = {}
    for key, belief in pairs(beliefs) do
        beliefList[#beliefList + 1] = {
            subjectType = belief.subjectType,
            subjectId = belief.subjectId,
            predicate = belief.predicate,
            value = belief.value,
            confidence = belief.confidence,
            source = belief.source,
            data = belief.data,
            decayPerHour = belief.decayPerHour,
            createdAt = belief.createdAt,
            lastUpdated = belief.lastUpdated,
        }
    end
    state.beliefs = beliefList

    -- Serialize active goals
    for _, goal in ipairs(brain.goals or {}) do
        if goal.status == 'active' or goal.status == 'in_progress' then
            state.goals[#state.goals + 1] = {
                id = goal.id,
                source = goal.source,
                priority = goal.priority,
                status = goal.status,
                targetId = goal.targetId,
                targetCoords = goal.targetCoords,
                data = goal.data,
            }
        end
    end

    -- Convert to JSON
    local success, jsonStr = pcall(json.encode, state)
    if not success then
        AINPC_Utils.warn('Failed to serialize brain state: ' .. tostring(jsonStr))
        return nil
    end

    return jsonStr
end

-- ===========================
--  LOAD BRAIN STATE
--  Deserializes a JSON string and reconstructs the brain
-- ===========================

function AINPC_BrainPersistence.deserialize(npc, jsonStr)
    if not npc or not jsonStr or jsonStr == '' then return false end

    local success, state = pcall(json.decode, jsonStr)
    if not success or not state then
        AINPC_Utils.warn('Failed to deserialize brain state: ' .. tostring(state))
        return false
    end

    -- Initialize brain if not already done
    if not npc.brain then
        if AINPC_Brain then
            AINPC_Brain.initBrain(npc)
        else
            return false
        end
    end

    local brain = npc.brain

    -- Restore needs
    if state.needs then
        for needName, savedNeed in pairs(state.needs) do
            if brain.needs[needName] then
                brain.needs[needName].value = savedNeed.value or brain.needs[needName].value
                brain.needs[needName].weight = savedNeed.weight or brain.needs[needName].weight
            end
        end
    end

    -- Restore beliefs
    if state.beliefs and brain.beliefs then
        -- Clear existing beliefs and restore from saved state
        brain.beliefs.beliefs = {}

        for _, savedBelief in ipairs(state.beliefs) do
            local key = savedBelief.subjectType .. ':' .. tostring(savedBelief.subjectId) .. ':' .. savedBelief.predicate
            brain.beliefs.beliefs[key] = {
                subjectType = savedBelief.subjectType,
                subjectId = savedBelief.subjectId,
                predicate = savedBelief.predicate,
                value = savedBelief.value,
                confidence = savedBelief.confidence,
                source = savedBelief.source,
                data = savedBelief.data or {},
                decayPerHour = savedBelief.decayPerHour,
                createdAt = savedBelief.createdAt or GetGameTimer(),
                lastUpdated = GetGameTimer(),  -- reset to now
            }
        end
    end

    -- Restore goals
    if state.goals and #state.goals > 0 then
        brain.goals = {}
        for _, savedGoal in ipairs(state.goals) do
            local goal = AINPC_Goals.create(savedGoal.id, savedGoal.source, savedGoal.priority)
            if goal then
                goal.status = savedGoal.status or 'active'
                goal.targetId = savedGoal.targetId
                goal.targetCoords = savedGoal.targetCoords
                goal.data = savedGoal.data or {}
                brain.goals[#brain.goals + 1] = goal
            end
        end
    end

    -- Restore emotions
    if state.emotions then
        brain.emotions = state.emotions
        if npc.identity then
            npc.identity.emotion = state.emotions.current or 'neutral'
        end
    end

    -- Restore life goals
    if state.lifeGoals then
        brain.lifeGoals = state.lifeGoals
    end

    -- Reset decay tracker so needs don't suddenly drop
    if AINPC_WorldTime then
        AINPC_WorldTime.resetDecayTracker(npc.id)
    end

    AINPC_Utils.debug(('Brain state restored for NPC %s: %d beliefs, %d goals'):format(
        npc.id:sub(1, 12),
        brain.beliefs and AINPC_Beliefs.count(brain.beliefs) or 0,
        #(brain.goals or {})
    ))

    return true
end

-- ===========================
--  DATABASE SAVE
--  Saves brain state to the database
-- ===========================

function AINPC_BrainPersistence.saveToDatabase(npcId)
    if not npcId then return end
    local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
    if not npc or not npc.brain then return end
    if npc.tier < 3 then return end  -- only persist Tier 3+

    local jsonStr = AINPC_BrainPersistence.serialize(npc)
    if not jsonStr then return end

    -- Upsert to database
    local query = [[
        INSERT INTO ai_npc_brain_state (npc_id, brain_state, updated_at)
        VALUES (?, ?, NOW())
        ON DUPLICATE KEY UPDATE
            brain_state = VALUES(brain_state),
            updated_at = NOW()
    ]]

    if MySQL then
        MySQL.query(query, { npcId, jsonStr }, function(result)
            if not result then
                AINPC_Utils.warn('Failed to save brain state for ' .. npcId)
            end
        end)
    elseif exports.oxmysql then
        exports.oxmysql:query(query, { npcId, jsonStr }, function(result)
            if not result then
                AINPC_Utils.warn('Failed to save brain state for ' .. npcId)
            end
        end)
    end
end

-- ===========================
--  DATABASE LOAD
--  Loads brain state from the database
-- ===========================

function AINPC_BrainPersistence.loadFromDatabase(npcId, callback)
    if not npcId then
        if callback then callback(false) end
        return
    end

    local query = 'SELECT brain_state FROM ai_npc_brain_state WHERE npc_id = ?'

    local function handleResult(result)
        if result and result[1] and result[1].brain_state then
            local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
            if npc then
                local success = AINPC_BrainPersistence.deserialize(npc, result[1].brain_state)
                if callback then callback(success) end
                return
            end
        end
        if callback then callback(false) end
    end

    if MySQL then
        MySQL.query(query, { npcId }, handleResult)
    elseif exports.oxmysql then
        exports.oxmysql:query(query, { npcId }, handleResult)
    else
        if callback then callback(false) end
    end
end

-- ===========================
--  BATCH SAVE
--  Saves all persistent NPC brain states (called periodically)
-- ===========================

function AINPC_BrainPersistence.saveAll()
    if not AINPC_Manager or not AINPC_Manager.npcs then return end

    local saved = 0
    for npcId, npc in pairs(AINPC_Manager.npcs) do
        if npc.tier >= 3 and npc.brain then
            AINPC_BrainPersistence.saveToDatabase(npcId)
            saved = saved + 1
        end
    end

    if saved > 0 then
        AINPC_Utils.debug(('Saved brain state for %d persistent NPCs'):format(saved))
    end
end

-- ===========================
--  AUTO-SAVE LOOP
--  Saves brain state every 5 minutes
-- ===========================

CreateThread(function()
    while not AINPC_Manager do Wait(1000) end
    Wait(300000)  -- wait 5 minutes before first save

    while true do
        Wait(300000)  -- every 5 minutes
        AINPC_BrainPersistence.saveAll()
    end
end)

-- Save on resource stop
AddEventHandler('onResourceStop', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end
    AINPC_BrainPersistence.saveAll()
end)

-- Save on server shutdown
AddEventHandler('txAdmin:events:scheduledRestart', function(eventData)
    if eventData.secondsRemaining == 60 then
        AINPC_Utils.log('Saving all NPC brain states before restart...')
        AINPC_BrainPersistence.saveAll()
    end
end)

-- ===========================
--  INTEGRATION WITH AI_MANAGER
--  When a Tier 3+ NPC is promoted, load its brain state from DB
-- ===========================

CreateThread(function()
    while not AINPC_Manager do Wait(500) end

    -- Hook into NPC promotion to load brain state
    local originalPromote = AINPC_Promote
    AINPC_Promote = function(npcId, newTier)
        local result = originalPromote(npcId, newTier)

        -- If promoted to Tier 3+, try to load saved brain state
        if result and newTier >= 3 then
            AINPC_BrainPersistence.loadFromDatabase(npcId, function(success)
                if success then
                    AINPC_Utils.debug(('Loaded saved brain state for %s'):format(npcId:sub(1, 12)))
                end
            end)
        end

        return result
    end

    AINPC_Utils.log('Brain persistence hooked into NPC promotion')
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('SerializeBrain', function(npc)
    return AINPC_BrainPersistence.serialize(npc)
end)

exports('DeserializeBrain', function(npc, jsonStr)
    return AINPC_BrainPersistence.deserialize(npc, jsonStr)
end)

exports('SaveBrainToDatabase', function(npcId)
    AINPC_BrainPersistence.saveToDatabase(npcId)
end)

exports('LoadBrainFromDatabase', function(npcId, callback)
    AINPC_BrainPersistence.loadFromDatabase(npcId, callback)
end)

exports('SaveAllBrains', function()
    AINPC_BrainPersistence.saveAll()
end)

_G.AINPC_BrainPersistence = AINPC_BrainPersistence
