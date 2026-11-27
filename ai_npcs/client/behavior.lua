-- ============================================================
--  AI NPCs — Client Behavior Engine
--  Executes AI decisions and manages NPC behavior
-- ============================================================

AINPC_Behavior = {}

local BehaviorState = {
    activeBehaviors = {},     -- [npcId] = { action, startTime, target, data }
    updateCooldowns = {},     -- [npcId] = cooldown
}

-- ===========================
--  EXECUTE DECISION
--  Takes a validated AI decision and executes it
-- ===========================

function AINPC_Behavior.executeDecision(npc, decision)
    if not npc or not decision then return end
    if not npc.handle or not DoesEntityExist(npc.handle) then return end

    local action = decision.intent or 'idle'
    local ped = npc.handle

    -- Validate action is safe
    if not AINPC_Utils.isValidAction(action) then
        AINPC_Utils.warn('Invalid action rejected: ' .. tostring(action))
        action = 'idle'
    end

    -- Clear previous behavior
    AINPC_Behavior.clearBehavior(npc.id)

    -- Track new behavior
    BehaviorState.activeBehaviors[npc.id] = {
        action = action,
        startTime = GetGameTimer(),
        target = decision.target,
        data = decision,
    }

    -- Execute the action
    local handler = AINPC_Behavior.handlers[action]
    if handler then
        handler(npc, decision)
    else
        AINPC_Utils.debug('No handler for action: ' .. action)
    end
end

-- ===========================
--  ACTION HANDLERS
-- ===========================

AINPC_Behavior.handlers = {}

-- Idle: do nothing, let native GTA behavior continue
AINPC_Behavior.handlers.idle = function(npc, decision)
    -- Reset to native behavior
    SetBlockingOfNonTemporaryEvents(npc.handle, false)
end

-- Walk away: NPC walks away from the target/player
AINPC_Behavior.handlers.walk_away = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)
    local playerPed = PlayerPedId()
    local playerCoords = GetEntityCoords(playerPed)

    -- Calculate direction away from player
    local dir = pedCoords - playerCoords
    local length = #(dir)
    if length > 0 then
        dir = dir / length
    else
        dir = vector3(math.random(-1, 1), math.random(-1, 1), 0.0)
    end

    -- Set destination 30m away
    local dest = pedCoords + dir * 30.0
    TaskGoStraightToCoord(ped, dest.x, dest.y, dest.z, 1.5, -1, 0.0, 0.0)
end

-- Run: NPC flees
AINPC_Behavior.handlers.run = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)
    local playerPed = PlayerPedId()
    local playerCoords = GetEntityCoords(playerPed)

    -- Flee from player
    TaskReactAndFleePed(ped, playerPed)

    -- Or use generic flee
    -- TaskSmartFleePed(ped, playerPed, 100.0, -1, false, false)
end

-- Hide: NPC takes cover
AINPC_Behavior.handlers.hide = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)
    local playerPed = PlayerPedId()

    -- Use native cover-finding: task the ped to find cover near threat
    local threatCoords = GetEntityCoords(playerPed)
    TaskPutPedDirectlyIntoCover(ped, threatCoords.x, threatCoords.y, threatCoords.z, -1, false, 0, false, false)

    -- Fallback: if ped hasn't moved after 3 seconds, flee instead
    SetTimeout(3000, function()
        if DoesEntityExist(ped) then
            local currentCoords = GetEntityCoords(ped)
            if #(currentCoords - pedCoords) < 2.0 then
                -- Ped didn't find cover, flee instead
                TaskSmartFleePed(ped, playerPed, 80.0, -1, false, false)
            end
        end
    end)
end

-- Call police: NPC plays animation and reports crime
AINPC_Behavior.handlers.call_police = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)

    -- Play phone animation
    RequestAnimDict('cellphone@')
    while not HasAnimDictLoaded('cellphone@') do Wait(100) end
    TaskPlayAnim(ped, 'cellphone@', 'cellphone_call_listen_base', 8.0, -8.0, 5000, 49, 0, false, false, false)

    -- Report crime to server
    TriggerServerEvent('ai_npcs:server:reportCrime', 'npc_report', pedCoords, 2)

    -- After 5 seconds, put phone away
    SetTimeout(5000, function()
        if DoesEntityExist(ped) then
            ClearPedTasks(ped)
        end
    end)
end

-- Help: NPC assists someone (e.g., injured person)
AINPC_Behavior.handlers.help = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)

    -- Find nearest injured ped
    local peds = GetGamePool('CPed')
    local nearestInjured = nil
    local nearestDist = math.huge

    for _, otherPed in ipairs(peds) do
        if otherPed ~= ped and DoesEntityExist(otherPed) and not IsEntityDead(otherPed) then
            local health = GetEntityHealth(otherPed)
            local maxHealth = GetEntityMaxHealth(otherPed)
            if health < maxHealth * 0.5 then
                local dist = #(pedCoords - GetEntityCoords(otherPed))
                if dist < nearestDist and dist < 20.0 then
                    nearestInjured = otherPed
                    nearestDist = dist
                end
            end
        end
    end

    if nearestInjured then
        -- Walk to injured person and perform help animation
        TaskGoToEntity(ped, nearestInjured, -1, 1.0, 2.0, 0)
        SetTimeout(5000, function()
            if DoesEntityExist(ped) and DoesEntityExist(nearestInjured) then
                RequestAnimDict('amb@medic@standing@tendtodead@base')
                while not HasAnimDictLoaded('amb@medic@standing@tendtodead@base') do Wait(100) end
                TaskPlayAnim(ped, 'amb@medic@standing@tendtodead@base', 'base', 8.0, -8.0, 10000, 49, 0, false, false, false)
            end
        end)
    end
end

-- Attack: NPC attacks the target
AINPC_Behavior.handlers.attack = function(npc, decision)
    local ped = npc.handle
    local target = decision.target

    -- Determine target ped
    local targetPed = nil
    if target == 'player' then
        targetPed = PlayerPedId()
    elseif target and type(target) == 'number' then
        targetPed = target
    elseif target and type(target) == 'string' then
        -- Target is an NPC ID — look up the ped handle
        local targetNpc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[target]
        if targetNpc and targetNpc.handle and DoesEntityExist(targetNpc.handle) then
            targetPed = targetNpc.handle
        end
    end

    if targetPed and DoesEntityExist(targetPed) then
        -- Give NPC a weapon if they don't have one (based on personality)
        if npc.identity and npc.identity.aggression and npc.identity.aggression > 60 then
            GiveWeaponToPed(ped, GetHashKey('WEAPON_PISTOL'), 100, false, true)
        end

        TaskCombatPed(ped, targetPed, 0, 16)
    end
end

