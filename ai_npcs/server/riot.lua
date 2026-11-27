-- ============================================================
--  AI NPCs — Riot System (Server)
--  Tracks NPC anger across the city, triggers riots when
--  anger reaches a threshold, spreads anger contagiously,
--  and manages riot lifecycle (formation → escalation → dispersal).
--
--  Anger sources:
--    - Witnessing violence (+20)
--    - Being threatened (+15)
--    - Police brutality (+30)
--    - Desperation (low needs: hunger, money, safety) (+2/tick)
--    - Contagion from nearby angry NPCs (+15/min)
--    - Personality (aggressive/gang/criminal more prone)
--
--  Riot lifecycle:
--    1. Anger accumulates in an area
--    2. When threshold + min rioters met → riot event spawns
--    3. Nearby NPCs join (contagion)
--    4. Escalation: protest → chant → throw → clash with police
--    5. Dispersal: fatigue, police response, or timeout
-- ============================================================

AINPC_Riot = {}

local RiotState = {
    -- [npcId] = anger level (0-100)
    npcAnger = {},

    -- [areaKey] = { anger, npcCount, lastUpdate }
    -- areaKey = grid cell coordinates "x,y"
    areaAnger = {},

    -- [riotId] = { coords, participants, startTime, phase, intensity }
    activeRiots = {},

    -- Stats
    stats = {
        riotsTriggered = 0,
        totalParticipants = 0,
        currentAngry = 0,
    },

    initialized = false,
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    while not AINPC_Manager do Wait(500) end
    RiotState.initialized = true

    if not AINPC_Config.riots or not AINPC_Config.riots.enabled then
        AINPC_Utils.log('Riot system disabled in config')
        return
    end

    -- Anger decay + area aggregation loop (every 30 seconds)
    CreateThread(function()
        while true do
            Wait(30000)
            AINPC_Riot._decayAnger()
            AINPC_Riot._aggregateAreaAnger()
        end
    end)

    -- Riot trigger check (every 10 seconds)
    CreateThread(function()
        while true do
            Wait(10000)
            AINPC_Riot._checkRiotTrigger()
        end
    end)

    -- Active riot management (every 5 seconds)
    CreateThread(function()
        while true do
            Wait(5000)
            AINPC_Riot._manageActiveRiots()
        end
    end)

    AINPC_Utils.log('Riot system initialized (threshold: ' ..
        (AINPC_Config.riots.angerThreshold or 70) .. ')')
end)

-- ===========================
--  ANGER MANAGEMENT
-- ===========================

-- Get an NPC's anger level (0-100)
function AINPC_Riot.getAnger(npcId)
    return RiotState.npcAnger[npcId] or 0
end

-- Add anger to an NPC
-- @param npcId string
-- @param amount number — anger to add (can be negative to reduce)
-- @param reason string — for logging
function AINPC_Riot.addAnger(npcId, amount, reason)
    if not AINPC_Config.riots or not AINPC_Config.riots.enabled then return end
    if not npcId or not amount then return end

    local current = RiotState.npcAnger[npcId] or 0
    local newAnger = math.max(0, math.min(100, current + amount))
    RiotState.npcAnger[npcId] = newAnger

    -- Update NPC emotion if anger is high
    local npc = AINPC_Manager and AINPC_Manager.npcs and AINPC_Manager.npcs[npcId]
    if npc then
        if newAnger >= 70 then
            if npc.state then
                npc.state.emotion = 'angry'
            end
            if npc.brain then
                npc.brain.emotions.current = 'angry'
                npc.brain.emotions.intensity = math.min(1.0, newAnger / 100)
                npc.brain.emotions.cause = 'furious (' .. (reason or 'unknown') .. ')'
            end
        elseif newAnger >= 40 then
            if npc.state and npc.state.emotion == 'neutral' then
                npc.state.emotion = 'suspicious'
            end
        end
    end

    if amount > 0 and newAnger >= AINPC_Config.riots.angerThreshold then
        AINPC_Utils.debug(('NPC %s anger: %d (%s) — RIOT THRESHOLD'):format(
            npcId:sub(1, 16), newAnger, reason or '?'))
    end
