-- ============================================================
--  AI NPCs — Population Manager (Client)
--  Discovers ambient GTA V pedestrians and registers them
--  with the AI system without spawning new peds.
--
--  This is the bridge between GTA's native population and
--  the AI Brain system. It:
--    1. Scans for nearby ambient peds at configurable intervals
--    2. Deduplicates (never registers the same ped twice)
--    3. Sends ped info (model, coords, heading) to the server
--    4. The server generates identity + personality
--    5. The server sends back the full NPC data
--    6. The client links the NPC to the ped entity
--
--  CRITICAL: This does NOT spawn peds. It only discovers
--  EXISTING ambient peds and makes them AI-aware.
-- ============================================================

AINPC_Population = {}

local PopState = {
    -- [pedHandle] = npcId  — tracks which peds are already registered
    registeredPeds = {},

    -- [pedHandle] = { startTime, coords } — peds being considered for promotion
    pendingPeds = {},
    -- [requestNpcId] = ped handle; exact response correlation avoids
    -- assigning a server identity to the wrong nearby pedestrian.
    registrationRequests = {},

    -- Stats for /ai population command
    stats = {
        ambientScanned = 0,
        registered = 0,
        deduped = 0,
        lostPeds = 0,
        lastScanTime = 0,
        scanDuration = 0,
    },

    -- Config (loaded from AINPC_Config)
    scanInterval = 2000,       -- ms between scans
    promotionTime = 3000,      -- ms a ped must be near player before promotion
    maxRegistrationPerScan = 5, -- don't register too many at once
    scanRadius = 60.0,          -- only scan peds within this radius
    maxTrackedPeds = 100,       -- max peds in pending list
    pendingRegistrationTimeout = 15000, -- retry if server never acknowledges
    skipMissionEntities = true, -- protect scripted/story/resource peds
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    -- Load config overrides
    if AINPC_Config.population then
        PopState.scanInterval = AINPC_Config.population.scanInterval or PopState.scanInterval
        PopState.promotionTime = AINPC_Config.population.promotionTime or PopState.promotionTime
        PopState.maxRegistrationPerScan = AINPC_Config.population.maxRegistrationPerScan or PopState.maxRegistrationPerScan
        PopState.scanRadius = AINPC_Config.population.scanRadius or PopState.scanRadius
        PopState.maxTrackedPeds = AINPC_Config.population.maxTrackedPeds or PopState.maxTrackedPeds
        PopState.skipMissionEntities = AINPC_Config.population.skipMissionEntities ~= false
        PopState.pendingRegistrationTimeout = AINPC_Config.population.pendingRegistrationTimeout or PopState.pendingRegistrationTimeout
    end

    -- Main discovery loop
    CreateThread(function()
        while true do
            Wait(PopState.scanInterval)
            AINPC_Population.scan()
        end
    end)

    -- Promotion loop (runs more frequently to check timers)
    CreateThread(function()
        while true do
            Wait(500)
            AINPC_Population.checkPromotions()
        end
    end)

    -- Cleanup loop (removes lost peds)
    CreateThread(function()
        while true do
            Wait(10000)  -- every 10 seconds
            AINPC_Population.cleanup()
        end
    end)

    AINPC_Utils.log('Population Manager initialized (scan: ' .. PopState.scanInterval .. 'ms, radius: ' .. PopState.scanRadius .. 'm)')
end)

-- ===========================
--  SCAN — Discover ambient peds near the player
-- ===========================