-- Attack another AI NPC by NPC ID
-- decision.targetNpcId = the NPC ID to attack
AINPC_Behavior.handlers.attack_npc = function(npc, decision)
    local ped = npc.handle
    if not ped or not DoesEntityExist(ped) then return end

    local targetNpcId = decision.targetNpcId or decision.target
    if not targetNpcId then return end

    -- Look up the target NPC's ped handle
    local targetNpc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[targetNpcId]
    if not targetNpc then
        AINPC_Utils.debug('attack_npc: target NPC not in client table: ' .. tostring(targetNpcId))
        return
    end

    -- Resolve the ped handle (may need to find it in the world if non-owner)
    local targetPed = targetNpc.handle
    if not targetPed or not DoesEntityExist(targetPed) then
        -- Try to find the ped near the last known coords
        if targetNpc.coords then
            local searchCoords = vector3(targetNpc.coords.x, targetNpc.coords.y, targetNpc.coords.z)
            local peds = GetGamePool('CPed')
            for _, p in ipairs(peds) do
                if DoesEntityExist(p) and not IsEntityDead(p) then
                    local pCoords = GetEntityCoords(p)
                    if #(pCoords - searchCoords) < 5.0 then
                        targetPed = p
                        targetNpc.handle = p  -- cache for future
                        break
                    end
                end
            end
        end
    end

    if not targetPed or not DoesEntityExist(targetPed) then
        AINPC_Utils.debug('attack_npc: target NPC ped not found: ' .. tostring(targetNpcId))
        return
    end

    if IsEntityDead(targetPed) then
        AINPC_Utils.debug('attack_npc: target NPC already dead: ' .. tostring(targetNpcId))
        return
    end

    -- Use the combat system to engage
    if AINPC_Combat then
        -- Determine force level based on personality
        local forceLevel = 1  -- melee by default
        local pType = npc.personalityType or 'friendly_civilian'
        if pType == 'gang_member' or pType == 'criminal' or pType == 'police_officer' then
            forceLevel = 3  -- lethal force for combat-oriented NPCs
        elseif pType == 'aggressive_civilian' then
            forceLevel = 1  -- melee
        end
        AINPC_Combat.engage(npc, targetPed, forceLevel)
    else
        -- Fallback: direct combat task
        TaskCombatPed(ped, targetPed, 0, 16)
    end

    AINPC_Utils.debug(('NPC %s attacking NPC %s'):format(
        npc.id:sub(1, 16), targetNpcId:sub(1, 16)))
end

-- Defend: NPC defends against a threat
-- If decision.targetNpcId is set, defend against that NPC
-- Otherwise, find nearest hostile NPC or threat
AINPC_Behavior.handlers.defend = function(npc, decision)
    local ped = npc.handle
    if not ped or not DoesEntityExist(ped) then return end

    local targetPed = nil

    -- Check for specific NPC target
    if decision.targetNpcId then
        local targetNpc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[decision.targetNpcId]
        if targetNpc and targetNpc.handle and DoesEntityExist(targetNpc.handle) then
            targetPed = targetNpc.handle
        end
    end

    -- If no specific target, find nearest hostile NPC
    if not targetPed and AINPC_ClientNPCs then
        local myFaction = AINPC_Personalities.getFaction(npc)
        local myCoords = GetEntityCoords(ped)
        local minDist = 30.0
        for otherId, otherNpc in pairs(AINPC_ClientNPCs.npcs) do
            if otherId ~= npc.id then
                local otherHandle = otherNpc.handle
                if not otherHandle or not DoesEntityExist(otherHandle) then
                    -- Try to resolve handle from coords
                    if otherNpc.coords then
                        local searchCoords = vector3(otherNpc.coords.x, otherNpc.coords.y, otherNpc.coords.z)
                        local peds = GetGamePool('CPed')
                        for _, p in ipairs(peds) do
                            if DoesEntityExist(p) and not IsEntityDead(p) then
                                if #(GetEntityCoords(p) - searchCoords) < 3.0 then
                                    otherHandle = p
                                    otherNpc.handle = p
                                    break
                                end
                            end
                        end
                    end
                end
                if otherHandle and DoesEntityExist(otherHandle) and not IsEntityDead(otherHandle) then
                    local otherFaction = AINPC_Personalities.getFaction(otherNpc)
                    if AINPC_Personalities.areFactionsHostile(myFaction, otherFaction) then
                        local dist = #(myCoords - GetEntityCoords(otherHandle))
                        if dist < minDist then
                            targetPed = otherHandle
                            minDist = dist
                        end
                    end
                end
            end
        end
    end

    -- If still no target, fall back to player (legacy behavior)
    if not targetPed then
        targetPed = PlayerPedId()
    end

    if targetPed and DoesEntityExist(targetPed) then
        TaskCombatPed(ped, targetPed, 0, 16)
    end
end

-- Talk: NPC stands and faces the player
AINPC_Behavior.handlers.talk = function(npc, decision)
    local ped = npc.handle
    local playerPed = PlayerPedId()

    -- Face the player
    TaskTurnPedToFaceEntity(ped, playerPed, -1)

    -- Stop moving
    ClearPedTasks(ped)
    SetBlockingOfNonTemporaryEvents(ped, true)

    -- Play idle animation
    RequestAnimDict('anim@mp_player_intmenu@key_fob@')
    while not HasAnimDictLoaded('anim@mp_player_intmenu@key_fob@') do Wait(100) end
    TaskPlayAnim(ped, 'anim@mp_player_intmenu@key_fob@', 'enter', 8.0, -8.0, -1, 49, 0, false, false, false)
end

-- Follow: NPC follows the player
AINPC_Behavior.handlers.follow = function(npc, decision)
    local ped = npc.handle
    local playerPed = PlayerPedId()
    TaskFollowToOffsetOfEntity(ped, playerPed, 0.0, -2.0, 0.0, 1.0, -1, 0.5, true)
end

-- Investigate: NPC walks to a specific location
AINPC_Behavior.handlers.investigate = function(npc, decision)
    local ped = npc.handle
    local targetCoords = decision.targetCoords

    if targetCoords then
        TaskGoToCoordAnyMeans(ped, targetCoords.x, targetCoords.y, targetCoords.z, 1.5, 0, false, 1.0)
    else
        -- Investigate last known crime location
        local events = AINPC_Perception.getWorldEvents()
        for _, event in pairs(events) do
            if event.category == 'crime' then
                TaskGoToCoordAnyMeans(ped, event.coords.x, event.coords.y, event.coords.z, 1.5, 0, false, 1.0)
                break
            end
        end
    end
end

-- Enter vehicle: NPC enters nearest vehicle
AINPC_Behavior.handlers.enter_vehicle = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)

    -- Find nearest vehicle
    local vehicles = GetGamePool('CVehicle')
    local nearestVehicle = nil
    local nearestDist = math.huge

    for _, vehicle in ipairs(vehicles) do
        if DoesEntityExist(vehicle) then
            local dist = #(pedCoords - GetEntityCoords(vehicle))
            if dist < nearestDist and dist < 15.0 then
                nearestVehicle = vehicle
                nearestDist = dist
            end
        end
    end

    if nearestVehicle then
        TaskEnterVehicle(ped, nearestVehicle, -1, -1, 1.5, 1, 0)
    end
end

-- Drive away: NPC drives away in current vehicle
AINPC_Behavior.handlers.drive_away = function(npc, decision)
    local ped = npc.handle

    if IsPedInAnyVehicle(ped, false) then
        local vehicle = GetVehiclePedIsIn(ped, false)
        -- Drive to a random point far away
        local pedCoords = GetEntityCoords(ped)
        local destX = pedCoords.x + math.random(-500, 500)
        local destY = pedCoords.y + math.random(-500, 500)
        TaskVehicleDriveToCoordLongrange(ped, vehicle, destX, destY, pedCoords.z, 20.0, 786603, 10.0)
    end
end

-- Go to work: NPC navigates to workplace
AINPC_Behavior.handlers.go_to_work = function(npc, decision)
    local ped = npc.handle
    -- Get workplace from server
    TriggerServerEvent('ai_npcs:server:getScheduleTarget', npc.id, 'work')
