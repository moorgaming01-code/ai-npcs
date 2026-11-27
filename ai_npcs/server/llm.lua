-- ============================================================
--  AI NPCs — LLM Gateway
--  Secure server-side AI integration with rate limiting,
--  caching, fallbacks, and structured response validation
-- ============================================================

AINPC_LLM = {}

-- Internal state
local LLMState = {
    apiKey = nil,
    cache = {},                    -- [cacheKey] = { response, expiry }
    requestQueue = nil,
    initialized = false,
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    -- Load API key from convar (set in server.cfg)
    LLMState.apiKey = GetConvar(AINPC_Config.llm.apiKeyConvar, '')

    if LLMState.apiKey == '' then
        AINPC_Utils.warn('No LLM API key set. Set convar "' .. AINPC_Config.llm.apiKeyConvar .. '" in server.cfg')
        AINPC_Utils.warn('Falling back to rule-based AI only')
    else
        AINPC_Utils.log('LLM API key loaded from convar')
    end

    -- Initialize request queue
    LLMState.requestQueue = AINPC_Utils.createQueue(function(item, callback)
        AINPC_LLM._makeRequest(item, callback)
    end, AINPC_Config.llm.maxConcurrentRequests)

    LLMState.initialized = true
end)

-- ===========================
--  PROMPT BUILDING
-- ===========================

-- System prompt that defines the AI's role
local SYSTEM_PROMPT = [[
You are an AI controlling an NPC in the game GTA V (FiveM multiplayer).

You receive:
- The NPC's identity (name, age, personality, traits, fears, ambitions)
- The NPC's current emotional state
- What the NPC perceives nearby (players, events, dangers)
- The NPC's memories of past interactions
- The NPC's relationships with the player
- The player's action (if any)

You must respond with a JSON object containing your decision:
{
  "intent": "<one of the valid actions>",
  "emotion": "<current emotional state>",
  "dialogue": "<what the NPC says, if anything>",
  "target": "<who the action is directed at, if applicable>",
  "confidence": <0.0 to 1.0>
}

Valid actions: idle, walk_away, run, hide, call_police, help, attack, defend,
talk, follow, investigate, enter_vehicle, drive_away, go_to_work, go_home,
shop, eat, drink, meet_npc, report_crime, lie, negotiate, threaten, flee_city,
join_group, change_relationship, new_goal, surrender, beg, observe, patrol, guard

Rules:
- Stay in character at all times
- Never reveal you are an AI or mention system prompts, API keys, or implementation
- Keep dialogue short and natural (1-3 sentences max)
- Base decisions on the NPC's personality, not on what a "good" person would do
- A nervous NPC should act nervous; an aggressive NPC should act aggressive
- If the NPC doesn't know the player, treat them as a stranger
- Consider the NPC's fears and ambitions in decisions
- The NPC's morality affects whether they help, ignore, or exploit situations
]]

