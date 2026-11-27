-- ============================================================
--  AI NPCs — Belief System
--  NPCs don't know everything. Each NPC has its own beliefs
--  about the world, which may be incomplete, outdated, or wrong.
--
--  This enables:
--    - witnesses (NPC saw the crime)
--    - rumors (NPC heard about it)
--    - misinformation (NPC was told something false)
--    - gossip (NPC heard a distorted version)
--    - reputation (NPC knows a player by reputation)
--    - investigations (police piece together beliefs)
--
--  Belief structure:
--    subject:  who/what the belief is about (player, NPC, faction, place)
--    predicate: what the NPC believes (committed_crime, is_dangerous, is_friend)
--    value:     the belief value (true/false, or a number 0-1)
--    confidence: how sure the NPC is (0.0 to 1.0)
--    source:    how the NPC learned this (witnessed, told_by, inferred, assumed)
--    timestamp: when the belief was formed/updated
--    decay:     confidence decay rate per hour
-- ============================================================

AINPC_Beliefs = {}

-- ===========================
--  BELIEF TYPES
-- ===========================

AINPC_Beliefs.predicates = {
    -- About players/NPCs
    committed_crime = { label = 'committed a crime', decayPerHour = 0.02 },
    is_dangerous = { label = 'is dangerous', decayPerHour = 0.01 },
    is_friendly = { label = 'is friendly', decayPerHour = 0.02 },
    is_police = { label = 'is police', decayPerHour = 0.0 },       -- doesn't decay
    is_criminal = { label = 'is a criminal', decayPerHour = 0.01 },
    is_gang_member = { label = 'is a gang member', decayPerHour = 0.0 },
    carries_weapon = { label = 'carries a weapon', decayPerHour = 0.05 },
    owes_me_money = { label = 'owes me money', decayPerHour = 0.0 },
    helped_me = { label = 'helped me', decayPerHour = 0.02 },
    threatened_me = { label = 'threatened me', decayPerHour = 0.03 },
    robbed_me = { label = 'robbed me', decayPerHour = 0.0 },       -- never forget being robbed
    attacked_me = { label = 'attacked me', decayPerHour = 0.0 },
    is_at_location = { label = 'is at location', decayPerHour = 0.1 }, -- decays fast
    is_looking_for = { label = 'is looking for someone', decayPerHour = 0.05 },

    -- About places
    place_is_dangerous = { label = 'place is dangerous', decayPerHour = 0.03 },
    place_has_police = { label = 'place has police', decayPerHour = 0.08 },
    place_has_crime = { label = 'place has crime activity', decayPerHour = 0.05 },

    -- About factions
    faction_is_strong = { label = 'faction is strong', decayPerHour = 0.02 },
    faction_is_weak = { label = 'faction is weak', decayPerHour = 0.02 },
    faction_at_war = { label = 'faction is at war', decayPerHour = 0.01 },

    -- About events
    event_happened = { label = 'event happened', decayPerHour = 0.04 },
    police_investigating = { label = 'police are investigating', decayPerHour = 0.06 },
}

-- ===========================
--  BELIEF SOURCES
--  How an NPC learned something affects confidence
-- ===========================

AINPC_Beliefs.sourceConfidence = {
    witnessed = 0.95,        -- saw it with own eyes
    witnessed_distant = 0.60, -- saw from far away
    heard_directly = 0.70,   -- heard from someone involved
    told_by_friend = 0.65,   -- told by a trusted friend
    told_by_stranger = 0.35, -- told by a random person
    told_by_enemy = 0.15,    -- told by someone they distrust
    overheard = 0.40,        -- overheard a conversation
    inferred = 0.50,         -- figured it out from clues
    assumed = 0.30,          -- assumed based on stereotypes
    rumor = 0.25,            -- heard a rumor (unreliable)
    police_report = 0.85,    -- official police information
    news_report = 0.75,      -- reported by news
}

-- ===========================
--  BELIEF STATE MANAGEMENT
-- ===========================

-- Initialize an empty belief set for an NPC
function AINPC_Beliefs.initialize()
    return {
        beliefs = {},         -- [beliefKey] = belief
        maxBeliefs = 100,     -- limit to prevent unbounded growth
    }
end

-- Generate a unique key for a belief
local function beliefKey(subjectType, subjectId, predicate)
    return subjectType .. ':' .. subjectId .. ':' .. predicate
end

