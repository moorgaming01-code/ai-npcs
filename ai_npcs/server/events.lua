-- ============================================================
--  AI NPCs — Dynamic World Events System
--  Generates emergent situations from NPC goals & world state
-- ============================================================

AINPC_Events = {}

local EventsState = {
    active = {},              -- [eventId] = { type, coords, participants, status, startTime }
    history = {},             -- recent resolved events
    lastSpawn = 0,
    initialized = false,
}

-- ===========================
--  EVENT DEFINITIONS
-- ===========================

AINPC_Events.definitions = {
    robbery = {
        label = 'Robbery',
        minParticipants = 2,           -- 1 robber + 1 victim
        maxParticipants = 4,
        duration = 180,                -- seconds
        requiresNPCs = { 'criminal', 'gang_member' },
        victimTypes = { 'shopkeeper', 'friendly_civilian', 'businessman', 'wealthy_resident' },
        spawnLocations = 'business',   -- spawn near businesses
        severity = 3,
        onSpawn = function(event)
            -- Robber threatens victim, may escalate
            return { dialogue = 'This is a robbery! Give me the cash!' }
        end,
    },
    fight = {
        label = 'Street Fight',
        minParticipants = 2,
        maxParticipants = 6,
        duration = 90,
        requiresNPCs = { 'aggressive_civilian', 'gang_member', 'criminal' },
        spawnLocations = 'any',
        severity = 2,
        onSpawn = function(event)
            return { dialogue = 'You wanna go?! Let\'s go!' }
        end,
    },
    accident = {
        label = 'Traffic Accident',
        minParticipants = 2,
        maxParticipants = 4,
        duration = 300,
        requiresNPCs = { 'friendly_civilian', 'nervous_civilian', 'businessman' },
        spawnLocations = 'road',
        severity = 2,
        onSpawn = function(event)
            return { dialogue = 'Oh my god, are you okay? Call 911!' }
        end,
    },
    gang_conflict = {
        label = 'Gang Conflict',
        minParticipants = 4,
        maxParticipants = 10,
        duration = 240,
        requiresNPCs = { 'gang_member' },
        spawnLocations = 'gang_territory',
        severity = 4,
        onSpawn = function(event)
            return { dialogue = 'This is our turf! Get out!' }
        end,
    },
    police_investigation = {
        label = 'Police Investigation',
        minParticipants = 2,
        maxParticipants = 4,
        duration = 180,
        requiresNPCs = { 'police_officer' },
        spawnLocations = 'any',
        severity = 3,
        onSpawn = function(event)
            return { dialogue = 'We got a report. Stay back, this is a crime scene.' }
        end,
    },
    missing_person = {
        label = 'Missing Person',
        minParticipants = 1,
        maxParticipants = 2,
        duration = 600,
        requiresNPCs = { 'friendly_civilian', 'nervous_civilian' },
        spawnLocations = 'residential',
        severity = 2,
        onSpawn = function(event)
            return { dialogue = 'Have you seen my friend? They\'ve been gone for hours...' }
        end,
    },
    suspicious_vehicle = {
        label = 'Suspicious Vehicle',
        minParticipants = 1,
        maxParticipants = 2,
        duration = 180,
        requiresNPCs = { 'nervous_civilian', 'security_guard' },
        spawnLocations = 'residential',
        severity = 1,
        onSpawn = function(event)
            return { dialogue = 'That car has been circling the block for a while...' }
        end,
    },
    business_dispute = {
        label = 'Business Dispute',
        minParticipants = 2,
        maxParticipants = 3,
        duration = 120,
        requiresNPCs = { 'businessman', 'shopkeeper' },
        spawnLocations = 'business',
        severity = 1,
        onSpawn = function(event)
            return { dialogue = 'You\'re driving my customers away with your prices!' }
        end,
    },
    npc_emergency = {
        label = 'Medical Emergency',
        minParticipants = 1,
        maxParticipants = 3,
        duration = 240,
        requiresNPCs = { 'friendly_civilian', 'elderly' },
        spawnLocations = 'any',
        severity = 3,
        onSpawn = function(event)
            return { dialogue = 'Someone call an ambulance! Please, help!' }
        end,
    },
    random_encounter = {
        label = 'Random Encounter',
        minParticipants = 1,
        maxParticipants = 2,
        duration = 120,
        requiresNPCs = { 'friendly_civilian', 'homeless', 'journalist' },
        spawnLocations = 'any',
        severity = 1,
        onSpawn = function(event)
            return { dialogue = 'Hey, you got a minute?' }
        end,
    },
    riot = {
        label = 'Riot',
        minParticipants = 4,
        maxParticipants = 20,
        duration = 600,               -- 10 minutes
        requiresNPCs = { 'aggressive_civilian', 'gang_member', 'criminal', 'friendly_civilian', 'nervous_civilian' },
        spawnLocations = 'any',
        severity = 5,                 -- maximum severity
        onSpawn = function(event)
            local chants = {
                'No justice, no peace!',
                'This is our city!',
                'We\'re not gonna take it anymore!',
                'Enough is enough!',
                'Power to the people!',
            }
            return { dialogue = chants[math.random(1, #chants)] }
        end,
    },
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    while not AINPC_Manager do Wait(500) end
    EventsState.initialized = true

    if AINPC_Config.events.enabled then
        -- Event spawner loop
        CreateThread(function()
            while true do
                Wait(30000)  -- check every 30 seconds
                AINPC_Events._maybeSpawnEvent()
            end
        end)

        -- Event cleanup loop
        CreateThread(function()
            while true do
                Wait(10000)  -- check every 10 seconds
                AINPC_Events._cleanupExpired()
            end
        end)
    end

    AINPC_Utils.log('Events system initialized')
end)

-- ===========================
--  EVENT SPAWNING
-- ===========================

function AINPC_Events._maybeSpawnEvent()
    -- Check max concurrent
    if AINPC_Utils.tableLength(EventsState.active) >= AINPC_Config.events.maxConcurrent then
        return
    end

    -- Check cooldown
    local now = GetGameTimer()
    local minIntervalMs = AINPC_Config.events.minInterval * 1000
    if now - EventsState.lastSpawn < minIntervalMs then
        return
    end

    -- Random chance to spawn
    if math.random() > 0.3 then return end

    -- Pick event type based on weights
    local types = {}
    local weights = {}
    for _, eventType in ipairs(AINPC_Config.events.types) do
        local def = AINPC_Events.definitions[eventType]
        if def then
            types[#types + 1] = eventType
            weights[#weights + 1] = AINPC_Config.events.weights[eventType] or 10
        end
    end

    if #types == 0 then return end
    local chosenType = AINPC_Utils.weightedChoice(types, weights)

    -- Spawn the event
    AINPC_Events.spawnEvent(chosenType)
end

function AINPC_Events.spawnEvent(eventType, customCoords)
    local def = AINPC_Events.definitions[eventType]
    if not def then
        AINPC_Utils.warn('Unknown event type: ' .. tostring(eventType))
        return nil
    end

    -- Determine location
    local coords = customCoords or AINPC_Events._pickLocation(def.spawnLocations)
    if not coords then return nil end

    -- Create event
    local eventId = AINPC_Utils.generateId('event')
    local event = {
        id = eventId,
        type = eventType,
        label = def.label,
        coords = coords,
        participants = {},
        status = 'active',
        startTime = GetGameTimer(),
        duration = def.duration * 1000,  -- convert to ms
        severity = def.severity,
    }

    -- Spawn initial data
    local spawnData = def.onSpawn and def.onSpawn(event) or {}
    event.spawnData = spawnData

    EventsState.active[eventId] = event
    EventsState.lastSpawn = GetGameTimer()

    -- Report to world state
    if def.severity >= 3 then
        AINPC_WorldState.reportCrime(eventType, coords, def.severity)
    elseif eventType == 'npc_emergency' then
        AINPC_WorldState.reportEmergency(eventType, coords)
    end

    -- Persist to database
    if AINPC_Config.database.useDatabase then
        local tables = AINPC_Config.database.tables
        MySQL.prepare(
            'INSERT INTO `' .. tables.world_events .. '` (event_type, coords, status, metadata) VALUES (?, ?, "active", ?)',
            { eventType, tostring(coords), json.encode({ severity = def.severity }) }
        )
    end

    -- Notify nearby clients
    AINPC_Events._broadcastEvent(event)

    AINPC_Utils.log(('Event spawned: %s at %s'):format(def.label, tostring(coords)))
    return eventId, event
end

-- Pick a location based on event type
function AINPC_Events._pickLocation(locationType)
    local playerCoords = nil

    -- Pick a random online player to spawn event near
    local playerCount = GetNumPlayerIndices()
    if playerCount > 0 then
        local randomIdx = math.random(0, playerCount - 1)
        local src = GetPlayerFromIndex(randomIdx)
        if src then
            local ped = GetPlayerPed(src)
            if DoesEntityExist(ped) then
                playerCoords = GetEntityCoords(ped)
            end
        end
    end

    if not playerCoords then
        -- Default to city center
        playerCoords = vector3(200.0, -800.0, 30.0)
    end

    -- Offset based on location type
    local offset = 200.0  -- spawn 200m away from player
    local angle = math.random() * math.pi * 2
    local x = playerCoords.x + math.cos(angle) * offset
    local y = playerCoords.y + math.sin(angle) * offset

    if locationType == 'gang_territory' and AINPC_Config.gangs.enabled then
        -- Pick a random gang territory center
        local gangs = AINPC_Config.gangs.gangs
        if #gangs > 0 then
            local gang = gangs[math.random(1, #gangs)]
            return gang.territory.center
        end
    end

    if locationType == 'business' then
        -- Pick near a known business location
        local businessLocations = {
            vector3(-47.0, -1757.0, 29.0),
            vector3(24.0, -1347.0, 29.0),
            vector3(1135.0, -982.0, 47.0),
            vector3(-818.0, -1023.0, 14.0),
            vector3(128.0, -1293.0, 29.0),
        }
        return businessLocations[math.random(1, #businessLocations)]
    end

    if locationType == 'residential' then
        local residentialAreas = {
            vector3(-195.0, -840.0, 30.0),
            vector3(220.0, -860.0, 30.0),
            vector3(900.0, -2200.0, 30.0),
            vector3(-300.0, -1500.0, 30.0),
        }
        return residentialAreas[math.random(1, #residentialAreas)]
    end

    if locationType == 'road' then
        -- Spawn near a road intersection
        local roadLocations = {
            vector3(200.0, -800.0, 30.0),
            vector3(400.0, -1200.0, 30.0),
            vector3(-100.0, -1000.0, 30.0),
            vector3(800.0, -500.0, 30.0),
        }
        return roadLocations[math.random(1, #roadLocations)]
    end

    -- Default: random offset from player
    return vector3(x, y, playerCoords.z)
end

-- ===========================
--  EVENT MANAGEMENT
-- ===========================

function AINPC_Events.getEvent(eventId)
    return EventsState.active[eventId]
end

function AINPC_Events.getActiveEvents()
    return EventsState.active
end

function AINPC_Events.resolveEvent(eventId, resolution)
    local event = EventsState.active[eventId]
    if not event then return end

    event.status = resolution or 'resolved'
    event.resolvedAt = GetGameTimer()

    -- Move to history
    EventsState.history[#EventsState.history + 1] = event
    if #EventsState.history > 50 then
        table.remove(EventsState.history, 1)
    end

    -- Remove from active
    EventsState.active[eventId] = nil

    -- Update database
    if AINPC_Config.database.useDatabase then
        local tables = AINPC_Config.database.tables
        MySQL.prepare(
            'UPDATE `' .. tables.world_events .. '` SET status = ?, resolved_at = CURRENT_TIMESTAMP WHERE event_type = ? AND coords = ?',
            { event.status, event.type, tostring(event.coords) }
        )
    end

    -- Notify clients
    TriggerClientEvent('ai_npcs:client:eventResolved', -1, eventId, event.status)

    AINPC_Utils.debug(('Event resolved: %s (%s)'):format(eventId, event.status))
end

function AINPC_Events._cleanupExpired()
    local now = GetGameTimer()
    for eventId, event in pairs(EventsState.active) do
        if now - event.startTime > event.duration then
            AINPC_Events.resolveEvent(eventId, 'expired')
        end
    end
end

function AINPC_Events._broadcastEvent(event)
    -- Broadcast to nearby players only
    for i = 0, GetNumPlayerIndices() - 1 do
        local src = GetPlayerFromIndex(i)
        if src then
            local ped = GetPlayerPed(src)
            if DoesEntityExist(ped) then
                local playerCoords = GetEntityCoords(ped)
                if AINPC_Utils.distance(playerCoords, event.coords) < 300.0 then
                    TriggerClientEvent('ai_npcs:client:eventSpawned', src, {
                        id = event.id,
                        type = event.type,
                        label = event.label,
                        coords = event.coords,
                        severity = event.severity,
                        spawnData = event.spawnData,
                    })
                end
            end
        end
    end
end

-- ===========================
--  PARTICIPANT MANAGEMENT
-- ===========================

function AINPC_Events.addParticipant(eventId, npcId, role)
    local event = EventsState.active[eventId]
    if not event then return false end

    event.participants[npcId] = {
        npcId = npcId,
        role = role or 'participant',
        joinedAt = GetGameTimer(),
    }
    return true
end

function AINPC_Events.removeParticipant(eventId, npcId)
    local event = EventsState.active[eventId]
    if not event then return false end
    event.participants[npcId] = nil
    return true
end

-- ===========================
--  ADMIN: FORCE SPAWN
-- ===========================

function AINPC_Events.forceSpawn(eventType, coords)
    return AINPC_Events.spawnEvent(eventType, coords)
end

-- ===========================
--  EXPORTS
-- ===========================

exports('SpawnEvent', function(eventType, coords)
    return AINPC_Events.spawnEvent(eventType, coords)
end)

exports('GetActiveEvents', function()
    return AINPC_Events.getActiveEvents()
end)

exports('ResolveEvent', function(eventId, resolution)
    return AINPC_Events.resolveEvent(eventId, resolution)
end)

exports('AddParticipant', function(eventId, npcId, role)
    return AINPC_Events.addParticipant(eventId, npcId, role)
end)

_G.AINPC_Events = AINPC_Events
