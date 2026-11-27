-- ============================================================
--  AI NPCs — Client NPC Manager
--  Manages NPC entities on the client, tier promotion,
--  and synchronization with the server
-- ============================================================

local ClientNPCs = {
    npcs = {},                -- [npcId] = { handle, tier, identity, state, coords, lastSeen }
    nearbyPeds = {},          -- peds near the player that could be promoted
    promotionTimers = {},     -- [pedHandle] = { startTime, time }
    syncCooldown = nil,
    scanCooldown = nil,
    debugViz = false,
}

-- Forward declarations
local ClientManager
local scanNearbyPeds
local promoteNearbyPeds
local updateNPCVisuals

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    ClientNPCs.syncCooldown = AINPC_Utils.createCooldown()
    ClientNPCs.scanCooldown = AINPC_Utils.createCooldown()

    -- Request initial NPC sync from server
    TriggerServerEvent('ai_npcs:server:requestSync')

    -- Main update loop
    -- The Population Manager handles ambient ped discovery and registration.
    -- This loop handles promotion checks for existing NPCs.
    CreateThread(function()
        while true do
            Wait(2000)  -- check every 2 seconds
            promoteNearbyPeds()
        end
    end)

    -- Sync loop
    CreateThread(function()
        while true do
            Wait(AINPC_Config.multiplayer.syncInterval)
            ClientManager.syncWithServer()
        end
    end)

    -- Debug visualization loop — MUST run every frame for 3D text to stay visible
    if AINPC_Config.debugViz.enabled then
        ClientNPCs.debugViz = true
        CreateThread(function()
            while true do
                Wait(0)  -- every frame — 3D text only persists for 1 frame
                updateNPCVisuals()
            end
        end)
    end

    AINPC_Utils.log('Client NPC Manager initialized')
end)

-- ===========================
--  SCAN NEARBY PEDS
--  DEPRECATED: The Population Manager (client/population_manager.lua)
--  now handles ambient ped discovery and registration.
--  This function is kept for backward compatibility but does nothing.
-- ===========================

scanNearbyPeds = function()
    -- No-op: Population Manager handles this now
end

-- ===========================
--  PROMOTE NEARBY PEDS
--  Checks if any Tier 1 NPCs should be promoted to Tier 2
--  (e.g., player is very close or interacting)
--  Ambient ped discovery is handled by the Population Manager.
-- ===========================

promoteNearbyPeds = function()
    local now = GetGameTimer()
    local playerPed = PlayerPedId()
    local playerCoords = GetEntityCoords(playerPed)

    -- Check existing Tier 1 NPCs for promotion to Tier 2
    -- Tier 2 is triggered by player proximity + interaction
    for npcId, npc in pairs(ClientNPCs.npcs) do
        if npc.tier == 1 and npc.handle and DoesEntityExist(npc.handle) then
            local npcCoords = GetEntityCoords(npc.handle)
            local dist = #(playerCoords - npcCoords)

            -- If player is very close (within interaction range), promote to Tier 2
            if dist < 5.0 and not npc.pendingIdentity then
                -- Only promote if identity has been received from server
                if npc.identity and npc.identity.name then
                    TriggerServerEvent('ai_npcs:server:promoteNPC', npcId, 2)
                    npc.tier = 2  -- optimistic local update

                    AINPC_Utils.debug(('NPC %s promoted to Tier 2 (player proximity)'):format(
                        npcId:sub(1, 16)))
                end
            end
        end
    end

    -- Clean up old promotion timers (legacy)
    for ped, _ in pairs(ClientNPCs.promotionTimers) do
        if not DoesEntityExist(ped) then
            ClientNPCs.promotionTimers[ped] = nil
        end
    end
end

-- ===========================
--  CLIENT MANAGER
-- ===========================

ClientManager = {}

