-- ============================================================
--  AI NPCs — Relationship System
--  Tracks NPC relationships with players, other NPCs, factions
-- ============================================================

AINPC_Relationships = {}

local RelState = {
    cache = {},             -- [npcId] = { [targetKey] = { trust, fear, ... } }
    initialized = false,
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    while GetResourceState('oxmysql') ~= 'started' do Wait(500) end
    RelState.initialized = true

    -- Start decay thread
    CreateThread(function()
        while true do
            Wait(3600000)  -- every hour
            AINPC_Relationships.applyDecay()
        end
    end)

    AINPC_Utils.log('Relationship system initialized')
end)

-- ===========================
--  GET / SET RELATIONSHIPS
-- ===========================

local function targetKey(targetType, targetId)
    return targetType .. ':' .. targetId
end

-- Get relationship from cache or database
function AINPC_Relationships.get(npcId, targetType, targetId, callback)
    local key = targetKey(targetType, targetId)

    -- Check cache first
    if RelState.cache[npcId] and RelState.cache[npcId][key] then
        callback(AINPC_Utils.shallowCopy(RelState.cache[npcId][key]))
        return
    end

    -- Load from database
    if not AINPC_Config.memory.useDatabase then
        callback({ trust = 0, fear = 0, respect = 0, friendship = 0, hatred = 0, loyalty = 0, suspicion = 0 })
        return
    end

    local tables = AINPC_Config.database.tables
    MySQL.query(
        'SELECT * FROM `' .. tables.relationships .. '` WHERE npc_id = ? AND target_type = ? AND target_id = ?',
        { npcId, targetType, targetId },
        function(results)
            local rel
            if results and #results > 0 then
                local row = results[1]
                rel = {
                    trust = tonumber(row.trust) or 0,
                    fear = tonumber(row.fear) or 0,
                    respect = tonumber(row.respect) or 0,
                    friendship = tonumber(row.friendship) or 0,
                    hatred = tonumber(row.hatred) or 0,
                    loyalty = tonumber(row.loyalty) or 0,
                    suspicion = tonumber(row.suspicion) or 0,
                    interactionCount = tonumber(row.interaction_count) or 0,
                    lastInteraction = row.last_interaction,
                }
            else
                rel = { trust = 0, fear = 0, respect = 0, friendship = 0, hatred = 0, loyalty = 0, suspicion = 0, interactionCount = 0 }
            end

            -- Cache it
            if not RelState.cache[npcId] then RelState.cache[npcId] = {} end
            RelState.cache[npcId][key] = AINPC_Utils.shallowCopy(rel)

            callback(rel)
        end
    )
end

-- Get all relationships for an NPC
function AINPC_Relationships.getAll(npcId, callback)
    if not AINPC_Config.memory.useDatabase then
        callback({})
        return
    end

    local tables = AINPC_Config.database.tables
    MySQL.query(
        'SELECT * FROM `' .. tables.relationships .. '` WHERE npc_id = ? ORDER BY last_interaction DESC LIMIT 20',
        { npcId },
        function(results)
            local rels = {}
            if results then
                for _, row in ipairs(results) do
                    rels[#rels + 1] = {
                        targetType = row.target_type,
                        targetId = row.target_id,
                        trust = tonumber(row.trust) or 0,
                        fear = tonumber(row.fear) or 0,
                        respect = tonumber(row.respect) or 0,
                        friendship = tonumber(row.friendship) or 0,
                        hatred = tonumber(row.hatred) or 0,
                        loyalty = tonumber(row.loyalty) or 0,
                        suspicion = tonumber(row.suspicion) or 0,
                        interactionCount = tonumber(row.interaction_count) or 0,
                    }
                end
            end
            callback(rels)
        end
    )
end

-- Update relationship in database
function AINPC_Relationships.update(npcId, targetType, targetId, changes)
    local key = targetKey(targetType, targetId)

    -- Update cache
    if not RelState.cache[npcId] then RelState.cache[npcId] = {} end
    if not RelState.cache[npcId][key] then
        RelState.cache[npcId][key] = { trust = 0, fear = 0, respect = 0, friendship = 0, hatred = 0, loyalty = 0, suspicion = 0, interactionCount = 0 }
    end

    local rel = RelState.cache[npcId][key]
    for dimension, delta in pairs(changes) do
        rel[dimension] = AINPC_Utils.clamp((rel[dimension] or 0) + delta, -100, 100)
    end
    rel.interactionCount = (rel.interactionCount or 0) + 1

    -- Persist to database
    if AINPC_Config.memory.useDatabase then
        local tables = AINPC_Config.database.tables
        MySQL.prepare(
            'INSERT INTO `' .. tables.relationships .. '` ' ..
            '(npc_id, target_type, target_id, trust, fear, respect, friendship, hatred, loyalty, suspicion, interaction_count) ' ..
            'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ' ..
            'ON DUPLICATE KEY UPDATE trust = VALUES(trust), fear = VALUES(fear), respect = VALUES(respect), ' ..
            'friendship = VALUES(friendship), hatred = VALUES(hatred), loyalty = VALUES(loyalty), ' ..
            'suspicion = VALUES(suspicion), interaction_count = VALUES(interaction_count), last_interaction = CURRENT_TIMESTAMP',
            {
                npcId, targetType, targetId,
                rel.trust, rel.fear, rel.respect, rel.friendship,
                rel.hatred, rel.loyalty, rel.suspicion, rel.interactionCount,
            }
        )
    end