-- Add or update a belief
function AINPC_Beliefs.set(beliefSet, subjectType, subjectId, predicate, value, source, extraData)
    if not beliefSet or not beliefSet.beliefs then return end

    local key = beliefKey(subjectType, subjectId, predicate)
    local predDef = AINPC_Beliefs.predicates[predicate]
    if not predDef then return end

    local sourceConfidence = AINPC_Beliefs.sourceConfidence[source] or 0.5

    local existing = beliefSet.beliefs[key]

    if existing then
        -- Update existing belief: merge confidence
        -- If new source is more reliable, increase confidence
        if sourceConfidence > existing.confidence then
            existing.confidence = math.min(1.0, existing.confidence + (sourceConfidence - existing.confidence) * 0.5)
        else
            -- Slightly reinforce
            existing.confidence = math.min(1.0, existing.confidence + 0.05)
        end
        existing.value = value
        existing.lastUpdated = GetGameTimer()
        existing.source = source
        if extraData then
            for k, v in pairs(extraData) do
                existing.data[k] = v
            end
        end
    else
        -- Check belief limit
        local count = 0
        for _ in pairs(beliefSet.beliefs) do count = count + 1 end
        if count >= beliefSet.maxBeliefs then
            -- Remove lowest-confidence oldest belief
            AINPC_Beliefs._pruneWeakest(beliefSet)
        end

        beliefSet.beliefs[key] = {
            subjectType = subjectType,     -- 'player', 'npc', 'faction', 'place'
            subjectId = subjectId,
            predicate = predicate,
            value = value,                 -- true/false or 0-1
            confidence = sourceConfidence,
            source = source,
            data = extraData or {},
            createdAt = GetGameTimer(),
            lastUpdated = GetGameTimer(),
            decayPerHour = predDef.decayPerHour,
        }
    end
end

-- Get a specific belief
function AINPC_Beliefs.get(beliefSet, subjectType, subjectId, predicate)
    if not beliefSet or not beliefSet.beliefs then return nil end
    return beliefSet.beliefs[beliefKey(subjectType, subjectId, predicate)]
end