end

-- Add anger to all NPCs in a radius (for events like police brutality)
-- @param coords vector3
-- @param radius number — meters
-- @param amount number — anger to add
-- @param reason string
function AINPC_Riot.addAngerInRadius(coords, radius, amount, reason)
    if not AINPC_Config.riots or not AINPC_Config.riots.enabled then return end
    if not coords or not radius or not amount then return end

    if not AINPC_Manager or not AINPC_Manager.npcs then return end

    -- Ensure coords is a vector3
    local cx = coords.x or coords[1] or 0
    local cy = coords.y or coords[2] or 0
    local cz = coords.z or coords[3] or 30.0
    local center = vector3(cx, cy, cz)

    local affected = 0
    for npcId, npc in pairs(AINPC_Manager.npcs) do
        if npc.coords then
            local nx = npc.coords.x or npc.coords[1] or 0
            local ny = npc.coords.y or npc.coords[2] or 0
            local nz = npc.coords.z or npc.coords[3] or 30.0
            local dist = #(vector3(nx, ny, nz) - center)

            if dist <= radius then
                -- Personality affects how much anger is gained
                local personalityMultiplier = 1.0
                local pType = npc.personalityType or 'friendly_civilian'
                local riotProne = AINPC_Config.riots.riotPronePersonalities or {}
                if riotProne[pType] then
                    personalityMultiplier = riotProne[pType]
                end

                -- For admin-triggered events, ensure minimum anger gain
                -- so even friendly civilians get angry enough to participate
                local adjustedAmount = amount * personalityMultiplier
                if reason == 'admin triggered' then
                    -- Guarantee at least 50 anger for all non-police NPCs
                    adjustedAmount = math.max(50, adjustedAmount)
                end

                AINPC_Riot.addAnger(npcId, adjustedAmount, reason)
                affected = affected + 1
            end
        end
    end

    AINPC_Utils.debug(('addAngerInRadius: affected %d NPCs (%s)'):format(affected, reason or '?'))
end

-- Natural anger decay (called every 30 seconds)
function AINPC_Riot._decayAnger()
    local decayPerTick = AINPC_Config.riots.angerDecayRate / 2  -- /2 because we tick every 30s, rate is per minute

    for npcId, anger in pairs(RiotState.npcAnger) do
        -- NPCs in active riots don't decay
        local inRiot = false
        for _, riot in pairs(RiotState.activeRiots) do
            if riot.participants[npcId] then
                inRiot = true
                break
            end
        end

        if not inRiot then
            local newAnger = anger - decayPerTick
            if newAnger <= 0 then
                RiotState.npcAnger[npcId] = nil
            else
                RiotState.npcAnger[npcId] = newAnger
            end
        end
    end
end

-- ===========================
--  AREA ANGER AGGREGATION
-- ===========================

function AINPC_Riot._aggregateAreaAnger()
    -- Clear old area data
    RiotState.areaAnger = {}

    if not AINPC_Manager or not AINPC_Manager.npcs then return end

    local cellSize = 100.0  -- 100m grid cells for area anger

    for npcId, npc in pairs(AINPC_Manager.npcs) do
        if npc.coords then
            local anger = RiotState.npcAnger[npcId] or 0
            if anger > 10 then  -- only count NPCs with meaningful anger
                local cellX = math.floor((npc.coords.x or 0) / cellSize)
                local cellY = math.floor((npc.coords.y or 0) / cellSize)
                local key = cellX .. ',' .. cellY

                if not RiotState.areaAnger[key] then
                    RiotState.areaAnger[key] = {
                        anger = 0,
                        npcCount = 0,
                        angryCount = 0,
                        coords = vector3(
                            (cellX + 0.5) * cellSize,
                            (cellY + 0.5) * cellSize,
                            npc.coords.z or 30.0
                        ),
                    }
                end

                local area = RiotState.areaAnger[key]
                area.anger = area.anger + anger
                area.npcCount = area.npcCount + 1
                if anger >= AINPC_Config.riots.angerThreshold then
                    area.angryCount = area.angryCount + 1
                end
            end
        end
    end

    -- Update stats
    local angryCount = 0
    for _, anger in pairs(RiotState.npcAnger) do
        if anger >= AINPC_Config.riots.angerThreshold then
            angryCount = angryCount + 1
        end
    end
    RiotState.stats.currentAngry = angryCount