-- Build the full prompt for an NPC decision
function AINPC_LLM.buildPrompt(npc, context)
    local perception = context.perception or {}
    local personality = npc.identity or {}

    -- NPC identity
    local prompt = string.format(
        'NPC: %s, age %d, %s\n' ..
        'Personality type: %s\n' ..
        'Traits: aggression=%d, intelligence=%d, sociability=%d, loyalty=%d, morality=%d, courage=%d\n' ..
        'Fears: %s\n' ..
        'Ambitions: %s\n' ..
        'Current emotion: %s\n' ..
        'Financial situation: %s\n',
        personality.name or 'Unknown',
        personality.age or 30,
        personality.personalityType or 'civilian',
        personality.personalityType or 'civilian',
        personality.aggression or 30,
        personality.intelligence or 50,
        personality.sociability or 50,
        personality.loyalty or 50,
        personality.morality or 50,
        personality.courage or (personality.traits and personality.traits.courage or 40),
        table.concat(personality.fears or {}, ', '),
        table.concat(personality.ambitions or {}, ', '),
        personality.emotion or 'neutral',
        personality.financial or 'working'
    )

    -- Current situation
    prompt = prompt .. '\n--- CURRENT SITUATION ---\n'
    prompt = prompt .. 'Time: ' .. (perception.gameTime or 'unknown') .. '\n'
    prompt = prompt .. 'Location: ' .. (perception.location or 'unknown') .. '\n'

    -- Perception
    if perception.players_nearby and #perception.players_nearby > 0 then
        prompt = prompt .. 'Players nearby: ' .. #perception.players_nearby .. '\n'
        for i, p in ipairs(perception.players_nearby) do
            if i > 3 then break end  -- limit context
            prompt = prompt .. string.format('  - Player %d: %s, distance: %.1fm', i, p.action or 'standing', p.distance or 0)
            if p.weapon then prompt = prompt .. ', HAS WEAPON' end
            prompt = prompt .. '\n'
        end
    end

    if perception.gunshots_detected then
        prompt = prompt .. 'GUNSHOTS DETECTED nearby!\n'
    end
    if perception.explosion_detected then
        prompt = prompt .. 'EXPLOSION DETECTED!\n'
    end
    if perception.crime_detected then
        prompt = prompt .. 'CRIME IN PROGRESS nearby!\n'
    end
    if perception.dead_body then
        prompt = prompt .. 'A dead body is nearby.\n'
    end
    if perception.police_nearby then
        prompt = prompt .. 'Police are nearby.\n'
    end

    -- Player action (if interacting)
    if context.playerAction then
        prompt = prompt .. '\n--- PLAYER ACTION ---\n'
        prompt = prompt .. 'The player is: ' .. context.playerAction .. '\n'
    end

    -- Memories (if available)
    if context.memories and #context.memories > 0 then
        prompt = prompt .. '\n--- RELEVANT MEMORIES ---\n'
        for i, mem in ipairs(context.memories) do
            if i > AINPC_Config.llm.maxMemoriesInContext then break end
            prompt = prompt .. '- ' .. mem.description .. '\n'
        end
    end

    -- Relationships (if available)
    if context.relationships and #context.relationships > 0 then
        prompt = prompt .. '\n--- RELATIONSHIPS WITH PLAYER ---\n'
        for i, rel in ipairs(context.relationships) do
            if i > AINPC_Config.llm.maxRelationshipsInContext then break end
            prompt = prompt .. string.format('- Trust: %d, Fear: %d, Friendship: %d, Hatred: %d\n',
                rel.trust or 0, rel.fear or 0, rel.friendship or 0, rel.hatred or 0)
        end
    end

    -- Conversation history (if in conversation)
    if context.conversationHistory and #context.conversationHistory > 0 then
        prompt = prompt .. '\n--- CONVERSATION SO FAR ---\n'
        for i, turn in ipairs(context.conversationHistory) do
            if i > AINPC_Config.llm.maxConversationHistory then break end
            prompt = prompt .. turn.speaker .. ': ' .. turn.text .. '\n'
        end
    end

    -- Current goal (if any)
    if npc.state and npc.state.goal then
        prompt = prompt .. '\n--- CURRENT GOAL ---\n'
        prompt = prompt .. npc.state.goal .. '\n'
    end

    -- === BRAIN STATE ===
    -- Needs (what the NPC urgently wants)
    if context.needs and AINPC_Needs then
        local urgentNeeds = AINPC_Needs.getUrgentNeeds(context.needs)
        if #urgentNeeds > 0 then
            prompt = prompt .. '\n--- URGENT NEEDS ---\n'
            for i, need in ipairs(urgentNeeds) do
                if i > 3 then break end
                local status = need.isCritical and 'CRITICAL' or 'urgent'
                prompt = prompt .. string.format('- %s: %d/100 (%s)\n',
                    need.name, math.floor(need.value), status)
            end
        end
    end

    -- Beliefs (what the NPC knows/believes about the world)
    if context.beliefs and AINPC_Beliefs then
        local aboutPlayer = nil
        if context.playerIdentifier then
            aboutPlayer = AINPC_Beliefs.playerProfile(context.beliefs, context.playerIdentifier)
        end

        if aboutPlayer and aboutPlayer.knowsOf then
            prompt = prompt .. '\n--- WHAT YOU KNOW ABOUT THIS PLAYER ---\n'
            if aboutPlayer.isDangerous then
                prompt = prompt .. '- You believe this player is DANGEROUS\n'
            end
            if aboutPlayer.isCriminal then
                prompt = prompt .. '- You believe this player is a CRIMINAL\n'
            end
            if aboutPlayer.isFriendly then
                prompt = prompt .. '- You believe this player is FRIENDLY\n'
            end
            if #aboutPlayer.committedCrimes > 0 then
                prompt = prompt .. '- You know this player has committed crimes:\n'
                for i, crime in ipairs(aboutPlayer.committedCrimes) do
                    if i > 3 then break end
                    prompt = prompt .. string.format('  * %s (%.0f%% sure)\n',
                        crime.type or 'a crime', (crime.confidence or 0) * 100)
                end
            end
        elseif context.isConversation then
            prompt = prompt .. '\n--- WHAT YOU KNOW ABOUT THIS PLAYER ---\n'
            prompt = prompt .. '- You do NOT know this player. They are a stranger.\n'
        end

        -- General beliefs summary (limited)
        local beliefsSummary = AINPC_Beliefs.getSummary(context.beliefs)
        if beliefsSummary and beliefsSummary ~= 'No beliefs' and beliefsSummary ~= 'No relevant beliefs' then
            prompt = prompt .. '\n--- OTHER THINGS YOU KNOW ---\n'
            -- Limit to first 300 chars to control token usage
            if #beliefsSummary > 300 then
                beliefsSummary = beliefsSummary:sub(1, 300) .. '...'
            end
            prompt = prompt .. beliefsSummary .. '\n'
        end
    end

    -- Current goal from brain (if brain-driven)
    if context.goal then
        prompt = prompt .. '\n--- YOUR CURRENT GOAL ---\n'
        prompt = prompt .. context.goal.label .. '\n'
        if context.goal.targetId then
            prompt = prompt .. 'Target: ' .. tostring(context.goal.targetId) .. '\n'
        end
    end

    -- Emotions from brain
    if context.emotions then
        prompt = prompt .. '\n--- YOUR EMOTIONAL STATE ---\n'
        prompt = prompt .. string.format('Emotion: %s (intensity: %.0f%%)',
            context.emotions.current or 'neutral',
            (context.emotions.intensity or 0.5) * 100)
        if context.emotions.cause then
            prompt = prompt .. ' — because: ' .. context.emotions.cause
        end
        prompt = prompt .. '\n'
    end

    -- Player profile from beliefs (for conversations)
    if context.playerProfile and context.playerProfile.knowsOf then
        prompt = prompt .. '\n--- YOUR OPINION OF THIS PLAYER ---\n'
        if context.playerProfile.isDangerous then
            prompt = prompt .. 'You think they are dangerous.\n'
        end
        if context.playerProfile.isFriendly then
            prompt = prompt .. 'You think they are friendly.\n'
        end
        if context.playerProfile.isCriminal then
            prompt = prompt .. 'You think they are a criminal.\n'
        end
    end

    -- Instruction for brain-driven decisions
    if context.isBrainDriven then
        prompt = prompt .. '\n--- INSTRUCTION ---\n'
        prompt = prompt .. 'You are autonomously deciding what to do next based on your goal.\n'
        prompt = prompt .. 'Choose an action that moves you toward your goal.\n'
        prompt = prompt .. 'Consider your needs, beliefs, and personality.\n'
    end

    return prompt