end

-- ===========================
--  APPLY INTERACTION MODIFIERS
-- ===========================

function AINPC_Relationships.applyInteraction(npcId, targetType, targetId, interactionType, data)
    local modifiers = AINPC_Config.relationships.modifiers[interactionType]
    if not modifiers then
        -- Default: small trust increase for any interaction
        AINPC_Relationships.update(npcId, targetType, targetId, { trust = 1 })
        return
    end

    -- Apply modifiers, scaled by NPC personality
    local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
    local personalityMultiplier = 1.0

    if npc and npc.identity then
        -- Aggressive NPCs react more strongly to negative interactions
        if interactionType == 'attacked' or interactionType == 'robbed' or interactionType == 'threatened' then
            personalityMultiplier = 1.0 + (npc.identity.aggression or 30) / 200
        end
        -- Friendly NPCs react more to positive interactions
        if interactionType == 'helped' or interactionType == 'talked_friendly' or interactionType == 'gifted' then
            personalityMultiplier = 1.0 + (npc.identity.sociability or 50) / 200
        end
    end

    local changes = {}
    for dimension, value in pairs(modifiers) do
        changes[dimension] = math.floor(value * personalityMultiplier)
    end

    AINPC_Relationships.update(npcId, targetType, targetId, changes)

    AINPC_Utils.debug(('Relationship update: NPC %s → %s %s: %s'):format(
        npcId, targetType, targetId, json.encode(changes)))
end

-- ===========================
--  RELATIONSHIP QUERIES
-- ===========================

-- Is the NPC hostile toward the target?
function AINPC_Relationships.isHostile(rel)
    if not rel then return false end
    local score = (rel.hatred or 0) - (rel.friendship or 0) - (rel.trust or 0)
    return score < AINPC_Config.relationships.hostileThreshold
end

-- Is the NPC friendly toward the target?
function AINPC_Relationships.isFriendly(rel)
    if not rel then return false end
    local score = (rel.friendship or 0) + (rel.trust or 0) - (rel.hatred or 0)
    return score > AINPC_Config.relationships.friendlyThreshold
end

-- Get a summary score (-100 to +100)
function AINPC_Relationships.getScore(rel)
    if not rel then return 0 end
    return (rel.trust or 0) + (rel.friendship or 0) + (rel.respect or 0) + (rel.loyalty or 0)
         - (rel.hatred or 0) - (rel.fear or 0) - (rel.suspicion or 0)
end

-- ===========================
--  DECAY
--  Relationships drift toward neutral over time
-- ===========================

function AINPC_Relationships.applyDecay()
    if not AINPC_Config.memory.useDatabase then return end
    local tables = AINPC_Config.database.tables
    local decay = AINPC_Config.relationships.decayPerHour

    -- Decay all dimensions toward 0
    for _, dim in ipairs(AINPC_Config.relationships.dimensions) do
        MySQL.query(
            'UPDATE `' .. tables.relationships .. '` SET ' .. dim .. ' = ' ..
            'CASE WHEN ' .. dim .. ' > 0 THEN GREATEST(0, ' .. dim .. ' - ?) ' ..
            'WHEN ' .. dim .. ' < 0 THEN LEAST(0, ' .. dim .. ' + ?) ' ..
            'ELSE 0 END ' ..
            'WHERE last_interaction < DATE_SUB(NOW(), INTERVAL 1 HOUR)',
            { decay, decay }
        )
    end

    AINPC_Utils.debug('Relationship decay applied')
end

-- ===========================
--  EXPORTS
-- ===========================

exports('GetRelationship', function(npcId, targetType, targetId, callback)
    AINPC_Relationships.get(npcId, targetType, targetId, callback)
end)

exports('UpdateRelationship', function(npcId, targetType, targetId, changes)
    AINPC_Relationships.update(npcId, targetType, targetId, changes)
end)

exports('ApplyInteraction', function(npcId, targetType, targetId, interactionType, data)
    AINPC_Relationships.applyInteraction(npcId, targetType, targetId, interactionType, data)
end)

exports('IsHostile', function(rel)
    return AINPC_Relationships.isHostile(rel)
end)

exports('IsFriendly', function(rel)
    return AINPC_Relationships.isFriendly(rel)
end)

_G.AINPC_Relationships = AINPC_Relationships