function AINPC_Population.scan()
    local scanStart = GetGameTimer()

    local playerPed = PlayerPedId()
    local playerCoords = GetEntityCoords(playerPed)
    local radius = PopState.scanRadius

    -- Get all peds (we filter by distance after)
    local peds = GetGamePool('CPed')
    local nearbyCount = 0
    local registeredThisScan = 0

    PopState.stats.ambientScanned = 0

    for _, ped in ipairs(peds) do
        -- Skip if too many already
        if registeredThisScan >= PopState.maxRegistrationPerScan then break end

        -- Skip player ped
        if ped == playerPed then goto continue end

        -- Only manage living human ambient pedestrians. Never take over
        -- players, animals, or mission/script-owned characters.
        if not DoesEntityExist(ped) then goto continue end
        if IsPedAPlayer(ped) then goto continue end
        if not IsPedHuman(ped) then goto continue end
        if IsEntityDead(ped) then goto continue end
        if PopState.skipMissionEntities and IsEntityAMissionEntity(ped) then goto continue end

        -- For networked peds, only the owning client should register/control it.
        if NetworkGetEntityIsNetworked(ped) then
            local owner = NetworkGetEntityOwner(ped)
            if owner ~= GetPlayerServerId(PlayerId()) then goto continue end
        end

        -- Skip peds in vehicles (they're driving — don't AI-manage them yet)
        -- unless they're parked
        if IsPedInAnyVehicle(ped, false) then
            local vehicle = GetVehiclePedIsIn(ped, false)
            if vehicle and GetEntitySpeed(vehicle) > 5.0 then
                goto continue
            end
        end

        local pedCoords = GetEntityCoords(ped)
        local dist = #(playerCoords - pedCoords)

        -- Skip peds outside scan radius
        if dist > radius then goto continue end

        PopState.stats.ambientScanned = PopState.stats.ambientScanned + 1

        -- Check if already registered
        if PopState.registeredPeds[ped] ~= nil then
            PopState.stats.deduped = PopState.stats.deduped + 1
            goto continue  -- registered OR awaiting server acknowledgement
        end

        -- Check if already in AINPC_ClientNPCs (from server sync)
        if AINPC_ClientNPCs then
            local alreadyTracked = false
            for _, npc in pairs(AINPC_ClientNPCs.npcs) do
                if npc.handle == ped then
                    alreadyTracked = true
                    PopState.registeredPeds[ped] = npc.id
                    break
                end
            end
            if alreadyTracked then goto continue end
        end

        -- Add to pending list (if not already there and not at capacity)
        if not PopState.pendingPeds[ped] then
            local pendingCount = 0
            for _ in pairs(PopState.pendingPeds) do pendingCount = pendingCount + 1 end
            if pendingCount < PopState.maxTrackedPeds then
                PopState.pendingPeds[ped] = {
                    startTime = GetGameTimer(),
                    coords = pedCoords,
                    model = GetEntityModel(ped),
                    heading = GetEntityHeading(ped),
                }
                nearbyCount = nearbyCount + 1
            end
        else
            -- Update coords for existing pending ped
            PopState.pendingPeds[ped].coords = pedCoords
            PopState.pendingPeds[ped].model = GetEntityModel(ped)
            PopState.pendingPeds[ped].heading = GetEntityHeading(ped)
        end

        ::continue::
    end

    PopState.stats.lastScanTime = GetGameTimer()
    PopState.stats.scanDuration = PopState.stats.lastScanTime - scanStart
end

-- ===========================
--  CHECK PROMOTIONS — Promote peds that have been near the player long enough
-- ===========================

function AINPC_Population.checkPromotions()
    local now = GetGameTimer()
    local promoted = 0

    for ped, info in pairs(PopState.pendingPeds) do
        if promoted >= PopState.maxRegistrationPerScan then break end

        -- Check if ped still exists
        if not DoesEntityExist(ped) then
            PopState.pendingPeds[ped] = nil
            PopState.stats.lostPeds = PopState.stats.lostPeds + 1
            goto continue
        end

        -- Check if ped has been near long enough
        local timeNear = now - info.startTime
        if timeNear >= PopState.promotionTime then
            -- Promote this ped!
            AINPC_Population.registerPed(ped, info)
            PopState.pendingPeds[ped] = nil
            promoted = promoted + 1
        end

        ::continue::
    end
end

-- ===========================
--  REGISTER PED — Send ped data to server for AI registration
-- ===========================

function AINPC_Population.registerPed(ped, info)
    -- Double-check the ped still exists
    if not DoesEntityExist(ped) then return end

    local pedCoords = GetEntityCoords(ped)
    local pedModel = GetEntityModel(ped)
    local pedHeading = GetEntityHeading(ped)

    -- Determine gender from model
    local gender = 'male'
    if AINPC_PedModels then
        gender = AINPC_PedModels.getGenderForModel(pedModel)
    end

    -- Determine personality type from model
    local personalityType = 'friendly_civilian'
    if AINPC_PedModels then
        local pType = AINPC_PedModels.getPersonalityForModel(pedModel)
        if pType then personalityType = pType end
    end

    -- Generate a stable ID based on ped handle + model + coords (deterministic)
    -- This helps prevent re-registration of the same ped
    local npcId = AINPC_Utils.generateNPCId()

    -- Send to server with full ped info
    TriggerServerEvent('ai_npcs:server:registerNPC', {
        id = npcId,
        tier = 1,
        personalityType = personalityType,
        coords = { x = pedCoords.x, y = pedCoords.y, z = pedCoords.z },
        modelHash = pedModel,
        heading = pedHeading,
        gender = gender,
    })

    -- Mark as pending registration. The server can reject/ignore a request;
    -- npcRegistered will turn this into a confirmed registration.
    PopState.registeredPeds[ped] = 'pending:' .. npcId
    PopState.registrationRequests[npcId] = { ped = ped, startedAt = GetGameTimer() }

    -- Also add to client NPC table immediately with placeholder
    -- The server will send back the full identity via npcRegistered
    if AINPC_ClientNPCs then
        -- Determine faction from personality type (will be confirmed when server responds)
        local faction = 'civilian'
        if personalityType == 'police_officer' or personalityType == 'corrupt_officer' then
            faction = 'police'
        elseif personalityType == 'gang_member' then
            faction = 'gang'
        elseif personalityType == 'criminal' then
            faction = 'criminal'
        end

        AINPC_ClientNPCs.npcs[npcId] = {
            id = npcId,
            handle = ped,
            tier = 1,
            personalityType = personalityType,
            faction = faction,
            identity = nil,  -- WILL BE FILLED when server responds
            state = { action = 'idle', emotion = 'neutral' },
            coords = { x = pedCoords.x, y = pedCoords.y, z = pedCoords.z },
            lastSeen = GetGameTimer(),
            isOwner = true,
            modelHash = pedModel,
            pendingIdentity = true,  -- flag: waiting for server identity
        }
    end

    PopState.stats.registered = PopState.stats.registered + 1

    AINPC_Utils.debug(('Population: registered ped %d as NPC %s (%s, %s)'):format(
        ped, npcId:sub(1, 16), personalityType, gender))