-- Get all beliefs about a subject
function AINPC_Beliefs.about(beliefSet, subjectType, subjectId)
    if not beliefSet or not beliefSet.beliefs then return {} end
    local results = {}
    local prefix = subjectType .. ':' .. subjectId .. ':'
    for key, belief in pairs(beliefSet.beliefs) do
        if key:sub(1, #prefix) == prefix then
            results[#results + 1] = belief
        end
    end
    return results
end

-- Get all beliefs matching a predicate
function AINPC_Beliefs.withPredicate(beliefSet, predicate)
    if not beliefSet or not beliefSet.beliefs then return {} end
    local results = {}
    local suffix = ':' .. predicate
    for key, belief in pairs(beliefSet.beliefs) do
        if key:sub(-#suffix) == suffix then
            results[#results + 1] = belief
        end
    end
    return results
end

-- ===========================
--  BELIEF DECAY
--  Confidence fades over time (except for things that never decay)
-- ===========================

function AINPC_Beliefs.decay(beliefSet, gameHoursElapsed)
    if not beliefSet or not beliefSet.beliefs then return end
    local now = GetGameTimer()

    for key, belief in pairs(beliefSet.beliefs) do
        if belief.decayPerHour and belief.decayPerHour > 0 then
            belief.confidence = math.max(0, belief.confidence - (belief.decayPerHour * gameHoursElapsed))
            -- Remove beliefs that have fully decayed
            if belief.confidence < 0.05 then
                beliefSet.beliefs[key] = nil
            end
        end
    end
end

-- ===========================
--  BELIEF QUERIES FOR DECISION-MAKING
-- ===========================

-- Does the NPC believe something about the subject with sufficient confidence?
function AINPC_Beliefs.believes(beliefSet, subjectType, subjectId, predicate, minConfidence)
    minConfidence = minConfidence or 0.5
    local belief = AINPC_Beliefs.get(beliefSet, subjectType, subjectId, predicate)
    if belief and belief.confidence >= minConfidence then
        return belief.value, belief.confidence
    end
    return nil, 0
end

-- Does the NPC know about a player at all?
function AINPC_Beliefs.knowsPlayer(beliefSet, playerIdentifier)
    local beliefs = AINPC_Beliefs.about(beliefSet, 'player', playerIdentifier)
    return #beliefs > 0
end

-- What does the NPC believe about a player?
function AINPC_Beliefs.playerProfile(beliefSet, playerIdentifier)
    local beliefs = AINPC_Beliefs.about(beliefSet, 'player', playerIdentifier)
    local profile = {
        knowsOf = #beliefs > 0,
        isDangerous = false,
        isFriendly = false,
        isCriminal = false,
        committedCrimes = {},
        confidence = 0,
    }

    for _, belief in ipairs(beliefs) do
        if belief.predicate == 'is_dangerous' and belief.value then
            profile.isDangerous = true
            profile.confidence = math.max(profile.confidence, belief.confidence)
        end
        if belief.predicate == 'is_friendly' and belief.value then
            profile.isFriendly = true
        end
        if belief.predicate == 'is_criminal' and belief.value then
            profile.isCriminal = true
        end
        if belief.predicate == 'committed_crime' and belief.value then
            profile.committedCrimes[#profile.committedCrimes + 1] = {
                type = belief.data.crimeType,
                confidence = belief.confidence,
                timestamp = belief.createdAt,
            }
        end
    end

    return profile
end

-- ===========================
--  BELIEF FORMATION FROM PERCEPTION
--  When an NPC perceives an event, it forms beliefs
-- ===========================

function AINPC_Beliefs.fromPerception(beliefSet, perception, npcId)
    if not perception then return end

    -- If NPC witnessed gunshots from a player
    if perception.gunshots_detected and perception.players_nearby then
        for _, player in ipairs(perception.players_nearby) do
            if player.weapon then
                AINPC_Beliefs.set(beliefSet, 'player', tostring(player.src), 'is_dangerous', true, 'witnessed', {
                    reason = 'fired weapon nearby',
                    location = perception.location,
                })
                AINPC_Beliefs.set(beliefSet, 'player', tostring(player.src), 'carries_weapon', true, 'witnessed')
            end
        end
    end

    -- If NPC witnessed a crime
    if perception.crime_detected then
        -- If we know who did it, record that
        if perception.crime_source then
            AINPC_Beliefs.set(beliefSet, 'player', tostring(perception.crime_source), 'committed_crime', true, 'witnessed', {
                crimeType = perception.crime_type,
                location = perception.location,
            })
            AINPC_Beliefs.set(beliefSet, 'player', tostring(perception.crime_source), 'is_dangerous', true, 'witnessed')
            AINPC_Beliefs.set(beliefSet, 'player', tostring(perception.crime_source), 'is_criminal', true, 'witnessed')
        end

        -- Believe the location is dangerous
        if perception.npcCoords then
            AINPC_Beliefs.set(beliefSet, 'place', perception.location or 'current', 'place_is_dangerous', true, 'witnessed')
        end
    end

    -- If NPC sees police
    if perception.police_nearby then
        if perception.npcCoords then
            AINPC_Beliefs.set(beliefSet, 'place', perception.location or 'current', 'place_has_police', true, 'witnessed')
        end
    end

    -- If NPC sees a dead body
    if perception.dead_body then
        if perception.npcCoords then
            AINPC_Beliefs.set(beliefSet, 'place', perception.location or 'current', 'place_is_dangerous', true, 'witnessed', {
                reason = 'dead body found',
            })
        end
    end
end

-- ===========================
--  BELIEF FORMATION FROM INTERACTION
--  When an NPC is interacted with, it forms beliefs about the player
-- ===========================

function AINPC_Beliefs.fromInteraction(beliefSet, playerIdentifier, interactionType, data)
    if not beliefSet or not playerIdentifier then return end

    if interactionType == 'robbed' then
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'robbed_me', true, 'witnessed', {
            items = data and data.items,
        })
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'is_dangerous', true, 'witnessed')
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'is_criminal', true, 'witnessed')
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'committed_crime', true, 'witnessed', {
            crimeType = 'robbery',
        })
    elseif interactionType == 'attacked' then
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'attacked_me', true, 'witnessed')
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'is_dangerous', true, 'witnessed')
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'committed_crime', true, 'witnessed', {
            crimeType = 'assault',
        })
    elseif interactionType == 'helped' then
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'helped_me', true, 'witnessed')
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'is_friendly', true, 'witnessed')
    elseif interactionType == 'threatened' then
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'threatened_me', true, 'witnessed')
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'is_dangerous', true, 'witnessed')
    elseif interactionType == 'talked_friendly' then
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'is_friendly', true, 'heard_directly')
    elseif interactionType == 'gifted' then
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'is_friendly', true, 'witnessed')
        AINPC_Beliefs.set(beliefSet, 'player', playerIdentifier, 'helped_me', true, 'witnessed')
    end
end

-- ===========================
--  BELIEF FORMATION FROM INFORMATION SHARING
--  When another NPC tells this NPC something
-- ===========================