end

-- Go home: NPC navigates home
AINPC_Behavior.handlers.go_home = function(npc, decision)
    local ped = npc.handle
    TriggerServerEvent('ai_npcs:server:getScheduleTarget', npc.id, 'home')
end

-- Shop: NPC goes to nearest shop
AINPC_Behavior.handlers.shop = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)
    local shops = {
        vector3(-47.0, -1757.0, 29.0),
        vector3(24.0, -1347.0, 29.0),
        vector3(1135.0, -982.0, 47.0),
    }
    local nearest = shops[1]
    local nearestDist = #(pedCoords - nearest)
    for i = 2, #shops do
        local d = #(pedCoords - shops[i])
        if d < nearestDist then
            nearest = shops[i]
            nearestDist = d
        end
    end
    TaskGoToCoordAnyMeans(ped, nearest.x, nearest.y, nearest.z, 1.5, 0, false, 1.0)
end

-- Eat: NPC goes to a restaurant
AINPC_Behavior.handlers.eat = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)
    local restaurants = {
        vector3(-1191.0, -893.0, 13.0),  -- Burger Shot
        vector3(106.0, -224.0, 54.0),     -- Up-n-Atom
        vector3(-1019.0, -1417.0, 5.0),   -- Bean Machine
    }
    local nearest = restaurants[1]
    local nearestDist = #(pedCoords - nearest)
    for i = 2, #restaurants do
        local d = #(pedCoords - restaurants[i])
        if d < nearestDist then
            nearest = restaurants[i]
            nearestDist = d
        end
    end
    TaskGoToCoordAnyMeans(ped, nearest.x, nearest.y, nearest.z, 1.5, 0, false, 1.0)
end

-- Drink: NPC goes to a bar
AINPC_Behavior.handlers.drink = function(npc, decision)
    local ped = npc.handle
    local bars = {
        vector3(-818.0, -1023.0, 14.0),
        vector3(128.0, -1293.0, 29.0),
        vector3(-559.0, 287.0, 82.0),
    }
    local pedCoords = GetEntityCoords(ped)
    local nearest = bars[1]
    local nearestDist = #(pedCoords - nearest)
    for i = 2, #bars do
        local d = #(pedCoords - bars[i])
        if d < nearestDist then
            nearest = bars[i]
            nearestDist = d
        end
    end
    TaskGoToCoordAnyMeans(ped, nearest.x, nearest.y, nearest.z, 1.5, 0, false, 1.0)
end

-- Talk to another NPC: walk close, face them, and ask the server to generate
-- a short in-world conversation. The server stores the exchange as memory.
AINPC_Behavior.handlers.talk_npc = function(npc, decision)
    local ped = npc.handle
    local targetId = decision.targetNpcId or decision.target
    if not targetId then return end

    local target = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[targetId]
    if not target then return end
    local targetPed = target.handle
    if not targetPed or not DoesEntityExist(targetPed) then
        return
    end

    ClearPedTasks(ped)
    TaskTurnPedToFaceEntity(ped, targetPed, 1500)
    TaskTurnPedToFaceEntity(targetPed, ped, 1500)
    SetBlockingOfNonTemporaryEvents(ped, true)

    TriggerServerEvent('ai_npcs:server:npcConversation', npc.id, targetId)
end

-- Simple ambient smoking routine. No prop dependency: uses a native smoking animation
-- so it works on a clean FiveM install.
AINPC_Behavior.handlers.smoke = function(npc, decision)
    local ped = npc.handle
    if not ped or not DoesEntityExist(ped) then return end

    ClearPedTasks(ped)
    SetBlockingOfNonTemporaryEvents(ped, true)
    local dict = 'amb@world_human_smoking@male@male_a@idle_a'
    RequestAnimDict(dict)
    local deadline = GetGameTimer() + 5000
    while not HasAnimDictLoaded(dict) and GetGameTimer() < deadline do Wait(50) end
    if HasAnimDictLoaded(dict) then
        TaskPlayAnim(ped, dict, 'idle_a', 8.0, -8.0, math.random(18000, 42000), 49, 0.0, false, false, false)
    end
end

-- Work routine: lets the native GTA ped idle at the workplace rather than constantly walking.
AINPC_Behavior.handlers.work = function(npc, decision)
    local ped = npc.handle
    if not ped or not DoesEntityExist(ped) then return end
    SetBlockingOfNonTemporaryEvents(ped, true)
    TaskStandStill(ped, math.random(8000, 18000))
end

-- Meet NPC: NPC goes to meet another NPC
AINPC_Behavior.handlers.meet_npc = function(npc, decision)
    local ped = npc.handle
    local target = decision.targetNpcId and AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[decision.targetNpcId]
    if target and target.handle and DoesEntityExist(target.handle) then
        local c = GetEntityCoords(target.handle)
        TaskGoToCoordAnyMeans(ped, c.x, c.y, c.z, 1.5, 0, false, 1.0)
    elseif decision.targetCoords then
        TaskGoToCoordAnyMeans(ped, decision.targetCoords.x, decision.targetCoords.y, decision.targetCoords.z, 1.5, 0, false, 1.0)
    end
end

-- Report crime: NPC goes to police station
AINPC_Behavior.handlers.report_crime = function(npc, decision)
    local ped = npc.handle
    local policeStation = vector3(428.0, -984.0, 30.0)
    TaskGoToCoordAnyMeans(ped, policeStation.x, policeStation.y, policeStation.z, 1.5, 0, false, 1.0)
end

-- Lie: NPC plays a dismissive animation
AINPC_Behavior.handlers.lie = function(npc, decision)
    local ped = npc.handle
    ClearPedTasks(ped)
    -- Play dismissive gesture
    RequestAnimDict('gestures@m@standing@casual')
    while not HasAnimDictLoaded('gestures@m@standing@casual') do Wait(100) end
    TaskPlayAnim(ped, 'gestures@m@standing@casual', 'gesture_hand_down', 8.0, -8.0, 3000, 49, 0, false, false, false)
end

-- Negotiate: NPC plays a negotiating gesture
AINPC_Behavior.handlers.negotiate = function(npc, decision)
    local ped = npc.handle
    local playerPed = PlayerPedId()
    TaskTurnPedToFaceEntity(ped, playerPed, -1)
    RequestAnimDict('mp_common')
    while not HasAnimDictLoaded('mp_common') do Wait(100) end
    TaskPlayAnim(ped, 'mp_common', 'givetake1_a', 8.0, -8.0, 3000, 49, 0, false, false, false)
end

-- Threaten: NPC plays a threatening gesture
AINPC_Behavior.handlers.threaten = function(npc, decision)
    local ped = npc.handle
    local playerPed = PlayerPedId()
    TaskTurnPedToFaceEntity(ped, playerPed, -1)
    RequestAnimDict('anim@mp_player_intmenu@key_fob@')
    while not HasAnimDictLoaded('anim@mp_player_intmenu@key_fob@') do Wait(100) end
    TaskPlayAnim(ped, 'random@mugging3', 'handsup_standing_base', 8.0, -8.0, -1, 49, 0, false, false, false)
end

