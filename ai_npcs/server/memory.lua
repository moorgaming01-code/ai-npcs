-- ============================================================
--  AI NPCs — Memory System
--  Short-term, episodic, and long-term memory for NPCs
-- ============================================================

AINPC_Memory = {}

local MemState = {
    shortTerm = {},         -- [npcId] = { [eventKey] = { event, timestamp } }
    initialized = false,
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    while GetResourceState('oxmysql') ~= 'started' do Wait(500) end
    MemState.initialized = true

    -- Start cleanup thread
    if AINPC_Config.memory.useDatabase then
        CreateThread(function()
            while true do
                Wait(AINPC_Config.memory.cleanupInterval * 1000)
                AINPC_Memory.cleanup()
            end
        end)
    end

    -- Start summarization thread
    if AINPC_Config.memory.longTermEnabled then
        CreateThread(function()
            while true do
                Wait(AINPC_Config.memory.longTermSummarizeInterval * 1000)
                AINPC_Memory.summarizeMemories()
            end
        end)
    end

    AINPC_Utils.log('Memory system initialized')
end)

-- ===========================
--  SHORT-TERM MEMORY (RAM only)
-- ===========================

function AINPC_Memory.addShortTerm(npcId, event)
    if not MemState.shortTerm[npcId] then
        MemState.shortTerm[npcId] = {}
    end

    local events = MemState.shortTerm[npcId]
    local key = tostring(GetGameTimer()) .. '_' .. math.random(1000, 9999)

    events[key] = {
        event = event,
        timestamp = GetGameTimer(),
    }

    -- Enforce max events
    local count = AINPC_Utils.tableLength(events)
    if count > AINPC_Config.memory.shortTermMaxEvents then
        -- Remove oldest
        local oldestKey, oldestTime = nil, math.huge
        for k, v in pairs(events) do
            if v.timestamp < oldestTime then
                oldestTime = v.timestamp
                oldestKey = k
            end
        end
        if oldestKey then events[oldestKey] = nil end
    end

    -- Decay: remove events older than decay time
    local now = GetGameTimer()
    local decayMs = AINPC_Config.memory.shortTermDecay * 1000
    for k, v in pairs(events) do
        if now - v.timestamp > decayMs then
            events[k] = nil
        end
    end
end

function AINPC_Memory.getShortTerm(npcId)
    return MemState.shortTerm[npcId] or {}
end

function AINPC_Memory.clearShortTerm(npcId)
    MemState.shortTerm[npcId] = nil
end

-- ===========================
--  EPISODIC MEMORY (database)
-- ===========================

