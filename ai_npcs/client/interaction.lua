-- ============================================================
--  AI NPCs — Client Interaction System
--  Handles player-to-NPC interactions and conversations
-- ============================================================

AINPC_Interaction = {}

local InteractionState = {
    activeConversations = {},    -- [npcId] = { history, startTime, mode }
    interactionCooldown = nil,
    promptShown = false,
    currentTargetNPC = nil,
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    InteractionState.interactionCooldown = AINPC_Utils.createCooldown()

    -- Interaction prompt loop
    CreateThread(function()
        while true do
            Wait(500)
            AINPC_Interaction._updatePrompt()
        end
    end)

    -- Key binding for interaction
    RegisterCommand('aitalk', function()
        AINPC_Interaction.startConversation()
    end)
    RegisterKeyMapping('aitalk', 'Talk to AI NPC', 'keyboard', 'E')

    -- Key binding for threatening
    RegisterCommand('aithreaten', function()
        AINPC_Interaction.interactWithNPC('threaten')
    end)
    RegisterKeyMapping('aithreaten', 'Threaten AI NPC', 'keyboard', 'H')

    -- Key binding for helping
    RegisterCommand('aihelp', function()
        AINPC_Interaction.interactWithNPC('helped')
    end)

    AINPC_Utils.log('Interaction system initialized')
end)

-- ===========================
--  PROMPT SYSTEM
--  Shows interaction prompt when near an AI NPC
-- ===========================

function AINPC_Interaction._updatePrompt()
    local playerPed = PlayerPedId()
    local playerCoords = GetEntityCoords(playerPed)

    -- Find nearest AI NPC within interaction range
    local nearestNPC = nil
    local nearestDist = 3.0  -- interaction range

    if AINPC_ClientNPCs then
        for npcId, npc in pairs(AINPC_ClientNPCs.npcs) do
            if npc.tier >= 2 and npc.handle and DoesEntityExist(npc.handle) then
                local dist = #(playerCoords - GetEntityCoords(npc.handle))
                if dist < nearestDist then
                    nearestNPC = npc
                    nearestDist = dist
                end
            end
        end
    end

    if nearestNPC then
        InteractionState.currentTargetNPC = nearestNPC
        -- Show prompt
        if not InteractionState.promptShown then
            InteractionState.promptShown = true
        end
        -- Draw prompt
        AINPC_Interaction._drawPrompt(nearestNPC)
    else
        InteractionState.currentTargetNPC = nil
        InteractionState.promptShown = false
    end
end

function AINPC_Interaction._drawPrompt(npc)
    local coords = GetEntityCoords(npc.handle)
    local text = '[E] Talk'
    if npc.identity and npc.identity.name then
        text = '[E] Talk to ' .. npc.identity.name
    end

    AINPC_Utils.drawText3D(coords.x, coords.y, coords.z + 1.1, text, 0.35, 255, 255, 255, 255)
end

-- ===========================
--  CONVERSATION SYSTEM
-- ===========================

function AINPC_Interaction.startConversation()
    local npc = InteractionState.currentTargetNPC
    if not npc then return end

    -- Check cooldown
    local cooldownKey = 'talk_' .. npc.id
    if InteractionState.interactionCooldown:isOnCooldown(cooldownKey) then
        return
    end
    InteractionState.interactionCooldown:set(cooldownKey, AINPC_Config.safety.playerInteractionCooldown * 1000)

    -- Start conversation
    if not InteractionState.activeConversations[npc.id] then
        InteractionState.activeConversations[npc.id] = {
            history = {},
            startTime = GetGameTimer(),
            mode = 'chat',
        }
    end

    local convo = InteractionState.activeConversations[npc.id]

    -- Notify server of interaction
    TriggerServerEvent('ai_npcs:server:interaction', npc.id, 'talked_neutral', {})

    -- Request AI response
    TriggerServerEvent('ai_npcs:server:requestDecision', npc.id, {
        playerAction = 'talk',
        conversationHistory = convo.history,
    })

    -- Open chat input for player
    AINPC_Interaction._openChatInput(npc)
end

function AINPC_Interaction._openChatInput(npc)
    -- Display text entry for player to type a message
    DisplayOnscreenKeyboard(1, 'Say to ' .. (npc.identity and npc.identity.name or 'NPC'), '', '', '', '', '', 100)
    while UpdateOnscreenKeyboard() ~= 1 and UpdateOnscreenKeyboard() ~= 2 do
        Wait(0)
    end
    if UpdateOnscreenKeyboard() == 1 then
        local message = GetOnscreenKeyboardResult()
        if message and #message > 0 then
            AINPC_Interaction.sendMessage(npc, message)
        end
    end
