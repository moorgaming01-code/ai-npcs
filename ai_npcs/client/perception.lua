-- ============================================================
--  AI NPCs — Client Perception System
--  Detects events and entities near AI NPCs
-- ============================================================

AINPC_Perception = {}

local PerceptionState = {
    worldEvents = {},         -- [eventId] = { type, coords, time }
    scanCooldowns = {},       -- [npcId] = cooldown tracker
    lastScanTime = 0,
}

-- ===========================
--  PERCEPTION SCAN
--  Scans the environment around an NPC
-- ===========================

function AINPC_Perception.scan(npc)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then
        return nil
    end

    local npcCoords = GetEntityCoords(npc.handle)
    local tier = npc.tier or 0

    -- Get perception radius based on tier
    local tierConfig = AINPC_Config.tiers['tier' .. tier]
    if not tierConfig then return nil end
    local radius = tierConfig.perceptionRadius or 30.0

    -- Cooldown check
    if not PerceptionState.scanCooldowns[npc.id] then
        PerceptionState.scanCooldowns[npc.id] = AINPC_Utils.createCooldown()
    end
    local cd = PerceptionState.scanCooldowns[npc.id]
    if cd:isOnCooldown('scan') then return nil end
    cd:set('scan', tierConfig.updateInterval or 2000)

    -- Convert vector3 to plain table for network serialization
    local coordsTable = {
        x = npcCoords.x,
        y = npcCoords.y,
        z = npcCoords.z,
    }

    local perception = {
        npcCoords = coordsTable,
        gameTime = AINPC_Utils.getTimeString(),
        location = AINPC_Perception._getAreaName(npcCoords),
        players_nearby = {},
        npcs_nearby = {},
        vehicles_nearby = {},
    }

    -- Detect players
    local players = GetActivePlayers()
    local playerCount = 0
    for _, src in ipairs(players) do
        local ped = GetPlayerPed(src)
        if DoesEntityExist(ped) then
            local pedCoords = GetEntityCoords(ped)
            local dist = #(npcCoords - pedCoords)
            if dist <= radius then
                playerCount = playerCount + 1
                perception.players_nearby[#perception.players_nearby + 1] = {
                    src = src,
                    distance = dist,
                    action = AINPC_Perception._getPlayerAction(ped),
                    weapon = AINPC_Perception._hasWeapon(ped),
                    aiming = IsPlayerFreeAiming(src),
                    inVehicle = IsPedInAnyVehicle(ped, false),
                }
            end
        end
    end

    -- Detect gunshots (uses audio event detection)
    if AINPC_Config.perception.detectGunshots then
        perception.gunshots_detected = AINPC_Perception._detectGunshots(npcCoords, radius)
    end

    -- Detect explosions
    if AINPC_Config.perception.detectExplosions then
        perception.explosion_detected = AINPC_Perception._detectExplosions(npcCoords, radius)
    end

    -- Detect fights/melee
    if AINPC_Config.perception.detectFights then
        perception.fight_detected = AINPC_Perception._detectFights(npcCoords, radius)
    end

    -- Detect dead bodies
    if AINPC_Config.perception.detectDeadBodies then
        perception.dead_body = AINPC_Perception._detectDeadBodies(npcCoords, radius)
    end

    -- Detect weapons (visible)
    if AINPC_Config.perception.detectWeapons then
        perception.weapon_visible = AINPC_Perception._detectVisibleWeapons(npcCoords, radius)
    end

    -- Detect fires
    if AINPC_Config.perception.detectFires then
        perception.fire_detected = AINPC_Perception._detectFires(npcCoords, radius)
    end

    -- Detect injured peds
    if AINPC_Config.perception.detectInjured then
        perception.injured_nearby = AINPC_Perception._detectInjured(npcCoords, radius)
    end

    -- Detect police activity
    if AINPC_Config.perception.detectPoliceActivity then
        perception.police_nearby = AINPC_Perception._detectPolice(npcCoords, radius)
    end

    -- Detect OTHER AI NPCs nearby (for NPC-vs-NPC combat)
    -- This is critical: without this, NPCs never know about each other
    if AINPC_ClientNPCs then
        local myFaction = AINPC_Personalities.getFaction(npc)
        for otherId, otherNpc in pairs(AINPC_ClientNPCs.npcs) do
            if otherId ~= npc.id then
                -- Try to get the other NPC's ped handle
                -- Owner has the handle directly; non-owner needs to find it in the world
                local otherHandle = otherNpc.handle
                local otherCoords = nil

                if otherHandle and DoesEntityExist(otherHandle) then
                    otherCoords = GetEntityCoords(otherHandle)
                elseif otherNpc.coords then
                    -- Non-owner: try to find the ped near the reported coords
                    -- Search the ped pool for a ped near the last known coords
                    local searchCoords = vector3(otherNpc.coords.x, otherNpc.coords.y, otherNpc.coords.z)
                    local peds = GetGamePool('CPed')
                    for _, ped in ipairs(peds) do
                        if DoesEntityExist(ped) and not IsEntityDead(ped) then
                            local pedCoords = GetEntityCoords(ped)
                            if #(pedCoords - searchCoords) < 3.0 then
                                -- Found it — cache the handle for future use
                                otherHandle = ped
                                otherCoords = pedCoords
                                otherNpc.handle = ped  -- cache for later
                                break
                            end
                        end
                    end
                end

                if otherHandle and DoesEntityExist(otherHandle) and not IsEntityDead(otherHandle) then
                    if not otherCoords then
                        otherCoords = GetEntityCoords(otherHandle)
                    end
                    local dist = #(npcCoords - otherCoords)
                    if dist <= radius then
                        local otherFaction = AINPC_Personalities.getFaction(otherNpc)
                        local isHostile = AINPC_Personalities.areFactionsHostile(myFaction, otherFaction)
                        perception.npcs_nearby[#perception.npcs_nearby + 1] = {
                            npcId = otherId,
                            distance = dist,
                            faction = otherFaction,
                            personalityType = otherNpc.personalityType or 'friendly_civilian',
                            hostile = isHostile,
                            coords = { x = otherCoords.x, y = otherCoords.y, z = otherCoords.z },
                            action = otherNpc.state and otherNpc.state.action or 'idle',
                            emotion = otherNpc.state and otherNpc.state.emotion or 'neutral',
                            dead = false,
                        }
                    end
                end
            end
        end
    end

    -- Check world events from server
    perception.crime_detected = false
    for _, event in pairs(PerceptionState.worldEvents) do
        if event.category == 'crime' or event.category == 'dynamic_event' then
            if AINPC_Utils.distance(npcCoords, event.coords) <= AINPC_Config.perception.crimeDetectionRadius then
                perception.crime_detected = true
                perception.crime_type = event.type
                perception.crime_coords = event.coords
                break
            end
        end
    end

    return perception