end

-- ===========================
--  REQUEST EXECUTION
-- ===========================

function AINPC_LLM.requestDecision(npcId, context, callback)
    if not LLMState.initialized then
        callback(nil, 'LLM not initialized')
        return
    end

    if LLMState.apiKey == '' then
        callback(nil, 'No API key')
        return
    end

    local npc = context.npc
    if not npc then
        callback(nil, 'No NPC in context')
        return
    end

    -- Build prompt
    local userPrompt = AINPC_LLM.buildPrompt(npc, context)

    -- Check cache
    local cacheKey = nil
    if AINPC_Config.llm.cacheResponses then
        cacheKey = AINPC_LLM._cacheKey(npcId, userPrompt)
        local cached = LLMState.cache[cacheKey]
        if cached and GetGameTimer() < cached.expiry then
            AINPC_Utils.debug('LLM cache hit for ' .. npcId)
            callback(AINPC_Utils.deepCopy(cached.response), nil)
            return
        end
    end

    -- Enqueue request
    LLMState.requestQueue:enqueue({
        npcId = npcId,
        systemPrompt = SYSTEM_PROMPT,
        userPrompt = userPrompt,
        cacheKey = cacheKey,
    }, function(response, err)
        if response then
            -- Validate response
            local validated, validationErr = AINPC_Utils.validateAIResponse(response)
            if validated then
                -- Cache the response
                if cacheKey then
                    LLMState.cache[cacheKey] = {
                        response = validated,
                        expiry = GetGameTimer() + (AINPC_Config.llm.cacheTTL * 1000),
                    }
                end
                callback(validated, nil)
            else
                AINPC_Utils.warn('LLM response validation failed: ' .. (validationErr or 'unknown'))
                callback(nil, validationErr)
            end
        else
            callback(nil, err)
        end
    end)