end

-- ===========================
--  RIOT TRIGGER
-- ===========================

function AINPC_Riot._checkRiotTrigger()
    if not AINPC_Config.riots or not AINPC_Config.riots.enabled then return end

    -- Don't trigger if too many active riots
    local maxConcurrent = 2
    local activeCount = 0
    for _ in pairs(RiotState.activeRiots) do activeCount = activeCount + 1 end
    if activeCount >= maxConcurrent then return end

    -- Check each area for riot conditions
    for areaKey, area in pairs(RiotState.areaAnger) do
        local avgAnger = area.anger / math.max(1, area.npcCount)

        if area.angryCount >= AINPC_Config.riots.minRioters and
           avgAnger >= AINPC_Config.riots.angerThreshold then

            -- Trigger a riot!
            AINPC_Riot._triggerRiot(area.coords, areaKey)
        end
    end
end

function AINPC_Riot._triggerRiot(coords, areaKey)
    local riotId = AINPC_Utils.generateId('riot')

    -- Ensure coords is a vector3
    local cx = coords.x or coords[1] or 0
    local cy = coords.y or coords[2] or 0
    local cz = coords.z or coords[3] or 30.0
    local riotCoords = vector3(cx, cy, cz)

    -- Find angry NPCs near the riot location to participate
    local participants = {}
    local count = 0

    if AINPC_Manager and AINPC_Manager.npcs then
        for npcId, npc in pairs(AINPC_Manager.npcs) do
            if count >= AINPC_Config.riots.maxRioters then break end
            if npc.coords then
                local nx = npc.coords.x or npc.coords[1] or 0
                local ny = npc.coords.y or npc.coords[2] or 0
                local nz = npc.coords.z or npc.coords[3] or 30.0
                local dist = #(vector3(nx, ny, nz) - riotCoords)

                if dist <= AINPC_Config.riots.contagionRadius then
                    local anger = RiotState.npcAnger[npcId] or 0
                    if anger >= 50 then  -- willing to join
                        -- Skip police — they respond to riots, don't join them
                        if npc.personalityType ~= 'police_officer' then
                            participants[npcId] = {
                                joinTime = GetGameTimer(),
                                anger = anger,
                                role = AINPC_Riot._assignRiotRole(npc),
                            }
                            count = count + 1

                            -- Give the NPC the riot goal
                            if npc.brain then
                                npc.brain.currentGoal = 'join_riot'
                                npc.state.goal = 'Join Riot'
                            end
                        end
                    end
                end
            end
        end
    end

    if count < AINPC_Config.riots.minRioters then
        AINPC_Utils.debug(('Riot trigger: not enough willing participants (%d, need %d)'):format(
            count, AINPC_Config.riots.minRioters))
        return false
    end

    local riot = {
        id = riotId,
        coords = riotCoords,
        participants = participants,
        startTime = GetGameTimer(),
        phase = 'protest',      -- protest → chant → escalate → clash → disperse
        intensity = 1,           -- 1-5
        areaKey = areaKey,
    }

    RiotState.activeRiots[riotId] = riot
    RiotState.stats.riotsTriggered = RiotState.stats.riotsTriggered + 1
    RiotState.stats.totalParticipants = RiotState.stats.totalParticipants + count

    -- Report as a world event
    if AINPC_WorldState then
        AINPC_WorldState.reportCrime('riot', riotCoords, 5)
    end

    -- Notify clients
    TriggerClientEvent('ai_npcs:client:riotStarted', -1, {
        id = riotId,
        coords = riotCoords,
        participantCount = count,
        phase = 'protest',
    })

    -- Also spawn it as a dynamic event for the events system
    if AINPC_Events then
        AINPC_Events.spawnEvent('riot', riotCoords)
    end

    AINPC_Utils.log(('RIOT triggered at %s with %d participants'):format(
        tostring(riotCoords), count))
    return true
end