end

-- ===========================
--  DETECTION HELPERS
-- ===========================

function AINPC_Perception._getPlayerAction(ped)
    if IsPedShooting(ped) then return 'shooting' end
    if IsPedInMeleeCombat(ped) then return 'fighting' end
    if IsPedRunning(ped) then return 'running' end
    if IsPedSprinting(ped) then return 'sprinting' end
    if IsPedInAnyVehicle(ped, false) then return 'driving' end
    if IsPedWalking(ped) then return 'walking' end
    if IsPlayerFreeAiming(PlayerId()) and ped == PlayerPedId() then return 'aiming' end
    return 'standing'
end

function AINPC_Perception._hasWeapon(ped)
    local weapon = GetSelectedPedWeapon(ped)
    if weapon == GetHashKey('WEAPON_UNARMED') then return false end
    return true
end

function AINPC_Perception._detectGunshots(coords, radius)
    -- Check for recent gunshot events via game pool
    local peds = GetGamePool('CPed')
    for _, ped in ipairs(peds) do
        if DoesEntityExist(ped) and not IsEntityDead(ped) then
            local pedCoords = GetEntityCoords(ped)
            if #(coords - pedCoords) <= radius then
                if IsPedShooting(ped) then
                    return true
                end
            end
        end
    end

    -- Also check for bullet impacts (particles)
    -- This is a simplified check; full gunshot detection would use audio events
    return false
end

function AINPC_Perception._detectExplosions(coords, radius)
    -- Check for explosion events via script event or fire count
    -- FiveM doesn't have a direct explosion pool; use GetNumberOfFiresInRange
    local fireCount = GetNumberOfFiresInRange(coords.x, coords.y, coords.z, radius)
    if fireCount and fireCount > 3 then
        return true  -- multiple fires likely indicate an explosion
    end
    return false
end

