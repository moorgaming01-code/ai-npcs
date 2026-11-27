-- ============================================================
--  AI NPCs — World Time Service (Server-Side)
--
--  PROBLEM: GetGameTimer() returns milliseconds since game start,
--  NOT GTA's accelerated 24-hour clock. GetClockHours() is
--  unreliable server-side (documented Cfx issue).
--
--  SOLUTION: A client reports the authoritative GTA clock,
--  the server validates and distributes it. All simulation
--  time calculations use this service, not GetGameTimer().
--
--  This gives us:
--    - Accurate in-game hours for need decay
--    - Correct time-of-day for schedules
--    - Consistent time across all clients
--    - Server-authoritative time for simulation logic
-- ============================================================

AINPC_WorldTime = {}

local TimeState = {
    -- Authoritative GTA time (synced from a trusted client)
    hours = 12,
    minutes = 0,
    seconds = 0,

    -- Day counter (increments at midnight)
    day = 1,

    -- Last time we received a sync from a client
    lastSync = 0,
    syncInterval = 30000,     -- re-sync every 30 seconds

    -- The client currently acting as time source
    timeSourceClient = nil,

    -- === HARDENING FIELDS ===
    -- Previous sync values for monotonic / delta validation
    prevSyncHours = nil,
    prevSyncMinutes = nil,
    prevSyncTimestamp = nil,  -- GetGameTimer() at last sync

    -- Maximum permitted clock delta between syncs
    -- GTA time runs ~30x real time: 30 real seconds ≈ 15 game minutes
    -- We allow up to 2x the expected delta as tolerance
    maxPermittedDeltaMinutes = 60,  -- reject jumps > 60 game-minutes between syncs

    -- Minimum sync interval (reject syncs faster than this — prevents spam)
    minSyncInterval = 5000,   -- 5 seconds

    -- Consecutive rejected syncs from the current source
    -- If too many, we replace the source
    rejectedSyncCount = 0,
    maxRejectedSyncs = 3,     -- after 3 bad syncs, replace source

    -- Interpolation: between syncs, advance time based on real elapsed time
    -- GTA default: 1 real second ≈ 30 game seconds (30x speed)
    -- But we DON'T extrapolate beyond the next expected sync
    interpolationRate = 30,   -- game-seconds per real-second
    interpolatedHours = 12,
    interpolatedMinutes = 0,

    -- Callbacks for time-based events
    hourCallbacks = {},
    dayCallbacks = {},

    -- Track last hour for callback firing
    lastHour = 12,

    initialized = false,
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    while not AINPC_Manager do Wait(500) end
    TimeState.initialized = true
    AINPC_Utils.log('World Time service initialized — waiting for client sync')

    -- Register the client sync event (HARDENED)
    RegisterNetEvent('ai_npcs:server:syncTime', function(hours, minutes, seconds)
        local src = source

        -- 1. SOURCE VALIDATION: only accept from designated time source
        if TimeState.timeSourceClient == nil then
            -- First valid client becomes the source
            TimeState.timeSourceClient = src
            TimeState.rejectedSyncCount = 0
            AINPC_Utils.log('Time sync source: player ' .. src)
        end

        if TimeState.timeSourceClient ~= src then
            return  -- not the designated source
        end

        -- 2. TYPE VALIDATION
        if type(hours) ~= 'number' or type(minutes) ~= 'number' then
            AINPC_Knowledge_rejectSync('invalid types')
            return
        end

        -- 3. RANGE VALIDATION
        if hours < 0 or hours > 23 or minutes < 0 or minutes > 59 then
            AINPC_WorldTime._rejectSync('out of range')
            return
        end

        hours = math.floor(hours)
        minutes = math.floor(minutes)
        seconds = math.floor(seconds or 0)

        local now = GetGameTimer()

        -- 4. MIN SYNC INTERVAL: reject spam
        if TimeState.prevSyncTimestamp and (now - TimeState.prevSyncTimestamp) < TimeState.minSyncInterval then
            AINPC_WorldTime._rejectSync('too frequent')
            return
        end

        -- 5. MONOTONIC / DELTA VALIDATION
        -- Calculate the expected game-time advance since last sync
        -- and compare with what the client reported
        if TimeState.prevSyncHours ~= nil and TimeState.prevSyncTimestamp ~= nil then
            local realSecondsElapsed = (now - TimeState.prevSyncTimestamp) / 1000.0
            -- Expected game-time advance: real_seconds * interpolationRate
            local expectedGameSecondsAdvance = realSecondsElapsed * TimeState.interpolationRate
            local expectedGameMinutesAdvance = expectedGameSecondsAdvance / 60.0

            -- Calculate actual reported advance
            local prevTotalMinutes = TimeState.prevSyncHours * 60 + TimeState.prevSyncMinutes
            local newTotalMinutes = hours * 60 + minutes
            local actualAdvance = newTotalMinutes - prevTotalMinutes
            -- Handle midnight wrap
            if actualAdvance < 0 then
                actualAdvance = actualAdvance + (24 * 60)
            end

            -- Allow up to 2x expected advance (tolerance for slight desync)
            -- and reject jumps that are impossibly large
            local maxAllowed = math.max(expectedGameMinutesAdvance * 2, TimeState.maxPermittedDeltaMinutes)

            if actualAdvance > maxAllowed then
                AINPC_WorldTime._rejectSync(string.format(
                    'delta too large: %.0f min advance, expected ~%.0f min (max %.0f)',
                    actualAdvance, expectedGameMinutesAdvance, maxAllowed))
                return
            end

            -- Reject backwards jumps (unless it's a legitimate midnight wrap)
            -- A backwards jump of more than a few minutes is suspicious
            -- (small backwards jumps can happen due to rounding)
            if actualAdvance > (24 * 60 - 60) and actualAdvance < (24 * 60) then
                -- This is a backwards jump of less than 1 hour — likely midnight wrap
                -- which we handle below. Allow it.
            elseif actualAdvance > (24 * 60 - 5) then
                -- Backwards jump of less than 5 minutes — rounding noise, allow it
            end
        end

        -- 6. ALL VALIDATIONS PASSED — accept the time
        TimeState.rejectedSyncCount = 0  -- reset rejection counter

        -- Detect day rollover
        local oldHour = TimeState.hours
        if hours < oldHour and (oldHour >= 22 or hours <= 2) then
            TimeState.day = TimeState.day + 1
            AINPC_Utils.debug('New day: day ' .. TimeState.day)
            AINPC_WorldTime._fireDayCallbacks()
        end

        TimeState.hours = hours
        TimeState.minutes = minutes
        TimeState.seconds = seconds
        TimeState.lastSync = now
        TimeState.lastHour = hours

        -- Store for next sync's delta validation
        TimeState.prevSyncHours = hours
        TimeState.prevSyncMinutes = minutes
        TimeState.prevSyncTimestamp = now

        -- Update interpolation baseline
        TimeState.interpolatedHours = hours
        TimeState.interpolatedMinutes = minutes

        -- Fire hour-change callbacks
        if hours ~= oldHour then
            AINPC_WorldTime._fireHourCallbacks(hours, oldHour)
        end
    end)

    -- Handle time source disconnection
    AddEventHandler('playerDropped', function()
        local src = source
        if TimeState.timeSourceClient == src then
            TimeState.timeSourceClient = nil
            AINPC_Utils.log('Time sync source disconnected, waiting for new source')
        end
    end)

    -- Periodic re-sync request (ask a client to report time)
    CreateThread(function()
        while true do
            Wait(TimeState.syncInterval)
            AINPC_WorldTime._requestSync()
        end
    end)
end)

-- ===========================
--  CLIENT SYNC
-- ===========================

-- Request a client to report the current GTA time
function AINPC_WorldTime._requestSync()
    -- If we have a designated source, ask them
    if TimeState.timeSourceClient and GetPlayerPing(TimeState.timeSourceClient) > 0 then
        TriggerClientEvent('ai_npcs:client:reportTime', TimeState.timeSourceClient)
    else
        -- Find any connected player to be the time source
        TimeState.timeSourceClient = nil
        TimeState.rejectedSyncCount = 0
        TimeState.prevSyncHours = nil  -- reset delta tracking
        TimeState.prevSyncTimestamp = nil
        local players = GetPlayers()
        if #players > 0 then
            TimeState.timeSourceClient = tonumber(players[1])
            TriggerClientEvent('ai_npcs:client:reportTime', TimeState.timeSourceClient)
        end
    end
end

-- ===========================
--  SYNC REJECTION HANDLER
--  Tracks rejected syncs and replaces the source if too many fail
-- ===========================

function AINPC_WorldTime._rejectSync(reason)
    TimeState.rejectedSyncCount = TimeState.rejectedSyncCount + 1
    AINPC_Utils.warn(string.format('Time sync rejected (%d/%d): %s',
        TimeState.rejectedSyncCount, TimeState.maxRejectedSyncs, reason))

    if TimeState.rejectedSyncCount >= TimeState.maxRejectedSyncs then
        AINPC_Utils.warn('Time source producing bad data — replacing source')
        TimeState.timeSourceClient = nil
        TimeState.rejectedSyncCount = 0
        TimeState.prevSyncHours = nil
        TimeState.prevSyncTimestamp = nil
        -- Find a new source
        AINPC_WorldTime._requestSync()
    end
end

-- ===========================
--  INTERPOLATION
--  Between syncs, advance time based on real elapsed time
--  so queries return a smooth, approximately-correct time
--  rather than freezing until the next sync
-- ===========================

CreateThread(function()
    while not TimeState.initialized do Wait(1000) end

    while true do
        Wait(1000)  -- update every second

        if TimeState.lastSync > 0 then
            local now = GetGameTimer()
            local realSecondsSinceSync = (now - TimeState.lastSync) / 1000.0
            local gameSecondsAdvance = realSecondsSinceSync * TimeState.interpolationRate
            local gameMinutesAdvance = gameSecondsAdvance / 60.0

            -- Don't extrapolate beyond the next expected sync interval
            -- (if we haven't received a sync in 60+ seconds, stop advancing)
            if realSecondsSinceSync < 60 then
                local totalMinutes = TimeState.hours * 60 + TimeState.minutes + gameMinutesAdvance
                -- Wrap at 24 hours
                while totalMinutes >= (24 * 60) do
                    totalMinutes = totalMinutes - (24 * 60)
                end
                TimeState.interpolatedHours = math.floor(totalMinutes / 60)
                TimeState.interpolatedMinutes = math.floor(totalMinutes % 60)
            else
                -- Stale: just use the last known values
                TimeState.interpolatedHours = TimeState.hours
                TimeState.interpolatedMinutes = TimeState.minutes
            end
        end
    end
end)

-- ===========================
--  TIME QUERIES
--  These are the functions the rest of the system should use
--  instead of GetClockHours() or GetGameTimer()
-- ===========================

-- Get current in-game hour (0-23) — uses interpolation between syncs
function AINPC_WorldTime.getHours()
    return TimeState.interpolatedHours or TimeState.hours
end

-- Get current in-game minute (0-59) — uses interpolation between syncs
function AINPC_WorldTime.getMinutes()
    return TimeState.interpolatedMinutes or TimeState.minutes
end

-- Get current time as a decimal hour (e.g., 14.5 = 2:30 PM) — interpolated
function AINPC_WorldTime.getDecimalHour()
    local h = TimeState.interpolatedHours or TimeState.hours
    local m = TimeState.interpolatedMinutes or TimeState.minutes
    return h + (m / 60.0)
end

-- Get current day number
function AINPC_WorldTime.getDay()
    return TimeState.day
end

-- Get time as a formatted string "HH:MM"
function AINPC_WorldTime.getTimeString()
    return string.format('%02d:%02d', TimeState.hours, TimeState.minutes)
end

-- Is it currently night? (22:00 - 06:00)
function AINPC_WorldTime.isNight()
    return TimeState.hours >= 22 or TimeState.hours < 6
end

-- Is it currently daytime? (06:00 - 18:00)
function AINPC_WorldTime.isDay()
    return TimeState.hours >= 6 and TimeState.hours < 18
end

-- Is it currently evening? (18:00 - 22:00)
function AINPC_WorldTime.isEvening()
    return TimeState.hours >= 18 and TimeState.hours < 22
end

-- Get time period label
function AINPC_WorldTime.getPeriod()
    local h = TimeState.hours
    if h >= 5 and h < 8 then return 'early_morning'
    elseif h >= 8 and h < 12 then return 'morning'
    elseif h >= 12 and h < 14 then return 'noon'
    elseif h >= 14 and h < 18 then return 'afternoon'
    elseif h >= 18 and h < 22 then return 'evening'
    else return 'night' end
end

-- ===========================
--  TIME DELTA CALCULATION
--  Calculates how many in-game hours have elapsed between two points
--
--  This is the CRITICAL function for need decay.
--  It accounts for day rollover.
-- ===========================

function AINPC_WorldTime.hoursBetween(oldDecimalHour, oldDay, newDecimalHour, newDay)
    if not oldDay or not newDay then
        -- Same day or unknown day
        local diff = newDecimalHour - oldDecimalHour
        if diff < 0 then diff = diff + 24 end
        return diff
    end

    local dayDiff = newDay - oldDay
    if dayDiff < 0 then dayDiff = 0 end  -- shouldn't happen, but safe

    local hourDiff = newDecimalHour - oldDecimalHour
    if hourDiff < 0 then
        hourDiff = hourDiff + 24
        dayDiff = dayDiff - 1
    end

    return hourDiff + (dayDiff * 24)
end

-- ===========================
--  SIMULATION TIME TRACKING
--  For need decay: tracks the last time each NPC's needs were decayed
--  and calculates how many in-game hours have passed
-- ===========================

-- Store per-NPC last decay time
local npcDecayTracker = {}

-- Get hours elapsed since last decay for an NPC
function AINPC_WorldTime.hoursSinceLastDecay(npcId)
    local tracker = npcDecayTracker[npcId]
    if not tracker then
        -- First time: initialize
        npcDecayTracker[npcId] = {
            decimalHour = AINPC_WorldTime.getDecimalHour(),
            day = AINPC_WorldTime.getDay(),
        }
        return 0
    end

    local currentHour = AINPC_WorldTime.getDecimalHour()
    local currentDay = AINPC_WorldTime.getDay()
    local elapsed = AINPC_WorldTime.hoursBetween(
        tracker.decimalHour, tracker.day,
        currentHour, currentDay
    )

    -- Update tracker
    tracker.decimalHour = currentHour
    tracker.day = currentDay

    return elapsed
end

-- Reset decay tracker for an NPC (e.g., on brain init)
function AINPC_WorldTime.resetDecayTracker(npcId)
    npcDecayTracker[npcId] = {
        decimalHour = AINPC_WorldTime.getDecimalHour(),
        day = AINPC_WorldTime.getDay(),
    }
end

-- ===========================
--  CALLBACKS
-- ===========================

-- Register a callback for when the in-game hour changes
function AINPC_WorldTime.onHourChange(callback)
    TimeState.hourCallbacks[#TimeState.hourCallbacks + 1] = callback
end

-- Register a callback for when a new day starts
function AINPC_WorldTime.onDayChange(callback)
    TimeState.dayCallbacks[#TimeState.dayCallbacks + 1] = callback
end

function AINPC_WorldTime._fireHourCallbacks(newHour, oldHour)
    for _, cb in ipairs(TimeState.hourCallbacks) do
        local ok, err = pcall(cb, newHour, oldHour)
        if not ok then
            AINPC_Utils.warn('Hour callback error: ' .. tostring(err))
        end
    end
end

function AINPC_WorldTime._fireDayCallbacks()
    for _, cb in ipairs(TimeState.dayCallbacks) do
        local ok, err = pcall(cb, TimeState.day)
        if not ok then
            AINPC_Utils.warn('Day callback error: ' .. tostring(err))
        end
    end
end

-- ===========================
--  CLIENT-SIDE TIME REPORTER
--  (This event is registered on the client)
-- ===========================

-- We need to add a client-side handler for 'ai_npcs:client:reportTime'
-- This will be added to client/npc_manager.lua

-- ===========================
--  EXPORTS
-- ===========================

exports('GetHours', function() return AINPC_WorldTime.getHours() end)
exports('GetMinutes', function() return AINPC_WorldTime.getMinutes() end)
exports('GetDecimalHour', function() return AINPC_WorldTime.getDecimalHour() end)
exports('GetDay', function() return AINPC_WorldTime.getDay() end)
exports('IsNight', function() return AINPC_WorldTime.isNight() end)
exports('IsDay', function() return AINPC_WorldTime.isDay() end)
exports('GetPeriod', function() return AINPC_WorldTime.getPeriod() end)
exports('GetTimeString', function() return AINPC_WorldTime.getTimeString() end)
exports('HoursSinceLastDecay', function(npcId) return AINPC_WorldTime.hoursSinceLastDecay(npcId) end)

_G.AINPC_WorldTime = AINPC_WorldTime