end

-- ===========================
--  CLEANUP — Remove tracking for lost peds
-- ===========================

function AINPC_Population.cleanup()
    -- Clean pending peds
    for ped, _ in pairs(PopState.pendingPeds) do
        if not DoesEntityExist(ped) then
            PopState.pendingPeds[ped] = nil
            PopState.stats.lostPeds = PopState.stats.lostPeds + 1
        end
    end

    -- Clean registered peds and recover requests that were never acknowledged.
    local now = GetGameTimer()
    for ped, npcId in pairs(PopState.registeredPeds) do
        if not DoesEntityExist(ped) then
            PopState.registeredPeds[ped] = nil
            if type(npcId) == 'string' and not npcId:find('^pending:') then
                TriggerServerEvent('ai_npcs:server:pedDespawned', npcId)
            elseif type(npcId) == 'string' then
                PopState.registrationRequests[npcId:gsub('^pending:', '')] = nil
            end
        elseif type(npcId) == 'string' and npcId:find('^pending:') then
            local requestId = npcId:gsub('^pending:', '')
            local request = PopState.registrationRequests[requestId]
            if request and now - request.startedAt > PopState.pendingRegistrationTimeout then
                PopState.registeredPeds[ped] = nil
                PopState.registrationRequests[requestId] = nil
                AINPC_Utils.warn(('Population: registration timed out for ped %d; it will be retried'):format(ped))
            end
        end
    end
end

-- ===========================
--  GETTERS
-- ===========================

function AINPC_Population.getStats()
    local tierCounts = { 0, 0, 0, 0, 0 }
    local brainActive = 0
    if AINPC_ClientNPCs then
        for _, npc in pairs(AINPC_ClientNPCs.npcs) do
            local tier = npc.tier or 0
            if tier >= 0 and tier <= 4 then
                tierCounts[tier + 1] = tierCounts[tier + 1] + 1
            end
            if tier >= 2 then
                brainActive = brainActive + 1
            end
        end
    end

    return {
        ambientScanned = PopState.stats.ambientScanned,
        registered = PopState.stats.registered,
        deduped = PopState.stats.deduped,
        lostPeds = PopState.stats.lostPeds,
        scanDuration = PopState.stats.scanDuration,
        scanInterval = PopState.scanInterval,
        pendingCount = (function()
            local c = 0
            for _ in pairs(PopState.pendingPeds) do c = c + 1 end
            return c
        end)(),
        trackedCount = (function()
            local c = 0
            for _ in pairs(PopState.registeredPeds) do c = c + 1 end
            return c
        end)(),
        tierCounts = tierCounts,
        brainActive = brainActive,
    }
end

-- Check if a ped is already registered
function AINPC_Population.isRegistered(ped)
    return PopState.registeredPeds[ped] ~= nil
end

-- Get the NPC ID for a ped
function AINPC_Population.getNPCIdForPed(ped)
    local value = PopState.registeredPeds[ped]
    if type(value) == 'string' and value:find('^pending:') then return nil end
    return value
end


RegisterNetEvent('ai_npcs:client:npcRegistered', function(npcId, npc)
    if not npcId or not npc then return end
    local request = PopState.registrationRequests[npcId]
    if not request then return end

    local ped = request.ped
    PopState.registrationRequests[npcId] = nil
    if DoesEntityExist(ped) then
        PopState.registeredPeds[ped] = npcId
    else
        -- The entity streamed out before the acknowledgement arrived.
        TriggerServerEvent('ai_npcs:server:pedDespawned', npcId)
    end
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('GetPopulationStats', function()
    return AINPC_Population.getStats()
end)

exports('IsPedRegistered', function(ped)
    return AINPC_Population.isRegistered(ped)
end)

exports('GetNPCIdForPed', function(ped)
    return AINPC_Population.getNPCIdForPed(ped)
end)

_G.AINPC_Population = AINPC_Population