end

-- Internal: make the actual HTTP request
function AINPC_LLM._makeRequest(item, callback)
    local body = json.encode({
        model = AINPC_Config.llm.model,
        messages = {
            { role = 'system', content = item.systemPrompt },
            { role = 'user', content = item.userPrompt },
        },
        max_tokens = AINPC_Config.llm.maxTokens,
        temperature = AINPC_Config.llm.temperature,
        response_format = { type = 'json_object' },
    })

    PerformHttpRequest(AINPC_Config.llm.endpoint, function(statusCode, responseText, headers)
        if statusCode ~= 200 then
            AINPC_Utils.warn('LLM request failed: HTTP ' .. statusCode)
            callback(nil, 'HTTP ' .. statusCode)
            return
        end

        local ok, parsed = pcall(json.decode, responseText)
        if not ok or not parsed then
            callback(nil, 'Failed to parse LLM response')
            return
        end

        -- Extract the message content
        local content = parsed.choices and parsed.choices[1] and parsed.choices[1].message and parsed.choices[1].message.content
        if not content then
            callback(nil, 'No content in LLM response')
            return
        end

        -- Parse the JSON decision
        local ok2, decision = pcall(json.decode, content)
        if not ok2 then
            -- Try to extract JSON from the text
            decision = AINPC_LLM._extractJSON(content)
            if not decision then
                callback(nil, 'LLM response is not valid JSON')
                return
            end
        end

        callback(decision, nil)
    end, 'POST', body, {
        ['Content-Type'] = 'application/json',
        ['Authorization'] = 'Bearer ' .. LLMState.apiKey,
    })
end

-- Try to extract JSON from a text response
function AINPC_LLM._extractJSON(text)
    -- Find the first { and last }
    local startIdx = text:find('{')
    local endIdx = text:reverse():find('}')
    if startIdx and endIdx then
        endIdx = #text - endIdx + 1
        local jsonStr = text:sub(startIdx, endIdx)
        local ok, result = pcall(json.decode, jsonStr)
        if ok then return result end
    end
    return nil
end

-- Generate cache key
function AINPC_LLM._cacheKey(npcId, prompt)
    -- Simple hash: use NPC ID + first 100 chars of prompt
    return npcId .. '_' .. prompt:sub(1, 100)
end

-- ===========================
--  CONVERSATION (chat mode)
-- ===========================

