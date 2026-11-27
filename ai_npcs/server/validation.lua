-- ============================================================
--  AI NPCs — Server-Side Validation Layer
--
--  PROBLEM: The client is trusted too much. A modified client
--  could send false perception data, fake crime reports, or
--  claim interactions that never happened.
--
--  SOLUTION: Every client report is validated server-side:
--    - Does this client own this NPC?
--    - Is the NPC actually near these coordinates?
--    - Could this NPC have perceived this event?
--    - Is this interaction physically possible?
--    - Is the reported player actually present?
--
--  All client-to-server events pass through this validator.
-- ============================================================

AINPC_Validation = {}

-- Track which NPCs we've already warned about (to avoid log spam)
AINPC_Validation._warnedCoords = {}

-- ===========================
--  CONFIGURATION
-- ===========================

local ValidationConfig = {
    -- Maximum distance an NPC can be from the reporting client
    -- (if client owns the NPC, they should be near it)
    maxClientNPCDistance = 150.0,     -- meters

    -- Maximum distance for perception events
    -- (an NPC can't perceive something 500m away)
    maxPerceptionDistance = 100.0,

    -- Maximum distance for crime reports
    maxCrimeReportDistance = 80.0,

    -- Maximum distance for interactions
    maxInteractionDistance = 5.0,

    -- Rate limiting: max reports per client per minute
    -- Each owned NPC sends 1 perception update per 3 seconds = 20/min per NPC
    -- With 10 owned NPCs, that's 200/min — allow a generous limit
    maxReportsPerMinute = 200,

    -- Cooldown between identical reports (dedup)
    dedupCooldown = 5000,  -- ms

    -- Maximum coordinates (GTA V map bounds)
    mapBounds = {
        minX = -4000, maxX = 4500,
        minY = -4000, maxY = 8000,
        minZ = -500, maxZ = 2000,
    },

    -- Valid interaction types
    validInteractions = {
        'talk', 'threaten', 'gift', 'help', 'rob', 'attack',
        'talked_neutral', 'talked_friendly', 'robbed', 'attacked',
        'helped', 'threatened', 'gifted',
    },

    -- Valid crime types
    validCrimeTypes = {
        'gunshot', 'explosion', 'fight', 'robbery', 'assault',
        'murder', 'arson', 'theft', 'vandalism', 'kidnapping',
    },

    -- === ENHANCED VALIDATION ===

    -- NPC states that prevent perception (can't witness if dead/unconscious)
    invalidNPCStates = {
        'dead', 'unconscious', 'incapacitated', 'cuffed',
    },

    -- Maximum time between an event and a report of it (ms)
    -- If a client reports witnessing something 10 minutes ago, reject
    maxEventReportDelay = 120000,  -- 2 minutes

    -- Maximum time in the future an event can be reported (clock skew tolerance)
    maxEventFutureSkew = 10000,  -- 10 seconds

    -- Field of view for perception (degrees from NPC's facing direction)
    -- NPCs can perceive things behind them, but at reduced range
    perceptionFOV = 130,  -- 130 degrees (slightly more than human FOV)
    perceptionBehindRange = 15.0,  -- reduced range for things behind NPC

    -- Maximum distance for witnessing a crime (line of sight dependent)
    maxWitnessDistance = 60.0,
}

-- ===========================
--  STATE
-- ===========================

local ValidationState = {
    -- Rate limit tracking: [playerSrc] = { count, windowStart }
    rateLimits = {},

    -- Dedup tracking: [hash] = timestamp
    dedupCache = {},
}

-- ===========================
--  COORDINATE VALIDATION
-- ===========================

-- Check if coordinates are within GTA V map bounds
function AINPC_Validation.validCoords(coords)
    if not coords then return false end

    -- Extract x, y, z from either a vector3 (userdata), table with string keys, or array table
    local x = coords.x or coords[1]
    local y = coords.y or coords[2]
    local z = coords.z or coords[3] or 0

    if type(x) ~= 'number' or type(y) ~= 'number' then return false end

    if x < ValidationConfig.mapBounds.minX or x > ValidationConfig.mapBounds.maxX then
        return false
    end
    if y < ValidationConfig.mapBounds.minY or y > ValidationConfig.mapBounds.maxY then
        return false
    end
    if z < ValidationConfig.mapBounds.minZ or z > ValidationConfig.mapBounds.maxZ then
        return false
    end

    return true
end

-- Check if two coordinate sets are within a distance
function AINPC_Validation.withinDistance(coords1, coords2, maxDist)
    if not coords1 or not coords2 then return false end
    if not AINPC_Validation.validCoords(coords1) or not AINPC_Validation.validCoords(coords2) then
        return false
    end

    local dx = coords1.x - coords2.x
    local dy = coords1.y - coords2.y
    local dz = (coords1.z or 0) - (coords2.z or 0)
    local distSq = dx * dx + dy * dy + dz * dz

    return distSq <= (maxDist * maxDist)
end

-- ===========================
--  OWNERSHIP VALIDATION
-- ===========================

-- Check if a client owns an NPC
function AINPC_Validation.clientOwnsNPC(src, npcId)
    if not AINPC_Manager then return false end
    local npc = AINPC_Manager.getNPC(npcId)
    if not npc then return false end

    -- The owner is the client responsible for this NPC
    return npc.ownerId == src
end

-- Check if a client is near an NPC
function AINPC_Validation.clientNearNPC(src, npcId, maxDist)
    if not AINPC_Manager then return false end
    local npc = AINPC_Manager.getNPC(npcId)
    if not npc or not npc.coords then return false end

    local playerPed = GetPlayerPed(src)
    if not playerPed or playerPed == 0 then return false end

    local playerCoords = GetEntityCoords(playerPed)
    if not playerCoords then return false end

    return AINPC_Validation.withinDistance(
        { x = playerCoords.x, y = playerCoords.y, z = playerCoords.z },
        npc.coords,
        maxDist or ValidationConfig.maxClientNPCDistance
    )
end

-- ===========================
--  RATE LIMITING
-- ===========================

function AINPC_Validation.checkRateLimit(src)
    local now = GetGameTimer()
    local rl = ValidationState.rateLimits[src]

    if not rl then
        ValidationState.rateLimits[src] = { count = 1, windowStart = now, warned = false }
        return true
    end

    -- Reset window every 60 seconds
    if now - rl.windowStart > 60000 then
        rl.count = 1
        rl.windowStart = now
        rl.warned = false
        return true
    end

    rl.count = rl.count + 1
    if rl.count > ValidationConfig.maxReportsPerMinute then
        -- Only log the FIRST rejection in this window, not every single one
        if not rl.warned then
            AINPC_Utils.warn(('Rate limit exceeded for player %s: %d+ reports/min (further rejections suppressed)'):format(src, rl.count))
            rl.warned = true
        end
        return false
    end

    return true
end

-- ===========================
--  NPC STATE VALIDATION
--  An NPC can't witness events if it's dead, unconscious, or cuffed
-- ===========================

function AINPC_Validation.npcCanPerceive(npcId)
    if not AINPC_Manager then return false end
    local npc = AINPC_Manager.getNPC(npcId)
    if not npc then return false end

    -- Check NPC state
    if npc.state and AINPC_Utils.tableContains(ValidationConfig.invalidNPCStates, npc.state) then
        AINPC_Utils.debug(('NPC %s cannot perceive: state is %s'):format(npcId:sub(1, 12), npc.state))
        return false
    end

    -- Check if NPC is marked as dead
    if npc.isDead then
        return false
    end

    -- Check health if available (server-side ped health)
    if npc.health ~= nil and npc.health <= 0 then
        return false
    end

    return true
end

-- ===========================
--  EVENT TIMING VALIDATION
--  Reject reports of events that happened too long ago or in the future
-- ===========================

function AINPC_Validation.validateEventTiming(eventTimestamp)
    if not eventTimestamp then return true end  -- no timestamp provided, skip
    if type(eventTimestamp) ~= 'number' then return false end

    local now = GetGameTimer()
    local delta = now - eventTimestamp

    -- Event too far in the past
    if delta > ValidationConfig.maxEventReportDelay then
        AINPC_Utils.warn(('Event report too old: %.1f seconds ago'):format(delta / 1000.0))
        return false
    end

    -- Event in the future (clock skew or manipulation)
    if delta < -ValidationConfig.maxEventFutureSkew then
        AINPC_Utils.warn(('Event timestamp in future: %.1f seconds ahead'):format(-delta / 1000.0))
        return false
    end

    return true
end

-- ===========================
--  FACING DIRECTION VALIDATION
--  Check if an NPC is facing towards an event (within FOV)
--  Returns: canPerceive (bool), effectiveRange (number)
-- ===========================

function AINPC_Validation.checkFacing(npcCoords, npcHeading, eventCoords)
    if not npcCoords or not eventCoords then return true, ValidationConfig.maxPerceptionDistance end
    if npcHeading == nil then return true, ValidationConfig.maxPerceptionDistance end

    -- Calculate direction from NPC to event
    local dx = eventCoords.x - npcCoords.x
    local dy = eventCoords.y - npcCoords.y

    -- Angle from NPC to event (in radians)
    local angleToEvent = math.atan2(dy, dx)

    -- NPC heading in GTA is in degrees, 0 = north, clockwise
    -- Convert to radians and align with atan2 (0 = east, counter-clockwise)
    local headingRad = (npcHeading - 90.0) * math.pi / 180.0
    -- Normalize to [-pi, pi]
    while headingRad > math.pi do headingRad = headingRad - 2 * math.pi end
    while headingRad < -math.pi do headingRad = headingRad + 2 * math.pi end

    -- Angle difference
    local angleDiff = angleToEvent - headingRad
    while angleDiff > math.pi do angleDiff = angleDiff - 2 * math.pi end
    while angleDiff < -math.pi do angleDiff = angleDiff + 2 * math.pi end

    local absDiffDeg = math.abs(angleDiff) * 180.0 / math.pi

    -- Within FOV?
    if absDiffDeg <= ValidationConfig.perceptionFOV / 2 then
        -- In front of NPC — full perception range
        return true, ValidationConfig.maxPerceptionDistance
    else
        -- Behind NPC — reduced range only
        return true, ValidationConfig.perceptionBehindRange
    end
end

-- ===========================
--  LINE OF SIGHT CHECK (server-side approximation)
--  The server can't do raycasts, but it can check for obvious occlusions
--  by comparing Z-heights and distance
-- ===========================

function AINPC_Validation.checkLineOfSight(npcCoords, eventCoords, distance)
    if not npcCoords or not eventCoords then return true end

    -- Z-height difference check: if event is far below/above NPC, likely occluded
    local dz = math.abs((npcCoords.z or 0) - (eventCoords.z or 0))

    -- If Z difference is larger than horizontal distance, likely blocked
    -- (e.g., NPC on street, event on roof of tall building)
    local horizontalDist = math.sqrt(
        (npcCoords.x - eventCoords.x) ^ 2 +
        (npcCoords.y - eventCoords.y) ^ 2
    )

    if dz > horizontalDist * 1.5 and dz > 20 then
        -- Significant vertical obstruction
        AINPC_Utils.debug(('Line of sight blocked by Z-difference: %.1fm'):format(dz))
        return false
    end

    return true
end

-- ===========================
--  DEDUPLICATION
-- ===========================

function AINPC_Validation.checkDedup(src, eventHash)
    local key = src .. '_' .. eventHash
    local now = GetGameTimer()
    local lastTime = ValidationState.dedupCache[key]

    if lastTime and (now - lastTime) < ValidationConfig.dedupCooldown then
        return false  -- duplicate within cooldown
    end

    ValidationState.dedupCache[key] = now
    return true
end

-- ===========================
--  PERCEPTION VALIDATION
-- ===========================

-- Validate a perception update from a client
function AINPC_Validation.validatePerceptionUpdate(src, npcId, perception)
    -- 1. Rate limit
    if not AINPC_Validation.checkRateLimit(src) then
        return false, 'rate_limited'
    end

    -- 2. Ownership
    if not AINPC_Validation.clientOwnsNPC(src, npcId) then
        -- Only log once per NPC per minute to avoid spam
        local ownerKey = 'owner_' .. npcId
        if not AINPC_Validation.checkDedup(src, ownerKey) then
            AINPC_Utils.warn(('Perception update from non-owner: player %s, NPC %s (suppressed further warnings)'):format(src, npcId:sub(1, 20)))
        end
        return false, 'not_owner'
    end

    -- 3. NPC exists and has coords
    local npc = AINPC_Manager.getNPC(npcId)
    if not npc then return false, 'npc_not_found' end

    -- 3a. NPC STATE CHECK: can this NPC actually perceive anything?
    if not AINPC_Validation.npcCanPerceive(npcId) then
        return false, 'npc_cannot_perceive'
    end

    -- 3b. EVENT TIMING CHECK: validate any event timestamps in perception
    if perception.eventTimestamp then
        if not AINPC_Validation.validateEventTiming(perception.eventTimestamp) then
            return false, 'invalid_event_timing'
        end
    end

    -- 4. Validate NPC coordinates
    if perception.npcCoords then
        if not AINPC_Validation.validCoords(perception.npcCoords) then
            -- Only log once per NPC to avoid spam
            if not AINPC_Validation._warnedCoords[npcId] then
                AINPC_Validation._warnedCoords[npcId] = true
                AINPC_Utils.warn(('Invalid NPC coords in perception: %s (will not warn again for this NPC)'):format(npcId))
            end
            return false, 'invalid_coords'
        end

        -- Check that NPC hasn't teleported (sanity check vs last known position)
        if npc.coords then
            local dist = AINPC_Utils.distance(perception.npcCoords, npc.coords)
            if dist > 200.0 then
                -- NPC moved more than 200m in 3 seconds — suspicious
                AINPC_Utils.warn(('NPC teleport detected: %s moved %.1fm'):format(npcId, dist))
                -- Don't reject outright (could be legitimate teleport), but log it
            end
        end
    end

    -- 5. Validate reported players are actually near
    if perception.players_nearby then
        for _, p in ipairs(perception.players_nearby) do
            -- Check that the reported player source actually exists
            if p.src and GetPlayerPing(p.src) == 0 then
                AINPC_Utils.warn(('Perception reports non-existent player: %s'):format(p.src))
                return false, 'invalid_player_in_perception'
            end

            -- Check distance: if player is reported as nearby, verify they're actually near the NPC
            if p.src and perception.npcCoords then
                local playerPed = GetPlayerPed(p.src)
                if playerPed and playerPed ~= 0 then
                    local pCoords = GetEntityCoords(playerPed)
                    if pCoords then
                        local dist = AINPC_Utils.distance(
                            { x = pCoords.x, y = pCoords.y, z = pCoords.z },
                            perception.npcCoords
                        )
                        if dist > ValidationConfig.maxPerceptionDistance then
                            -- Player is too far to be perceived — skip this entry
                            -- (don't reject the whole update, just filter this player out)
                            p._invalid = true
                        end
                    end
                end
            end
        end

        -- Remove invalid entries
        local filtered = {}
        for _, p in ipairs(perception.players_nearby) do
            if not p._invalid then
                filtered[#filtered + 1] = p
            end
        end
        perception.players_nearby = filtered
    end

    -- 6. Dedup
    local hash = 'perception_' .. npcId
    if not AINPC_Validation.checkDedup(src, hash) then
        return false, 'duplicate'
    end

    return true, nil
end

-- ===========================
--  CRIME REPORT VALIDATION
-- ===========================

function AINPC_Validation.validateCrimeReport(src, crimeType, coords, severity, witnessNPCId)
    -- 1. Rate limit
    if not AINPC_Validation.checkRateLimit(src) then
        return false, 'rate_limited'
    end

    -- 2. Valid crime type
    if not ValidationConfig.validCrimeTypes[crimeType] and
       not AINPC_Utils.tableContains(ValidationConfig.validCrimeTypes, crimeType) then
        AINPC_Utils.warn(('Invalid crime type: %s from player %s'):format(crimeType, src))
        return false, 'invalid_crime_type'
    end

    -- 3. Valid coordinates
    if not AINPC_Validation.validCoords(coords) then
        return false, 'invalid_coords'
    end

    -- 4. Player is near the crime scene
    local playerPed = GetPlayerPed(src)
    if playerPed and playerPed ~= 0 then
        local pCoords = GetEntityCoords(playerPed)
        if pCoords then
            if not AINPC_Validation.withinDistance(
                { x = pCoords.x, y = pCoords.y, z = pCoords.z },
                coords,
                ValidationConfig.maxCrimeReportDistance
            ) then
                AINPC_Utils.warn(('Crime report too far from player: %s'):format(src))
                return false, 'too_far'
            end
        end
    end

    -- 4a. WITNESS NPC VALIDATION (if a specific NPC is claimed as witness)
    if witnessNPCId then
        local npc = AINPC_Manager and AINPC_Manager.getNPC(witnessNPCId)
        if npc then
            -- NPC must be alive and conscious
            if not AINPC_Validation.npcCanPerceive(witnessNPCId) then
                return false, 'witness_cannot_perceive'
            end

            -- NPC must be near the crime scene
            if npc.coords then
                local dist = AINPC_Utils.distance(npc.coords, coords)
                if dist > ValidationConfig.maxWitnessDistance then
                    AINPC_Utils.warn(('Witness NPC too far from crime: %.1fm'):format(dist))
                    return false, 'witness_too_far'
                end

                -- Facing direction check
                local canPerceive, effectiveRange = AINPC_Validation.checkFacing(
                    npc.coords, npc.heading, coords)
                if dist > effectiveRange then
                    AINPC_Utils.warn(('Witness NPC not facing crime (dist %.1f > range %.1f)'):format(
                        dist, effectiveRange))
                    return false, 'witness_not_facing'
                end

                -- Line of sight check (server-side approximation)
                if not AINPC_Validation.checkLineOfSight(npc.coords, coords, dist) then
                    return false, 'witness_no_los'
                end
            end
        end
    end

    -- 5. Severity is valid
    if severity and (type(severity) ~= 'number' or severity < 1 or severity > 5) then
        severity = 2  -- default
    end

    -- 6. Dedup
    local hash = 'crime_' .. crimeType .. '_' .. math.floor(coords.x / 50) .. '_' .. math.floor(coords.y / 50)
    if not AINPC_Validation.checkDedup(src, hash) then
        return false, 'duplicate'
    end

    return true, nil
end

-- ===========================
--  INTERACTION VALIDATION
-- ===========================

function AINPC_Validation.validateInteraction(src, npcId, interactionType, data)
    -- 1. Rate limit
    if not AINPC_Validation.checkRateLimit(src) then
        return false, 'rate_limited'
    end

    -- 2. Valid interaction type
    local validType = false
    for _, vt in ipairs(ValidationConfig.validInteractions) do
        if vt == interactionType then
            validType = true
            break
        end
    end
    if not validType then
        AINPC_Utils.warn(('Invalid interaction type: %s from player %s'):format(interactionType, src))
        return false, 'invalid_interaction_type'
    end

    -- 3. NPC exists
    local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
    if not npc then return false, 'npc_not_found' end

    -- 3a. NPC STATE CHECK: can this NPC interact?
    -- (dead NPCs can't talk, but can be 'robbed' or 'attacked')
    if npc.state and AINPC_Utils.tableContains(ValidationConfig.invalidNPCStates, npc.state) then
        -- Allow some interactions with dead/incapacitated NPCs
        if interactionType ~= 'attack' and interactionType ~= 'attacked' and
           interactionType ~= 'rob' and interactionType ~= 'robbed' then
            AINPC_Utils.warn(('NPC %s cannot interact: state is %s'):format(npcId:sub(1, 12), npc.state))
            return false, 'npc_cannot_interact'
        end
    end

    -- 3b. EVENT TIMING CHECK
    if data and data.timestamp then
        if not AINPC_Validation.validateEventTiming(data.timestamp) then
            return false, 'invalid_event_timing'
        end
    end

    -- 4. Player is near the NPC
    if npc.coords then
        local playerPed = GetPlayerPed(src)
        if playerPed and playerPed ~= 0 then
            local pCoords = GetEntityCoords(playerPed)
            if pCoords then
                if not AINPC_Validation.withinDistance(
                    { x = pCoords.x, y = pCoords.y, z = pCoords.z },
                    npc.coords,
                    ValidationConfig.maxInteractionDistance
                ) then
                    AINPC_Utils.warn(('Interaction too far: player %s is not near NPC %s'):format(src, npcId))
                    return false, 'too_far'
                end
            end
        end
    end

    -- 5. Dedup
    local hash = 'interaction_' .. npcId .. '_' .. interactionType
    if not AINPC_Validation.checkDedup(src, hash) then
        return false, 'duplicate'
    end

    return true, nil
end

-- ===========================
--  NPC REGISTRATION VALIDATION
-- ===========================

function AINPC_Validation.validateNPCRegistration(src, npcData)
    -- 1. Rate limit
    if not AINPC_Validation.checkRateLimit(src) then
        return false, 'rate_limited'
    end

    -- 2. Valid coordinates
    if not npcData.coords or not AINPC_Validation.validCoords(npcData.coords) then
        return false, 'invalid_coords'
    end

    -- 3. Player is near the NPC being registered
    local playerPed = GetPlayerPed(src)
    if playerPed and playerPed ~= 0 then
        local pCoords = GetEntityCoords(playerPed)
        if pCoords then
            if not AINPC_Validation.withinDistance(
                { x = pCoords.x, y = pCoords.y, z = pCoords.z },
                npcData.coords,
                ValidationConfig.maxClientNPCDistance
            ) then
                AINPC_Utils.warn(('NPC registration too far from player: %s'):format(src))
                return false, 'too_far'
            end
        end
    end

    -- 4. Valid model hash
    if not npcData.modelHash or type(npcData.modelHash) ~= 'number' then
        return false, 'invalid_model'
    end

    -- 5. Dedup
    local hash = 'register_' .. npcData.modelHash .. '_' ..
        math.floor(npcData.coords.x / 10) .. '_' ..
        math.floor(npcData.coords.y / 10)
    if not AINPC_Validation.checkDedup(src, hash) then
        return false, 'duplicate'
    end

    return true, nil
end

-- ===========================
--  CLEANUP
-- ===========================

CreateThread(function()
    while true do
        Wait(60000)  -- every minute
        local now = GetGameTimer()

        -- Clean up old dedup entries
        for key, timestamp in pairs(ValidationState.dedupCache) do
            if now - timestamp > 60000 then  -- older than 1 minute
                ValidationState.dedupCache[key] = nil
            end
        end

        -- Clean up rate limit entries for disconnected players
        for src, _ in pairs(ValidationState.rateLimits) do
            if GetPlayerPing(src) == 0 then
                ValidationState.rateLimits[src] = nil
            end
        end
    end
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('ValidatePerceptionUpdate', function(src, npcId, perception)
    return AINPC_Validation.validatePerceptionUpdate(src, npcId, perception)
end)

exports('ValidateCrimeReport', function(src, crimeType, coords, severity, witnessNPCId)
    return AINPC_Validation.validateCrimeReport(src, crimeType, coords, severity, witnessNPCId)
end)

exports('ValidateInteraction', function(src, npcId, interactionType, data)
    return AINPC_Validation.validateInteraction(src, npcId, interactionType, data)
end)

exports('ValidateNPCRegistration', function(src, npcData)
    return AINPC_Validation.validateNPCRegistration(src, npcData)
end)

exports('ClientOwnsNPC', function(src, npcId)
    return AINPC_Validation.clientOwnsNPC(src, npcId)
end)

exports('ValidCoords', function(coords)
    return AINPC_Validation.validCoords(coords)
end)

exports('NPCCanPerceive', function(npcId)
    return AINPC_Validation.npcCanPerceive(npcId)
end)

exports('ValidateEventTiming', function(timestamp)
    return AINPC_Validation.validateEventTiming(timestamp)
end)

exports('CheckFacing', function(npcCoords, npcHeading, eventCoords)
    return AINPC_Validation.checkFacing(npcCoords, npcHeading, eventCoords)
end)

exports('CheckLineOfSight', function(npcCoords, eventCoords, distance)
    return AINPC_Validation.checkLineOfSight(npcCoords, eventCoords, distance)
end)

_G.AINPC_Validation = AINPC_Validation