function AINPC_Perception._detectFights(coords, radius)
    local peds = GetGamePool('CPed')
    for _, ped in ipairs(peds) do
        if DoesEntityExist(ped) and not IsEntityDead(ped) then
            local pedCoords = GetEntityCoords(ped)
            if #(coords - pedCoords) <= radius then
                if IsPedInMeleeCombat(ped) then
                    return true
                end
            end
        end
    end
    return false
end

function AINPC_Perception._detectDeadBodies(coords, radius)
    local peds = GetGamePool('CPed')
    for _, ped in ipairs(peds) do
        if DoesEntityExist(ped) and IsEntityDead(ped) then
            local pedCoords = GetEntityCoords(ped)
            if #(coords - pedCoords) <= radius then
                return true
            end
        end
    end
    return false
end

function AINPC_Perception._detectVisibleWeapons(coords, radius)
    local peds = GetGamePool('CPed')
    for _, ped in ipairs(peds) do
        if DoesEntityExist(ped) and not IsEntityDead(ped) then
            local pedCoords = GetEntityCoords(ped)
            if #(coords - pedCoords) <= radius then
                if IsPedArmed(ped, 7) and not IsPedInCover(ped, false) then
                    return true
                end
            end
        end
    end
    return false
end

function AINPC_Perception._detectFires(coords, radius)
    -- Use native fire count in range
    local fireCount = GetNumberOfFiresInRange(coords.x, coords.y, coords.z, radius)
    return fireCount and fireCount > 0
end

function AINPC_Perception._detectInjured(coords, radius)
    local peds = GetGamePool('CPed')
    for _, ped in ipairs(peds) do
        if DoesEntityExist(ped) and not IsEntityDead(ped) then
            local health = GetEntityHealth(ped)
            local maxHealth = GetEntityMaxHealth(ped)
            if health < maxHealth * 0.5 then
                local pedCoords = GetEntityCoords(ped)
                if #(coords - pedCoords) <= radius then
                    return true
                end
            end
        end
    end
    return false
end

function AINPC_Perception._detectPolice(coords, radius)
    local peds = GetGamePool('CPed')
    for _, ped in ipairs(peds) do
        if DoesEntityExist(ped) and not IsEntityDead(ped) then
            local pedCoords = GetEntityCoords(ped)
            if #(coords - pedCoords) <= radius then
                if IsPedInAnyPoliceVehicle(ped) or GetPedType(ped) == 6 then  -- 6 = police ped type
                    return true
                end
            end
        end
    end
    return false
end

-- ===========================
--  AREA NAME LOOKUP
-- ===========================

local areaNames = {
    { name = 'Legion Square',     coords = vector3(200.0, -800.0, 30.0),    radius = 200 },
    { name = 'Vinewood',          coords = vector3(300.0, 200.0, 90.0),     radius = 300 },
    { name = 'Mirror Park',       coords = vector3(1140.0, -660.0, 60.0),   radius = 200 },
    { name = 'Davis',             coords = vector3(200.0, -1700.0, 30.0),   radius = 250 },
    { name = 'La Mesa',           coords = vector3(850.0, -1400.0, 30.0),   radius = 200 },
    { name = 'Vespucci Beach',    coords = vector3(-1200.0, -1500.0, 5.0),  radius = 300 },
    { name = 'Sandy Shores',      coords = vector3(2000.0, 3700.0, 30.0),   radius = 400 },
    { name = 'Paleto Bay',        coords = vector3(-450.0, 6000.0, 30.0),   radius = 300 },
    { name = 'Grapeseed',         coords = vector3(1700.0, 4900.0, 40.0),   radius = 300 },
    { name = 'Chumash',           coords = vector3(-3200.0, 1000.0, 10.0),  radius = 200 },
    { name = 'Del Perro',         coords = vector3(-1600.0, -700.0, 20.0),  radius = 200 },
    { name = 'Rockford Hills',    coords = vector3(-400.0, -200.0, 40.0),   radius = 200 },
    { name = 'Little Seoul',      coords = vector3(-700.0, -1100.0, 15.0),  radius = 200 },
    { name = 'Mission Row',       coords = vector3(400.0, -1000.0, 30.0),   radius = 150 },
    { name = 'Strawberry',        coords = vector3(200.0, -1300.0, 30.0),   radius = 200 },
    { name = 'Rancho',            coords = vector3(400.0, -2000.0, 20.0),   radius = 200 },
    { name = 'Cypress Flats',     coords = vector3(800.0, -200.0, 60.0),    radius = 200 },
    { name = 'El Burro Heights',  coords = vector3(1200.0, -1400.0, 35.0),  radius = 200 },
}

