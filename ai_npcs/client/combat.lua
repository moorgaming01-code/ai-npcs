-- ============================================================
--  AI NPCs — Client Combat System
--  Handles NPC combat behavior, force escalation, and tactics
-- ============================================================

AINPC_Combat = {}

local CombatState = {
    activeCombats = {},        -- [npcId] = { target, startTime, forceLevel, lastAttack }
    weaponLoadouts = {},       -- personality-based weapon assignments
}

-- Expose state for cleanup by perception system
AINPC_Combat._state = CombatState

-- ===========================
--  WEAPON LOADOUTS BY PERSONALITY
-- ===========================

AINPC_Combat.weaponLoadouts = {
    -- Civilians: unarmed or melee
    friendly_civilian = { 'WEAPON_UNARMED' },
    nervous_civilian = { 'WEAPON_UNARMED' },
    aggressive_civilian = { 'WEAPON_UNARMED', 'WEAPON_KNIFE', 'WEAPON_BAT' },
    businessman = { 'WEAPON_UNARMED' },
    shopkeeper = { 'WEAPON_UNARMED', 'WEAPON_PISTOL' },
    security_guard = { 'WEAPON_PISTOL', 'WEAPON_NIGHTSTICK' },

    -- Criminals
    criminal = { 'WEAPON_PISTOL', 'WEAPON_KNIFE', 'WEAPON_MICROSMG' },
    gang_member = { 'WEAPON_PISTOL', 'WEAPON_SMG', 'WEAPON_KNIFE' },

    -- Police: escalating force
    police_officer = { 'WEAPON_PISTOL', 'WEAPON_NIGHTSTICK', 'WEAPON_STUNGUN' },
    corrupt_officer = { 'WEAPON_PISTOL', 'WEAPON_NIGHTSTICK' },

    -- Emergency (non-combatant)
    paramedic = { 'WEAPON_UNARMED' },
    firefighter = { 'WEAPON_UNARMED', 'WEAPON_FIREEXTINGUISHER' },
}

-- ===========================
--  ENGAGE IN COMBAT
-- ===========================

function AINPC_Combat.engage(npc, targetPed, forceLevel)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end
    if not targetPed or not DoesEntityExist(targetPed) then return end

    forceLevel = forceLevel or 1

    -- Equip appropriate weapon
    AINPC_Combat._equipWeapon(npc, forceLevel)

    -- Start combat task
    if forceLevel >= 3 then
        -- Lethal force
        TaskCombatPed(npc.handle, targetPed, 0, 16)
    elseif forceLevel == 2 then
        -- Non-lethal (taser)
        GiveWeaponToPed(npc.handle, GetHashKey('WEAPON_STUNGUN'), 100, false, true)
        TaskCombatPed(npc.handle, targetPed, 0, 16)
    else
        -- Melee
        TaskPutPedDirectlyIntoMelee(npc.handle, targetPed, 0.0, -1.0, 0.0, false)
    end

    -- Track combat state
    CombatState.activeCombats[npc.id] = {
        target = targetPed,
        startTime = GetGameTimer(),
        forceLevel = forceLevel,
        lastAttack = GetGameTimer(),
    }

    AINPC_Utils.debug(('NPC %s engaged combat (force level %d)'):format(npc.id, forceLevel))
end

