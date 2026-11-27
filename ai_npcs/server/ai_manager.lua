-- ============================================================
--  AI NPCs — Server AI Manager
--  Central orchestration for all AI NPC state
-- ============================================================

-- Server-side state
local AINPC = {
    npcs = {},               -- [npcId] = { identity, tier, state, ownerId, lastUpdate }
    playerNPCs = {},         -- [playerSrc] = { [npcId] = true }  (NPCs near player)
    npcGrid = nil,           -- spatial grid for proximity queries
    rateLimiter = nil,       -- LLM rate limiter
    requestQueue = nil,      -- LLM request queue
    cooldowns = nil,         -- interaction cooldowns
    initialized = false,
    stats = {
        totalNPCs = 0,
        tierCounts = { [0] = 0, [1] = 0, [2] = 0, [3] = 0, [4] = 0 },
        llmRequests = 0,
        llmErrors = 0,
        eventsTriggered = 0,
    },
}

-- Forward declarations
local AINPC_Manager = {}
local AINPC_Promote
local AINPC_Demote
local AINPC_SyncToClient

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    -- Wait for oxmysql to be ready
    while GetResourceState('oxmysql') ~= 'started' do Wait(500) end

    -- Initialize spatial grid
    AINPC.npcGrid = AINPC_Utils.createGrid(AINPC_Config.performance.gridCellSize)
    AINPC_Manager.grid = AINPC.npcGrid  -- assign to manager after creation

    -- Initialize rate limiter
    AINPC.rateLimiter = AINPC_Utils.createRateLimiter(
        AINPC_Config.llm.maxRequestsPerSecond,
        AINPC_Config.llm.maxRequestsPerMinute
    )

    -- Initialize cooldowns
    AINPC.cooldowns = AINPC_Utils.createCooldown()

    -- Initialize request queue (LLM processor set up in llm.lua)
    -- The queue will be connected once llm.lua loads

    -- Auto-create database tables
    if AINPC_Config.database.autoMigrate then
        AINPC_Manager.runMigrations()
    end

    -- Detect framework
    local framework = AINPC_Utils.detectFramework()
    AINPC_Utils.log('Framework detected: ' .. framework)
    AINPC_Config.framework.type = framework

    AINPC.initialized = true
    AINPC_Utils.log('AI NPC Manager initialized successfully')
end)

-- ===========================
--  DATABASE MIGRATIONS
-- ===========================