-- Assign a role to a rioter based on personality
function AINPC_Riot._assignRiotRole(npc)
    local pType = npc.personalityType or 'friendly_civilian'
    local traits = npc.identity and npc.identity.traits or {}
    local aggression = traits.aggression or 30

    if pType == 'gang_member' or pType == 'criminal' then
        return math.random() < 0.6 and 'frontline' or 'agitator'
    elseif pType == 'aggressive_civilian' then
        return math.random() < 0.5 and 'frontline' or 'protester'
    elseif aggression > 60 then
        return 'frontline'
    else
        return 'protester'
    end
end

-- ===========================
--  ACTIVE RIOT MANAGEMENT
-- ===========================

function AINPC_Riot._manageActiveRiots()
    local now = GetGameTimer()

    for riotId, riot in pairs(RiotState.activeRiots) do
        local elapsed = (now - riot.startTime) / 1000  -- seconds
        local maxDuration = AINPC_Config.riots.maxDuration

        -- Check if riot should end
        if elapsed >= maxDuration then
            AINPC_Riot._disperseRiot(riotId, 'timeout')
            goto continue
        end

        -- Count remaining participants (NPCs that still exist)
        local activeCount = 0
        for npcId, _ in pairs(riot.participants) do
            local npc = AINPC_Manager and AINPC_Manager.npcs and AINPC_Manager.npcs[npcId]
            if npc then
                activeCount = activeCount + 1
            else
                -- NPC is gone, remove from riot
                riot.participants[npcId] = nil
            end
        end

        -- Only disperse if low participants AND not in force mode (give force mode time to recruit)
        if activeCount < 2 and not riot.forceMode then
            AINPC_Riot._disperseRiot(riotId, 'dispersed')
            goto continue
        end

        -- Force mode: cancel force mode after 60 seconds (enough time to recruit)
        if riot.forceMode and elapsed > 60 and activeCount < 2 then
            AINPC_Riot._disperseRiot(riotId, 'no recruits')
            goto continue
        elseif riot.forceMode and elapsed > 60 then
            riot.forceMode = false  -- switch to normal mode
        end

        -- Progress through phases
        -- Admin-triggered (force) riots escalate faster
        local protestTime = riot.forceMode and 30 or 60
        local chantTime = riot.forceMode and 90 or 180
        local escalateTime = riot.forceMode and 180 or 300

        if riot.phase == 'protest' and elapsed > protestTime then
            riot.phase = 'chant'
            AINPC_Riot._notifyPhaseChange(riotId, 'chant')
        elseif riot.phase == 'chant' and elapsed > chantTime then
            riot.phase = 'escalate'
            riot.intensity = 3
            AINPC_Riot._notifyPhaseChange(riotId, 'escalate')
        elseif riot.phase == 'escalate' and elapsed > escalateTime then
            riot.phase = 'clash'
            riot.intensity = 5
            AINPC_Riot._notifyPhaseChange(riotId, 'clash')

            -- Report major crime
            if AINPC_WorldState then
                AINPC_WorldState.reportCrime('riot_escalation', riot.coords, 5)
            end
        end

        -- Spread anger to nearby NPCs (contagion)
        AINPC_Riot._spreadContagion(riot)

        -- Send action updates to clients for each participant
        AINPC_Riot._directRioters(riot)

        ::continue::
    end
end