-- Equip weapon based on personality and force level
function AINPC_Combat._equipWeapon(npc, forceLevel)
    local personalityType = npc.personalityType or 'friendly_civilian'
    local loadout = AINPC_Combat.weaponLoadouts[personalityType] or { 'WEAPON_UNARMED' }

    local weapon
    if forceLevel >= 3 and #loadout > 1 then
        -- Use most powerful weapon
        weapon = loadout[#loadout]
    elseif forceLevel == 2 then
        -- Non-lethal
        weapon = 'WEAPON_STUNGUN'
    elseif forceLevel == 1 then
        -- Melee
        weapon = loadout[1]
    else
        weapon = 'WEAPON_UNARMED'
    end

    if weapon ~= 'WEAPON_UNARMED' then
        local weaponHash = GetHashKey(weapon)
        GiveWeaponToPed(npc.handle, weaponHash, 100, false, true)
        SetCurrentPedWeapon(npc.handle, weaponHash, true)
    end
end

-- ===========================
--  FORCE ESCALATION
-- ===========================

function AINPC_Combat.escalateForce(npc)
    local combat = CombatState.activeCombats[npc.id]
    if not combat then return end

    local currentLevel = combat.forceLevel
    local newLevel = math.min(3, currentLevel + 1)

    if newLevel ~= currentLevel then
        combat.forceLevel = newLevel
        AINPC_Combat._equipWeapon(npc, newLevel)

        -- Re-engage with new force level
        if DoesEntityExist(combat.target) then
            TaskCombatPed(npc.handle, combat.target, 0, 16)
        end

        AINPC_Utils.debug(('NPC %s escalated to force level %d'):format(npc.id, newLevel))
    end
end

-- ===========================
--  DISENGAGE
-- ===========================

function AINPC_Combat.disengage(npc)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end

    -- Clear combat task
    ClearPedTasks(npc.handle)

    -- Remove weapons (return to civilian state)
    if npc.personalityType ~= 'police_officer' and npc.personalityType ~= 'gang_member' and npc.personalityType ~= 'criminal' then
        RemoveAllPedWeapons(npc.handle, false)
    end

    CombatState.activeCombats[npc.id] = nil
end

-- ===========================
--  COVER SYSTEM
-- ===========================

function AINPC_Combat.takeCover(npc, threatCoords)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end

    local pedCoords = GetEntityCoords(npc.handle)

    -- Use native cover task - ped finds nearest cover from threat
    TaskPutPedDirectlyIntoCover(npc.handle, threatCoords.x, threatCoords.y, threatCoords.z, -1, false, 0, false, false)

    -- Fallback: if ped hasn't moved after 3 seconds, cower
    SetTimeout(3000, function()
        if DoesEntityExist(npc.handle) then
            local currentCoords = GetEntityCoords(npc.handle)
            if #(currentCoords - pedCoords) < 2.0 then
                TaskCower(npc.handle, 5000)
            end
        end
    end)
end

-- ===========================
--  SUPPRESSION FIRE
-- ===========================

function AINPC_Combat.suppressingFire(npc, targetCoords)
    if not npc or not npc.handle or not DoesEntityExist(npc.handle) then return end

    -- Ensure NPC has a firearm
    local weapon = GetSelectedPedWeapon(npc.handle)
    if weapon == GetHashKey('WEAPON_UNARMED') then
        AINPC_Combat._equipWeapon(npc, 3)
    end

    -- Shoot at target area
    TaskShootAtCoord(npc.handle, targetCoords.x, targetCoords.y, targetCoords.z, 5000, 'FIRING_PATTERN_BURST_FIRE')
end

-- ===========================
--  COMBAT MONITORING
-- ===========================

CreateThread(function()
    while true do
        Wait(5000)

        for npcId, combat in pairs(CombatState.activeCombats) do
            local npc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[npcId]
            if not npc or not npc.handle or not DoesEntityExist(npc.handle) then
                CombatState.activeCombats[npcId] = nil
            elseif IsEntityDead(npc.handle) then
                -- NPC died in combat
                CombatState.activeCombats[npcId] = nil
                AINPC_Utils.debug('NPC ' .. npcId .. ' died in combat')
            elseif not DoesEntityExist(combat.target) or IsEntityDead(combat.target) then
                -- Target eliminated or gone
                AINPC_Combat.disengage(npc)
            else
                -- Check if should escalate
                local now = GetGameTimer()
                if now - combat.lastAttack > 15000 and combat.forceLevel < 3 then
                    -- If combat lasting > 15s, consider escalation
                    if math.random() < 0.3 then
                        AINPC_Combat.escalateForce(npc)
                    end
                end
                combat.lastAttack = now
            end
        end
    end
end)

-- ===========================
--  GROUP COMBAT
--  Multiple NPCs coordinate against a target
-- ===========================

function AINPC_Combat.groupEngage(npcIds, targetPed)
    if not npcIds or #npcIds == 0 then return end

    -- Assign roles: some flank, some suppress
    for i, npcId in ipairs(npcIds) do
        local npc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[npcId]
        if npc and npc.handle and DoesEntityExist(npc.handle) then
            if i <= #npcIds / 2 then
                -- Frontal assault
                AINPC_Combat.engage(npc, targetPed, 3)
            else
                -- Flanking maneuver
                local targetCoords = GetEntityCoords(targetPed)
                local pedCoords = GetEntityCoords(npc.handle)
                local flankAngle = (i % 2 == 0) and 1 or -1
                local flankCoords = vector3(
                    targetCoords.x + flankAngle * 15.0,
                    targetCoords.y + 15.0,
                    targetCoords.z
                )
                AINPC_Navigation.runTo(npc, flankCoords)
                SetTimeout(5000, function()
                    if DoesEntityExist(npc.handle) and DoesEntityExist(targetPed) then
                        AINPC_Combat.engage(npc, targetPed, 3)
                    end
                end)
            end
        end
    end
end

-- ===========================
--  EXPORTS
-- ===========================

exports('Engage', function(npc, targetPed, forceLevel)
    AINPC_Combat.engage(npc, targetPed, forceLevel)
end)

exports('Disengage', function(npc)
    AINPC_Combat.disengage(npc)
end)

exports('TakeCover', function(npc, threatCoords)
    AINPC_Combat.takeCover(npc, threatCoords)
end)

exports('GroupEngage', function(npcIds, targetPed)
    AINPC_Combat.groupEngage(npcIds, targetPed)
end)

_G.AINPC_Combat = AINPC_Combat