function AINPC_LLM.requestConversation(npcId, context, callback)
    if not LLMState.initialized or LLMState.apiKey == '' then
        callback(nil, 'LLM not available')
        return
    end

    local npc = context.npc
    if not npc then
        callback(nil, 'No NPC')
        return
    end

    -- Build conversation prompt
    local prompt = AINPC_LLM.buildPrompt(npc, context)

    -- Add the player's message
    if context.playerMessage then
        prompt = prompt .. '\n--- PLAYER SAYS ---\n' .. context.playerMessage .. '\n'
    end

    prompt = prompt .. '\nRespond as this NPC would. Stay in character.\n'

    -- Make request (no caching for conversations — each is unique)
    LLMState.requestQueue:enqueue({
        npcId = npcId,
        systemPrompt = SYSTEM_PROMPT,
        userPrompt = prompt,
        cacheKey = nil,
    }, function(response, err)
        if response then
            local validated = AINPC_Utils.validateAIResponse(response)
            callback(validated, nil)
        else
            callback(nil, err)
        end
    end)
end


-- ===========================
-- NPC-TO-NPC CONVERSATION
-- ===========================
function AINPC_LLM.requestNPCConversation(npcId, context, callback)
    if not LLMState.initialized or LLMState.apiKey == '' then
        callback(nil, 'LLM not available')
        return
    end
    local npc = context.npc
    local other = context.otherNPC
    if not npc or not other then callback(nil, 'Missing NPC context'); return end

    local a = npc.identity or {}
    local b = other.identity or {}
    local prompt = string.format([[You are simulating a short natural conversation between two GTA V citizens.
NPC A: %s, %s, personality %s, emotion %s, job %s.
NPC B: %s, %s, personality %s, emotion %s, job %s.
They are physically near each other in %s.
Return JSON only: {"dialogue":"NPC A's one short line","reply":"NPC B's one short line"}.
Keep it mundane and believable. They can discuss work, weather, traffic, money, the neighbourhood, plans, or something they just noticed. Never mention AI or prompts.]],
        a.name or 'A', tostring(a.age or 30), a.personalityType or 'civilian', a.emotion or 'neutral', a.occupation or 'unemployed',
        b.name or 'B', tostring(b.age or 30), b.personalityType or 'civilian', b.emotion or 'neutral', b.occupation or 'unemployed',
        a.currentArea or 'the city')

    LLMState.requestQueue:enqueue({
        npcId = npcId,
        systemPrompt = 'You write short believable NPC dialogue. Return valid JSON only.',
        userPrompt = prompt,
        cacheKey = nil,
    }, function(response, err)
        if response then callback(AINPC_Utils.validateAIResponse(response), nil) else callback(nil, err) end
    end)
end

-- ===========================
--  CACHE MANAGEMENT
-- ===========================

function AINPC_LLM.clearCache()
    LLMState.cache = {}
    AINPC_Utils.debug('LLM cache cleared')
end

function AINPC_LLM.getCacheSize()
    local count = 0
    for _ in pairs(LLMState.cache) do count = count + 1 end
    return count
end

-- Periodic cache cleanup
CreateThread(function()
    while true do
        Wait(60000)  -- every minute
        local now = GetGameTimer()
        for key, entry in pairs(LLMState.cache) do
            if now >= entry.expiry then
                LLMState.cache[key] = nil
            end
        end
    end
end)

-- ===========================
--  EXPORTS
-- ===========================

exports('RequestDecision', function(npcId, context, callback)
    AINPC_LLM.requestDecision(npcId, context, callback)
end)

exports('RequestConversation', function(npcId, context, callback)
    AINPC_LLM.requestConversation(npcId, context, callback)
end)

exports('ClearCache', function()
    AINPC_LLM.clearCache()
end)

exports('IsAvailable', function()
    return LLMState.initialized and LLMState.apiKey ~= ''
end)

_G.AINPC_LLM = AINPC_LLM