end

function AINPC_Interaction.sendMessage(npc, message)
    if not npc or not message then return end

    local convo = InteractionState.activeConversations[npc.id]
    if not convo then
        convo = {
            history = {},
            startTime = GetGameTimer(),
            mode = 'chat',
        }
        InteractionState.activeConversations[npc.id] = convo
    end

    -- Add player message to history
    convo.history[#convo.history + 1] = {
        speaker = 'Player',
        text = message,
    }

    -- Limit history length
    if #convo.history > AINPC_Config.llm.maxConversationHistory * 2 then
        table.remove(convo.history, 1)
    end

    -- Request AI response
    TriggerServerEvent('ai_npcs:server:requestDecision', npc.id, {
        playerAction = 'talk',
        playerMessage = message,
        conversationHistory = convo.history,
    })
end

-- ===========================
--  QUICK INTERACTIONS
--  Non-conversation interactions
-- ===========================

function AINPC_Interaction.interactWithNPC(interactionType)
    local npc = InteractionState.currentTargetNPC
    if not npc then return end

    -- Check cooldown
    local cooldownKey = interactionType .. '_' .. npc.id
    if InteractionState.interactionCooldown:isOnCooldown(cooldownKey) then
        return
    end
    InteractionState.interactionCooldown:set(cooldownKey, AINPC_Config.safety.playerInteractionCooldown * 1000)

    -- Notify server
    TriggerServerEvent('ai_npcs:server:interaction', npc.id, interactionType, {})

    -- Request AI decision
    TriggerServerEvent('ai_npcs:server:requestDecision', npc.id, {
        playerAction = interactionType,
    })

    AINPC_Utils.debug(('Interaction: %s with NPC %s'):format(interactionType, npc.id))
end

-- ===========================
--  CONVERSATION MANAGEMENT
-- ===========================

function AINPC_Interaction.endConversation(npcId)
    InteractionState.activeConversations[npcId] = nil
end

function AINPC_Interaction.getConversation(npcId)
    return InteractionState.activeConversations[npcId]
end

-- Auto-end conversations after inactivity
CreateThread(function()
    while true do
        Wait(30000)
        local now = GetGameTimer()
        for npcId, convo in pairs(InteractionState.activeConversations) do
            -- End conversations inactive for 2 minutes
            if now - (convo.lastActivity or convo.startTime) > 120000 then
                InteractionState.activeConversations[npcId] = nil
            end
        end
    end
end)

-- ===========================
--  SERVER RESPONSE HANDLER
--  (Additional handler for conversation responses)
-- ===========================

RegisterNetEvent('ai_npcs:client:conversationResponse', function(npcId, response)
    local npc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[npcId]
    if not npc then return end

    local convo = InteractionState.activeConversations[npcId]
    if convo then
        -- Add NPC response to history
        convo.history[#convo.history + 1] = {
            speaker = 'NPC',
            text = response.dialogue or '...',
        }
        convo.lastActivity = GetGameTimer()
    end

    -- Display dialogue
    if response.dialogue and response.dialogue ~= '' then
        if AINPC_ClientManager then
            AINPC_ClientManager.showDialogue(npc, response.dialogue)
        end

        -- If voice/TTS is enabled, make the NPC speak the dialogue
        if AINPC_Voice and AINPC_Voice.isEnabled() then
            AINPC_Voice.speak(npc, response.dialogue)
        end
    end
end)

-- ===========================
--  GIVE ITEM / GIFT
-- ===========================

RegisterCommand('aigift', function()
    local npc = InteractionState.currentTargetNPC
    if not npc then return end
    AINPC_Interaction.interactWithNPC('gifted')
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('StartConversation', function()
    AINPC_Interaction.startConversation()
end)

exports('SendMessage', function(npc, message)
    AINPC_Interaction.sendMessage(npc, message)
end)

exports('InteractWithNPC', function(interactionType)
    AINPC_Interaction.interactWithNPC(interactionType)
end)

exports('EndConversation', function(npcId)
    AINPC_Interaction.endConversation(npcId)
end)

_G.AINPC_Interaction = AINPC_Interaction