-- Spread anger contagiously to nearby NPCs
function AINPC_Riot._spreadContagion(riot)
    local contagionPerTick = AINPC_Config.riots.contagionRate / 12  -- /12 because we tick every 5s, rate is per minute

    if not AINPC_Manager or not AINPC_Manager.npcs then return end

    -- Ensure riot coords is a vector3
    local cx = riot.coords.x or riot.coords[1] or 0
    local cy = riot.coords.y or riot.coords[2] or 0
    local cz = riot.coords.z or riot.coords[3] or 30.0
    local riotCenter = vector3(cx, cy, cz)

    for npcId, npc in pairs(AINPC_Manager.npcs) do
        -- Don't affect existing participants
        if not riot.participants[npcId] then
            if npc.coords then
                local nx = npc.coords.x or npc.coords[1] or 0
                local ny = npc.coords.y or npc.coords[2] or 0
                local nz = npc.coords.z or npc.coords[3] or 30.0
                local dist = #(vector3(nx, ny, nz) - riotCenter)

                if dist <= AINPC_Config.riots.contagionRadius then
                    -- Skip police
                    if npc.personalityType == 'police_officer' then goto continue end

                    -- Personality affects susceptibility to contagion
                    local pType = npc.personalityType or 'friendly_civilian'
                    local riotProne = AINPC_Config.riots.riotPronePersonalities or {}
                    local susceptibility = riotProne[pType] or 1.0

                    -- Force-mode riots spread anger faster
                    local forceBoost = riot.forceMode and 2.0 or 1.0
                    local angerGain = contagionPerTick * susceptibility * riot.intensity * forceBoost
                    AINPC_Riot.addAnger(npcId, angerGain, 'riot contagion')

                    -- If anger crosses threshold, they join the riot
                    -- In force mode, lower the join threshold to 50
                    local joinThreshold = riot.forceMode and 50 or AINPC_Config.riots.angerThreshold
                    local anger = RiotState.npcAnger[npcId] or 0
                    if anger >= joinThreshold then
                        local participantCount = 0
                        for _ in pairs(riot.participants) do participantCount = participantCount + 1 end
                        if participantCount < AINPC_Config.riots.maxRioters then
                            riot.participants[npcId] = {
                                joinTime = GetGameTimer(),
                                anger = anger,
                                role = AINPC_Riot._assignRiotRole(npc),
                            }

                            if npc.brain then
                                npc.brain.currentGoal = 'join_riot'
                                npc.state.goal = 'Join Riot'
                            end

                            AINPC_Utils.debug(('NPC %s joined riot (anger %d)'):format(
                                npcId:sub(1, 16), anger))
                        end
                    end
                end
            end
        end
        ::continue::
    end
end

