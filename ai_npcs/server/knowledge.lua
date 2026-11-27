-- ============================================================
--  AI NPCs — Knowledge Propagation System
--  Manages how information spreads between NPCs.
--
--  This is what makes the city feel ALIVE:
--    - A player robs a store → witness NPC tells other NPCs
--    - A gang member sees a rival → warns their gang
--    - A journalist hears about a crime → investigates
--    - Police receive reports → investigate
--    - Rumors spread with decreasing accuracy
--    - Reputation builds over time
--
--  Information pathways:
--    Witness → directly tells police
--    Witness → tells friend → friend tells friend (rumor)
--    Police → broadcast to other police
--    Journalist → publishes (broadcast to many)
--    Overheard → random NPC picks up partial info
-- ============================================================

AINPC_Knowledge = {}

-- ===========================
--  HARD LIMITS (prevents chain reactions)
-- ===========================

local KnowledgeLimits = {
    -- Maximum propagation depth (how many hops information can make)
    maxPropagationDepth = 5,

    -- Maximum recipients per event (one NPC can't tell 100 others at once)
    maxRecipientsPerEvent = 3,

    -- Maximum updates per NPC per minute (rate limiting)
    maxUpdatesPerNPCPerMinute = 5,

    -- Deduplication: don't spread the same info twice within this window
    dedupCooldown = 10000,  -- 10 seconds

    -- Police broadcast cooldown (don't spam the radio)
    policeBroadcastCooldown = 30000,  -- 30 seconds

    -- Maximum total pending exchanges (global cap)
    maxPendingExchanges = 200,

    -- Auto-spread: maximum NPCs that can spread info per tick
    maxAutoSpreadsPerTick = 5,

    -- Belief update cooldown: don't update the same belief too rapidly
    beliefUpdateCooldown = 5000,  -- 5 seconds per NPC per belief
}

local KnowledgeState = {
    -- Pending information exchanges (NPC A wants to tell NPC B something)
    pendingExchanges = {},
    -- Reputation cache: [playerIdentifier] = { crimeScore, helpScore, knownByCount }
    reputationCache = {},
    -- Information spread tracking: [infoHash] = { spreadCount, lastSpread, depth }
    spreadTracking = {},
    -- Per-NPC rate limiting: [npcId] = { count, windowStart }
    npcRateLimits = {},
    -- Per-NPC belief update cooldowns: [npcId_beliefKey] = timestamp
    beliefCooldowns = {},
    -- Police broadcast cooldown tracker
    lastPoliceBroadcast = 0,
    -- Dedup: [exchangeHash] = timestamp
    exchangeDedup = {},
    initialized = false,
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    while not AINPC_Manager or not AINPC_Brain do Wait(500) end
    KnowledgeState.initialized = true

    -- Knowledge spread tick: process pending information exchanges
    CreateThread(function()
        while true do
            Wait(2000)  -- check every 2 seconds
            AINPC_Knowledge._processExchanges()
        end
    end)

    -- Reputation update tick
    CreateThread(function()
        while true do
            Wait(60000)  -- update every minute
            AINPC_Knowledge._updateReputationCache()
        end
    end)

    AINPC_Utils.log('Knowledge propagation system initialized')
end)

-- ===========================
--  INFORMATION EXCHANGE
--  One NPC tells another NPC something
-- ===========================

-- Queue an information exchange (NPC A tells NPC B)
function AINPC_Knowledge.queueExchange(fromNpcId, toNpcId, info)
    if not fromNpcId or not toNpcId or not info then return end
    if fromNpcId == toNpcId then return end  -- don't tell yourself

    -- LIMIT 1: Global cap on pending exchanges
    if #KnowledgeState.pendingExchanges >= KnowledgeLimits.maxPendingExchanges then
        return  -- drop the exchange; system is overloaded
    end

    -- LIMIT 2: Rate limiting per source NPC
    if not AINPC_Knowledge._checkNPCRateLimit(fromNpcId) then
        return  -- this NPC has spread too much info recently
    end

    -- LIMIT 3: Dedup — don't queue the same exchange twice
    local exchangeHash = fromNpcId .. '_' .. toNpcId .. '_' ..
        info.subjectType .. '_' .. tostring(info.subjectId) .. '_' .. info.predicate
    if not AINPC_Knowledge._checkExchangeDedup(exchangeHash) then
        return  -- duplicate exchange
    end

    -- LIMIT 4: Propagation depth — track how far this info has spread
    local infoHash = info.subjectType .. ':' .. tostring(info.subjectId) .. ':' .. info.predicate
    local tracking = KnowledgeState.spreadTracking[infoHash]
    if tracking and tracking.depth >= KnowledgeLimits.maxPropagationDepth then
        return  -- this info has spread too far; stop the chain
    end

    KnowledgeState.pendingExchanges[#KnowledgeState.pendingExchanges + 1] = {
        fromNpcId = fromNpcId,
        toNpcId = toNpcId,
        info = info,            -- { subjectType, subjectId, predicate, value, data }
        queuedAt = GetGameTimer(),
        infoHash = infoHash,
    }
end

-- Check NPC rate limit (max updates per NPC per minute)
function AINPC_Knowledge._checkNPCRateLimit(npcId)
    local now = GetGameTimer()
    local rl = KnowledgeState.npcRateLimits[npcId]

    if not rl then
        KnowledgeState.npcRateLimits[npcId] = { count = 1, windowStart = now }
        return true
    end

    if now - rl.windowStart > 60000 then
        rl.count = 1
        rl.windowStart = now
        return true
    end

    rl.count = rl.count + 1
    return rl.count <= KnowledgeLimits.maxUpdatesPerNPCPerMinute
end

-- Check exchange dedup
function AINPC_Knowledge._checkExchangeDedup(hash)
    local now = GetGameTimer()
    local lastTime = KnowledgeState.exchangeDedup[hash]

    if lastTime and (now - lastTime) < KnowledgeLimits.dedupCooldown then
        return false  -- duplicate
    end

    KnowledgeState.exchangeDedup[hash] = now
    return true
end

-- Check belief update cooldown for a specific NPC + belief
function AINPC_Knowledge._checkBeliefCooldown(npcId, beliefKey)
    local key = npcId .. '_' .. beliefKey
    local now = GetGameTimer()
    local lastTime = KnowledgeState.beliefCooldowns[key]

    if lastTime and (now - lastTime) < KnowledgeLimits.beliefUpdateCooldown then
        return false  -- too soon
    end

    KnowledgeState.beliefCooldowns[key] = now
    return true
end

-- Process pending exchanges
function AINPC_Knowledge._processExchanges()
    if #KnowledgeState.pendingExchanges == 0 then return end

    -- Process up to 10 exchanges per tick
    local processed = 0
    while #KnowledgeState.pendingExchanges > 0 and processed < 10 do
        local exchange = table.remove(KnowledgeState.pendingExchanges, 1)

        local fromNpc = AINPC_Manager.getNPC(exchange.fromNpcId)
        local toNpc = AINPC_Manager.getNPC(exchange.toNpcId)

        if fromNpc and toNpc and fromNpc.brain and toNpc.brain then
            -- Check if both NPCs are near each other
            if fromNpc.coords and toNpc.coords then
                local dist = AINPC_Utils.distance(fromNpc.coords, toNpc.coords)
                if dist < 20.0 then  -- must be within 20m to talk
                    -- Get relationship between the two NPCs
                    local rel = nil
                    if AINPC_Relationships then
                        -- We need synchronous access; use cache
                        -- For now, use the cached relationship if available
                        -- (the async get would complicate this)
                    end

                    -- Transfer the belief
                    AINPC_Beliefs.fromInformation(
                        toNpc.brain.beliefs,
                        exchange.info,
                        rel
                    )

                    -- Track spread depth
                    AINPC_Knowledge._trackSpread(exchange.infoHash or '')

                    -- If the receiving NPC now knows this, they might spread it further
                    -- but the rate limiter and depth cap will prevent chain reactions

                    -- Small social need boost for both
                    AINPC_Needs.restore(fromNpc.brain.needs, 'social', 'talk')
                    AINPC_Needs.restore(toNpc.brain.needs, 'social', 'talk')

                    AINPC_Utils.debug(('Knowledge: %s told %s about %s:%s:%s'):format(
                        exchange.fromNpcId:sub(1, 12),
                        exchange.toNpcId:sub(1, 12),
                        exchange.info.subjectType,
                        exchange.info.subjectId,
                        exchange.info.predicate))

                    processed = processed + 1
                end
            end
        end
    end
end

-- ===========================
--  AUTOMATIC SPREAD
--  When NPCs are near each other and one has notable information,
--  there's a chance they'll share it
-- ===========================

function AINPC_Knowledge._autoSpreadTick()
    if not AINPC_Manager or not AINPC_Manager.npcs then return end

    local spreadsThisTick = 0

    -- Group NPCs by proximity
    for npcId, npc in pairs(AINPC_Manager.npcs) do
        if spreadsThisTick >= KnowledgeLimits.maxAutoSpreadsPerTick then
            break  -- hit the cap for this tick
        end

        if npc.tier >= 2 and npc.brain and npc.coords then
            -- Find nearby NPCs
            local nearby = AINPC_Manager.getNPCsNear(npc.coords, 15.0)
            for otherId, otherCoords in pairs(nearby) do
                if spreadsThisTick >= KnowledgeLimits.maxAutoSpreadsPerTick then
                    break
                end

                if otherId ~= npcId then
                    local otherNpc = AINPC_Manager.getNPC(otherId)
                    if otherNpc and otherNpc.tier >= 2 and otherNpc.brain then
                        -- Chance to share information
                        if math.random() < 0.05 then  -- 5% chance per proximity check
                            AINPC_Knowledge._maybeShareInfo(npc, otherNpc)
                            spreadsThisTick = spreadsThisTick + 1
                        end
                    end
                end
            end
        end
    end
end

-- Maybe share notable information from NPC A to NPC B
function AINPC_Knowledge._maybeShareInfo(fromNpc, toNpc)
    if not fromNpc.brain or not toNpc.brain then return end

    -- Find notable beliefs worth sharing
    local shareableBeliefs = {}
    for _, belief in pairs(fromNpc.brain.beliefs.beliefs or {}) do
        -- Only share high-confidence, notable beliefs
        if belief.confidence > 0.5 then
            -- Crime information is most likely to be shared
            if belief.predicate == 'committed_crime' or
               belief.predicate == 'is_dangerous' or
               belief.predicate == 'is_criminal' then
                shareableBeliefs[#shareableBeliefs + 1] = belief
            end
        end
    end

    if #shareableBeliefs == 0 then return end

    -- Pick one belief to share
    local belief = shareableBeliefs[math.random(1, #shareableBeliefs)]

    -- Check if toNpc already knows this
    local existing = AINPC_Beliefs.get(toNpc.brain.beliefs, belief.subjectType, belief.subjectId, belief.predicate)
    if existing and existing.confidence > 0.7 then
        return  -- already knows
    end

    -- Queue the exchange
    AINPC_Knowledge.queueExchange(fromNpc.id, toNpc.id, {
        subjectType = belief.subjectType,
        subjectId = belief.subjectId,
        predicate = belief.predicate,
        value = belief.value,
        data = belief.data,
    })
end

-- ===========================
--  WITNESS REPORTING
--  When an NPC witnesses a crime, they can report it to police
-- ===========================

function AINPC_Knowledge.witnessReportCrime(witnessNpcId, crimeInfo)
    local witness = AINPC_Manager.getNPC(witnessNpcId)
    if not witness or not witness.brain then return end

    -- Find nearby police NPCs
    local nearbyPolice = {}
    if witness.coords then
        local nearby = AINPC_Manager.getNPCsNear(witness.coords, 50.0)
        for npcId, _ in pairs(nearby) do
            local npc = AINPC_Manager.getNPC(npcId)
            if npc and npc.personalityType == 'police_officer' then
                nearbyPolice[#nearbyPolice + 1] = npc
            end
        end
    end

    -- If no police nearby, report to world state (triggers police dispatch)
    if #nearbyPolice == 0 then
        if AINPC_WorldState then
            AINPC_WorldState.reportCrime(crimeInfo.type, witness.coords, crimeInfo.severity or 2, witnessNpcId)
        end
        return
    end

    -- Tell the nearest police officer
    local nearest = nearbyPolice[1]
    local nearestDist = math.huge
    for _, police in ipairs(nearbyPolice) do
        if police.coords and witness.coords then
            local d = AINPC_Utils.distance(police.coords, witness.coords)
            if d < nearestDist then
                nearest = police
                nearestDist = d
            end
        end
    end

    if nearest then
        AINPC_Knowledge.queueExchange(witnessNpcId, nearest.id, {
            subjectType = 'player',
            subjectId = crimeInfo.playerIdentifier or 'unknown',
            predicate = 'committed_crime',
            value = true,
            data = {
                crimeType = crimeInfo.type,
                location = crimeInfo.coords or witness.coords,
                witnessId = witnessNpcId,
            },
        })

        -- Also set the police officer's belief directly (more reliable than rumor)
        if nearest.brain then
            AINPC_Beliefs.set(nearest.brain.beliefs, 'player',
                crimeInfo.playerIdentifier or 'unknown',
                'committed_crime', true, 'heard_directly', {
                    crimeType = crimeInfo.type,
                    location = crimeInfo.coords or witness.coords,
                    witnessId = witnessNpcId,
                })
        end

        AINPC_Utils.debug(('Witness %s reported crime to officer %s'):format(
            witnessNpcId:sub(1, 12), nearest.id:sub(1, 12)))
    end
end

-- ===========================
--  POLICE BROADCAST
--  When one police officer learns about a crime, they tell other officers
-- ===========================

function AINPC_Knowledge.policeBroadcast(fromOfficerId, crimeInfo)
    -- COOLDOWN: don't spam police broadcasts
    local now = GetGameTimer()
    if now - KnowledgeState.lastPoliceBroadcast < KnowledgeLimits.policeBroadcastCooldown then
        return  -- too soon since last broadcast
    end
    KnowledgeState.lastPoliceBroadcast = now

    local officer = AINPC_Manager.getNPC(fromOfficerId)
    if not officer or not officer.brain then return end

    -- Find all other police NPCs
    for npcId, npc in pairs(AINPC_Manager.npcs or {}) do
        if npc.personalityType == 'police_officer' and npcId ~= fromOfficerId then
            if npc.brain then
                -- Check if they already know
                local existing = AINPC_Beliefs.get(npc.brain.beliefs, 'player',
                    crimeInfo.playerIdentifier or 'unknown', 'committed_crime')
                if not existing or existing.confidence < 0.5 then
                    -- Set belief directly (police radio is reliable)
                    AINPC_Beliefs.set(npc.brain.beliefs, 'player',
                        crimeInfo.playerIdentifier or 'unknown',
                        'committed_crime', true, 'police_report', {
                            crimeType = crimeInfo.type,
                            location = crimeInfo.coords,
                            source = fromOfficerId,
                        })
                    AINPC_Beliefs.set(npc.brain.beliefs, 'player',
                        crimeInfo.playerIdentifier or 'unknown',
                        'is_dangerous', true, 'police_report')
                end
            end
        end
    end

    AINPC_Utils.debug(('Police broadcast from %s about %s'):format(
        fromOfficerId:sub(1, 12), crimeInfo.type or 'crime'))
end

-- ===========================
--  REPUTATION SYSTEM
--  Tracks how well-known a player is among NPCs
-- ===========================

function AINPC_Knowledge._updateReputationCache()
    local newCache = {}

    for npcId, npc in pairs(AINPC_Manager.npcs or {}) do
        if npc.brain and npc.brain.beliefs then
            -- Find all beliefs about players
            for _, belief in pairs(npc.brain.beliefs.beliefs or {}) do
                if belief.subjectType == 'player' then
                    local pid = belief.subjectId
                    if not newCache[pid] then
                        newCache[pid] = {
                            crimeScore = 0,
                            helpScore = 0,
                            knownByCount = 0,
                            dangerBelieved = 0,
                            friendlyBelieved = 0,
                        }
                    end

                    newCache[pid].knownByCount = newCache[pid].knownByCount + 1

                    if belief.predicate == 'committed_crime' and belief.value then
                        newCache[pid].crimeScore = newCache[pid].crimeScore + belief.confidence
                    elseif belief.predicate == 'is_dangerous' and belief.value then
                        newCache[pid].dangerBelieved = newCache[pid].dangerBelieved + 1
                    elseif belief.predicate == 'is_friendly' and belief.value then
                        newCache[pid].friendlyBelieved = newCache[pid].friendlyBelieved + 1
                    elseif belief.predicate == 'helped_me' and belief.value then
                        newCache[pid].helpScore = newCache[pid].helpScore + belief.confidence
                    end
                end
            end
        end
    end

    KnowledgeState.reputationCache = newCache
end

function AINPC_Knowledge.getPlayerReputation(playerIdentifier)
    return KnowledgeState.reputationCache[playerIdentifier] or {
        crimeScore = 0,
        helpScore = 0,
        knownByCount = 0,
        dangerBelieved = 0,
        friendlyBelieved = 0,
    }
end

-- ===========================
--  RUMOR DISTORTION
--  When information spreads through multiple hops,
--  it can become distorted
-- ===========================

function AINPC_Knowledge._trackSpread(infoHash)
    if not infoHash or infoHash == '' then return end
    if not KnowledgeState.spreadTracking[infoHash] then
        KnowledgeState.spreadTracking[infoHash] = {
            spreadCount = 0,
            depth = 0,
            lastSpread = GetGameTimer(),
            originalValue = nil,
        }
    end

    local tracking = KnowledgeState.spreadTracking[infoHash]
    tracking.spreadCount = tracking.spreadCount + 1
    tracking.depth = tracking.depth + 1
    tracking.lastSpread = GetGameTimer()
end

-- Get the appropriate source for spreading information
function AINPC_Knowledge.getSpreadSource(originalSource, info)
    local hash = info.subjectType .. ':' .. info.subjectId .. ':' .. info.predicate
    local tracking = KnowledgeState.spreadTracking[hash]

    if tracking and tracking.spreadCount > 5 then
        return 'rumor'  -- after 5 hops, it's a rumor
    elseif tracking and tracking.spreadCount > 2 then
        return 'told_by_stranger'  -- after 2 hops, less reliable
    end

    return originalSource or 'told_by_stranger'
end

-- ===========================
--  GOSSIP GENERATION
--  NPCs near each other might gossip about players they know
-- ===========================

CreateThread(function()
    while not KnowledgeState.initialized do Wait(1000) end

    while true do
        Wait(30000)  -- every 30 seconds
        AINPC_Knowledge._autoSpreadTick()
    end
end)

-- ===========================
--  INTEGRATION: CRIME WITNESSING
--  When a crime is reported to world state, nearby NPCs become witnesses
-- ===========================

-- Hook into world state crime reports
local originalReportCrime = AINPC_WorldState and AINPC_WorldState.reportCrime

CreateThread(function()
    while not AINPC_WorldState do Wait(500) end

    -- Override reportCrime to also notify nearby NPCs
    local originalReport = AINPC_WorldState.reportCrime
    AINPC_WorldState.reportCrime = function(eventType, coords, severity, source)
        -- Call original
        local id = originalReport(eventType, coords, severity, source)

        -- Find nearby NPCs who could be witnesses
        if coords and AINPC_Manager then
            local nearby = AINPC_Manager.getNPCsNear(coords, 30.0)
            for npcId, _ in pairs(nearby) do
                local npc = AINPC_Manager.getNPC(npcId)
                if npc and npc.brain then
                    -- NPC witnesses the crime
                    AINPC_Beliefs.set(npc.brain.beliefs, 'place',
                        'current',
                        'place_is_dangerous', true, 'witnessed')

                    -- If source is a player, record belief about the player
                    if source and type(source) == 'number' then
                        local playerIdentifier = GetPlayerIdentifierByType(source, 'license') or tostring(source)
                        AINPC_Beliefs.set(npc.brain.beliefs, 'player', playerIdentifier,
                            'committed_crime', true, 'witnessed', {
                                crimeType = eventType,
                                location = coords,
                            })
                        AINPC_Beliefs.set(npc.brain.beliefs, 'player', playerIdentifier,
                            'is_dangerous', true, 'witnessed')

                        -- Drop safety need
                        AINPC_Needs.drop(npc.brain.needs, 'safety', 30)

                        -- 30% chance to report to police (depends on personality)
                        local courage = npc.identity.traits and npc.identity.traits.courage or 40
                        local morality = npc.identity.morality or 50
                        local reportChance = (morality / 100) * 0.4 + (courage / 100) * 0.2
                        if math.random() < reportChance then
                            AINPC_Knowledge.witnessReportCrime(npcId, {
                                type = eventType,
                                coords = coords,
                                playerIdentifier = playerIdentifier,
                                severity = severity,
                            })
                        end
                    end
                end
            end
        end

        return id
    end

    AINPC_Utils.log('Knowledge system hooked into world state crime reports')
end)

-- ===========================
--  ADMIN: GET KNOWLEDGE STATE
-- ===========================

function AINPC_Knowledge.getStats()
    return {
        pendingExchanges = #KnowledgeState.pendingExchanges,
        trackedInfo = AINPC_Utils.tableLength(KnowledgeState.spreadTracking),
        reputationEntries = AINPC_Utils.tableLength(KnowledgeState.reputationCache),
    }
end

function AINPC_Knowledge.getPlayerReputationSummary(playerIdentifier)
    local rep = AINPC_Knowledge.getPlayerReputation(playerIdentifier)
    return string.format('Known by %d NPCs | Crime score: %.1f | Help score: %.1f | Danger believed by: %d | Friendly believed by: %d',
        rep.knownByCount, rep.crimeScore, rep.helpScore, rep.dangerBelieved, rep.friendlyBelieved)
end

-- ===========================
--  EXPORTS
-- ===========================

exports('QueueExchange', function(fromNpcId, toNpcId, info)
    AINPC_Knowledge.queueExchange(fromNpcId, toNpcId, info)
end)

exports('WitnessReportCrime', function(witnessNpcId, crimeInfo)
    AINPC_Knowledge.witnessReportCrime(witnessNpcId, crimeInfo)
end)

exports('PoliceBroadcast', function(fromOfficerId, crimeInfo)
    AINPC_Knowledge.policeBroadcast(fromOfficerId, crimeInfo)
end)

exports('GetPlayerReputation', function(playerIdentifier)
    return AINPC_Knowledge.getPlayerReputation(playerIdentifier)
end)

exports('GetPlayerReputationSummary', function(playerIdentifier)
    return AINPC_Knowledge.getPlayerReputationSummary(playerIdentifier)
end)

_G.AINPC_Knowledge = AINPC_Knowledge
