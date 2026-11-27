-- ============================================================
--  AI NPCs — World State Tracker
--  Tracks global world state that NPCs can reference
-- ============================================================

AINPC_WorldState = {}

local WorldState = {
    time = 12,                    -- game hour (0-23)
    weather = 'CLEAR',
    isNight = false,
    activeCrimes = {},            -- [eventId] = { type, coords, time, severity }
    activeEmergencies = {},       -- [eventId] = { type, coords, time }
    policeActivity = {},          -- [eventId] = { coords, time, officers }
    gangActivity = {},            -- [eventId] = { gang, coords, time }
    playerLocations = {},         -- [playerSrc] = coords
    playerCount = 0,
    recentEvents = {},            -- ring buffer of recent world events
    eventIndex = 1,
    maxRecentEvents = 100,
}

-- ===========================
--  INITIALIZATION & UPDATE LOOP
-- ===========================

CreateThread(function()
    while true do
        Wait(5000)  -- update every 5 seconds

        -- Update time from World Time service (client-synced, not GetClockHours)
        if AINPC_WorldTime then
            WorldState.time = AINPC_WorldTime.getHours()
            WorldState.isNight = AINPC_WorldTime.isNight()
        end

        -- Get weather from convar or native
        local weatherType = GetConvar('weather', 'CLEAR')
        WorldState.weather = weatherType

        -- Update player count
        WorldState.playerCount = GetNumPlayerIndices()

        -- Update player locations
        WorldState.playerLocations = {}
        for i = 0, WorldState.playerCount - 1 do
            local src = GetPlayerFromIndex(i)
            if src then
                local ped = GetPlayerPed(src)
                if DoesEntityExist(ped) then
                    WorldState.playerLocations[src] = GetEntityCoords(ped)
                end
            end
        end

        -- Clean up old events (older than 5 minutes)
        local now = GetGameTimer()
        local cleanupTime = 300000  -- 5 minutes
        for id, event in pairs(WorldState.activeCrimes) do
            if now - event.time > cleanupTime then
                WorldState.activeCrimes[id] = nil
            end
        end
        for id, event in pairs(WorldState.activeEmergencies) do
            if now - event.time > cleanupTime then
                WorldState.activeEmergencies[id] = nil
            end
        end
        for id, event in pairs(WorldState.policeActivity) do
            if now - event.time > cleanupTime then
                WorldState.policeActivity[id] = nil
            end
        end
        for id, event in pairs(WorldState.gangActivity) do
            if now - event.time > cleanupTime then
                WorldState.gangActivity[id] = nil
            end
        end
    end
end)

-- ===========================
--  EVENT REPORTING
-- ===========================

function AINPC_WorldState.reportCrime(eventType, coords, severity, source)
    local id = AINPC_Utils.generateId('crime')
    WorldState.activeCrimes[id] = {
        id = id,
        type = eventType,
        coords = coords,
        time = GetGameTimer(),
        severity = severity or 1,
        source = source,
    }

    -- Add to recent events
    AINPC_WorldState._addRecentEvent('crime', eventType, coords)

    -- Notify nearby clients
    AINPC_WorldState._broadcastEvent('crime', id, WorldState.activeCrimes[id])

    AINPC_Utils.debug(('Crime reported: %s at %s'):format(eventType, tostring(coords)))
    return id
end

function AINPC_WorldState.reportEmergency(eventType, coords, source)
    local id = AINPC_Utils.generateId('emergency')
    WorldState.activeEmergencies[id] = {
        id = id,
        type = eventType,
        coords = coords,
        time = GetGameTimer(),
        source = source,
    }

    AINPC_WorldState._addRecentEvent('emergency', eventType, coords)
    AINPC_WorldState._broadcastEvent('emergency', id, WorldState.activeEmergencies[id])
    return id
end

function AINPC_WorldState.reportPoliceActivity(coords, officers, source)
    local id = AINPC_Utils.generateId('police')
    WorldState.policeActivity[id] = {
        id = id,
        coords = coords,
        time = GetGameTimer(),
        officers = officers or 1,
        source = source,
    }

    AINPC_WorldState._addRecentEvent('police', 'activity', coords)
    return id
end

function AINPC_WorldState.reportGangActivity(gangId, coords, activity, source)
    local id = AINPC_Utils.generateId('gang')
    WorldState.gangActivity[id] = {
        id = id,
        gang = gangId,
        coords = coords,
        time = GetGameTimer(),
        activity = activity,
        source = source,
    }

    AINPC_WorldState._addRecentEvent('gang', activity, coords)
    return id
end

-- ===========================
--  QUERIES
-- ===========================