function AINPC_Perception._getAreaName(coords)
    for _, area in ipairs(areaNames) do
        if #(coords - area.coords) <= area.radius then
            return area.name
        end
    end
    return 'Los Santos'
end

-- ===========================
--  WORLD EVENT HANDLING
-- ===========================

function AINPC_Perception.onWorldEvent(category, id, data)
    PerceptionState.worldEvents[id] = {
        id = id,
        category = category,
        type = data.type,
        coords = data.coords,
        time = GetGameTimer(),
        severity = data.severity,
    }

    -- Auto-remove after 5 minutes
    SetTimeout(300000, function()
        AINPC_Perception.clearWorldEvent(id)
    end)
end

function AINPC_Perception.clearWorldEvent(id)
    PerceptionState.worldEvents[id] = nil
end

function AINPC_Perception.getWorldEvents()
    return PerceptionState.worldEvents
end

-- ===========================
--  REPORT EVENTS TO SERVER
--  When a player causes events, report them
-- ===========================

local lastGunshotReport = 0
local lastExplosionReport = 0

CreateThread(function()
    while true do
        Wait(1000)
        local playerPed = PlayerPedId()
        local playerCoords = GetEntityCoords(playerPed)

        -- Report gunshots
        if IsPedShooting(playerPed) then
            local now = GetGameTimer()
            if now - lastGunshotReport > 5000 then  -- throttle to once per 5s
                lastGunshotReport = now
                TriggerServerEvent('ai_npcs:server:reportCrime', 'gunshot', playerCoords, 3)
            end
        end

        -- Report explosions (simplified)
        -- In a real implementation, you'd hook into explosion events
    end
end)

-- ===========================
--  PERCEPTION UPDATE LOOP
--  Periodically scans for managed NPCs and sends perception to server
-- ===========================

CreateThread(function()
    while true do
        Wait(5000)  -- every 5 seconds
        if AINPC_ClientNPCs then
            -- Clean up stale/dead/despawned NPCs first
            local toRemove = {}
            for npcId, npc in pairs(AINPC_ClientNPCs.npcs) do
                if npc.handle then
                    if not DoesEntityExist(npc.handle) then
                        -- Ped despawned
                        toRemove[#toRemove + 1] = npcId
                    elseif IsEntityDead(npc.handle) then
                        -- Ped is dead — mark for removal after a delay
                        -- (keep it briefly so other systems can detect the death)
                        if not npc._deadSince then
                            npc._deadSince = GetGameTimer()
                        elseif GetGameTimer() - npc._deadSince > 30000 then
                            -- Dead for 30 seconds, remove
                            toRemove[#toRemove + 1] = npcId
                        end
                    else
                        npc._deadSince = nil
                    end
                end
            end
            for _, npcId in ipairs(toRemove) do
                -- Clean up combat state if exists
                if AINPC_Combat and AINPC_Combat._state then
                    AINPC_Combat._state.activeCombats[npcId] = nil
                end
                AINPC_ClientNPCs.npcs[npcId] = nil
                -- Notify server that this NPC is gone
                TriggerServerEvent('ai_npcs:server:npcDespawned', npcId)
            end

            -- Send perception updates for valid NPCs this client owns
            for npcId, npc in pairs(AINPC_ClientNPCs.npcs) do
                -- Only send perception for NPCs this client owns
                if npc.isOwner and npc.tier >= 1 and DoesEntityExist(npc.handle) and not IsEntityDead(npc.handle) then
                    local perception = AINPC_Perception.scan(npc)
                    if perception then
                        -- Send to server for AI processing
                        TriggerServerEvent('ai_npcs:server:perceptionUpdate', npcId, perception)

                        -- Also trigger local behavior for Tier 1 (rule-based)
                        if npc.tier == 1 and AINPC_Behavior then
                            AINPC_Behavior.localUpdate(npc, perception)
                        end
                    end
                end
            end
        end
    end
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('ScanNPC', function(npc)
    return AINPC_Perception.scan(npc)
end)

exports('GetWorldEvents', function()
    return AINPC_Perception.getWorldEvents()
end)

_G.AINPC_Perception = AINPC_Perception
