-- ============================================================
--  AI NPCs — Admin Commands
--  Server-side admin tools for managing the AI NPC system
-- ============================================================

local AdminState = {
    debugPlayers = {},       -- [src] = true (players with debug mode enabled)
}

-- ===========================
--  COMMAND REGISTRATION
-- ===========================

-- /ai — Admin command (requires ace permission 'ai_npcs.admin')
RegisterCommand('ai', function(source, args)
    -- Permission check
    if source ~= 0 then
        -- source 0 = server console, always allowed
        -- In-game players must have the 'ai_npcs.admin' ace permission
        if not IsPlayerAceAllowed(source, 'ai_npcs.admin') then
            TriggerClientEvent('chat:addMessage', source, {
                color = { 255, 0, 0 },
                multiline = true,
                args = { '[AI NPCs]', 'You do not have permission to use this command.' }
            })
            return
        end
    end

    local subCommand = args and args[1] or 'status'

    if subCommand == 'status' then
        AdminCommands.status(source)
    elseif subCommand == 'debug' then
        AdminCommands.debug(source, args)
    elseif subCommand == 'npc' then
        AdminCommands.npcInfo(source, args)
    elseif subCommand == 'memory' then
        AdminCommands.memory(source, args)
    elseif subCommand == 'reset' then
        AdminCommands.reset(source)
    elseif subCommand == 'reload' then
        AdminCommands.reload(source)
    elseif subCommand == 'event' then
        AdminCommands.spawnEvent(source, args)
    elseif subCommand == 'promote' then
        AdminCommands.promote(source, args)
    elseif subCommand == 'brain' then
        AdminCommands.brainInfo(source, args)
    elseif subCommand == 'reputation' then
        AdminCommands.reputation(source, args)
    elseif subCommand == 'population' then
        AdminCommands.population(source, args)
    elseif subCommand == 'inspect' then
        AdminCommands.inspect(source, args)
    elseif subCommand == 'riot' then
        AdminCommands.riot(source, args)
    else
        AdminCommands.help(source)
    end
end)

-- ===========================
--  ADMIN COMMANDS
-- ===========================

AdminCommands = {}

function AdminCommands.help(source)
    local msg = [[
=== AI NPCs Admin Commands ===
/ai status          - Show system status
/ai debug           - Toggle debug visualization
/ai npc [id]        - Show NPC info
/ai memory [npcId]  - Show NPC memories
/ai reset           - Reset all NPCs (clears state, not database)
/ai reload          - Reload configuration
/ai event [type]    - Spawn a dynamic event
/ai promote [id] [tier] - Promote NPC to tier
/ai brain [npcId]   - Show NPC brain state (needs, goals, beliefs)
/ai reputation [playerId] - Show player reputation
/ai population      - Show population statistics
/ai inspect         - Inspect nearest NPC (client-side)
/ai riot            - Trigger a riot at your location (or show riot stats)
=== Tiers ===
0=Ambient  1=Enhanced  2=Interactive  3=Persistent  4=Hero
]]
    AdminCommands._send(source, msg)
end

function AdminCommands.status(source)
    local stats = AINPC_Manager and AINPC_Manager.stats or {}
    local worldState = AINPC_WorldState and AINPC_WorldState.getState() or {}
    local llmAvailable = AINPC_LLM and exports['ai_npcs']:IsAvailable() or false
    local cacheSize = AINPC_LLM and AINPC_LLM.getCacheSize and AINPC_LLM.getCacheSize() or 0

    local msg = string.format([[
=== AI NPCs Status ===
Total NPCs: %d
  Tier 0: %d | Tier 1: %d | Tier 2: %d | Tier 3: %d | Tier 4: %d
LLM Available: %s
  Model: %s
  Requests: %d | Errors: %d
  Cache Size: %d
Events Triggered: %d
World State:
  Time: %02d:00 | Weather: %s | Night: %s
  Players: %d
  Active Crimes: %d | Emergencies: %d
  Police Activity: %d | Gang Activity: %d
Brain: %s | Knowledge: %s
  Pending Exchanges: %d | Tracked Info: %d
Framework: %s
]],
        stats.totalNPCs or 0,
        stats.tierCounts and stats.tierCounts[0] or 0,
        stats.tierCounts and stats.tierCounts[1] or 0,
        stats.tierCounts and stats.tierCounts[2] or 0,
        stats.tierCounts and stats.tierCounts[3] or 0,
        stats.tierCounts and stats.tierCounts[4] or 0,
        llmAvailable and 'YES' or 'NO',
        AINPC_Config.llm.model,
        stats.llmRequests or 0,
        stats.llmErrors or 0,
        cacheSize,
        stats.eventsTriggered or 0,
        worldState.time or 12,
        worldState.weather or 'CLEAR',
        worldState.isNight and 'YES' or 'NO',
        worldState.playerCount or 0,
        worldState.activeCrimes or 0,
        worldState.activeEmergencies or 0,
        worldState.policeActivity or 0,
        worldState.gangActivity or 0,
        AINPC_Brain and 'ACTIVE' or 'OFF',
        AINPC_Knowledge and 'ACTIVE' or 'OFF',
        AINPC_Knowledge and AINPC_Knowledge.getStats().pendingExchanges or 0,
        AINPC_Knowledge and AINPC_Knowledge.getStats().trackedInfo or 0,
        AINPC_Config.framework.type
    )

    AdminCommands._send(source, msg)