-- Direct rioters to perform actions based on riot phase
function AINPC_Riot._directRioters(riot)
    local phase = riot.phase
    local actions = {
        protest = { 'riot_protest', 'riot_chant' },
        chant = { 'riot_chant', 'riot_protest' },
        escalate = { 'riot_throw', 'riot_chant', 'riot_protest' },
        clash = { 'riot_clash', 'riot_throw', 'riot_flee' },
    }

    local phaseActions = actions[phase] or actions.protest

    for npcId, participant in pairs(riot.participants) do
        local npc = AINPC_Manager and AINPC_Manager.npcs and AINPC_Manager.npcs[npcId]
        if npc and npc.state then
            -- Skip if the NPC is already doing the same action
            -- (re-sending causes clearBehavior which interrupts animations)
            if npc.state.action and string.find(npc.state.action, 'riot') then
                -- Only reassign if the phase changed or enough time has passed
                local lastAssigned = participant.lastActionTime or 0
                if GetGameTimer() - lastAssigned < 15000 then
                    goto continue  -- keep doing current action
                end
            end

            -- Assign action based on role and phase
            local action
            if participant.role == 'frontline' then
                action = phaseActions[1]
            elseif participant.role == 'agitator' then
                action = 'riot_incite'
            else
                action = phaseActions[math.random(1, #phaseActions)]
            end

            -- Random chance to throw or clash in later phases
            if phase == 'escalate' or phase == 'clash' then
                if math.random() < AINPC_Config.riots.throwChance then
                    action = 'riot_throw'
                elseif math.random() < AINPC_Config.riots.clashChance then
                    action = 'riot_clash'
                end
            end

            -- Only send if action changed
            if npc.state.action ~= action then
                npc.state.action = action
                participant.lastActionTime = GetGameTimer()

                -- Broadcast to ALL clients — each client checks if it has the ped
                TriggerClientEvent('ai_npcs:client:riotAction', -1, npcId, action, riot.coords)
            end

            ::continue::
        end
    end
end

-- Notify clients of phase change
function AINPC_Riot._notifyPhaseChange(riotId, newPhase)
    local riot = RiotState.activeRiots[riotId]
    if not riot then return end

    TriggerClientEvent('ai_npcs:client:riotPhaseChanged', -1, riotId, newPhase, riot.coords)

    AINPC_Utils.log(('Riot %s phase: %s → %s'):format(riotId:sub(1, 16), riot.phase, newPhase))
end

-- Disperse a riot
function AINPC_Riot._disperseRiot(riotId, reason)
    local riot = RiotState.activeRiots[riotId]
    if not riot then return end

    -- Clear riot goals from participants
    for npcId, _ in pairs(riot.participants) do
        local npc = AINPC_Manager and AINPC_Manager.npcs and AINPC_Manager.npcs[npcId]
        if npc then
            if npc.brain then
                npc.brain.currentGoal = nil
            end
            if npc.state then
                npc.state.goal = nil
                npc.state.action = 'idle'
                -- Reduce anger after dispersal
                npc.state.emotion = 'tired'
            end
            -- Reduce anger
            RiotState.npcAnger[npcId] = math.max(0, (RiotState.npcAnger[npcId] or 0) - 40)
        end
    end

    -- Notify clients
    TriggerClientEvent('ai_npcs:client:riotDispersed', -1, riotId, reason)

    AINPC_Utils.log(('Riot %s dispersed (%s)'):format(riotId:sub(1, 16), reason))
    RiotState.activeRiots[riotId] = nil
end

-- ===========================
--  PUBLIC API
-- ===========================

-- Manually trigger a riot at coords (admin command)
-- @param force boolean — if true, bypass minRioters check and force-trigger
function AINPC_Riot.triggerRiotAtCoords(coords, force)
    if not coords then return false, 'no coords' end

    -- Ensure coords is a vector3
    local x = coords.x or coords[1] or 0
    local y = coords.y or coords[2] or 0
    local z = coords.z or coords[3] or 30.0
    local riotCoords = vector3(x, y, z)

    -- Pump up anger for nearby NPCs — use a large amount to guarantee threshold
    AINPC_Riot.addAngerInRadius(riotCoords, 80.0, 80, 'admin triggered')

    -- Count how many NPCs are nearby for feedback
    local nearbyCount = 0
    if AINPC_Manager and AINPC_Manager.npcs then
        for npcId, npc in pairs(AINPC_Manager.npcs) do
            if npc.coords then
                local nx = npc.coords.x or npc.coords[1] or 0
                local ny = npc.coords.y or npc.coords[2] or 0
                local nz = npc.coords.z or npc.coords[3] or 0
                local dist = #(vector3(nx, ny, nz) - riotCoords)
                if dist <= 80.0 then
                    nearbyCount = nearbyCount + 1
                end
            end
        end
    end

    AINPC_Utils.log(('Riot trigger: %d NPCs found near coords, force=%s'):format(
        nearbyCount, tostring(force)))

    -- Trigger the riot immediately (no delay)
    if force then
        -- Force mode: create the riot even with 0 participants
        -- Nearby NPCs will be recruited as they get registered
        return AINPC_Riot._forceTriggerRiot(riotCoords, nearbyCount)
    else
        return AINPC_Riot._triggerRiot(riotCoords, 'manual'), nearbyCount
    end
end

-- Force-trigger a riot even if there aren't enough participants yet
-- The riot will recruit NPCs as they register and gain anger
function AINPC_Riot._forceTriggerRiot(coords, initialCount)
    local riotId = AINPC_Utils.generateId('riot')

    -- Find any angry NPCs near the riot location
    local participants = {}
    local count = 0

    if AINPC_Manager and AINPC_Manager.npcs then
        for npcId, npc in pairs(AINPC_Manager.npcs) do
            if count >= AINPC_Config.riots.maxRioters then break end
            if npc.coords then
                local nx = npc.coords.x or npc.coords[1] or 0
                local ny = npc.coords.y or npc.coords[2] or 0
                local nz = npc.coords.z or npc.coords[3] or 0
                local dist = #(vector3(nx, ny, nz) - coords)

                if dist <= AINPC_Config.riots.contagionRadius then
                    -- In force mode, accept any NPC with anger >= 20 (lowered threshold)
                    local anger = RiotState.npcAnger[npcId] or 0
                    if anger >= 20 and npc.personalityType ~= 'police_officer' then
                        participants[npcId] = {
                            joinTime = GetGameTimer(),
                            anger = anger,
                            role = AINPC_Riot._assignRiotRole(npc),
                            lastActionTime = 0,
                        }
                        count = count + 1

                        if npc.brain then
                            npc.brain.currentGoal = 'join_riot'
                            npc.state.goal = 'Join Riot'
                        end
                    end
                end
            end
        end
    end

    -- In force mode, create the riot even with 0 participants
    -- The contagion system will recruit more as NPCs register
    local riot = {
        id = riotId,
        coords = coords,
        participants = participants,
        startTime = GetGameTimer(),
        phase = 'protest',
        intensity = 2,           -- start slightly escalated for admin trigger
        areaKey = 'manual',
        forceMode = true,  -- flag: keep trying to recruit
    }

    RiotState.activeRiots[riotId] = riot
    RiotState.stats.riotsTriggered = RiotState.stats.riotsTriggered + 1
    RiotState.stats.totalParticipants = RiotState.stats.totalParticipants + count

    -- Report as a world event
    if AINPC_WorldState then
        AINPC_WorldState.reportCrime('riot', coords, 5)
    end

    -- Notify clients
    TriggerClientEvent('ai_npcs:client:riotStarted', -1, {
        id = riotId,
        coords = coords,
        participantCount = count,
        phase = 'protest',
    })

    -- Also spawn it as a dynamic event
    if AINPC_Events then
        AINPC_Events.spawnEvent('riot', coords)
    end

    -- Immediately direct rioters to start protesting
    AINPC_Riot._directRioters(riot)

    AINPC_Utils.log(('RIOT force-triggered at %s with %d initial participants'):format(
        tostring(coords), count))
    return true, count
end

-- Get riot stats for admin command
function AINPC_Riot.getStats()
    local activeCount = 0
    local totalParticipants = 0
    for _, riot in pairs(RiotState.activeRiots) do
        activeCount = activeCount + 1
        local pCount = 0
        for _ in pairs(riot.participants) do pCount = pCount + 1 end
        totalParticipants = totalParticipants + pCount
    end

    return {
        riotsTriggered = RiotState.stats.riotsTriggered,
        activeRiots = activeCount,
        currentParticipants = totalParticipants,
        currentAngry = RiotState.stats.currentAngry,
        totalParticipants = RiotState.stats.totalParticipants,
    }
end

-- Get active riots info
function AINPC_Riot.getActiveRiots()
    local result = {}
    for riotId, riot in pairs(RiotState.activeRiots) do
        local pCount = 0
        for _ in pairs(riot.participants) do pCount = pCount + 1 end
        result[riotId] = {
            coords = riot.coords,
            phase = riot.phase,
            intensity = riot.intensity,
            participants = pCount,
            elapsed = (GetGameTimer() - riot.startTime) / 1000,
        }
    end
    return result
end

-- ===========================
--  EXPORTS
-- ===========================

-- ===========================
--  EVENT HANDLERS
-- ===========================

-- Agitator NPC incites nearby NPCs (adds anger in radius)
RegisterNetEvent('ai_npcs:server:riotIncite', function(npcId, coords)
    local src = source
    if not coords then return end
    if not AINPC_Config.riots or not AINPC_Config.riots.enabled then return end

    -- Validate the NPC is owned by this client
    local npc = AINPC_Manager and AINPC_Manager.npcs and AINPC_Manager.npcs[npcId]
    if not npc or npc.ownerId ~= src then return end

    -- Add anger to nearby NPCs (incite effect)
    AINPC_Riot.addAngerInRadius(coords, 30.0, 10, 'incited by agitator')
end)

exports('GetRiotStats', function()
    return AINPC_Riot.getStats()
end)

exports('TriggerRiot', function(coords)
    return AINPC_Riot.triggerRiotAtCoords(coords)
end)

exports('AddAnger', function(npcId, amount, reason)
    AINPC_Riot.addAnger(npcId, amount, reason)
end)

exports('AddAngerInRadius', function(coords, radius, amount, reason)
    AINPC_Riot.addAngerInRadius(coords, radius, amount, reason)
end)

_G.AINPC_Riot = AINPC_Riot