function AINPC_WorldState.getCrimesNear(coords, radius)
    local results = {}
    for _, crime in pairs(WorldState.activeCrimes) do
        if AINPC_Utils.distance(coords, crime.coords) <= radius then
            results[#results + 1] = crime
        end
    end
    return results
end

function AINPC_WorldState.getEmergenciesNear(coords, radius)
    local results = {}
    for _, emerg in pairs(WorldState.activeEmergencies) do
        if AINPC_Utils.distance(coords, emerg.coords) <= radius then
            results[#results + 1] = emerg
        end
    end
    return results
end

function AINPC_WorldState.getPoliceNear(coords, radius)
    local results = {}
    for _, police in pairs(WorldState.policeActivity) do
        if AINPC_Utils.distance(coords, police.coords) <= radius then
            results[#results + 1] = police
        end
    end
    return results
end

function AINPC_WorldState.getGangActivityNear(coords, radius)
    local results = {}
    for _, gang in pairs(WorldState.gangActivity) do
        if AINPC_Utils.distance(coords, gang.coords) <= radius then
            results[#results + 1] = gang
        end
    end
    return results
end

function AINPC_WorldState.getPlayersNear(coords, radius)
    local results = {}
    for src, playerCoords in pairs(WorldState.playerLocations) do
        if AINPC_Utils.distance(coords, playerCoords) <= radius then
            results[#results + 1] = { src = src, coords = playerCoords }
        end
    end
    return results
end

function AINPC_WorldState.getState()
    return {
        time = WorldState.time,
        weather = WorldState.weather,
        isNight = WorldState.isNight,
        playerCount = WorldState.playerCount,
        activeCrimes = AINPC_Utils.tableLength(WorldState.activeCrimes),
        activeEmergencies = AINPC_Utils.tableLength(WorldState.activeEmergencies),
        policeActivity = AINPC_Utils.tableLength(WorldState.policeActivity),
        gangActivity = AINPC_Utils.tableLength(WorldState.gangActivity),
    }
end

function AINPC_WorldState.getRecentEvents(limit)
    limit = limit or 20
    local events = {}
    local count = #WorldState.recentEvents
    local startIdx = math.max(1, count - limit + 1)
    for i = startIdx, count do
        events[#events + 1] = WorldState.recentEvents[i]
    end
    return events
end

-- ===========================
--  INTERNAL HELPERS
-- ===========================

function AINPC_WorldState._addRecentEvent(category, type, coords)
    WorldState.recentEvents[WorldState.eventIndex] = {
        category = category,
        type = type,
        coords = coords,
        time = GetGameTimer(),
    }
    WorldState.eventIndex = WorldState.eventIndex + 1

    -- Ring buffer: reset index when exceeding max
    if WorldState.eventIndex > WorldState.maxRecentEvents then
        WorldState.eventIndex = 1
    end
end

function AINPC_WorldState._broadcastEvent(category, id, data)
    -- Only broadcast to nearby players to save bandwidth
    if not data.coords then return end
    for src, playerCoords in pairs(WorldState.playerLocations) do
        if AINPC_Utils.distance(playerCoords, data.coords) < 200.0 then
            TriggerClientEvent('ai_npcs:client:worldEvent', src, category, id, data)
        end
    end
end

-- ===========================
--  CLIENT EVENT REPORTING
-- ===========================

RegisterNetEvent('ai_npcs:server:reportCrime', function(eventType, coords, severity)
    local src = source
    -- Validate the crime report
    if AINPC_Validation then
        local valid, reason = AINPC_Validation.validateCrimeReport(src, eventType, coords, severity)
        if not valid then
            AINPC_Utils.debug(('Crime report rejected: %s'):format(reason))
            return
        end
    end
    AINPC_WorldState.reportCrime(eventType, coords, severity, src)
end)

RegisterNetEvent('ai_npcs:server:reportEmergency', function(eventType, coords)
    local src = source
    -- Validate coordinates
    if AINPC_Validation and not AINPC_Validation.validCoords(coords) then
        AINPC_Utils.debug('Emergency report rejected: invalid coords')
        return
    end
    AINPC_WorldState.reportEmergency(eventType, coords, src)
end)

RegisterNetEvent('ai_npcs:server:reportPoliceActivity', function(coords, officers)
    local src = source
    -- Validate coordinates
    if AINPC_Validation and not AINPC_Validation.validCoords(coords) then
        AINPC_Utils.debug('Police activity report rejected: invalid coords')
        return
    end
    AINPC_WorldState.reportPoliceActivity(coords, officers, src)
end)

RegisterNetEvent('ai_npcs:server:reportGangActivity', function(gangId, coords, activity)
    local src = source
    AINPC_WorldState.reportGangActivity(gangId, coords, activity, src)
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('GetState', function()
    return AINPC_WorldState.getState()
end)

exports('GetCrimesNear', function(coords, radius)
    return AINPC_WorldState.getCrimesNear(coords, radius)
end)

exports('ReportCrime', function(eventType, coords, severity)
    return AINPC_WorldState.reportCrime(eventType, coords, severity)
end)

exports('ReportEmergency', function(eventType, coords)
    return AINPC_WorldState.reportEmergency(eventType, coords)
end)

_G.AINPC_WorldState = AINPC_WorldState