-- Surrender: NPC puts hands up
AINPC_Behavior.handlers.surrender = function(npc, decision)
    local ped = npc.handle
    RequestAnimDict('random@mugging3')
    while not HasAnimDictLoaded('random@mugging3') do Wait(100) end
    TaskPlayAnim(ped, 'random@mugging3', 'handsup_standing_base', 8.0, -8.0, -1, 49, 0, false, false, false)
end

-- Beg: NPC begs
AINPC_Behavior.handlers.beg = function(npc, decision)
    local ped = npc.handle
    RequestAnimDict('amb@code_human_wander_drinking_fat@male_a@idle_b')
    while not HasAnimDictLoaded('amb@code_human_wander_drinking_fat@male_a@idle_b') do Wait(100) end
    TaskPlayAnim(ped, 'amb@code_human_wander_drinking_fat@male_a@idle_b', 'idle_d', 8.0, -8.0, -1, 49, 0, false, false, false)
end

-- Observe: NPC stands and looks around
AINPC_Behavior.handlers.observe = function(npc, decision)
    local ped = npc.handle
    ClearPedTasks(ped)
    TaskLookAtEntity(ped, PlayerPedId(), 5000, 2048, 3)
end

-- Patrol: NPC walks a patrol route
AINPC_Behavior.handlers.patrol = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)
    -- Walk to random nearby points
    local destX = pedCoords.x + math.random(-50, 50)
    local destY = pedCoords.y + math.random(-50, 50)
    TaskWanderStandard(ped, 10.0, 10)
end

-- Guard: NPC stands guard at current position
AINPC_Behavior.handlers.guard = function(npc, decision)
    local ped = npc.handle
    ClearPedTasks(ped)
    SetBlockingOfNonTemporaryEvents(ped, true)
    TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_COP_IDLES', 0, true)
end

-- Flee city: NPC flees far away
AINPC_Behavior.handlers.flee_city = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)
    -- Flee to edge of map
    local destX = pedCoords.x > 0 and 3000 or -3000
    local destY = pedCoords.y > 0 and 3000 or -3000
    TaskGoToCoordAnyMeans(ped, destX, destY, pedCoords.z, 3.0, 0, false, 1.0)
end

-- Join group: NPC joins a nearby group
AINPC_Behavior.handlers.join_group = function(npc, decision)
    local ped = npc.handle
    local pedCoords = GetEntityCoords(ped)
    -- Find nearby group of peds
    local peds = GetGamePool('CPed')
    for _, otherPed in ipairs(peds) do
        if otherPed ~= ped and DoesEntityExist(otherPed) then
            local dist = #(pedCoords - GetEntityCoords(otherPed))
            if dist < 20.0 then
                TaskFollowToOffsetOfEntity(ped, otherPed, 1.0, -1.0, 0.0, 1.0, -1, 0.5, true)
                return
            end
        end
    end
end

-- Change relationship: handled server-side
AINPC_Behavior.handlers.change_relationship = function(npc, decision)
    -- This is a server-side action, just notify
    TriggerServerEvent('ai_npcs:server:interaction', npc.id, 'change_relationship', decision.data or {})
end

-- New goal: update NPC's current goal
AINPC_Behavior.handlers.new_goal = function(npc, decision)
    if decision.goal then
        npc.state.goal = decision.goal
    end
end

-- ===========================
--  RIOT BEHAVIOR HANDLERS
--  These execute when an NPC is participating in a riot
-- ===========================

-- Helper: get a spread-out position around the riot center for this ped
local function getRiotPosition(ped, riotCoords, radius)
    radius = radius or 12.0
    -- Use ped's coords as seed for consistent but unique positions
    local pedCoords = GetEntityCoords(ped)
    local seed = math.floor((pedCoords.x + pedCoords.y) * 1000) % 100000
    -- Use GetGameTimer for randomness instead of os.time (not available client-side)
    math.randomseed(seed + GetGameTimer() % 100000)
    local angle = math.random() * math.pi * 2
    local dist = math.random() * radius
    return vector3(
        riotCoords.x + math.cos(angle) * dist,
        riotCoords.y + math.sin(angle) * dist,
        riotCoords.z
    )
end

-- Helper: check if a ped is a police officer
local function isPolicePed(ped)
    if not DoesEntityExist(ped) then return false end
    local model = GetEntityModel(ped)
    return model == GetHashKey('s_m_y_cop_01') or model == GetHashKey('s_f_y_cop_01') or
           model == GetHashKey('s_m_y_sheriff_01') or model == GetHashKey('s_m_y_hwaycop_01') or
           model == GetHashKey('s_m_m_hwaycop_01') or model == GetHashKey('s_f_y_sheriff_01')
end

-- Helper: find nearest police ped
local function findNearestPolice(pedCoords, maxDist)
    maxDist = maxDist or 40.0
    local nearestPed = nil
    local minDist = maxDist
    for _, otherPed in ipairs(GetGamePool('CPed')) do
        if DoesEntityExist(otherPed) and not IsEntityDead(otherPed) then
            if isPolicePed(otherPed) then
                local dist = #(pedCoords - GetEntityCoords(otherPed))
                if dist < minDist then
                    nearestPed = otherPed
                    minDist = dist
                end
            end
        end
    end
    return nearestPed, minDist
end

-- Helper: find nearest vehicle
local function findNearestVehicle(pedCoords, maxDist)
    maxDist = maxDist or 25.0
    local nearestVeh = nil
    local minDist = maxDist
    for _, veh in ipairs(GetGamePool('CVehicle')) do
        if DoesEntityExist(veh) then
            local dist = #(pedCoords - GetEntityCoords(veh))
            if dist < minDist then
                nearestVeh = veh
                minDist = dist
            end
        end
    end
    return nearestVeh, minDist
end