end

function AdminCommands.debug(source, args)
    if source == 0 then
        AINPC_Utils.log('Debug toggle only works in-game')
        return
    end

    if AdminState.debugPlayers[source] then
        AdminState.debugPlayers[source] = nil
        TriggerClientEvent('ai_npcs:client:toggleDebug', source, false)
        AdminCommands._send(source, 'Debug mode: OFF')
    else
        AdminState.debugPlayers[source] = true
        TriggerClientEvent('ai_npcs:client:toggleDebug', source, true)
        AdminCommands._send(source, 'Debug mode: ON')
    end
end

function AdminCommands.npcInfo(source, args)
    local npcId = args and args[2]
    if not npcId then
        -- List all NPCs (limited)
        local npcs = AINPC_Manager and AINPC_Manager.getAllNPCs() or {}
        local count = 0
        local msg = '=== AI NPCs (first 20) ===\n'
        for id, npc in pairs(npcs) do
            if count >= 20 then break end
            msg = msg .. string.format('  %s | T%d | %s | %s | %s\n',
                id:sub(1, 20),
                npc.tier,
                npc.personalityType or '?',
                npc.identity and npc.identity.name or 'Unknown',
                npc.state and npc.state.action or 'idle'
            )
            count = count + 1
        end
        msg = msg .. string.format('Total: %d NPCs', count)
        AdminCommands._send(source, msg)
        return
    end

    local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
    if not npc then
        AdminCommands._send(source, 'NPC not found: ' .. npcId)
        return
    end

    local msg = string.format([[
=== NPC Info ===
ID: %s
Name: %s
Tier: %d
Personality: %s
Age: %d
Emotion: %s
Action: %s
Goal: %s
Interactions: %d
Owner: %s
Traits:
  Aggression: %d
  Intelligence: %d
  Sociability: %d
  Loyalty: %d
  Morality: %d
]],
        npc.id,
        npc.identity and npc.identity.name or 'Unknown',
        npc.tier,
        npc.personalityType or '?',
        npc.identity and npc.identity.age or '?',
        npc.state and npc.state.emotion or 'neutral',
        npc.state and npc.state.action or 'idle',
        npc.state and npc.state.goal or 'none',
        npc.interactionCount or 0,
        tostring(npc.ownerId or 'none'),
        npc.identity and npc.identity.aggression or 0,
        npc.identity and npc.identity.intelligence or 0,
        npc.identity and npc.identity.sociability or 0,
        npc.identity and npc.identity.loyalty or 0,
        npc.identity and npc.identity.morality or 0
    )

    AdminCommands._send(source, msg)
end