function AINPC_Manager.runMigrations()
    local tables = AINPC_Config.database.tables

    -- NPC entities table
    MySQL.query([[
        CREATE TABLE IF NOT EXISTS `]] .. tables.npcs .. [[` (
            `id` VARCHAR(64) PRIMARY KEY,
            `name` VARCHAR(100) NOT NULL,
            `personality_type` VARCHAR(50) NOT NULL,
            `tier` INT DEFAULT 0,
            `traits` JSON,
            `fears` JSON,
            `ambitions` JSON,
            `financial` VARCHAR(20) DEFAULT 'working',
            `faction` VARCHAR(50),
            `home_coords` VARCHAR(100),
            `work_coords` VARCHAR(100),
            `occupation` VARCHAR(100),
            `criminal_history` JSON,
            `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ]])

    -- Memory table
    MySQL.query([[
        CREATE TABLE IF NOT EXISTS `]] .. tables.memory .. [[` (
            `id` INT AUTO_INCREMENT PRIMARY KEY,
            `npc_id` VARCHAR(64) NOT NULL,
            `memory_type` VARCHAR(20) NOT NULL DEFAULT 'episodic',
            `event_type` VARCHAR(50),
            `description` TEXT,
            `importance` FLOAT DEFAULT 0.5,
            `involves_player` BOOLEAN DEFAULT FALSE,
            `player_identifier` VARCHAR(100),
            `metadata` JSON,
            `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX `idx_npc` (`npc_id`),
            INDEX `idx_importance` (`importance`),
            INDEX `idx_type` (`memory_type`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ]])

    -- Relationships table
    MySQL.query([[
        CREATE TABLE IF NOT EXISTS `]] .. tables.relationships .. [[` (
            `id` INT AUTO_INCREMENT PRIMARY KEY,
            `npc_id` VARCHAR(64) NOT NULL,
            `target_type` VARCHAR(20) NOT NULL DEFAULT 'player',
            `target_id` VARCHAR(100) NOT NULL,
            `trust` INT DEFAULT 0,
            `fear` INT DEFAULT 0,
            `respect` INT DEFAULT 0,
            `friendship` INT DEFAULT 0,
            `hatred` INT DEFAULT 0,
            `loyalty` INT DEFAULT 0,
            `suspicion` INT DEFAULT 0,
            `last_interaction` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            `interaction_count` INT DEFAULT 0,
            UNIQUE KEY `uniq_rel` (`npc_id`, `target_type`, `target_id`),
            INDEX `idx_npc` (`npc_id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ]])

    -- World events table
    MySQL.query([[
        CREATE TABLE IF NOT EXISTS `]] .. tables.world_events .. [[` (
            `id` INT AUTO_INCREMENT PRIMARY KEY,
            `event_type` VARCHAR(50) NOT NULL,
            `coords` VARCHAR(100),
            `status` VARCHAR(20) DEFAULT 'active',
            `participants` JSON,
            `metadata` JSON,
            `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            `resolved_at` TIMESTAMP NULL,
            INDEX `idx_status` (`status`),
            INDEX `idx_type` (`event_type`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ]])

    -- Gangs table
    MySQL.query([[
        CREATE TABLE IF NOT EXISTS `]] .. tables.gangs .. [[` (
            `id` VARCHAR(50) PRIMARY KEY,
            `name` VARCHAR(100) NOT NULL,
            `leader_npc_id` VARCHAR(64),
            `territory_center` VARCHAR(100),
            `territory_radius` FLOAT DEFAULT 300.0,
            `rivalries` JSON,
            `alliances` JSON,
            `resources` INT DEFAULT 100,
            `member_count` INT DEFAULT 0,
            `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
    ]])

    AINPC_Utils.log('Database migrations complete')
end

-- ===========================
--  NPC REGISTRATION & MANAGEMENT
-- ===========================

-- Register or update an NPC on the server
-- This is called when a client discovers an ambient ped and wants
-- to register it with the AI system.
-- CRITICAL: This generates a full identity (name, age, occupation, personality)
-- so the client never shows "Name: ?" again.
function AINPC_Manager.registerNPC(npcId, data)
    if not npcId then
        npcId = AINPC_Utils.generateNPCId()
    end

    -- Extract ped info sent by the Population Manager
    local modelHash = data.modelHash
    local gender = data.gender or 'male'
    local coords = data.coords
    local personalityType = data.personalityType or 'friendly_civilian'

    -- Generate occupation using the new Occupations system
    -- This infers job from model, location, and personality
    local occupation = 'unemployed'
    if AINPC_Occupations then
        occupation = AINPC_Occupations.detect(modelHash, coords, personalityType)
    end

    -- Generate identity using the personality system
    -- but override with our new name generator for more diversity
    local identity = AINPC_Personalities.generate(personalityType, {
        name = AINPC_Names and AINPC_Names.generate(gender, occupation) or nil,
    })

    -- Enrich identity with occupation and gender
    identity.occupation = occupation
    identity.gender = gender
    identity.modelHash = modelHash

    -- Determine home area from coords
    if coords then
        identity.homeArea = AINPC_PedModels and AINPC_PedModels.getContextForCoords(coords) or 'unknown'
        identity.currentArea = identity.homeArea
    end

    -- Determine faction from personality type
    if personalityType == 'gang_member' then
        identity.faction = 'gang'
    elseif personalityType == 'police_officer' then
        identity.faction = 'police'
    elseif personalityType == 'criminal' then
        identity.faction = 'criminal'
    else
        identity.faction = 'civilian'
    end

    local npc = {
        id = npcId,
        identity = identity,
        -- Every employed/job NPC gets a persistent brain. Ordinary civilians remain lighter.
        tier = (AINPC_Config.autonomy and AINPC_Config.autonomy.jobNPCsArePersistent and occupation ~= 'unemployed') and 2 or (data.tier or 0),
        state = {
            action = 'idle',
            goal = nil,
            emotion = 'neutral',
            lastDecision = nil,
            lastUpdate = GetGameTimer(),
        },
        ownerId = nil,
        entityHandle = nil,
        coords = coords,
        personalityType = personalityType,
        faction = identity.faction or 'civilian',  -- expose faction at top level
        modelHash = modelHash,
        occupation = occupation,
        gender = gender,
        createdAt = GetGameTimer(),
        interactionCount = 0,
    }

    AINPC.npcs[npcId] = npc

    -- IMPORTANT: registering an occupation is not enough to give an NPC a
    -- daily life. The Jobs system owns the workplace/home/schedule state.
    -- Previously we detected `shopkeeper` (etc.) but never called
    -- assignOccupation(), so job NPCs had no schedule and naturally just stood
    -- around. Assign the detected job immediately.
    if occupation ~= 'unemployed' and AINPC_Jobs and AINPC_Jobs.assignOccupation then
        local assigned = AINPC_Jobs.assignOccupation(npcId, occupation)
        if not assigned then
            AINPC_Utils.warn(('Failed to assign occupation %s to NPC %s'):format(occupation, npcId))
        end
    end

    AINPC.stats.totalNPCs = AINPC.stats.totalNPCs + 1
    AINPC.stats.tierCounts[npc.tier] = (AINPC.stats.tierCounts[npc.tier] or 0) + 1

    -- Insert into spatial grid
    if npc.coords then
        AINPC.npcGrid:insert(npcId, npc.coords)
    end

    -- Persist every job NPC so their identity, memories and relationships survive streaming/restarts.
    if npc.tier >= 2 and AINPC_Config.database.useOxmysql then
        AINPC_Manager.persistNPC(npc)
    end

    -- Initialize lightweight brain for Tier 1 NPCs
    -- This gives them basic needs and emotions so debug text shows real data
    if npc.tier == 1 and AINPC_Brain and AINPC_Brain.initLightweight then
        AINPC_Brain.initLightweight(npc)
    end

    if npc.tier >= 2 and AINPC_Brain and AINPC_Brain.initBrain then
        AINPC_Brain.initBrain(npc)
    end

    AINPC_Utils.debug(('Registered NPC: %s (Tier %d, %s, %s, %s)'):format(
        npcId:sub(1, 16), npc.tier, identity.name, occupation, gender))
    return npcId, npc
end

-- Persist NPC to database
function AINPC_Manager.persistNPC(npc)
    if not AINPC_Config.database.useOxmysql then return end
    local tables = AINPC_Config.database.tables

    MySQL.prepare(
        'INSERT INTO `' .. tables.npcs .. '` (id, name, personality_type, tier, traits, fears, ambitions, financial, faction, home_coords, work_coords, occupation) ' ..
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ' ..
        'ON DUPLICATE KEY UPDATE tier = VALUES(tier), traits = VALUES(traits), updated_at = CURRENT_TIMESTAMP',
        {
            npc.id,
            npc.identity.name or 'Unknown',
            npc.personalityType,
            npc.tier,
            json.encode(npc.identity.traits or {}),
            json.encode(npc.identity.fears or {}),
            json.encode(npc.identity.ambitions or {}),
            npc.identity.financial or 'working',
            npc.faction or nil,
            npc.home and tostring(npc.home) or nil,
            npc.work and tostring(npc.work) or nil,
            npc.occupation or nil,
        }
    )
end

-- Unregister an NPC
function AINPC_Manager.unregisterNPC(npcId)
    local npc = AINPC.npcs[npcId]
    if not npc then return end

    if npc.coords then
        AINPC.npcGrid:remove(npcId, npc.coords)
    end

    AINPC.stats.tierCounts[npc.tier] = (AINPC.stats.tierCounts[npc.tier] or 1) - 1
    AINPC.stats.totalNPCs = AINPC.stats.totalNPCs - 1
    AINPC.npcs[npcId] = nil

    -- Notify clients
    TriggerClientEvent('ai_npcs:client:npcRemoved', -1, npcId)

    AINPC_Utils.debug('Unregistered NPC: ' .. npcId)
end

-- Get NPC by ID
function AINPC_Manager.getNPC(npcId)
    return AINPC.npcs[npcId]
end

-- Get all NPCs
function AINPC_Manager.getAllNPCs()
    return AINPC.npcs
end

-- Get NPCs near a coordinate
function AINPC_Manager.getNPCsNear(coords, radius)
    if not AINPC.npcGrid then return {} end
    return AINPC.npcGrid:queryRadius(coords, radius)
end

-- ===========================
--  TIER PROMOTION / DEMOTION
-- ===========================

AINPC_Promote = function(npcId, newTier)
    local npc = AINPC.npcs[npcId]
    if not npc then return false end

    newTier = math.max(0, math.min(4, newTier))
    if newTier == npc.tier then return true end

    -- Check caps
    if newTier == 3 and AINPC.stats.tierCounts[3] >= AINPC_Config.personality.maxPersistentNPCs then
        AINPC_Utils.warn('Max persistent NPCs reached, cannot promote to Tier 3')
        return false
    end
    if newTier == 4 and AINPC.stats.tierCounts[4] >= AINPC_Config.personality.maxFullAINPCs then
        AINPC_Utils.warn('Max full AI NPCs reached, cannot promote to Tier 4')
        return false
    end

    -- Update counts
    AINPC.stats.tierCounts[npc.tier] = (AINPC.stats.tierCounts[npc.tier] or 1) - 1
    AINPC.stats.tierCounts[newTier] = (AINPC.stats.tierCounts[newTier] or 0) + 1

    local oldTier = npc.tier
    npc.tier = newTier

    -- Generate identity if promoting from Tier 0/1 to Tier 2+
    if oldTier <= 1 and newTier >= 2 then
        if not npc.identity or not npc.identity.name or npc.identity.name == 'Unknown' then
            -- Use new name generator for diverse names
            local gender = npc.gender or (npc.identity and npc.identity.gender) or 'male'
            local occupation = npc.occupation or (npc.identity and npc.identity.occupation) or 'unemployed'
            local name = AINPC_Names and AINPC_Names.generate(gender, occupation) or nil
            npc.identity = AINPC_Personalities.generate(npc.personalityType, { name = name })
            npc.identity.occupation = occupation
            npc.identity.gender = gender
        end
        -- Initialize the full brain when reaching Tier 2+
        if AINPC_Brain and newTier >= (AINPC_Config.brain.minTierForBrain or 2) then
            AINPC_Brain.initBrain(npc)
        end
    end

    -- Initialize lightweight brain for Tier 1 (basic needs + emotions for debug)
    if newTier == 1 and AINPC_Brain and AINPC_Brain.initLightweight then
        AINPC_Brain.initLightweight(npc)
    end

    -- Persist if Tier 3+
    if newTier >= 3 then
        AINPC_Manager.persistNPC(npc)
    end

    -- Notify clients
    TriggerClientEvent('ai_npcs:client:npcTierChanged', -1, npcId, newTier, oldTier)

    AINPC_Utils.debug(('NPC %s promoted from Tier %s to Tier %s'):format(npcId, oldTier, newTier))
    return true
end

AINPC_Demote = function(npcId)
    local npc = AINPC.npcs[npcId]
    if not npc or npc.tier <= 0 then return false end

    local newTier = npc.tier - 1
    AINPC.stats.tierCounts[npc.tier] = (AINPC.stats.tierCounts[npc.tier] or 1) - 1
    AINPC.stats.tierCounts[newTier] = (AINPC.stats.tierCounts[newTier] or 0) + 1

    local oldTier = npc.tier
    npc.tier = newTier
    npc.state.action = 'idle'
    npc.state.goal = nil

    TriggerClientEvent('ai_npcs:client:npcTierChanged', -1, npcId, newTier, oldTier)

    AINPC_Utils.debug(('NPC %s demoted from Tier %s to Tier %s'):format(npcId, oldTier, newTier))
    return true
end

-- ===========================
--  OWNERSHIP (multiplayer)
-- ===========================

function AINPC_Manager.assignOwnership(npcId, src)
    local npc = AINPC.npcs[npcId]
    if not npc then return false end

    -- Don't steal ownership from another player unless they're out of range
    if npc.ownerId and npc.ownerId ~= src then
        local ownerPed = GetPlayerPed(npc.ownerId)
        local ownerCoords = GetEntityCoords(ownerPed)
        if npc.coords and AINPC_Utils.distance(ownerCoords, npc.coords) < AINPC_Config.multiplayer.ownershipTransferDistance then
            return false  -- current owner is still in range
        end
    end

    -- Remove from previous owner's list
    if npc.ownerId and AINPC.playerNPCs[npc.ownerId] then
        AINPC.playerNPCs[npc.ownerId][npcId] = nil
    end

    -- Assign to new owner
    npc.ownerId = src
    if not AINPC.playerNPCs[src] then
        AINPC.playerNPCs[src] = {}
    end
    AINPC.playerNPCs[src][npcId] = true

    return true
end

function AINPC_Manager.releaseOwnership(npcId, src)
    local npc = AINPC.npcs[npcId]
    if not npc or npc.ownerId ~= src then return end

    npc.ownerId = nil
    if AINPC.playerNPCs[src] then
        AINPC.playerNPCs[src][npcId] = nil
    end
end

-- ===========================
--  CLIENT SYNC
-- ===========================

AINPC_SyncToClient = function(src)
    -- Send NPC data to a specific client
    local playerPed = GetPlayerPed(src)
    local playerCoords = GetEntityCoords(playerPed)
    local nearbyNPCs = {}

    if AINPC.npcGrid then
        local found = AINPC.npcGrid:queryRadius(playerCoords, 100.0)
        for npcId, coords in pairs(found) do
            local npc = AINPC.npcs[npcId]
            if npc then
                nearbyNPCs[#nearbyNPCs + 1] = {
                    id = npcId,
                    tier = npc.tier,
                    personalityType = npc.personalityType,
                    faction = npc.faction or (npc.identity and npc.identity.faction) or 'civilian',
                    identity = npc.identity,
                    state = npc.state,
                    coords = coords,
                }
            end
        end
    end

    TriggerClientEvent('ai_npcs:client:syncNPCs', src, nearbyNPCs)
end

-- ===========================
--  EVENTS (client → server)
-- ===========================

-- Client reports an NPC it wants to register
RegisterNetEvent('ai_npcs:server:registerNPC', function(data)
    local src = source
    if not data then return end

    -- Idempotency guard: a retry or duplicate client event must not create
    -- a second server-side identity for the same registration ID.
    if data.id and AINPC.npcs[data.id] then
        local existing = AINPC.npcs[data.id]
        if not existing.ownerId or existing.ownerId == src then
            AINPC_Manager.assignOwnership(data.id, src)
            TriggerClientEvent('ai_npcs:client:npcRegistered', src, data.id, existing)
        end
        return
    end

    -- Validate the registration
    if AINPC_Validation then
        local valid, reason = AINPC_Validation.validateNPCRegistration(src, data)
        if not valid then
            AINPC_Utils.debug(('NPC registration rejected: %s'):format(reason))
            return
        end
    end

    local npcId, npc = AINPC_Manager.registerNPC(data.id, data)
    if npcId then
        AINPC_Manager.assignOwnership(npcId, src)
        -- Send the FULL NPC data (with identity) back to the client
        -- This is critical: the client has a placeholder with identity=nil,
        -- and this is where the identity gets filled in.
        TriggerClientEvent('ai_npcs:client:npcRegistered', src, npcId, npc)
    end
end)

-- Client reports that a ped has despawned (left streaming range or deleted)
RegisterNetEvent('ai_npcs:server:pedDespawned', function(npcId)
    local src = source
    if not npcId then return end

    local npc = AINPC.npcs[npcId]
    if not npc then return end

    -- Only the owner should report despawns
    if npc.ownerId and npc.ownerId ~= src then return end

    -- Release ownership
    AINPC_Manager.releaseOwnership(npcId, src)

    -- For Tier 0-1 NPCs, just remove them (they're not persistent)
    if npc.tier <= 1 then
        AINPC_Manager.unregisterNPC(npcId)
    else
        -- For Tier 2+ NPCs, save state but keep them in the registry
        -- They'll be re-associated when a ped spawns near them again
        npc.entityHandle = nil
        npc.lastSeen = GetGameTimer()
        if npc.tier >= 3 and AINPC_Config.database.useOxmysql then
            AINPC_Manager.persistNPC(npc)
        end
        AINPC_Utils.debug(('NPC %s ped despawned, state preserved (Tier %d)'):format(
            npcId:sub(1, 16), npc.tier))
    end
end)

-- Alias for npcDespawned (sent by perception cleanup loop)
RegisterNetEvent('ai_npcs:server:npcDespawned', function(npcId)
    local src = source
    if not npcId then return end

    local npc = AINPC.npcs[npcId]
    if not npc then return end

    -- Only the owner should report despawns
    if npc.ownerId and npc.ownerId ~= src then return end

    -- Release ownership and unregister
    AINPC_Manager.releaseOwnership(npcId, src)
    if npc.tier <= 1 then
        AINPC_Manager.unregisterNPC(npcId)
    else
        npc.entityHandle = nil
        npc.lastSeen = GetGameTimer()
    end

    -- Remove from spatial grid
    if AINPC.npcGrid and npc.coords then
        AINPC.npcGrid:remove(npcId, npc.coords)
    end
end)

-- Client requests tier promotion for an NPC
RegisterNetEvent('ai_npcs:server:promoteNPC', function(npcId, newTier)
    local src = source
    if not npcId or not newTier then return end

    local npc = AINPC.npcs[npcId]
    if not npc then return end

    -- Only the owner can promote
    if npc.ownerId and npc.ownerId ~= src then return end

    -- Can only promote up (not down)
    if newTier <= npc.tier then return end

    -- Cap at Tier 4
    newTier = math.min(newTier, 4)

    AINPC_Promote(npcId, newTier)
end)

-- Client reports NPC perception data
RegisterNetEvent('ai_npcs:server:perceptionUpdate', function(npcId, perceptionData)
    local src = source

    -- Validate the perception update
    if AINPC_Validation then
        local valid, reason = AINPC_Validation.validatePerceptionUpdate(src, npcId, perceptionData)
        if not valid then
            if reason ~= 'duplicate' then  -- don't log duplicates, too noisy
                AINPC_Utils.debug(('Perception update rejected: %s'):format(reason))
            end
            return
        end
    end

    local npc = AINPC.npcs[npcId]
    if not npc or npc.ownerId ~= src then return end

    -- Store perception data for decision making
    npc.perception = perceptionData
    npc.state.lastUpdate = GetGameTimer()

    -- Update coords in grid
    if perceptionData.npcCoords then
        if npc.coords then
            AINPC.npcGrid:remove(npcId, npc.coords)
        end
        npc.coords = perceptionData.npcCoords
        AINPC.npcGrid:insert(npcId, npc.coords)
    end
end)

-- Client requests AI decision for an NPC
-- This is now a COMPATIBILITY WRAPPER — the Brain is the sole authority
-- for Tier 2+ NPC decisions. This event submits a stimulus to the Brain
-- and the Brain will send the decision back to the client.
RegisterNetEvent('ai_npcs:server:requestDecision', function(npcId, context)
    local src = source
    local npc = AINPC.npcs[npcId]
    if not npc then return end

    -- If the Brain is loaded, route through it (unified pathway)
    if AINPC_Brain then
        -- Ensure brain is initialized
        if not npc.brain then
            AINPC_Brain.initBrain(npc)
        end

        -- Submit the player action as a stimulus to the Brain
        -- The Brain will decide: local reflex or LLM reasoning
        -- and will send the result back to the client via
        -- 'ai_npcs:client:executeBrainDecision' or 'ai_npcs:client:conversationResponse'
        if context and context.playerAction then
            -- This is a conversation request — route through brain's interaction handler
            AINPC_Brain.handlePlayerInteraction(npcId, src, context.playerAction, context.data or {})
        else
            -- This is a general decision request — force a brain tick
            -- The brain will select a goal and execute it
            AINPC_Brain.tick(npc)
        end

        -- Also send the result via the old event for backwards compatibility
        -- (the client may be listening on 'ai_npcs:client:decisionResult')
        if npc.state and npc.state.lastDecision then
            TriggerClientEvent('ai_npcs:client:decisionResult', src, npcId, npc.state.lastDecision, nil)
        end
        return
    end

    -- === FALLBACK: Brain not loaded — use old pathway ===
    -- Check rate limits
    if not AINPC.rateLimiter:canRequest() then
        AINPC_Utils.debug('Rate limited: skipping AI decision for ' .. npcId)
        TriggerClientEvent('ai_npcs:client:decisionResult', src, npcId, nil, 'rate_limited')
        return
    end

    -- Build full context for AI
    local fullContext = {
        npc = npc,
        perception = context.perception or npc.perception,
        playerAction = context.playerAction,
        conversationHistory = context.conversationHistory,
    }

    -- Request decision from LLM (async)
    if AINPC_LLM then
        AINPC_LLM.requestDecision(npcId, fullContext, function(decision, err)
            if err then
                AINPC.stats.llmErrors = AINPC.stats.llmErrors + 1
                -- Fallback to rule-based
                if AINPC_Config.llm.fallbackToRules then
                    decision = AINPC_Manager.ruleBasedDecision(npc, fullContext)
                end
            else
                AINPC.stats.llmRequests = AINPC.stats.llmRequests + 1
            end

            if decision then
                npc.state.lastDecision = decision
                npc.state.action = decision.intent or 'idle'
                if decision.emotion then
                    npc.state.emotion = decision.emotion
                    npc.identity.emotion = decision.emotion
                end
            end

            TriggerClientEvent('ai_npcs:client:decisionResult', src, npcId, decision, err)
        end)
    else
        -- LLM not loaded yet, use rule-based
        local decision = AINPC_Manager.ruleBasedDecision(npc, fullContext)
        TriggerClientEvent('ai_npcs:client:decisionResult', src, npcId, decision, nil)
    end
end)

-- Client reports NPC interaction
RegisterNetEvent('ai_npcs:server:interaction', function(npcId, interactionType, data)
    local src = source

    -- Validate the interaction
    if AINPC_Validation then
        local valid, reason = AINPC_Validation.validateInteraction(src, npcId, interactionType, data)
        if not valid then
            AINPC_Utils.debug(('Interaction rejected: %s'):format(reason))
            return
        end
    end

    local npc = AINPC.npcs[npcId]
    if not npc then return end

    -- Check cooldown
    local cooldownKey = src .. '_' .. npcId
    if AINPC.cooldowns:isOnCooldown(cooldownKey) then
        AINPC_Utils.debug('Interaction cooldown for player ' .. src .. ' NPC ' .. npcId)
        return
    end
    AINPC.cooldowns:set(cooldownKey, AINPC_Config.safety.playerInteractionCooldown * 1000)

    -- Increment interaction count
    npc.interactionCount = (npc.interactionCount or 0) + 1

    -- Auto-promote based on interaction count
    if npc.interactionCount >= AINPC_Config.tiers.promotion.tier3InteractionCount and npc.tier < 3 then
        AINPC_Promote(npcId, 3)
    elseif npc.tier < 2 and AINPC_Config.tiers.promotion.tier2OnInteraction then
        AINPC_Promote(npcId, 2)
    end

    -- Update relationships
    if AINPC_Relationships then
        local playerIdentifier = GetPlayerIdentifierByType(src, 'license') or tostring(src)
        AINPC_Relationships.applyInteraction(npcId, 'player', playerIdentifier, interactionType, data)
    end

    -- Route through the Brain (handles beliefs, needs, emotions, and LLM)
    if AINPC_Brain then
        AINPC_Brain.handlePlayerInteraction(npcId, src, interactionType, data)
    end

    -- Store memory
    if AINPC_Memory then
        AINPC_Memory.storeEvent(npcId, {
            type = 'player_interaction',
            interactionType = interactionType,
            playerSrc = src,
            data = data,
            involvedNPC = true,
        })
    end

    AINPC_Utils.debug(('NPC %s interaction: %s from player %s'):format(npcId, interactionType, src))
end)

-- ===========================
--  RULE-BASED FALLBACK AI
--  Used when LLM is unavailable
-- ===========================

function AINPC_Manager.ruleBasedDecision(npc, context)
    if not npc or not context then
        return { intent = 'idle', emotion = 'neutral', confidence = 0.5 }
    end

    local perception = context.perception or {}
    local personality = npc.identity or {}
    local bias = personality.reactionBias or {}
    local emotion = personality.emotion or 'neutral'

    -- Check for immediate threats
    if perception.gunshots_detected then
        local reaction = bias.gunshot or 'flee'
        -- Map reactionBias values to valid actions
        local gunshotActionMap = {
            flee = 'run',
            panic_flee = 'run',
            take_cover_then_fight = math.random() < 0.5 and 'hide' or 'defend',
            flee_call_police = math.random() < 0.5 and 'run' or 'call_police',
            fight_or_flee = math.random() < 0.5 and 'attack' or 'run',
            fight = 'attack',
            respond_code3 = 'patrol',
            assess_profit = 'investigate',
            wait_for_safe = 'hide',
            ignore_focus_fire = 'idle',
            drive_away = 'drive_away',
            hide_in_shop = 'hide',
            duck_call_police = math.random() < 0.5 and 'hide' or 'call_police',
            call_police_take_cover = math.random() < 0.5 and 'call_police' or 'hide',
            flee_call_security = math.random() < 0.5 and 'run' or 'call_police',
            film_from_distance = 'observe',
        }
        reaction = gunshotActionMap[reaction] or 'run'
        return {
            intent = reaction,
            emotion = AINPC_Personalities.emotionTransition(emotion, 'gunshot', personality),
            dialogue = AINPC_Manager.getReactionDialogue(reaction, personality),
            confidence = 0.8,
        }
    end

    -- Check for threats from player
    if context.playerAction == 'threaten' then
        local reaction = bias.threat or 'comply'
        -- Map reactionBias values to valid actions
        local threatActionMap = {
            comply = 'surrender',
            comply_immediately = 'surrender',
            fight_back = 'attack',
            negotiate = 'negotiate',
            arrest = 'attack',  -- police "arrest" → confront = attack
            extort = 'threaten',
            retreat = 'walk_away',
            stand_ground = 'defend',
            give_money = 'surrender',
            warn_then_retreat = 'walk_away',
            beg = 'beg',
            pay_off = 'surrender',
            bargain = 'negotiate',
            offer_info = 'negotiate',
        }
        reaction = threatActionMap[reaction] or 'surrender'
        return {
            intent = reaction,
            emotion = AINPC_Personalities.emotionTransition(emotion, 'threatened', personality),
            dialogue = AINPC_Manager.getReactionDialogue(reaction, personality),
            confidence = 0.75,
        }
    end

    -- Check for friendly interaction
    if context.playerAction == 'talk' then
        local reaction = bias.friendly or 'respond_friendly'
        return {
            intent = 'talk',
            emotion = AINPC_Personalities.emotionTransition(emotion, 'friendly_interaction', personality),
            dialogue = AINPC_Manager.getGreeting(personality),
            confidence = 0.7,
        }
    end

    -- Check for crime nearby
    if perception.crime_detected then
        local reaction = bias.crime or 'ignore'
        -- Map reactionBias values to valid actions
        local crimeActionMap = {
            ignore = 'idle',
            ignore_or_report = math.random() < 0.5 and 'report_crime' or 'idle',
            hide = 'hide',
            join_or_watch = math.random() < 0.3 and 'investigate' or 'idle',
            report_if_safe = math.random() < 0.5 and 'call_police' or 'idle',
            join = 'investigate',
            participate = 'investigate',
            intervene = 'investigate',
            ignore_or_extort = math.random() < 0.3 and 'investigate' or 'idle',
            treat_injured = 'help',
            ignore_if_not_fire = 'idle',
            drive_away = 'drive_away',
            call_police_if_safe = math.random() < 0.5 and 'call_police' or 'idle',
            kick_out_or_ignore = math.random() < 0.3 and 'investigate' or 'idle',
            confront_or_report = math.random() < 0.5 and 'investigate' or 'report_crime',
            call_police = 'call_police',
            document = 'observe',
            sell_info_to_police = 'call_police',
        }
        reaction = crimeActionMap[reaction] or 'idle'
        return {
            intent = reaction,
            emotion = AINPC_Personalities.emotionTransition(emotion, 'witnessed_violence', personality),
            confidence = 0.6,
        }
    end

    -- Default: idle
    return {
        intent = 'idle',
        emotion = emotion,
        confidence = 0.5,
    }
end

-- Simple dialogue generators for fallback
function AINPC_Manager.getGreeting(personality)
    local greetings = {
        friendly_civilian = { 'Hey there! Nice day, huh?', 'How\'s it going?', 'Hey! What\'s up?' },
        nervous_civilian = { 'Oh... hi.', 'C-can I help you?', 'Please don\'t hurt me...' },
        aggressive_civilian = { 'What do you want?', 'You got a problem?', 'Make it quick.' },
        businessman = { 'Yes? I\'m quite busy.', 'Can this wait? I have a meeting.', 'Make it quick, time is money.' },
        shopkeeper = { 'Welcome! Looking for anything specific?', 'Come in, come in!', 'How can I help you today?' },
        homeless = { 'Spare some change?', 'Hey... you got anything to eat?', 'It\'s cold today...' },
        police_officer = { 'Everything okay here?', 'Can I help you, citizen?', 'Move along, nothing to see.' },
        gang_member = { 'What you doing in my hood?', 'You lost or something?', 'Better have a good reason to be here.' },
    }
    local list = greetings[personality.personalityType] or greetings.friendly_civilian
    return list[math.random(1, #list)]
end

function AINPC_Manager.getReactionDialogue(reaction, personality)
    local dialogues = {
        flee = { 'Oh god, run!', 'Get out of here!', 'I\'m not staying for this!' },
        panic_flee = { 'AAAAHHH!', 'HELP! SOMEBODY HELP!', 'I DON\'T WANNA DIE!' },
        comply = { 'Okay, okay! Just don\'t hurt me!', 'Take whatever you want!', 'Please, I have a family!' },
        comply_immediately = { 'Whatever you say! Here, take it!', 'Don\'t shoot! Please!', 'I\'ll do anything!' },
        fight_back = { 'You think I\'m scared of you?!', 'Bring it on!', 'You messed with the wrong person!' },
        call_police = { 'I\'m calling the cops!', '911, help!', 'The police will hear about this!' },
        hide = { 'I need to hide...', 'Get down, get down!', 'Don\'t let them see me.' },
        respond_friendly = { 'Hey, nice to meet you!', 'How\'s your day going?', 'Good to see you!' },
        suspicious = { 'What do you want from me?', 'Why are you talking to me?', 'I don\'t know you...' },
        negotiate = { 'Maybe we can work something out?', 'Let\'s be reasonable here.', 'There\'s a deal to be made.' },
        ignore = { 'Not my problem.', 'I didn\'t see anything.', 'Mind my own business.' },
        report_if_safe = { 'I should tell someone about this...', 'Is it safe to call?', 'Someone needs to know.' },
    }
    local list = dialogues[reaction] or { '...' }
    return list[math.random(1, #list)]
end

-- ===========================
--  DEMOTION CHECKER
--  Periodically demotes inactive NPCs
-- ===========================

CreateThread(function()
    while not AINPC.initialized do Wait(1000) end

    while true do
        Wait(60000)  -- check every minute
        local now = GetGameTimer()
        local timeout = AINPC_Config.tiers.demotionTimeout * 1000

        for npcId, npc in pairs(AINPC.npcs) do
            if npc.tier > 0 and npc.state.lastUpdate then
                if now - npc.state.lastUpdate > timeout then
                    AINPC_Demote(npcId)
                end
            end
        end
    end
end)

-- ===========================
--  PLAYER CONNECT/DISCONNECT
-- ===========================

AddEventHandler('playerJoining', function()
    local src = source
    AINPC_Utils.debug('Player joining: ' .. src)
    -- Sync nearby NPCs after a short delay
    SetTimeout(5000, function()
        if GetPlayerPing(src) > 0 then
            AINPC_SyncToClient(src)
        end
    end)
end)

AddEventHandler('playerDropped', function()
    local src = source
    AINPC_Utils.debug('Player dropped: ' .. src)

    -- Release ownership of all NPCs owned by this player
    if AINPC.playerNPCs[src] then
        for npcId in pairs(AINPC.playerNPCs[src]) do
            AINPC_Manager.releaseOwnership(npcId, src)
        end
        AINPC.playerNPCs[src] = nil
    end
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('GetNPC', function(npcId)
    return AINPC.npcs[npcId]
end)

exports('GetAllNPCs', function()
    return AINPC.npcs
end)

exports('GetStats', function()
    return AINPC.stats
end)

exports('RegisterNPC', function(data)
    return AINPC_Manager.registerNPC(nil, data)
end)

exports('PromoteNPC', function(npcId, tier)
    return AINPC_Promote(npcId, tier)
end)

exports('DemoteNPC', function(npcId)
    return AINPC_Demote(npcId)
end)

exports('GetNPCsNear', function(coords, radius)
    return AINPC_Manager.getNPCsNear(coords, radius)
end)

-- Global reference for other server scripts
AINPC_Manager.npcs = AINPC.npcs
AINPC_Manager.stats = AINPC.stats
AINPC_Manager.grid = AINPC.npcGrid -- set during initialization; may be nil until oxmysql is ready
AINPC_Manager.PromoteNPC = AINPC_Promote
AINPC_Manager.DemoteNPC = AINPC_Demote
AINPC_Manager.unregisterNPC = AINPC_Manager.unregisterNPC
_G.AINPC_Manager = AINPC_Manager