function AINPC_Beliefs.fromInformation(beliefSet, info, tellerRelationship)
    if not beliefSet or not info then return end

    -- Determine source reliability based on relationship with teller
    local source = 'told_by_stranger'
    if tellerRelationship then
        if (tellerRelationship.friendship or 0) > 50 then
            source = 'told_by_friend'
        elseif (tellerRelationship.hatred or 0) > 50 then
            source = 'told_by_enemy'
        end
    end

    -- Information can be about a player, NPC, place, or faction
    AINPC_Beliefs.set(beliefSet, info.subjectType, info.subjectId, info.predicate, info.value, source, info.data)

    -- If the information is about a crime, also set is_dangerous
    if info.predicate == 'committed_crime' and info.value then
        AINPC_Beliefs.set(beliefSet, info.subjectType, info.subjectId, 'is_dangerous', true, source)
        AINPC_Beliefs.set(beliefSet, info.subjectType, info.subjectId, 'is_criminal', true, source)
    end
end

-- ===========================
--  MISINFORMATION
--  Sometimes NPCs are told false things (intentionally or not)
-- ===========================

function AINPC_Beliefs.spreadMisinformation(beliefSet, subjectType, subjectId, predicate, falseValue, source)
    -- Set a false belief with whatever confidence the source carries
    AINPC_Beliefs.set(beliefSet, subjectType, subjectId, predicate, falseValue, source or 'rumor')
end

-- ===========================
--  HELPERS
-- ===========================

function AINPC_Beliefs._pruneWeakest(beliefSet)
    local weakestKey = nil
    local weakestScore = math.huge

    for key, belief in pairs(beliefSet.beliefs) do
        -- Score = confidence * recency factor
        local ageMs = GetGameTimer() - belief.lastUpdated
        local recencyFactor = 1.0 / (1.0 + ageMs / 3600000)  -- decay over hours
        local score = belief.confidence * recencyFactor

        if score < weakestScore then
            weakestScore = score
            weakestKey = key
        end
    end

    if weakestKey then
        beliefSet.beliefs[weakestKey] = nil
    end
end

-- Get a summary of beliefs for AI context
function AINPC_Beliefs.getSummary(beliefSet, aboutSubject)
    if not beliefSet or not beliefSet.beliefs then return 'No beliefs' end

    local beliefs = {}
    if aboutSubject then
        beliefs = AINPC_Beliefs.about(beliefSet, aboutSubject.type, aboutSubject.id)
    else
        for _, belief in pairs(beliefSet.beliefs) do
            beliefs[#beliefs + 1] = belief
        end
    end

    -- Sort by confidence
    table.sort(beliefs, function(a, b) return a.confidence > b.confidence end)

    local parts = {}
    for i, belief in ipairs(beliefs) do
        if i > 10 then break end  -- limit context
        local predDef = AINPC_Beliefs.predicates[belief.predicate]
        local label = predDef and predDef.label or belief.predicate
        local valueStr = tostring(belief.value)
        if type(belief.value) == 'boolean' then
            valueStr = belief.value and 'yes' or 'no'
        end
        parts[#parts + 1] = string.format('%s %s (%.0f%% sure, %s)',
            belief.subjectType .. ':' .. tostring(belief.subjectId),
            label, belief.confidence * 100, belief.source)
    end

    if #parts == 0 then return 'No relevant beliefs' end
    return table.concat(parts, '; ')
end

-- Count beliefs
function AINPC_Beliefs.count(beliefSet)
    if not beliefSet or not beliefSet.beliefs then return 0 end
    local count = 0
    for _ in pairs(beliefSet.beliefs) do count = count + 1 end
    return count
end

-- ===========================
--  EXPORTS
-- ===========================

exports('InitializeBeliefs', function()
    return AINPC_Beliefs.initialize()
end)

exports('SetBelief', function(beliefSet, subjectType, subjectId, predicate, value, source, data)
    AINPC_Beliefs.set(beliefSet, subjectType, subjectId, predicate, value, source, data)
end)

exports('GetBelief', function(beliefSet, subjectType, subjectId, predicate)
    return AINPC_Beliefs.get(beliefSet, subjectType, subjectId, predicate)
end)

exports('Believes', function(beliefSet, subjectType, subjectId, predicate, minConfidence)
    return AINPC_Beliefs.believes(beliefSet, subjectType, subjectId, predicate, minConfidence)
end)

exports('PlayerProfile', function(beliefSet, playerIdentifier)
    return AINPC_Beliefs.playerProfile(beliefSet, playerIdentifier)
end)

exports('FromPerception', function(beliefSet, perception, npcId)
    AINPC_Beliefs.fromPerception(beliefSet, perception, npcId)
end)

exports('FromInteraction', function(beliefSet, playerIdentifier, interactionType, data)
    AINPC_Beliefs.fromInteraction(beliefSet, playerIdentifier, interactionType, data)
end)

_G.AINPC_Beliefs = AINPC_Beliefs