function AdminCommands.memory(source, args)
    local npcId = args and args[2]
    if not npcId then
        AdminCommands._send(source, 'Usage: /ai memory [npcId]')
        return
    end

    if not AINPC_Memory then
        AdminCommands._send(source, 'Memory system not loaded')
        return
    end

    AINPC_Memory.getMemoriesForNPC(npcId, function(memories)
        if not memories or #memories == 0 then
            AdminCommands._send(source, 'No memories found for NPC: ' .. npcId)
            return
        end

        local msg = '=== Memories for ' .. npcId .. ' ===\n'
        for i, mem in ipairs(memories) do
            if i > 20 then break end
            msg = msg .. string.format('  [%s] %s (importance: %.2f) - %s\n',
                mem.memory_type or 'episodic',
                mem.event_type or 'unknown',
                tonumber(mem.importance) or 0.5,
                mem.description or ''
            )
        end
        msg = msg .. string.format('Total: %d memories', #memories)
        AdminCommands._send(source, msg)
    end)
end

function AdminCommands.reset(source)
    if AINPC_Manager then
        local count = 0
        for npcId in pairs(AINPC_Manager.npcs or {}) do
            AINPC_Manager.unregisterNPC(npcId)
            count = count + 1
        end
        AINPC_Manager.stats = {
            totalNPCs = 0,
            tierCounts = { [0] = 0, [1] = 0, [2] = 0, [3] = 0, [4] = 0 },
            llmRequests = 0,
            llmErrors = 0,
            eventsTriggered = 0,
        }
        AdminCommands._send(source, 'Reset ' .. count .. ' NPCs (database preserved)')
    end
end

function AdminCommands.reload(source)
    AINPC_Config.loadConvars()
    AdminCommands._send(source, 'Configuration reloaded from convars')
end

function AdminCommands.spawnEvent(source, args)
    local eventType = args and args[2]
    if not eventType then
        local types = {}
        for t, _ in pairs(AINPC_Events.definitions or {}) do
            types[#types + 1] = t
        end
        AdminCommands._send(source, 'Usage: /ai event [type]\nAvailable: ' .. table.concat(types, ', '))
        return
    end

    if not AINPC_Events then
        AdminCommands._send(source, 'Events system not loaded')
        return
    end

    local coords = nil
    if source ~= 0 then
        local ped = GetPlayerPed(source)
        if DoesEntityExist(ped) then
            coords = GetEntityCoords(ped)
        end
    end

    local eventId = AINPC_Events.spawnEvent(eventType, coords)
    if eventId then
        AdminCommands._send(source, 'Event spawned: ' .. eventType .. ' (ID: ' .. eventId .. ')')
    else
        AdminCommands._send(source, 'Failed to spawn event: ' .. eventType)
    end
end

function AdminCommands.promote(source, args)
    local npcId = args and args[2]
    local tier = tonumber(args and args[3] or '3')

    if not npcId then
        AdminCommands._send(source, 'Usage: /ai promote [npcId] [tier]')
        return
    end

    if AINPC_Manager and AINPC_Manager.PromoteNPC then
        local success = AINPC_Manager.PromoteNPC(npcId, tier)
        if success then
            AdminCommands._send(source, 'NPC ' .. npcId .. ' promoted to tier ' .. tier)
        else
            AdminCommands._send(source, 'Failed to promote NPC ' .. npcId)
        end
    end
end

-- ===========================
--  BRAIN INFO
--  Shows the brain state of a specific NPC
-- ===========================

function AdminCommands.brainInfo(source, args)
    local npcId = args and args[2]

    if not npcId then
        AdminCommands._send(source, 'Usage: /ai brain [npcId]')
        return
    end

    if not AINPC_Brain then
        AdminCommands._send(source, 'Brain system not loaded')
        return
    end

    local brainState = AINPC_Brain.getBrainState(npcId)
    if not brainState then
        AdminCommands._send(source, 'No brain state for NPC ' .. npcId .. ' (must be Tier 2+)')
        return
    end

    local goalStr = 'None'
    if brainState.currentGoal then
        goalStr = brainState.currentGoal.label .. ' (' .. brainState.currentGoal.status .. ')'
    end

    local msg = string.format([[
=== NPC Brain: %s ===
Needs: %s
Emotion: %s (intensity: %.0f%%) — %s
Current Goal: %s
Current Action: %s
Decision Mode: %s
Active Goals: %d
Beliefs: %d
  %s
]],
        npcId:sub(1, 16),
        brainState.needs or 'N/A',
        brainState.emotions and brainState.emotions.current or 'neutral',
        (brainState.emotions and brainState.emotions.intensity or 0) * 100,
        (brainState.emotions and brainState.emotions.cause) or '',
        goalStr,
        brainState.currentAction or 'idle',
        brainState.decisionMode or 'local',
        brainState.activeGoals or 0,
        brainState.beliefCount or 0,
        (brainState.beliefsSummary or 'No beliefs'):sub(1, 200)
    )

    AdminCommands._send(source, msg)
end

-- ===========================
--  REPUTATION
--  Shows a player's reputation among NPCs
-- ===========================

function AdminCommands.reputation(source, args)
    local playerId = args and args[2]

    if not playerId then
        if source > 0 then
            playerId = GetPlayerIdentifierByType(source, 'license') or tostring(source)
        else
            AdminCommands._send(source, 'Usage: /ai reputation [playerId]')
            return
        end
    end

    if not AINPC_Knowledge then
        AdminCommands._send(source, 'Knowledge system not loaded')
        return
    end

    local summary = AINPC_Knowledge.getPlayerReputationSummary(playerId)
    AdminCommands._send(source, 'Reputation for ' .. playerId:sub(1, 20) .. '...\n' .. summary)
end

-- ===========================
--  POPULATION STATS
-- ===========================

function AdminCommands.population(source, args)
    -- Server-side population stats
    local tierCounts = AINPC.stats.tierCounts or { [0] = 0, [1] = 0, [2] = 0, [3] = 0, [4] = 0 }
    local totalNPCs = AINPC.stats.totalNPCs or 0
    local brainActive = 0
    local llmQueue = 0

    -- Count active brains
    for npcId, npc in pairs(AINPC.npcs or {}) do
        if npc.brain then brainActive = brainActive + 1 end
    end

    -- LLM queue size
    if AINPC.requestQueue and AINPC.requestQueue.size then
        llmQueue = AINPC.requestQueue:size()
    end

    local msg = string.format([[
=== AI NPC Population Stats ===
Total AI NPCs: %d
  Tier 0 (Ambient):    %d
  Tier 1 (Enhanced):   %d
  Tier 2 (Interactive):%d
  Tier 3 (Persistent): %d
  Tier 4 (Hero):       %d
Brains active: %d
LLM queue: %d
LLM requests total: %d
LLM errors: %d
Events triggered: %d
=== Performance ===
Scan interval: %dms
Sync interval: %dms
Max managed NPCs: %d
Grid cell size: %.0f
]],
        totalNPCs,
        tierCounts[0] or 0,
        tierCounts[1] or 0,
        tierCounts[2] or 0,
        tierCounts[3] or 0,
        tierCounts[4] or 0,
        brainActive,
        llmQueue,
        AINPC.stats.llmRequests or 0,
        AINPC.stats.llmErrors or 0,
        AINPC.stats.eventsTriggered or 0,
        AINPC_Config.population and AINPC_Config.population.scanInterval or 2000,
        AINPC_Config.multiplayer and AINPC_Config.multiplayer.syncInterval or 5000,
        AINPC_Config.performance and AINPC_Config.performance.maxManagedNPCs or 100,
        AINPC_Config.performance and AINPC_Config.performance.gridCellSize or 100.0
    )

    AdminCommands._send(source, msg)

    -- Request client-side population stats (ambient peds scanned, etc.)
    if source ~= 0 then
        TriggerClientEvent('ai_npcs:client:reportPopulationStats', source)
    end
end

-- ===========================
--  INSPECT NEAREST NPC
--  Shows detailed info about the nearest AI NPC
-- ===========================

function AdminCommands.inspect(source, args)
    if source == 0 then
        AdminCommands._send(source, 'This command must be used in-game.')
        return
    end

    -- Tell client to find and inspect the nearest NPC
    TriggerClientEvent('ai_npcs:client:inspectNearest', source)
end

-- ===========================
--  RIOT COMMAND
--  /ai riot        - Show riot stats
--  /ai riot start  - Trigger a riot at your location
-- ===========================

function AdminCommands.riot(source, args)
    local action = args and args[2]

    if action == 'start' then
        if source == 0 then
            AdminCommands._send(source, 'This command must be used in-game to trigger at your location.')
            return
        end

        -- Get player coords
        local ped = GetPlayerPed(source)
        if not DoesEntityExist(ped) then
            AdminCommands._send(source, 'Could not find your ped.')
            return
        end

        local coords = GetEntityCoords(ped)
        if AINPC_Riot then
            -- Force-trigger: bypasses minRioters check, creates riot immediately
            local success, participantCount = AINPC_Riot.triggerRiotAtCoords(coords, true)
            if success then
                AdminCommands._send(source, string.format(
                    'Riot triggered at your location! %d NPCs initially participating. More will join as anger spreads.',
                    participantCount or 0))
            else
                AdminCommands._send(source, 'Riot trigger failed — no NPCs found nearby. Try walking near a group of pedestrians first.')
            end
        else
            AdminCommands._send(source, 'Riot system not loaded.')
        end
    else
        -- Show riot stats
        local stats = AINPC_Riot and AINPC_Riot.getStats() or {}
        local activeRiots = AINPC_Riot and AINPC_Riot.getActiveRiots() or {}

        local msg = string.format([[
=== Riot System Stats ===
Riots triggered (total): %d
Active riots: %d
Current participants: %d
NPCs at riot threshold: %d
Total participants (all time): %d
]],
            stats.riotsTriggered or 0,
            stats.activeRiots or 0,
            stats.currentParticipants or 0,
            stats.currentAngry or 0,
            stats.totalParticipants or 0
        )

        -- List active riots
        for riotId, info in pairs(activeRiots) do
            msg = msg .. string.format('\n  Riot %s: phase=%s intensity=%d participants=%d elapsed=%.0fs',
                riotId:sub(1, 12), info.phase, info.intensity, info.participants, info.elapsed)
        end

        if not next(activeRiots) then
            msg = msg .. '\n  No active riots.'
        end

        AdminCommands._send(source, msg)
    end
end

-- ===========================
--  HELPERS
-- ===========================

function AdminCommands._send(source, msg)
    if source == 0 then
        -- Console
        print(msg)
    else
        -- In-game chat
        TriggerClientEvent('chat:addMessage', source, {
            color = { 0, 255, 100 },
            multiline = true,
            args = { '[AI NPCs]', msg }
        })
    end
end

-- ===========================
--  CLIENT POPULATION STATS REPORT
--  Client sends its local population stats after /ai population
-- ===========================

RegisterNetEvent('ai_npcs:server:populationStatsReport', function(clientStats)
    local src = source
    if not clientStats then return end

    local msg = string.format([[
=== Client Population (Player %d) ===
Ambient peds scanned: %d
AI registered (total): %d
Pending registration: %d
Tracked peds: %d
Lost peds: %d
Last scan duration: %dms
Scan interval: %dms
Client tier breakdown:
  T0: %d  T1: %d  T2: %d  T3: %d  T4: %d
Brains active (T2+): %d
]],
        src,
        clientStats.ambientScanned or 0,
        clientStats.registered or 0,
        clientStats.pendingCount or 0,
        clientStats.trackedCount or 0,
        clientStats.lostPeds or 0,
        clientStats.scanDuration or 0,
        clientStats.scanInterval or 0,
        (clientStats.tierCounts and clientStats.tierCounts[1]) or 0,
        (clientStats.tierCounts and clientStats.tierCounts[2]) or 0,
        (clientStats.tierCounts and clientStats.tierCounts[3]) or 0,
        (clientStats.tierCounts and clientStats.tierCounts[4]) or 0,
        (clientStats.tierCounts and clientStats.tierCounts[5]) or 0,
        clientStats.brainActive or 0
    )

    AdminCommands._send(src, msg)
end)

-- ===========================
--  TTS SERVER HANDLER
--  Receives TTS requests from client, calls OpenAI TTS API,
--  saves audio to a temp file, and tells the client to play it.
--
--  FiveM's PerformHttpRequest can handle binary responses using
--  the 'binary' data type. We save the file to the resource's
--  web/ directory so the client can load it via NUI fetch.
-- ===========================

local ttsCounter = 0
local ttsTempDir = 'resources/[standalone]/ai_npcs/web/audio'

-- Ensure the audio temp directory exists
os.execute('mkdir "' .. ttsTempDir .. '" 2>nul')

-- Clean up old audio files periodically
CreateThread(function()
    while true do
        Wait(120000)  -- every 2 minutes
        local cmd = 'del /q "' .. ttsTempDir .. '\\*.mp3" 2>nul'
        os.execute(cmd)
    end
end)

RegisterNetEvent('ai_npcs:server:requestTTS', function(npcId, text, voice)
    local src = source

    if not AINPC_Config.voice.enabled then return end

    local apiKey = GetConvar(AINPC_Config.llm.apiKeyConvar, '')
    if apiKey == '' then return end

    -- Rate limit: max 1 TTS request per player per 2 seconds
    local now = GetGameTimer()
    if not AINPC_TTSRateLimits then AINPC_TTSRateLimits = {} end
    if AINPC_TTSRateLimits[src] and (now - AINPC_TTSRateLimits[src]) < 2000 then
        return
    end
    AINPC_TTSRateLimits[src] = now

    -- Generate unique filename
    ttsCounter = ttsCounter + 1
    local filename = string.format('tts_%d_%d.mp3', src, ttsCounter)
    local filepath = ttsTempDir .. '/' .. filename

    local body = json.encode({
        model = AINPC_Config.voice.ttsModel,
        input = text,
        voice = voice or 'alloy',
        response_format = 'mp3',
    })

    -- Use PerformHttpRequest with binary handler
    PerformHttpRequest(AINPC_Config.voice.ttsEndpoint, function(statusCode, response, headers)
        if statusCode ~= 200 then
            AINPC_Utils.warn('TTS request failed: HTTP ' .. tostring(statusCode))
            if response and #response < 500 then
                AINPC_Utils.debug('TTS error response: ' .. tostring(response))
            end
            return
        end

        if not response or #response == 0 then
            AINPC_Utils.warn('TTS returned empty response')
            return
        end

        -- Save the binary audio data to a file
        local file = io.open(filepath, 'wb')
        if file then
            file:write(response)
            file:close()

            -- Estimate duration (rough: ~150 chars per 10 seconds of speech)
            local estDuration = math.max(2, math.min(30, math.ceil(#text / 15)))

            -- Tell the client to play the audio file via NUI
            TriggerClientEvent('ai_npcs:client:playVoice', src, npcId, filename, estDuration)

            -- Schedule file deletion after 30 seconds (should be played by then)
            SetTimeout(30000, function()
                os.execute('del "' .. filepath:gsub('/', '\\') .. '" 2>nul')
            end)
        else
            AINPC_Utils.warn('Failed to write TTS audio file: ' .. filepath)
        end
    end, 'POST', body, {
        ['Content-Type'] = 'application/json',
        ['Authorization'] = 'Bearer ' .. apiKey,
    }, true)  -- true = binary response
end)

-- ===========================
--  STT SERVER HANDLER
--  Receives recorded audio from client, sends to OpenAI Whisper
--  API for transcription, returns the text back to client
-- ===========================

RegisterNetEvent('ai_npcs:server:transcribeAudio', function(audioBase64)
    local src = source

    if not AINPC_Config.voice.enabled or not AINPC_Config.voice.sttEnabled then return end

    local apiKey = GetConvar(AINPC_Config.llm.apiKeyConvar, '')
    if apiKey == '' then return end

    -- Rate limit STT: max 1 per 1.5 seconds
    local now = GetGameTimer()
    if not AINPC_STTRateLimits then AINPC_STTRateLimits = {} end
    if AINPC_STTRateLimits[src] and (now - AINPC_STTRateLimits[src]) < 1500 then
        return
    end
    AINPC_STTRateLimits[src] = now

    if not audioBase64 or #audioBase64 < 100 then
        return  -- too short to be meaningful
    end

    -- Save audio to temp file for multipart upload
    local sttFilename = string.format('stt_%d_%d.webm', src, GetGameTimer())
    local sttFilepath = ttsTempDir .. '/' .. sttFilename

    -- Decode base64 and save
    local file = io.open(sttFilepath, 'wb')
    if not file then return end
    file:write(AINPC_Utils.fromBase64(audioBase64))
    file:close()

    -- Build multipart form data for OpenAI Whisper API
    -- OpenAI expects: multipart/form-data with 'file' and 'model' fields
    local boundary = '----FormBoundary' .. tostring(math.random(100000, 999999))
    local model = AINPC_Config.voice.sttModel or 'whisper-1'

    -- Read the audio file
    local audioFile = io.open(sttFilepath, 'rb')
    if not audioFile then return end
    local audioData = audioFile:read('*a')
    audioFile:close()

    -- Build multipart body
    local parts = {}

    -- 'model' field
    parts[#parts + 1] = '--' .. boundary .. '\r\n'
    parts[#parts + 1] = 'Content-Disposition: form-data; name="model"\r\n\r\n'
    parts[#parts + 1] = model .. '\r\n'

    -- 'file' field
    parts[#parts + 1] = '--' .. boundary .. '\r\n'
    parts[#parts + 1] = 'Content-Disposition: form-data; name="file"; filename="audio.webm"\r\n'
    parts[#parts + 1] = 'Content-Type: audio/webm\r\n\r\n'

    local bodyParts = table.concat(parts)
    local bodyEnd = '\r\n--' .. boundary .. '--\r\n'

    -- Combine: string parts + binary audio + string end
    -- We need to use a different approach since PerformHttpRequest body is a string
    -- Save the full multipart body to a file and read it back
    local multipartFile = sttFilepath .. '.multipart'
    local mpFile = io.open(multipartFile, 'wb')
    if not mpFile then return end
    mpFile:write(bodyParts)
    mpFile:write(audioData)
    mpFile:write(bodyEnd)
    mpFile:close()

    -- Read the multipart body back as binary
    local mpRead = io.open(multipartFile, 'rb')
    if not mpRead then return end
    local multipartBody = mpRead:read('*a')
    mpRead:close()

    -- Clean up temp files
    os.execute('del "' .. sttFilepath:gsub('/', '\\') .. '" 2>nul')
    os.execute('del "' .. multipartFile:gsub('/', '\\') .. '" 2>nul')

    -- Send to OpenAI Whisper API
    PerformHttpRequest(AINPC_Config.voice.sttEndpoint, function(statusCode, response, headers)
        if statusCode ~= 200 then
            AINPC_Utils.warn('STT request failed: HTTP ' .. tostring(statusCode))
            if response and #response < 500 then
                AINPC_Utils.debug('STT error: ' .. tostring(response))
            end
            -- Send empty transcript so client can recover
            TriggerClientEvent('ai_npcs:client:sttResult', src, '')
            return
        end

        -- Parse JSON response: { "text": "transcribed text here" }
        local ok, result = pcall(json.decode, response)
        if ok and result and result.text then
            local transcript = result.text:match('^%s*(.-)%s*$')  -- trim whitespace
            if transcript and #transcript > 0 then
                AINPC_Utils.debug(('STT result for player %s: "%s"'):format(src, transcript:sub(1, 80)))
                TriggerClientEvent('ai_npcs:client:sttResult', src, transcript)
            else
                TriggerClientEvent('ai_npcs:client:sttResult', src, '')
            end
        else
            AINPC_Utils.warn('STT: failed to parse response')
            TriggerClientEvent('ai_npcs:client:sttResult', src, '')
        end
    end, 'POST', multipartBody, {
        ['Content-Type'] = 'multipart/form-data; boundary=' .. boundary,
        ['Authorization'] = 'Bearer ' .. apiKey,
    }, true)
end)

-- ===========================
--  SCHEDULE TARGET HANDLER
--  Returns workplace or home coordinates for NPC navigation
-- ===========================

RegisterNetEvent('ai_npcs:server:getScheduleTarget', function(npcId, targetType)
    local src = source
    local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
    if not npc then return end

    local targetCoords = nil
    if targetType == 'work' and npc.work then
        targetCoords = npc.work
    elseif targetType == 'home' and npc.home then
        targetCoords = npc.home
    end

    if targetCoords then
        TriggerClientEvent('ai_npcs:client:scheduleTarget', src, npcId, targetCoords)
    end
end)

-- ===========================
--  BATCH PERCEPTION UPDATE
--  More efficient than individual updates
-- ===========================

RegisterNetEvent('ai_npcs:server:perceptionBatchUpdate', function(updates)
    local src = source
    if not updates then return end

    for npcId, data in pairs(updates) do
        local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
        if npc then
            if data.removed then
                AINPC_Manager.unregisterNPC(npcId)
            else
                if data.npcCoords then
                    -- Update grid (guard against grid not being initialized yet)
                    local grid = AINPC_Manager.grid or AINPC.npcGrid
                    if npc.coords and grid then
                        grid:remove(npcId, npc.coords)
                    end
                    npc.coords = data.npcCoords
                    if grid then
                        grid:insert(npcId, npc.coords)
                    end
                end
                npc.state.lastUpdate = GetGameTimer()
            end
        end
    end
end)

-- ===========================
--  INITIAL SYNC REQUEST
-- ===========================

RegisterNetEvent('ai_npcs:server:requestSync', function()
    local src = source
    if AINPC_Manager then
        -- Use the sync function from ai_manager
        -- Send nearby NPCs to the client
        local playerPed = GetPlayerPed(src)
        if DoesEntityExist(playerPed) then
            local playerCoords = GetEntityCoords(playerPed)
            local nearbyNPCs = {}
            -- The client can request its initial sync before the spatial grid has
            -- finished initializing (especially during resource restart). Never
            -- dereference a nil grid here; an empty sync is safe and the normal
            -- population/sync loop will catch the NPCs once initialization completes.
            local found = {}
            local grid = AINPC_Manager.grid or (AINPC and AINPC.npcGrid)
            if grid and grid.queryRadius then
                found = grid:queryRadius(playerCoords, 100.0) or {}
            end
            for npcId, coords in pairs(found) do
                local npc = AINPC_Manager.getNPC(npcId)
                if npc then
                    nearbyNPCs[#nearbyNPCs + 1] = {
                        id = npcId,
                        tier = npc.tier,
                        personalityType = npc.personalityType,
                        identity = npc.identity,
                        state = npc.state,
                        coords = coords,
                    }
                end
            end
            TriggerClientEvent('ai_npcs:client:syncNPCs', src, nearbyNPCs)
        end
    end
end)

-- ===========================
--  CONVERSATION RESPONSE
--  Server forwards LLM conversation results to client
-- ===========================

-- Hook into the decision result to also handle conversation responses
local originalRequestDecision = AINPC_LLM and AINPC_LLM.requestDecision

CreateThread(function()
    while not AINPC_LLM do Wait(100) end

    -- The conversation response is handled within the decision flow
    -- When the LLM returns a dialogue, it's sent via decisionResult
    -- The client's interaction.lua handles displaying it

    -- Additional: handle conversation-specific requests
    RegisterNetEvent('ai_npcs:server:requestConversation', function(npcId, context)
        local src = source
        local npc = AINPC_Manager and AINPC_Manager.getNPC(npcId)
        if not npc then return end

        -- Get memories and relationships for context
        local playerIdentifier = GetPlayerIdentifierByType(src, 'license') or tostring(src)

        if AINPC_Memory then
            AINPC_Memory.getRelevantMemories(npcId, playerIdentifier, function(memories)
                context.memories = memories
                context.npc = npc

                if AINPC_Relationships then
                    AINPC_Relationships.get(npcId, 'player', playerIdentifier, function(rel)
                        if rel then
                            context.relationships = { rel }
                        end

                        AINPC_LLM.requestConversation(npcId, context, function(response, err)
                            if response then
                                -- Store memory of conversation
                                if AINPC_Memory then
                                    AINPC_Memory.storeEvent(npcId, {
                                        type = 'player_interaction',
                                        interactionType = 'conversation',
                                        playerSrc = src,
                                        data = { dialogue = response.dialogue },
                                        involvedNPC = true,
                                    })
                                end

                                TriggerClientEvent('ai_npcs:client:conversationResponse', src, npcId, response)
                            else
                                TriggerClientEvent('ai_npcs:client:conversationResponse', src, npcId, {
                                    dialogue = '...',
                                    intent = 'idle',
                                })
                            end
                        end)
                    end)
                else
                    AINPC_LLM.requestConversation(npcId, context, function(response, err)
                        if response then
                            TriggerClientEvent('ai_npcs:client:conversationResponse', src, npcId, response)
                        end
                    end)
                end
            end)
        else
            AINPC_LLM.requestConversation(npcId, context, function(response, err)
                if response then
                    TriggerClientEvent('ai_npcs:client:conversationResponse', src, npcId, response)
                end
            end)
        end
    end)
end)

-- ===========================
--  CLIENT DEBUG TOGGLE
-- ===========================

RegisterNetEvent('ai_npcs:client:toggleDebug', function(enabled)
    -- This is a client event, but we register it on server for forwarding
    -- Actually this should be in client code; the server triggers it
end)

AINPC_Utils.log('Admin commands registered: /ai [status|debug|npc|memory|reset|reload|event|promote]')
