-- ============================================================
--  AI NPCs — Client Driving System
--  Handles NPC vehicle behavior and driving AI
-- ============================================================

AINPC_Driving = {}

local DrivingState = {
    activeDrivers = {},       -- [npcId] = { vehicle, dest, startTime, style }
}

-- ===========================
--  DRIVING STYLES
-- ===========================

AINPC_Driving.styles = {
    normal = 786603,          -- standard driving
    aggressive = 1074528293,  -- fast, reckless
    emergency = 1074528293,   -- fast, lights and sirens
    cautious = 5,             -- slow, careful
    panic = 262668,           -- erratic, fleeing
}

-- ===========================
--  ENTER VEHICLE
-- ===========================

function AINPC_Driving.enterVehicle(npc, vehicle, seat)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    if not vehicle or not DoesEntityExist(vehicle) then return end
    seat = seat or -1  -- driver seat by default

    TaskEnterVehicle(npc.handle, vehicle, -1, seat, 1.5, 1, 0)
end

-- ===========================
--  DRIVE TO DESTINATION
-- ===========================

function AINPC_Driving.driveTo(npc, dest, speed, style)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end

    speed = speed or 20.0
    style = style or 'normal'
    local drivingStyle = AINPC_Driving.styles[style] or AINPC_Driving.styles.normal

    -- If not in vehicle, find one
    if not IsPedInAnyVehicle(npc.handle, false) then
        local pedCoords = GetEntityCoords(npc.handle)
        local nearestVehicle = AINPC_Driving._findNearestVehicle(pedCoords, 20.0)
        if nearestVehicle then
            AINPC_Driving.enterVehicle(npc, nearestVehicle, -1)
            -- Wait for entry, then drive
            CreateThread(function()
                local timeout = 0
                while not IsPedInAnyVehicle(npc.handle, false) and timeout < 10000 do
                    Wait(500)
                    timeout = timeout + 500
                end
                if IsPedInAnyVehicle(npc.handle, false) then
                    AINPC_Driving._startDriving(npc, dest, speed, drivingStyle)
                end
            end)
            return
        end
        return
    end

    AINPC_Driving._startDriving(npc, dest, speed, drivingStyle)
end

function AINPC_Driving._startDriving(npc, dest, speed, drivingStyle)
    local vehicle = GetVehiclePedIsIn(npc.handle, false)
    if not DoesEntityExist(vehicle) then return end

    TaskVehicleDriveToCoordLongrange(npc.handle, vehicle, dest.x, dest.y, dest.z, speed, drivingStyle, 10.0)

    DrivingState.activeDrivers[npc.id] = {
        vehicle = vehicle,
        dest = dest,
        startTime = GetGameTimer(),
        style = drivingStyle,
        speed = speed,
    }
end

-- ===========================
--  FLEE IN VEHICLE
-- ===========================

function AINPC_Driving.fleeInVehicle(npc, threatCoords, distance)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    distance = distance or 200.0

    -- If in vehicle, flee
    if IsPedInAnyVehicle(npc.handle, false) then
        local vehicle = GetVehiclePedIsIn(npc.handle, false)
        TaskVehicleFleeCoord(npc.handle, vehicle, threatCoords.x, threatCoords.y, threatCoords.z, distance, 100, 0)
    else
        -- Not in vehicle, flee on foot
        TaskSmartFleeCoord(npc.handle, threatCoords.x, threatCoords.y, threatCoords.z, distance, -1, false, false)
    end
end

-- ===========================
--  PURSUIT
-- ===========================

function AINPC_Driving.pursue(npc, targetVehicle, style)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    if not targetVehicle or not DoesEntityExist(targetVehicle) then return end
    style = style or 'aggressive'
    local drivingStyle = AINPC_Driving.styles[style] or AINPC_Driving.styles.aggressive

    -- If not in vehicle, find one
    if not IsPedInAnyVehicle(npc.handle, false) then
        local pedCoords = GetEntityCoords(npc.handle)
        local nearestVehicle = AINPC_Driving._findNearestVehicle(pedCoords, 30.0)
        if nearestVehicle then
            AINPC_Driving.enterVehicle(npc, nearestVehicle, -1)
            CreateThread(function()
                local timeout = 0
                while not IsPedInAnyVehicle(npc.handle, false) and timeout < 10000 do
                    Wait(500)
                    timeout = timeout + 500
                end
                if IsPedInAnyVehicle(npc.handle, false) then
                    AINPC_Driving._startPursuit(npc, targetVehicle, drivingStyle)
                end
            end)
        end
    else
        AINPC_Driving._startPursuit(npc, targetVehicle, drivingStyle)
    end
end

function AINPC_Driving._startPursuit(npc, targetVehicle, drivingStyle)
    local vehicle = GetVehiclePedIsIn(npc.handle, false)
    local targetCoords = GetEntityCoords(targetVehicle)

    -- Drive toward target vehicle
    TaskVehicleDriveToCoordLongrange(npc.handle, vehicle, targetCoords.x, targetCoords.y, targetCoords.z, 40.0, drivingStyle, 10.0)

    DrivingState.activeDrivers[npc.id] = {
        vehicle = vehicle,
        target = targetVehicle,
        startTime = GetGameTimer(),
        style = drivingStyle,
        mode = 'pursuit',
    }