function AINPC_Memory.storeEvent(npcId, event)
    if not npcId or not event then return end

    -- Always add to short-term
    AINPC_Memory.addShortTerm(npcId, event)

    -- Check if important enough to persist
    local importance = AINPC_Utils.scoreEventImportance(event)
    if importance < AINPC_Config.memory.episodicImportanceThreshold then
        return  -- not important enough
    end

    if not AINPC_Config.memory.episodicEnabled or not AINPC_Config.memory.useDatabase then
        return
    end

    -- Check if NPC has too many memories
    -- (we'll let the cleanup handle pruning)

    local tables = AINPC_Config.database.tables
    local involvesPlayer = event.playerSrc ~= nil or false
    local playerIdentifier = nil
    if event.playerSrc then
        playerIdentifier = GetPlayerIdentifierByType(event.playerSrc, 'license') or tostring(event.playerSrc)
    end

    MySQL.prepare(
        'INSERT INTO `' .. tables.memory .. '` (npc_id, memory_type, event_type, description, importance, involves_player, player_identifier, metadata) ' ..
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        {
            npcId,
            'episodic',
            event.type or 'unknown',
            AINPC_Memory._describeEvent(event),
            importance,
            involvesPlayer and 1 or 0,
            playerIdentifier,
            json.encode(event.data or {}),
        }
    )

    AINPC_Utils.debug(('Stored episodic memory for %s: %s (importance: %.2f)'):format(
        npcId, event.type or 'unknown', importance))
end

-- Generate a human-readable description of an event
function AINPC_Memory._describeEvent(event)
    local descriptions = {
        player_interaction = 'Interacted with a player (' .. (event.interactionType or 'unknown') .. ')',
        gunshot = 'Heard gunshots nearby',
        explosion = 'Heard an explosion nearby',
        attacked = 'Was attacked',
        robbed = 'Was robbed',
        helped = 'Was helped by someone',
        witnessed_crime = 'Witnessed a crime',
        threatened = 'Was threatened',
        friendly_interaction = 'Had a friendly interaction',
        police_response = 'Police responded to a situation nearby',
        gang_activity = 'Observed gang activity',
        npc_conversation = 'Had a conversation with another NPC',
    }
    return descriptions[event.type] or (event.type or 'An event occurred')
end

-- Retrieve episodic memories for an NPC
function AINPC_Memory.getEpisodicMemories(npcId, limit, callback, playerIdentifier)
    if not AINPC_Config.memory.useDatabase then
        callback({})
        return
    end

    limit = limit or AINPC_Config.llm.maxMemoriesInContext
    local tables = AINPC_Config.database.tables

    local query = 'SELECT * FROM `' .. tables.memory .. '` WHERE npc_id = ? AND memory_type = \"episodic\"'
    local params = { npcId }
    if playerIdentifier then
        query = query .. ' AND (involves_player = 0 OR player_identifier = ?)'
        params[#params + 1] = playerIdentifier
    end
    query = query .. ' ORDER BY importance DESC, created_at DESC LIMIT ?'
    params[#params + 1] = limit

    MySQL.query(
        query,
        params,
        function(results)
            local memories = {}
            if results then
                for _, row in ipairs(results) do
                    memories[#memories + 1] = {
                        id = row.id,
                        type = row.event_type,
                        description = row.description,
                        importance = tonumber(row.importance) or 0.5,
                        timestamp = row.created_at,
                        involvesPlayer = row.involves_player == 1,
                        playerIdentifier = row.player_identifier,
                    }
                end
            end
            callback(memories)
        end
    )
end

-- ===========================
--  LONG-TERM MEMORY (summarized)
-- ===========================

function AINPC_Memory.summarizeMemories()
    if not AINPC_Config.memory.longTermEnabled or not AINPC_Config.memory.useDatabase then return end
    if not AINPC_LLM or not AINPC_LLM.IsAvailable or not exports['ai_npcs']:IsAvailable() then return end

    local tables = AINPC_Config.database.tables

    -- Find NPCs with many episodic memories that need summarization
    MySQL.query(
        'SELECT npc_id, COUNT(*) as count FROM `' .. tables.memory .. '` ' ..
        'WHERE memory_type = "episodic" GROUP BY npc_id HAVING count > ?',
        { AINPC_Config.memory.episodicMaxPerNPC / 2 },
        function(results)
            if not results then return end
            for _, row in ipairs(results) do
                AINPC_Memory._summarizeNPC(row.npc_id)
            end
        end
    )
end

function AINPC_Memory._summarizeNPC(npcId)
    local tables = AINPC_Config.database.tables

    -- Get old episodic memories
    MySQL.query(
        'SELECT * FROM `' .. tables.memory .. '` WHERE npc_id = ? AND memory_type = "episodic" ORDER BY created_at ASC LIMIT 20',
        { npcId },
        function(results)
            if not results or #results == 0 then return end

            -- Build a summary prompt
            local summary = 'Past experiences of this NPC:\n'
            for _, row in ipairs(results) do
                summary = summary .. '- ' .. row.description .. '\n'
            end

            -- Store as long-term memory
            MySQL.prepare(
                'INSERT INTO `' .. tables.memory .. '` (npc_id, memory_type, event_type, description, importance, metadata) ' ..
                'VALUES (?, "long_term", "summary", ?, 0.8, ?)',
                { npcId, summary, json.encode({ summarized_count = #results }) }
            )

            -- Delete the old episodic memories that were summarized
            local ids = {}
            for _, row in ipairs(results) do
                ids[#ids + 1] = row.id
            end
            if #ids > 0 then
                local placeholders = {}
                for i = 1, #ids do placeholders[i] = '?' end
                MySQL.query(
                    'DELETE FROM `' .. tables.memory .. '` WHERE id IN (' .. table.concat(placeholders, ',') .. ')',
                    ids
                )
            end

            AINPC_Utils.debug(('Summarized %d memories for NPC %s'):format(#results, npcId))
        end
    )
end

-- Get long-term memories
function AINPC_Memory.getLongTermMemories(npcId, callback)
    if not AINPC_Config.memory.useDatabase then
        callback({})
        return
    end

    local tables = AINPC_Config.database.tables
    MySQL.query(
        'SELECT * FROM `' .. tables.memory .. '` WHERE npc_id = ? AND memory_type = "long_term" ORDER BY created_at DESC LIMIT ?',
        { npcId, AINPC_Config.memory.longTermMaxPerNPC },
        function(results)
            local memories = {}
            if results then
                for _, row in ipairs(results) do
                    memories[#memories + 1] = {
                        description = row.description,
                        importance = tonumber(row.importance) or 0.8,
                        timestamp = row.created_at,
                    }
                end
            end
            callback(memories)
        end
    )
end

-- ===========================
--  GET ALL RELEVANT MEMORIES
--  Combines short-term, episodic, and long-term for LLM context
-- ===========================

function AINPC_Memory.getRelevantMemories(npcId, playerIdentifier, callback)
    -- Start with short-term
    local allMemories = {}
    local shortTerm = AINPC_Memory.getShortTerm(npcId)
    for _, entry in pairs(shortTerm) do
        allMemories[#allMemories + 1] = {
            description = AINPC_Memory._describeEvent(entry.event),
            importance = AINPC_Utils.scoreEventImportance(entry.event),
            type = 'short_term',
        }
    end

    -- Get episodic from database
    if AINPC_Config.memory.useDatabase then
        AINPC_Memory.getEpisodicMemories(npcId, AINPC_Config.llm.maxMemoriesInContext, function(episodic)
            for _, mem in ipairs(episodic) do
                allMemories[#allMemories + 1] = mem
            end

            -- Get long-term
            AINPC_Memory.getLongTermMemories(npcId, function(longTerm)
                for _, mem in ipairs(longTerm) do
                    allMemories[#allMemories + 1] = mem
                end

                -- Sort by importance and limit
                table.sort(allMemories, function(a, b)
                    return (a.importance or 0) > (b.importance or 0)
                end)

                local result = {}
                for i = 1, math.min(#allMemories, AINPC_Config.llm.maxMemoriesInContext) do
                    result[i] = allMemories[i]
                end

                callback(result)
            end)
        end, playerIdentifier)
    else
        callback(allMemories)
    end
end

-- ===========================
--  CLEANUP
-- ===========================

function AINPC_Memory.cleanup()
    if not AINPC_Config.memory.useDatabase then return end
    local tables = AINPC_Config.database.tables

    -- Delete old memories
    MySQL.query(
        'DELETE FROM `' .. tables.memory .. '` WHERE created_at < DATE_SUB(NOW(), INTERVAL ? DAY)',
        { AINPC_Config.memory.maxAgeDays }
    )

    -- Prune NPCs with too many memories
    MySQL.query(
        'DELETE FROM `' .. tables.memory .. '` WHERE id IN (' ..
        'SELECT id FROM (SELECT id, ROW_NUMBER() OVER (PARTITION BY npc_id ORDER BY importance DESC, created_at DESC) as rn ' ..
        'FROM `' .. tables.memory .. '` WHERE memory_type = "episodic") t WHERE t.rn > ?)',
        { AINPC_Config.memory.episodicMaxPerNPC }
    )

    AINPC_Utils.debug('Memory cleanup complete')
end

-- ===========================
--  API: Get memories for a specific NPC (admin tool)
-- ===========================

function AINPC_Memory.getMemoriesForNPC(npcId, callback)
    if not AINPC_Config.memory.useDatabase then
        callback({})
        return
    end

    local tables = AINPC_Config.database.tables
    MySQL.query(
        'SELECT * FROM `' .. tables.memory .. '` WHERE npc_id = ? ORDER BY created_at DESC LIMIT 50',
        { npcId },
        function(results)
            callback(results or {})
        end
    )
end

-- ===========================
--  EXPORTS
-- ===========================

exports('StoreEvent', function(npcId, event)
    AINPC_Memory.storeEvent(npcId, event)
end)

exports('GetMemories', function(npcId, callback)
    AINPC_Memory.getRelevantMemories(npcId, nil, callback)
end)

exports('GetNPCMemories', function(npcId, callback)
    AINPC_Memory.getMemoriesForNPC(npcId, callback)
end)

_G.AINPC_Memory = AINPC_Memory