-- Riot protest: NPC walks to a spread-out position near riot center, raises fists, shouts
AINPC_Behavior.handlers.riot_protest = function(npc, decision)
    local ped = npc.handle
    if not ped or not DoesEntityExist(ped) then return end

    local riotCoords = decision.target or (decision.data and decision.data.riotCoords)
    if not riotCoords then return end

    -- Ensure riotCoords is a vector3
    local rc = vector3(riotCoords.x or riotCoords[1] or 0,
                       riotCoords.y or riotCoords[2] or 0,
                       riotCoords.z or riotCoords[3] or 30.0)

    -- Stop native AI and clear existing tasks
    SetBlockingOfNonTemporaryEvents(ped, true)
    ClearPedTasks(ped)

    -- Give the ped a unique spread-out position around the riot center
    local protestPos = getRiotPosition(ped, rc, 15.0)

    -- Walk to the spread-out position
    TaskGoToCoordAnyMeans(ped, protestPos.x, protestPos.y, protestPos.z, 1.8, 0, false, 1.0)

    -- After arriving, raise fists and shout periodically
    CreateThread(function()
        -- Wait until close to protest position
        local arrived = false
        local timeout = GetGameTimer() + 15000  -- 15s max to arrive
        while DoesEntityExist(ped) and not arrived do
            Wait(500)
            local pedCoords = GetEntityCoords(ped)
            if #(pedCoords - protestPos) < 3.0 then
                arrived = true
            elseif GetGameTimer() > timeout then
                arrived = true  -- give up waiting
            end
        end

        if not DoesEntityExist(ped) then return end

        -- Arrived — raise fists and shout
        SetPedFleeAttributes(ped, 0, false)
        SetPedCombatAttributes(ped, 46, true)  -- can fight
        TaskPutPedDirectlyIntoMelee(ped, 0, 0.0, 0.0, 0.0, 0)

        -- Periodically shout and gesture
        local shouts = { 'GENERIC_CURSE_HIGH', 'GENERIC_INSULT_HIGH', 'GENERIC_HOWDY' }
        while DoesEntityExist(ped) do
            Wait(math.random(2000, 5000))
            if not DoesEntityExist(ped) then break end
            PlayAmbientSpeech1(ped, shouts[math.random(1, #shouts)], 'SPEECH_PARAMS_SHOUTED')

            -- Check if still in riot
            if npc.state and npc.state.action and not string.find(npc.state.action, 'riot') then
                break
            end
        end
    end)
end

-- Riot chant: NPC stands still at a spread-out position and chants
AINPC_Behavior.handlers.riot_chant = function(npc, decision)
    local ped = npc.handle
    if not ped or not DoesEntityExist(ped) then return end

    local riotCoords = decision.target or (decision.data and decision.data.riotCoords)
    local rc = riotCoords and vector3(riotCoords.x or riotCoords[1] or 0,
                       riotCoords.y or riotCoords[2] or 0,
                       riotCoords.z or riotCoords[3] or 30.0) or GetEntityCoords(ped)

    SetBlockingOfNonTemporaryEvents(ped, true)
    ClearPedTasks(ped)

    -- Stand at a spread-out position, facing the riot center
    local chantPos = getRiotPosition(ped, rc, 10.0)
    TaskGoToCoordAnyMeans(ped, chantPos.x, chantPos.y, chantPos.z, 1.5, 0, false, 1.0)

    CreateThread(function()
        -- Wait until close to position
        local timeout = GetGameTimer() + 10000
        while DoesEntityExist(ped) do
            Wait(400)
            local pedCoords = GetEntityCoords(ped)
            if #(pedCoords - chantPos) < 2.5 or GetGameTimer() > timeout then break end
        end
        if not DoesEntityExist(ped) then return end

        -- Face the riot center
        local heading = math.atan2(rc.y - GetEntityCoords(ped).y, rc.x - GetEntityCoords(ped).x)
        SetEntityHeading(ped, heading * 180.0 / math.pi)

        -- Stand still and chant
        TaskStandStill(ped, 30000)

        -- Play angry chants and fist-pump
        local chants = {
            'GENERIC_CURSE_HIGH', 'GENERIC_INSULT_HIGH',
            'GENERIC_FRIGHTENED_HIGH', 'GENERIC_HOWDY',
        }
        RequestAnimDict('amb@world_human_hang_out_street@male_b@idle_a')

        while DoesEntityExist(ped) do
            Wait(math.random(2500, 5000))
            if not DoesEntityExist(ped) then break end
            PlayAmbientSpeech1(ped, chants[math.random(1, #chants)], 'SPEECH_PARAMS_SHOUTED')

            -- Fist pump animation
            if HasAnimDictLoaded('amb@world_human_hang_out_street@male_b@idle_a') then
                TaskPlayAnim(ped, 'amb@world_human_hang_out_street@male_b@idle_a',
                    'idle_b', 8.0, -4.0, 2000, 49, 0, false, false, false)
            end

            if npc.state and npc.state.action ~= 'riot_chant' then break end
        end
    end)
end

-- Riot throw: NPC throws a rock at police or a vehicle
AINPC_Behavior.handlers.riot_throw = function(npc, decision)
    local ped = npc.handle
    if not ped or not DoesEntityExist(ped) then return end

    SetBlockingOfNonTemporaryEvents(ped, true)
    ClearPedTasks(ped)

    local pedCoords = GetEntityCoords(ped)

    -- Find target: police first, then vehicle, then just throw in air
    local target, targetDist = findNearestPolice(pedCoords, 35.0)
    if not target then
        target, targetDist = findNearestVehicle(pedCoords, 25.0)
    end

    PlayAmbientSpeech1(ped, 'GENERIC_CURSE_HIGH', 'SPEECH_PARAMS_SHOUTED')

    if target then
        -- Face the target
        TaskTurnPedToFaceEntity(ped, target, 1500)
        Wait(800)

        if not DoesEntityExist(ped) then return end

        -- Load and play throw animation
        local throwDict = 'anim@mp_player_intupperthrow_mp_f'
        RequestAnimDict(throwDict)
        local loadTimeout = GetGameTimer() + 2000
        while not HasAnimDictLoaded(throwDict) and GetGameTimer() < loadTimeout do
            Wait(50)
        end

        if HasAnimDictLoaded(throwDict) then
            TaskPlayAnim(ped, throwDict, 'upperthrow', 8.0, -8.0, 2000, 48, 0, false, false, false)
        end

        -- Spawn and throw a rock after animation reaches throw point
        CreateThread(function()
            Wait(400)
            if not DoesEntityExist(ped) then return end

            local myCoords = GetEntityCoords(ped)
            local targetCoords = GetEntityCoords(target)
            local direction = targetCoords - myCoords
            local length = #(direction)
            if length > 0 then
                direction = direction / length
            end

            -- Spawn a rock prop
            local rockModel = GetHashKey('prop_rock_1_a')
            RequestModel(rockModel)
            local modelTimeout = GetGameTimer() + 2000
            while not HasModelLoaded(rockModel) and GetGameTimer() < modelTimeout do Wait(50) end

            if HasModelLoaded(rockModel) then
                local rock = CreateObject(rockModel,
                    myCoords.x, myCoords.y, myCoords.z + 1.0,
                    true, true, false)

                -- Apply force toward target
                ApplyForceToEntity(rock, 1,
                    direction.x * 60.0, direction.y * 60.0, direction.z * 30.0 + 15.0,
                    0, 0, 0, 0, true, true, true, false, true)

                -- Clean up rock after 8 seconds
                SetTimeout(8000, function()
                    if DoesEntityExist(rock) then
                        DeleteEntity(rock)
                    end
                end)
            end
        end)
    else
        -- No target — throw fist in air aggressively
        local dict = 'anim@mp_player_intupperthrow_mp_f'
        RequestAnimDict(dict)
        local loadTimeout = GetGameTimer() + 2000
        while not HasAnimDictLoaded(dict) and GetGameTimer() < loadTimeout do Wait(50) end
        if HasAnimDictLoaded(dict) then
            TaskPlayAnim(ped, dict, 'upperthrow', 8.0, -8.0, 2000, 48, 0, false, false, false)
        end
    end
end

-- Riot clash: NPC charges at police and fights, or attacks a vehicle
AINPC_Behavior.handlers.riot_clash = function(npc, decision)
    local ped = npc.handle
    if not ped or not DoesEntityExist(ped) then return end

    SetBlockingOfNonTemporaryEvents(ped, true)
    ClearPedTasks(ped)

    local pedCoords = GetEntityCoords(ped)

    -- Make the ped aggressive
    SetPedFleeAttributes(ped, 0, false)
    SetPedCombatAttributes(ped, 46, true)  -- CA_PED_CAN_FIGHT
    SetPedCombatAttributes(ped, 5, true)   -- CA_USE_VEHICLE
    SetPedCombatMovement(2)  -- CM_WILLCHASE
    SetPedAsEnemy(ped, false)  -- don't make enemy of player

    -- Find nearest police
    local targetPed, targetDist = findNearestPolice(pedCoords, 50.0)

    if targetPed then
        -- Charge at police and enter melee combat
        PlayAmbientSpeech1(ped, 'GENERIC_CURSE_HIGH', 'SPEECH_PARAMS_SHOUTED')

        -- Give the ped a weapon if they don't have one (fists only, but make them aggressive)
        SetPedCombatAttributes(ped, 46, true)
        SetPedCombatRange(ped, 1)  -- CR_NEAR

        -- Actually fight the police ped
        TaskPutPedDirectlyIntoMelee(ped, targetPed, 0.0, 0.0, 0.0, 0)

        -- Also set relationship so they actually attack
        -- The melee task should handle the fighting
    else
        -- No police — attack nearest vehicle (flip it, punch it)
        local veh, vehDist = findNearestVehicle(pedCoords, 20.0)
        if veh then
            PlayAmbientSpeech1(ped, 'GENERIC_CURSE_HIGH', 'SPEECH_PARAMS_SHOUTED')
            TaskTurnPedToFaceEntity(ped, veh, 1000)
            Wait(500)

            if DoesEntityExist(ped) then
                -- Play melee attack animation on the vehicle
                local dict = 'melee@unarmed@streamed_core_fps'
                RequestAnimDict(dict)
                local loadTimeout = GetGameTimer() + 2000
                while not HasAnimDictLoaded(dict) and GetGameTimer() < loadTimeout do Wait(50) end

                if HasAnimDictLoaded(dict) then
                    TaskPlayAnim(ped, dict, 'plyr_takedown_front_takedown',
                        8.0, -8.0, 2000, 48, 0, false, false, false)
                end

                -- Apply damage to vehicle
                CreateThread(function()
                    Wait(600)
                    if DoesEntityExist(ped) and DoesEntityExist(veh) then
                        -- Shake/damage the vehicle
                        local vehCoords = GetEntityCoords(veh)
                        ApplyForceToEntity(veh, 1,
                            (vehCoords.x - pedCoords.x) * 20.0,
                            (vehCoords.y - pedCoords.y) * 20.0,
                            10.0,
                            0, 0, 0, 0, true, true, true, false, true)
                    end
                end)
            end
        else
            -- No targets — just act aggressively in place
            PlayAmbientSpeech1(ped, 'GENERIC_CURSE_HIGH', 'SPEECH_PARAMS_SHOUTED')
            TaskPutPedDirectlyIntoMelee(ped, 0, 0.0, 0.0, 0.0, 0)
        end
    end
end

-- Riot flee: NPC runs away from police/danger
AINPC_Behavior.handlers.riot_flee = function(npc, decision)
    local ped = npc.handle
    if not ped or not DoesEntityExist(ped) then return end

    ClearPedTasks(ped)
    SetBlockingOfNonTemporaryEvents(ped, false)  -- allow native flee behavior

    local pedCoords = GetEntityCoords(ped)

    -- Find nearest police threat
    local policePed, policeDist = findNearestPolice(pedCoords, 30.0)

    if policePed then
        PlayAmbientSpeech1(ped, 'GENERIC_FRIGHTENED_HIGH', 'SPEECH_PARAMS_SHOUTED')
        TaskSmartFleeCoord(ped, GetEntityCoords(policePed), 80.0, -1, false)
    else
        -- No police — run in a random direction
        local angle = math.random() * math.pi * 2
        local fleeX = pedCoords.x + math.cos(angle) * 60.0
        local fleeY = pedCoords.y + math.sin(angle) * 60.0
        TaskSmartFleeCoord(ped, pedCoords.x, pedCoords.y, pedCoords.z, 80.0, -1, false)
    end
end

-- Riot incite: agitator NPC shouts and gestures to encourage others
AINPC_Behavior.handlers.riot_incite = function(npc, decision)
    local ped = npc.handle
    if not ped or not DoesEntityExist(ped) then return end

    SetBlockingOfNonTemporaryEvents(ped, true)
    ClearPedTasks(ped)
    TaskStandStill(ped, 10000)

    -- Load gesture animation
    local gestureDict = 'amb@world_human_hang_out_street@male_b@idle_a'
    RequestAnimDict(gestureDict)

    CreateThread(function()
        local inciteLines = {
            'GENERIC_CURSE_HIGH', 'GENERIC_INSULT_HIGH', 'GENERIC_HOWDY',
        }
        for i = 1, 5 do
            if not DoesEntityExist(ped) then break end
            Wait(math.random(1500, 3000))

            -- Shout
            PlayAmbientSpeech1(ped, inciteLines[math.random(1, #inciteLines)], 'SPEECH_PARAMS_SHOUTED')

            -- Aggressive gesture animation
            if HasAnimDictLoaded(gestureDict) then
                TaskPlayAnim(ped, gestureDict, 'idle_b', 8.0, -4.0, 2000, 49, 0, false, false, false)
            end
        end
    end)

    -- Notify server to add anger to nearby NPCs
    TriggerServerEvent('ai_npcs:server:riotIncite', npc.id, GetEntityCoords(ped))
end

-- ===========================
--  RIOT EVENT HANDLERS (client)
--  Receive riot events from server
-- ===========================

-- Riot started nearby
RegisterNetEvent('ai_npcs:client:riotStarted', function(riotData)
    if not riotData then return end

    AINPC_Utils.debug(('RIOT started nearby: %d participants at %s'):format(
        riotData.participantCount or 0, tostring(riotData.coords)))

    -- Show notification to player
    BeginTextCommandThefeedPost('STRING')
    AddTextComponentSubstringPlayerName('A riot has broken out nearby!')
    EndTextCommandThefeedPostTicker(false, true)
end)

-- Riot phase changed
RegisterNetEvent('ai_npcs:client:riotPhaseChanged', function(riotId, newPhase, coords)
    local phaseMessages = {
        protest = 'Protesters are gathering...',
        chant = 'The crowd is chanting loudly.',
        escalate = 'The protest is escalating! Objects are being thrown!',
        clash = 'Rioters are clashing with police!',
    }

    if phaseMessages[newPhase] then
        BeginTextCommandThefeedPost('STRING')
        AddTextComponentSubstringPlayerName(phaseMessages[newPhase])
        EndTextCommandThefeedPostTicker(false, true)
    end
end)

-- Riot dispersed
RegisterNetEvent('ai_npcs:client:riotDispersed', function(riotId, reason)
    local messages = {
        timeout = 'The riot has ended.',
        dispersed = 'The crowd has dispersed.',
    }
    if messages[reason] then
        BeginTextCommandThefeedPost('STRING')
        AddTextComponentSubstringPlayerName(messages[reason])
        EndTextCommandThefeedPostTicker(false, true)
    end
end)

-- Server directs an NPC to perform a riot action
RegisterNetEvent('ai_npcs:client:riotAction', function(npcId, action, riotCoords)
    local npc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[npcId]
    if not npc then return end
    if not npc.handle or not DoesEntityExist(npc.handle) then return end

    -- Only execute if this client has network ownership of the ped
    -- (prevents multiple clients from issuing conflicting tasks)
    if NetworkGetEntityIsNetworked(npc.handle) then
        local netOwner = NetworkGetEntityOwner(npc.handle)
        local myPlayer = PlayerId()
        if netOwner ~= myPlayer then return end
    end

    -- Create a decision and execute it
    local decision = {
        intent = action,
        target = riotCoords,
        data = { riotCoords = riotCoords },
    }

    AINPC_Behavior.executeDecision(npc, decision)
end)

-- ===========================
--  LOCAL UPDATE (Tier 1)
--  Rule-based behavior for Tier 1 NPCs without LLM
-- ===========================

function AINPC_Behavior.localUpdate(npc, perception)
    if not npc or not perception then return end
    if not npc.handle or not DoesEntityExist(npc.handle) then return end

    -- Cooldown check
    if not BehaviorState.updateCooldowns[npc.id] then
        BehaviorState.updateCooldowns[npc.id] = AINPC_Utils.createCooldown()
    end
    local cd = BehaviorState.updateCooldowns[npc.id]
    if cd:isOnCooldown('update') then return end
    cd:set('update', 5000)  -- 5 second cooldown for rule-based updates

    -- Get personality reaction bias
    local bias = npc.identity and npc.identity.reactionBias or {}

    -- === NPC-VS-NPC COMBAT (highest priority) ===
    -- Check for hostile AI NPCs nearby and engage them
    if perception.npcs_nearby and #perception.npcs_nearby > 0 then
        local myFaction = AINPC_Personalities.getFaction(npc)
        local myCoords = GetEntityCoords(npc.handle)
        local closestHostile = nil
        local closestDist = math.huge

        for _, nearbyNpc in ipairs(perception.npcs_nearby) do
            if nearbyNpc.hostile and not nearbyNpc.dead then
                -- Double-check faction hostility
                if AINPC_Personalities.areFactionsHostile(myFaction, nearbyNpc.faction) then
                    -- Verify the target NPC still exists and is alive
                    local targetNpc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[nearbyNpc.npcId]
                    if targetNpc then
                        local targetHandle = targetNpc.handle
                        -- Try to resolve handle if not cached
                        if not targetHandle or not DoesEntityExist(targetHandle) then
                            if targetNpc.coords then
                                local searchCoords = vector3(targetNpc.coords.x, targetNpc.coords.y, targetNpc.coords.z)
                                local peds = GetGamePool('CPed')
                                for _, p in ipairs(peds) do
                                    if DoesEntityExist(p) and not IsEntityDead(p) then
                                        if #(GetEntityCoords(p) - searchCoords) < 3.0 then
                                            targetHandle = p
                                            targetNpc.handle = p
                                            break
                                        end
                                    end
                                end
                            end
                        end
                        if targetHandle and DoesEntityExist(targetHandle) and not IsEntityDead(targetHandle) then
                            local dist = #(myCoords - GetEntityCoords(targetHandle))
                            if dist < closestDist then
                                closestHostile = nearbyNpc
                                closestDist = dist
                            end
                        end
                    end
                end
            end
        end

        if closestHostile then
            -- Only attack if not already attacking this target
            local currentAction = npc.state.action or ''
            if currentAction ~= 'attack_npc' or npc.state.lastDecision == nil or
               npc.state.lastDecision.targetNpcId ~= closestHostile.npcId then
                -- Determine if NPC should attack or flee based on courage
                local traits = npc.identity and npc.identity.traits or {}
                local courage = traits.courage or 30
                local aggression = traits.aggression or 30

                -- Combat-oriented personalities always attack
                local pType = npc.personalityType or 'friendly_civilian'
                local shouldAttack = false
                if pType == 'police_officer' or pType == 'gang_member' or pType == 'criminal' then
                    shouldAttack = true
                elseif pType == 'aggressive_civilian' and aggression > 50 then
                    shouldAttack = true
                elseif courage > 50 and aggression > 40 then
                    shouldAttack = true
                elseif closestDist < 10.0 then
                    -- Very close hostile — fight or flight
                    shouldAttack = courage > 25
                end

                if shouldAttack then
                    AINPC_Behavior.executeDecision(npc, {
                        intent = 'attack_npc',
                        targetNpcId = closestHostile.npcId,
                        emotion = 'angry',
                        confidence = 0.9,
                    })
                else
                    -- Flee from hostile
                    AINPC_Behavior.executeDecision(npc, {
                        intent = 'run',
                        emotion = 'fearful',
                        confidence = 0.8,
                    })
                end
            end
            return  -- combat decision made, skip rest
        end
    end

    -- React to gunshots
    if perception.gunshots_detected then
        local reaction = bias.gunshot or 'flee'
        -- Map reactionBias values to valid actions
        local gunshotActionMap = {
            flee = 'run',
            panic_flee = 'run',
            take_cover_then_fight = math.random() < 0.5 and 'hide' or 'defend',
            flee_call_police = math.random() < 0.5 and 'run' or 'call_police',
            fight_or_flee = math.random() < 0.5 and 'attack' or 'run',
            fight = 'attack',
            respond_code3 = 'patrol',
            assess_profit = 'investigate',
            wait_for_safe = 'hide',
            ignore_focus_fire = 'idle',
            drive_away = 'drive_away',
            hide_in_shop = 'hide',
            duck_call_police = math.random() < 0.5 and 'hide' or 'call_police',
            call_police_take_cover = math.random() < 0.5 and 'call_police' or 'hide',
            flee_call_security = math.random() < 0.5 and 'run' or 'call_police',
            film_from_distance = 'observe',
        }
        reaction = gunshotActionMap[reaction] or 'run'
        if reaction ~= npc.state.action then
            AINPC_Behavior.executeDecision(npc, {
                intent = reaction,
                emotion = 'fearful',
                confidence = 0.8,
            })
        end
        return
    end

    -- React to visible weapons
    if perception.weapon_visible then
        local personality = npc.identity or {}
        if personality.traits and personality.traits.courage and personality.traits.courage < 30 then
            AINPC_Behavior.executeDecision(npc, {
                intent = 'hide',
                emotion = 'fearful',
                confidence = 0.7,
            })
        end
        return
    end

    -- React to crimes
    if perception.crime_detected then
        local reaction = bias.crime or 'ignore'
        -- Map reactionBias values to valid actions
        -- reactionBias values are behavioral descriptors, not direct actions
        local crimeActionMap = {
            ignore = 'idle',
            ignore_or_report = math.random() < 0.5 and 'report_crime' or 'idle',
            hide = 'hide',
            join_or_watch = math.random() < 0.3 and 'investigate' or 'idle',
            report_if_safe = math.random() < 0.5 and 'call_police' or 'idle',
            join = 'investigate',
            participate = 'investigate',
            intervene = 'investigate',
            ignore_or_extort = math.random() < 0.3 and 'investigate' or 'idle',
            treat_injured = 'help',
            ignore_if_not_fire = 'idle',
            drive_away = 'drive_away',
            call_police_if_safe = math.random() < 0.5 and 'call_police' or 'idle',
            kick_out_or_ignore = math.random() < 0.3 and 'investigate' or 'idle',
            confront_or_report = math.random() < 0.5 and 'investigate' or 'report_crime',
            call_police = 'call_police',
            document = 'observe',
            sell_info_to_police = 'call_police',
        }
        reaction = crimeActionMap[reaction] or 'idle'
        if reaction ~= 'idle' and reaction ~= npc.state.action then
            AINPC_Behavior.executeDecision(npc, {
                intent = reaction,
                emotion = 'suspicious',
                confidence = 0.6,
            })
        end
        return
    end

    -- Default: idle
    if npc.state.action ~= 'idle' and math.random() < 0.1 then
        AINPC_Behavior.executeDecision(npc, {
            intent = 'idle',
            emotion = 'neutral',
            confidence = 0.5,
        })
    end
end

-- ===========================
--  CLEAR BEHAVIOR
-- ===========================

function AINPC_Behavior.clearBehavior(npcId)
    local behavior = BehaviorState.activeBehaviors[npcId]
    if behavior then
        -- Don't cancel tasks here; let them complete naturally
        -- unless explicitly clearing
    end
    BehaviorState.activeBehaviors[npcId] = nil
end

-- Get current behavior for an NPC
function AINPC_Behavior.getCurrentBehavior(npcId)
    return BehaviorState.activeBehaviors[npcId]
end

-- ===========================
--  CLEANUP LOOP
--  Removes stale behaviors
-- ===========================

CreateThread(function()
    while true do
        Wait(30000)
        local now = GetGameTimer()
        for npcId, behavior in pairs(BehaviorState.activeBehaviors) do
            -- Remove behaviors older than 60 seconds
            if now - behavior.startTime > 60000 then
                BehaviorState.activeBehaviors[npcId] = nil
            end
        end
    end
end)

-- ===========================
--  BRAIN DECISION HANDLER
--  Receives decisions from the server-side Brain and executes them
--  Reports completion back to the server
-- ===========================

RegisterNetEvent('ai_npcs:client:executeBrainDecision', function(npcId, data)
    local npc = AINPC_NPCManager and AINPC_NPCManager.getNPC(npcId)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then
        -- Report failure
        TriggerServerEvent('ai_npcs:server:actionComplete', npcId, { success = false, reason = 'npc_not_found' })
        return
    end

    local decision = data and data.decision
    local goal = data and data.goal
    if not decision then return end

    -- Store goal info on the NPC for tracking
    npc.currentGoal = goal
    npc.state = npc.state or {}
    npc.state.action = decision.intent
    npc.state.emotion = decision.emotion or npc.state.emotion
    npc.state.lastDecision = decision

    -- Job/brain NPCs must be able to take control from GTA ambient tasks
    -- (and from idle animation resources). Only do this when we actually have
    -- a brain decision, so ordinary peds keep their normal GTA behaviour.
    if npc.tier and npc.tier >= 2 then
        SetBlockingOfNonTemporaryEvents(npc.handle, true)
        ClearPedSecondaryTask(npc.handle)
    end

    -- Execute the decision using existing behavior handlers
    AINPC_Behavior.executeDecision(npc, decision)

    -- Track the behavior for completion reporting
    BehaviorState.activeBehaviors[npcId] = {
        action = decision.intent,
        startTime = GetGameTimer(),
        goal = goal,
        decision = decision,
    }

    -- Show dialogue if present (for nearby players to see)
    if decision.dialogue and decision.dialogue ~= '' then
        AINPC_Behavior._showNPCDialogue(npc, decision.dialogue)
    end
end)

-- Show NPC dialogue as subtitle text for nearby players
function AINPC_Behavior._showNPCDialogue(npc, text)
    if not npc or not npc.handle then return end
    local coords = GetEntityCoords(npc.handle)
    local playerPed = PlayerPedId()
    local playerCoords = GetEntityCoords(playerPed)
    local dist = #(coords - playerCoords)

    -- Only show if player is within hearing range
    if dist < 15.0 then
        local name = npc.identity and npc.identity.name or 'NPC'
        BeginTextCommandThefeedPost('STRING')
        AddTextComponentSubstringPlayerName(name .. ': ' .. text)
        EndTextCommandThefeedPostTicker(false, false)
    end
end

-- ===========================
--  ACTION COMPLETION REPORTER
--  Monitors active behaviors and reports completion to server
-- ===========================

CreateThread(function()
    while true do
        Wait(2000)  -- check every 2 seconds
        local now = GetGameTimer()

        for npcId, behavior in pairs(BehaviorState.activeBehaviors) do
            local npc = AINPC_NPCManager and AINPC_NPCManager.getNPC(npcId)
            if not npc or not npc.handle or not DoesEntityExist(npc.handle) then
                -- NPC gone, report as failed
                TriggerServerEvent('ai_npcs:server:actionComplete', npcId, {
                    success = false,
                    reason = 'npc_despawned',
                })
                BehaviorState.activeBehaviors[npcId] = nil
            else
                -- Check if action is complete
                local action = behavior.action
                local elapsed = now - behavior.startTime

                -- Action-specific completion checks
                local isComplete = false
                local success = true

                if action == 'idle' or action == 'observe' then
                    -- These complete after a short time
                    if elapsed > 5000 then isComplete = true end
                elseif action == 'run' or action == 'flee' or action == 'walk_away' then
                    -- Complete when far from threat or after timeout
                    if elapsed > 15000 then
                        isComplete = true
                        success = true  -- escaped
                    end
                elseif action == 'hide' then
                    if elapsed > 10000 then isComplete = true end
                elseif action == 'call_police' then
                    if elapsed > 3000 then isComplete = true end
                elseif action == 'eat' or action == 'drink' or action == 'shop' then
                    if elapsed > 8000 then isComplete = true end
                elseif action == 'go_home' or action == 'go_to_work' then
                    -- These are long-running; complete after 60s or when reached
                    if elapsed > 60000 then
                        isComplete = true
                        success = true
                    end
                elseif action == 'patrol' or action == 'guard' then
                    -- Patrols complete after a circuit
                    if elapsed > 30000 then isComplete = true end
                elseif action == 'talk' or action == 'meet_npc' or action == 'talk_npc' then
                    if elapsed > 12000 then isComplete = true end
                elseif action == 'smoke' then
                    if elapsed > 20000 then isComplete = true end
                elseif action == 'work' then
                    if elapsed > 15000 then isComplete = true end
                elseif action == 'beg' then
                    if elapsed > 15000 then isComplete = true end
                elseif action == 'investigate' then
                    if elapsed > 20000 then isComplete = true end
                elseif action:find('riot_') then
                    -- Riot actions: longer duration, don't auto-complete quickly
                    if action == 'riot_flee' then
                        if elapsed > 15000 then isComplete = true end
                    elseif action == 'riot_throw' then
                        if elapsed > 5000 then isComplete = true end
                    elseif action == 'riot_clash' then
                        if elapsed > 15000 then isComplete = true end
                    elseif action == 'riot_incite' then
                        if elapsed > 10000 then isComplete = true end
                    else
                        -- protest/chant: keep going for 30 seconds
                        if elapsed > 30000 then isComplete = true end
                    end
                else
                    -- Default: complete after 10 seconds
                    if elapsed > 10000 then isComplete = true end
                end

                -- Global timeout: 2 minutes max for any action
                if elapsed > 120000 then
                    isComplete = true
                    success = false
                end

                if isComplete then
                    TriggerServerEvent('ai_npcs:server:actionComplete', npcId, {
                        success = success,
                        action = action,
                        elapsed = elapsed,
                    })
                    BehaviorState.activeBehaviors[npcId] = nil
                end
            end
        end
    end
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('ExecuteDecision', function(npc, decision)
    AINPC_Behavior.executeDecision(npc, decision)
end)

exports('LocalUpdate', function(npc, perception)
    AINPC_Behavior.localUpdate(npc, perception)
end)

exports('ClearBehavior', function(npcId)
    AINPC_Behavior.clearBehavior(npcId)
end)

_G.AINPC_Behavior = AINPC_Behavior