end

-- ===========================
--  PATROL DRIVING
-- ===========================

function AINPC_Driving.patrol(npc, waypoints, style)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    if not waypoints or #waypoints == 0 then return end
    style = style or 'normal'

    local drivingStyle = AINPC_Driving.styles[style] or AINPC_Driving.styles.normal
    local currentIndex = 1

    local function driveToNext()
        if not DoesEntityExist(npc.handle) then return end
        if not IsPedInAnyVehicle(npc.handle, false) then return end

        local wp = waypoints[currentIndex]
        local vehicle = GetVehiclePedIsIn(npc.handle, false)
        TaskVehicleDriveToCoordLongrange(npc.handle, vehicle, wp.x, wp.y, wp.z, 15.0, drivingStyle, 10.0)

        DrivingState.activeDrivers[npc.id] = {
            vehicle = vehicle,
            dest = wp,
            startTime = GetGameTimer(),
            style = drivingStyle,
            mode = 'patrol',
        }

        -- Check arrival
        CreateThread(function()
            local timeout = 0
            while timeout < 60000 do
                Wait(2000)
                if not DoesEntityExist(npc.handle) then return end
                local pedCoords = GetEntityCoords(npc.handle)
                if #(pedCoords - wp) < 10.0 then
                    currentIndex = (currentIndex % #waypoints) + 1
                    driveToNext()
                    return
                end
                timeout = timeout + 2000
            end
            -- Timeout, move to next
            currentIndex = (currentIndex % #waypoints) + 1
            driveToNext()
        end)
    end

    -- Ensure in vehicle
    if not IsPedInAnyVehicle(npc.handle, false) then
        local pedCoords = GetEntityCoords(npc.handle)
        local nearestVehicle = AINPC_Driving._findNearestVehicle(pedCoords, 30.0)
        if nearestVehicle then
            AINPC_Driving.enterVehicle(npc, nearestVehicle, -1)
            CreateThread(function()
                local timeout = 0
                while not IsPedInAnyVehicle(npc.handle, false) and timeout < 10000 do
                    Wait(500)
                    timeout = timeout + 500
                end
                if IsPedInAnyVehicle(npc.handle, false) then
                    driveToNext()
                end
            end)
        end
    else
        driveToNext()
    end
end

-- ===========================
--  PARK VEHICLE
-- ===========================

function AINPC_Driving.parkVehicle(npc, parkCoords)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    if not IsPedInAnyVehicle(npc.handle, false) then return end

    local vehicle = GetVehiclePedIsIn(npc.handle, false)
    TaskVehiclePark(npc.handle, vehicle, parkCoords.x, parkCoords.y, parkCoords.z, 0.0, 1, 30.0, false)

    -- Exit vehicle after parking
    SetTimeout(10000, function()
        if DoesEntityExist(npc.handle) and IsPedInAnyVehicle(npc.handle, false) then
            TaskLeaveVehicle(npc.handle, vehicle, 0)
        end
    end)
end

-- ===========================
--  HELPERS
-- ===========================

function AINPC_Driving._findNearestVehicle(coords, radius)
    local vehicles = GetGamePool('CVehicle')
    local nearest = nil
    local nearestDist = math.huge

    for _, vehicle in ipairs(vehicles) do
        if DoesEntityExist(vehicle) then
            local dist = #(coords - GetEntityCoords(vehicle))
            if dist < nearestDist and dist <= radius then
                -- Check if vehicle is empty (driver seat)
                if GetPedInVehicleSeat(vehicle, -1) == 0 then
                    nearest = vehicle
                    nearestDist = dist
                end
            end
        end
    end

    return nearest
end

function AINPC_Driving.stopDriving(npc)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    ClearPedTasks(npc.handle)
    DrivingState.activeDrivers[npc.id] = nil
end

function AINPC_Driving.isDriving(npcId)
    return DrivingState.activeDrivers[npcId] ~= nil
end

-- ===========================
--  MONITORING
-- ===========================

CreateThread(function()
    while true do
        Wait(10000)
        for npcId, driver in pairs(DrivingState.activeDrivers) do
            local npc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[npcId]
            if not npc or not npc.handle or not DoesEntityExist(npc.handle) then
                DrivingState.activeDrivers[npcId] = nil
            elseif IsEntityDead(npc.handle) then
                DrivingState.activeDrivers[npcId] = nil
            elseif not DoesEntityExist(driver.vehicle) then
                DrivingState.activeDrivers[npcId] = nil
            end
        end
    end
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('DriveTo', function(npc, dest, speed, style)
    AINPC_Driving.driveTo(npc, dest, speed, style)
end)

exports('FleeInVehicle', function(npc, threatCoords, distance)
    AINPC_Driving.fleeInVehicle(npc, threatCoords, distance)
end)

exports('Pursue', function(npc, targetVehicle, style)
    AINPC_Driving.pursue(npc, targetVehicle, style)
end)

exports('Patrol', function(npc, waypoints, style)
    AINPC_Driving.patrol(npc, waypoints, style)
end)

exports('ParkVehicle', function(npc, parkCoords)
    AINPC_Driving.parkVehicle(npc, parkCoords)
end)

_G.AINPC_Driving = AINPC_Driving
