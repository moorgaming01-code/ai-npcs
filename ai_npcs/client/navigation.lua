-- ============================================================
--  AI NPCs — Client Navigation System
--  Handles NPC pathfinding and movement
-- ============================================================

AINPC_Navigation = {}

local NavState = {
    activeRoutes = {},        -- [npcId] = { dest, startTime, method }
    pathfindCooldowns = {},
}

-- ===========================
--  NAVIGATION METHODS
-- ===========================

-- Walk to a coordinate
function AINPC_Navigation.walkTo(npc, dest, speed)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    speed = speed or 1.0

    TaskGoToCoordAnyMeans(npc.handle, dest.x, dest.y, dest.z, speed, 0, false, 1.0)

    NavState.activeRoutes[npc.id] = {
        dest = dest,
        startTime = GetGameTimer(),
        method = 'walk',
        speed = speed,
    }
end

-- Run to a coordinate
function AINPC_Navigation.runTo(npc, dest)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    TaskGoToCoordAnyMeans(npc.handle, dest.x, dest.y, dest.z, 4.0, 0, false, 1.0)

    NavState.activeRoutes[npc.id] = {
        dest = dest,
        startTime = GetGameTimer(),
        method = 'run',
    }
end

-- Flee from a coordinate
function AINPC_Navigation.fleeFrom(npc, threatCoords, distance)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    distance = distance or 100.0

    local pedCoords = GetEntityCoords(npc.handle)
    local dir = pedCoords - threatCoords
    local len = #(dir)
    if len > 0 then
        dir = dir / len
    else
        dir = vector3(1.0, 0.0, 0.0)
    end

    local dest = pedCoords + dir * distance
    TaskSmartFleeCoord(npc.handle, threatCoords.x, threatCoords.y, threatCoords.z, distance, -1, false, false)

    NavState.activeRoutes[npc.id] = {
        dest = dest,
        startTime = GetGameTimer(),
        method = 'flee',
    }
end

-- Drive to a coordinate
function AINPC_Navigation.driveTo(npc, dest, speed)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    speed = speed or 20.0

    if IsPedInAnyVehicle(npc.handle, false) then
        local vehicle = GetVehiclePedIsIn(npc.handle, false)
        TaskVehicleDriveToCoordLongrange(npc.handle, vehicle, dest.x, dest.y, dest.z, speed, 786603, 10.0)

        NavState.activeRoutes[npc.id] = {
            dest = dest,
            startTime = GetGameTimer(),
            method = 'drive',
        }
    else
        -- Not in vehicle, walk instead
        AINPC_Navigation.walkTo(npc, dest, 1.5)
    end
end

-- Wander randomly
function AINPC_Navigation.wander(npc, radius)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    radius = radius or 50.0

    local pedCoords = GetEntityCoords(npc.handle)
    local angle = math.random() * math.pi * 2
    local dist = math.random() * radius
    local dest = vector3(
        pedCoords.x + math.cos(angle) * dist,
        pedCoords.y + math.sin(angle) * dist,
        pedCoords.z
    )

    TaskWanderStandard(npc.handle, 10.0, 10)

    NavState.activeRoutes[npc.id] = {
        dest = dest,
        startTime = GetGameTimer(),
        method = 'wander',
    }
end

-- Follow an entity
function AINPC_Navigation.followEntity(npc, targetEntity, offset)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    if not DoesEntityExist(targetEntity) then return end
    offset = offset or vector3(0.0, -2.0, 0.0)

    TaskFollowToOffsetOfEntity(npc.handle, targetEntity, offset.x, offset.y, offset.z, 1.0, -1, 0.5, true)

    NavState.activeRoutes[npc.id] = {
        target = targetEntity,
        startTime = GetGameTimer(),
        method = 'follow',
    }
end

-- Stop navigation
function AINPC_Navigation.stop(npc)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    ClearPedTasks(npc.handle)
    NavState.activeRoutes[npc.id] = nil
end

-- ===========================
--  STATUS CHECKS
-- ===========================

function AINPC_Navigation.hasReachedDestination(npc)
    local route = NavState.activeRoutes[npc.id]
    if not route or not route.dest then return false end
    if not DoesEntityExist(npc.handle) then return false end

    local pedCoords = GetEntityCoords(npc.handle)
    local dist = #(pedCoords - route.dest)
    return dist < 3.0
end

function AINPC_Navigation.isNavigating(npcId)
    return NavState.activeRoutes[npcId] ~= nil
end

function AINPC_Navigation.getRoute(npcId)
    return NavState.activeRoutes[npcId]
end

-- ===========================
--  WAYPOINT NAVIGATION
--  For complex routes with multiple waypoints
-- ===========================

function AINPC_Navigation.followWaypoints(npc, waypoints, onComplete)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    if not waypoints or #waypoints == 0 then return end

    local currentIndex = 1

    local function goToNext()
        if currentIndex > #waypoints then
            if onComplete then onComplete() end
            NavState.activeRoutes[npc.id] = nil
            return
        end

        local wp = waypoints[currentIndex]
        AINPC_Navigation.walkTo(npc, wp, 1.5)

        -- Check arrival after a delay
        CreateThread(function()
            while not AINPC_Navigation.hasReachedDestination(npc) do
                Wait(1000)
                if not DoesEntityExist(npc.handle) then return end
            end
            currentIndex = currentIndex + 1
            goToNext()
        end)
    end

    goToNext()
end

-- ===========================
--  ROAD NAVIGATION
--  Uses GTA's native pathfinding
-- ===========================

function AINPC_Navigation.navigateToRoad(npc, dest)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end

    -- TaskGoToCoordAnyMeans already uses road navigation internally
    -- so we can just use the destination directly
    TaskGoToCoordAnyMeans(npc.handle, dest.x, dest.y, dest.z, 1.5, 0, true, 1.0)
end

-- ===========================
--  CLEANUP
-- ===========================

CreateThread(function()
    while true do
        Wait(60000)
        -- Remove routes for NPCs that no longer exist
        for npcId, route in pairs(NavState.activeRoutes) do
            local npc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[npcId]
            if not npc or not npc.handle or not DoesEntityExist(npc.handle) then
                NavState.activeRoutes[npcId] = nil
            end
        end
    end
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('WalkTo', function(npc, dest, speed)
    AINPC_Navigation.walkTo(npc, dest, speed)
end)

exports('RunTo', function(npc, dest)
    AINPC_Navigation.runTo(npc, dest)
end)

exports('FleeFrom', function(npc, threatCoords, distance)
    AINPC_Navigation.fleeFrom(npc, threatCoords, distance)
end)

exports('DriveTo', function(npc, dest, speed)
    AINPC_Navigation.driveTo(npc, dest, speed)
end)

exports('Stop', function(npc)
    AINPC_Navigation.stop(npc)
end)

_G.AINPC_Navigation = AINPC_Navigation