-- Guess personality type from ped model
-- Uses the new AINPC_PedModels system for comprehensive model mapping
ClientManager.guessPersonality = function(ped, model)
    -- Use the new PedModels system first
    if AINPC_PedModels then
        local pType = AINPC_PedModels.getPersonalityForModel(model)
        if pType then return pType end
    end

    -- Fallback: weighted random civilian type
    -- friendly_civilian is weighted higher to match GTA's mostly-neutral population
    local civilianTypes = {
        'friendly_civilian', 'friendly_civilian', 'friendly_civilian',
        'nervous_civilian', 'nervous_civilian',
        'aggressive_civilian',
    }
    return civilianTypes[math.random(1, #civilianTypes)]
end

-- Sync with server
ClientManager.syncWithServer = function()
    if ClientNPCs.syncCooldown:isOnCooldown('sync') then return end
    ClientNPCs.syncCooldown:set('sync', AINPC_Config.multiplayer.syncInterval)

    -- Send perception updates for NPCs we own
    local updates = {}
    for npcId, npc in pairs(ClientNPCs.npcs) do
        if DoesEntityExist(npc.handle) then
            local coords = GetEntityCoords(npc.handle)
            -- Convert vector3 to plain table for network serialization
            updates[npcId] = {
                npcCoords = { x = coords.x, y = coords.y, z = coords.z },
                action = npc.state.action,
                emotion = npc.state.emotion,
            }
            npc.coords = { x = coords.x, y = coords.y, z = coords.z }
            npc.lastSeen = GetGameTimer()
        else
            -- Ped no longer exists, mark for removal
            updates[npcId] = { removed = true }
        end
    end

    -- Send batched updates
    TriggerServerEvent('ai_npcs:server:perceptionBatchUpdate', updates)
end

-- Get NPC by entity handle
ClientManager.getNPCByHandle = function(ped)
    for _, npc in pairs(ClientNPCs.npcs) do
        if npc.handle == ped then
            return npc
        end
    end
    return nil
end

-- Get NPC by ID
ClientManager.getNPC = function(npcId)
    return ClientNPCs.npcs[npcId]
end

-- Get all managed NPCs
ClientManager.getAllNPCs = function()
    return ClientNPCs.npcs
end

-- ===========================
--  SERVER EVENT HANDLERS
-- ===========================

-- Receive NPC sync from server
RegisterNetEvent('ai_npcs:client:syncNPCs', function(npcs)
    for _, data in ipairs(npcs) do
        if ClientNPCs.npcs[data.id] then
            -- UPDATE existing entry (don't overwrite handle if we own it)
            local existing = ClientNPCs.npcs[data.id]
            existing.tier = data.tier or existing.tier
            existing.identity = data.identity or existing.identity
            existing.faction = data.faction or existing.faction or 'civilian'
            existing.state = data.state or existing.state
            existing.coords = data.coords or existing.coords
            existing.pendingIdentity = false
        else
            -- New NPC from server (not owned by this client)
            ClientNPCs.npcs[data.id] = {
                id = data.id,
                handle = nil,  -- will be matched when ped is found
                tier = data.tier,
                personalityType = data.personalityType,
                faction = data.faction or 'civilian',
                identity = data.identity,
                state = data.state,
                coords = data.coords,
                lastSeen = GetGameTimer(),
                isOwner = false,
                pendingIdentity = false,
            }
        end
    end
end)

-- NPC registered (received from server — this client may or may not own it)
-- CRITICAL: This must UPDATE existing entries, not skip them.
-- The client creates a placeholder entry with identity=nil when it registers a ped.
-- The server then generates the identity and sends it back here.
-- If we skip the update, the identity is never applied (root cause of Name: ?).
RegisterNetEvent('ai_npcs:client:npcRegistered', function(npcId, npc)
    if not npc then return end

    if ClientNPCs.npcs[npcId] then
        -- UPDATE the existing entry with the server-generated identity
        -- This is the critical fix: the client created a placeholder with identity=nil,
        -- and now the server is sending back the full NPC data with identity.
        local existing = ClientNPCs.npcs[npcId]
        existing.identity = npc.identity or existing.identity
        existing.tier = npc.tier or existing.tier
        existing.personalityType = npc.personalityType or existing.personalityType
        existing.faction = npc.faction or (npc.identity and npc.identity.faction) or existing.faction
        existing.state = npc.state or existing.state
        existing.coords = npc.coords or existing.coords
        existing.pendingIdentity = false  -- identity has arrived

        AINPC_Utils.debug(('NPC %s identity received: %s (%s)'):format(
            npcId:sub(1, 16),
            (npc.identity and npc.identity.name) or '?',
            (npc.identity and npc.identity.occupation) or '?'))
    else
        -- New NPC from server that this client didn't register
        ClientNPCs.npcs[npcId] = {
            id = npcId,
            handle = nil,
            tier = npc.tier,
            personalityType = npc.personalityType,
            faction = npc.faction or (npc.identity and npc.identity.faction) or 'civilian',
            identity = npc.identity,
            state = npc.state,
            coords = npc.coords,
            lastSeen = GetGameTimer(),
            isOwner = false,
            pendingIdentity = false,
        }
    end
end)

-- NPC tier changed
RegisterNetEvent('ai_npcs:client:npcTierChanged', function(npcId, newTier, oldTier)
    local npc = ClientNPCs.npcs[npcId]
    if npc then
        npc.tier = newTier
        AINPC_Utils.debug(('NPC %s tier changed: %s → %s'):format(npcId, oldTier, newTier))
    end
end)

-- NPC removed
RegisterNetEvent('ai_npcs:client:npcRemoved', function(npcId)
    ClientNPCs.npcs[npcId] = nil
end)

-- AI decision result
RegisterNetEvent('ai_npcs:client:decisionResult', function(npcId, decision, err)
    local npc = ClientNPCs.npcs[npcId]
    if not npc then return end

    if err then
        AINPC_Utils.debug(('Decision error for %s: %s'):format(npcId, err))
        return
    end

    if decision then
        npc.state.action = decision.intent or 'idle'
        npc.state.emotion = decision.emotion or npc.state.emotion
        npc.state.lastDecision = decision

        -- Execute the decision
        if AINPC_Behavior then
            AINPC_Behavior.executeDecision(npc, decision)
        end

        -- Show dialogue if present
        if decision.dialogue and decision.dialogue ~= '' then
            ClientManager.showDialogue(npc, decision.dialogue)
        end
    end
end)

-- World event from server
RegisterNetEvent('ai_npcs:client:worldEvent', function(category, id, data)
    -- Forward to perception system
    if AINPC_Perception then
        AINPC_Perception.onWorldEvent(category, id, data)
    end
end)

-- Event spawned nearby
RegisterNetEvent('ai_npcs:client:eventSpawned', function(event)
    -- Notify perception system about the new event
    if AINPC_Perception then
        AINPC_Perception.onWorldEvent('dynamic_event', event.id, event)
    end
    AINPC_Utils.debug(('Nearby event: %s at %s'):format(event.label, tostring(event.coords)))
end)

-- Event resolved
RegisterNetEvent('ai_npcs:client:eventResolved', function(eventId, status)
    if AINPC_Perception then
        AINPC_Perception.clearWorldEvent(eventId)
    end
end)

-- Debug mode toggle (from admin command)
RegisterNetEvent('ai_npcs:client:toggleDebug', function(enabled)
    ClientNPCs.debugViz = enabled
    if enabled then
        AINPC_Utils.log('Debug visualization enabled')
        -- Start debug viz loop — MUST run every frame for 3D text to stay visible
        CreateThread(function()
            while ClientNPCs.debugViz do
                Wait(0)  -- every frame — 3D text only persists for 1 frame
                updateNPCVisuals()
            end
        end)
    else
        AINPC_Utils.log('Debug visualization disabled')
    end
end)

-- Schedule target from server
RegisterNetEvent('ai_npcs:client:scheduleTarget', function(npcId, coords)
    local npc = ClientNPCs.npcs[npcId]
    if npc and coords and AINPC_Navigation then
        AINPC_Navigation.walkTo(npc, coords, 1.5)
    end
end)

-- ===========================
--  DIALOGUE DISPLAY
-- ===========================

function ClientManager.showDialogue(npc, text)
    if not npc or not text or text == '' then return end
    if not DoesEntityExist(npc.handle) then return end

    -- Use FiveM's native chat bubble above NPC
    local coords = GetEntityCoords(npc.handle)
    local soundRef = 'GENERIC_INSULT_HIGH'  -- default

    -- Play subtle voice sound
    if npc.state.emotion == 'angry' then
        soundRef = 'GENERIC_INSULT_HIGH'
    elseif npc.state.emotion == 'fearful' or npc.state.emotion == 'panicked' then
        soundRef = 'GENERIC_FRIGHTENED_HIGH'
    elseif npc.state.emotion == 'happy' then
        soundRef = 'GENERIC_HOWDY'
    end

    -- Display text above NPC
    AINPC_Utils.drawText3D(coords.x, coords.y, coords.z + 1.0, text, 0.35, 255, 255, 255, 255)

    -- Alternative: use notification for longer dialogue
    if #text > 100 then
        BeginTextCommandThefeedPost('STRING')
        AddTextComponentSubstringPlayerName(('[%s] %s'):format(
            npc.identity and npc.identity.name or 'NPC', text))
        EndTextCommandThefeedPostTicker(false, true)
    end
end

-- ===========================
--  DEBUG VISUALIZATION
-- ===========================

updateNPCVisuals = function()
    if not ClientNPCs.debugViz then return end

    local playerCoords = GetEntityCoords(PlayerPedId())
    local count = 0

    for npcId, npc in pairs(ClientNPCs.npcs) do
        if count >= AINPC_Config.debugViz.maxVisualized then break end
        if DoesEntityExist(npc.handle) then
            local coords = GetEntityCoords(npc.handle)
            local dist = #(playerCoords - coords)

            if dist < 50.0 then
                -- Perception radius line
                if AINPC_Config.debugViz.showPerceptionRadius then
                    DrawLine(coords, coords + vector3(0, 0, 2.0), 255, 255, 0, 100)
                end

                -- NPC info above head — clean, readable format
                if AINPC_Config.debugViz.showNPCInfo then
                    local identity = npc.identity
                    local name = (identity and identity.name) or 'Unknown'
                    local occupation = (identity and identity.occupation) or 'Unemployed'
                    local tier = npc.tier or 0
                    local emotion = (npc.state and npc.state.emotion) or 'neutral'
                    local action = (npc.state and npc.state.action) or 'idle'
                    local goal = (npc.state and npc.state.goal) or '-'
                    local brainActive = tier >= 2

                    -- Line 1: Name + Occupation (white, larger)
                    local line1 = string.format('%s — %s', name, occupation)
                    AINPC_Utils.drawText3D(coords.x, coords.y, coords.z + 1.3, line1, 0.35, 255, 255, 255, 255)

                    -- Line 2: Tier + Emotion + Action (green, smaller)
                    local tierLabel = 'T' .. tier
                    if brainActive then tierLabel = tierLabel .. ' [BRAIN]' end
                    local line2 = string.format('%s | %s | %s', tierLabel, emotion, action)
                    local line2Color = brainActive and { 100, 255, 100 } or { 180, 180, 180 }
                    AINPC_Utils.drawText3D(coords.x, coords.y, coords.z + 1.0, line2, 0.30,
                        line2Color[1], line2Color[2], line2Color[3], 255)

                    -- Line 3: Goal (if any, yellow)
                    if goal and goal ~= '-' then
                        AINPC_Utils.drawText3D(coords.x, coords.y, coords.z + 0.7, 'Goal: ' .. goal, 0.28, 255, 220, 100, 255)
                    end
                end

                count = count + 1
            end
        end
    end
end

-- ===========================
--  CLEANUP
-- ===========================

CreateThread(function()
    while true do
        Wait(30000)  -- every 30 seconds
        -- Remove NPCs whose peds no longer exist
        for npcId, npc in pairs(ClientNPCs.npcs) do
            if npc.handle and not DoesEntityExist(npc.handle) then
                -- Give it a grace period
                if not npc.lostPedTime then
                    npc.lostPedTime = GetGameTimer()
                elseif GetGameTimer() - npc.lostPedTime > 60000 then
                    ClientNPCs.npcs[npcId] = nil
                    AINPC_Utils.debug('Removed lost NPC: ' .. npcId)
                end
            else
                npc.lostPedTime = nil
            end
        end
    end
end)

-- ===========================
--  EXPORTS (client)
-- ===========================

exports('GetNPC', function(npcId)
    return ClientNPCs.npcs[npcId]
end)

exports('GetNPCByPed', function(ped)
    return ClientManager.getNPCByHandle(ped)
end)

exports('GetAllNPCs', function()
    return ClientNPCs.npcs
end)

exports('GetNearbyNPCs', function(radius)
    local playerCoords = GetEntityCoords(PlayerPedId())
    local results = {}
    for npcId, npc in pairs(ClientNPCs.npcs) do
        if DoesEntityExist(npc.handle) then
            local coords = GetEntityCoords(npc.handle)
            if #(playerCoords - coords) <= radius then
                results[npcId] = npc
            end
        end
    end
    return results
end)

-- Global reference
_G.AINPC_ClientManager = ClientManager
_G.AINPC_ClientNPCs = ClientNPCs

-- ===========================
--  WORLD TIME REPORTER
--  The server asks us to report the GTA clock so it can
--  maintain an authoritative in-game time for the simulation.
--  GetClockHours() works on the client, not the server.
-- ===========================

RegisterNetEvent('ai_npcs:client:reportTime', function()
    local hours = GetClockHours()
    local minutes = GetClockMinutes()
    local seconds = GetClockSeconds()
    TriggerServerEvent('ai_npcs:server:syncTime', hours, minutes, seconds)
end)

-- ===========================
--  POPULATION STATS (client → server)
--  Server requests client-side population stats for /ai population
-- ===========================

RegisterNetEvent('ai_npcs:client:reportPopulationStats', function()
    local stats = {}
    if AINPC_Population then
        stats = AINPC_Population.getStats()
    end
    TriggerServerEvent('ai_npcs:server:populationStatsReport', stats)
end)

-- ===========================
--  INSPECT NEAREST NPC
--  Shows detailed info about the nearest AI NPC in chat
-- ===========================

RegisterNetEvent('ai_npcs:client:inspectNearest', function()
    local playerPed = PlayerPedId()
    local playerCoords = GetEntityCoords(playerPed)
    local nearestNpc = nil
    local nearestDist = 999.0

    for npcId, npc in pairs(ClientNPCs.npcs) do
        if npc.handle and DoesEntityExist(npc.handle) then
            local coords = GetEntityCoords(npc.handle)
            local dist = #(playerCoords - coords)
            if dist < nearestDist and dist < 20.0 then
                nearestNpc = npc
                nearestDist = dist
            end
        end
    end

    if not nearestNpc then
        TriggerEvent('chat:addMessage', {
            color = { 255, 100, 100 },
            multiline = true,
            args = { '[AI NPCs]', 'No AI NPC found within 20m.' }
        })
        return
    end

    local id = nearestNpc.id
    local identity = nearestNpc.identity or {}
    local state = nearestNpc.state or {}
    local tier = nearestNpc.tier or 0

    local msg = string.format([[
=== NPC Inspection ===
ID: %s
Name: %s
Age: %s
Gender: %s
Occupation: %s
Personality: %s
Tier: %d
Emotion: %s
Action: %s
Goal: %s
Faction: %s
Home Area: %s
Model Hash: %s
Distance: %.1fm
]],
        id:sub(1, 20),
        identity.name or 'Unknown',
        tostring(identity.age or '?'),
        identity.gender or '?',
        identity.occupation or 'Unemployed',
        nearestNpc.personalityType or '?',
        tier,
        state.emotion or 'neutral',
        state.action or 'idle',
        state.goal or '-',
        identity.faction or 'civilian',
        identity.homeArea or 'unknown',
        tostring(nearestNpc.modelHash or '?'),
        nearestDist
    )

    TriggerEvent('chat:addMessage', {
        color = { 0, 255, 100 },
        multiline = true,
        args = { '[AI NPCs]', msg }
    })
end)
