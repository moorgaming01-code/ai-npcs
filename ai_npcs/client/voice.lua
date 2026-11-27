-- ============================================================
--  AI NPCs — Client Voice System
--  Text-to-speech (NPC speaks) and speech-to-text (player speaks)
--
--  TTS: Server calls OpenAI TTS API → saves MP3 → client plays via NUI
--  STT: Player presses PTT key → NUI records mic → server sends to
--       OpenAI Whisper → transcript sent back → fed into NPC conversation
-- ============================================================

AINPC_Voice = {}

local VoiceState = {
    enabled = false,
    sttEnabled = false,
    activeVoices = {},        -- [npcId] = { startTime, duration }
    voiceCount = 0,
    isRecording = false,
    pttKeyDown = false,
    currentTargetNPC = nil,  -- NPC the player is talking to
}

-- ===========================
--  INITIALIZATION
-- ===========================

CreateThread(function()
    VoiceState.enabled = AINPC_Config.voice.enabled
    VoiceState.sttEnabled = AINPC_Config.voice.sttEnabled

    if not VoiceState.enabled then
        AINPC_Utils.log('Voice system disabled (enable in config)')
        return
    end

    AINPC_Utils.log('Voice system initialized (TTS: on, STT: ' ..
        (VoiceState.sttEnabled and 'on' or 'off') .. ')')

    -- Register push-to-talk keybind if STT is enabled
    if VoiceState.sttEnabled then
        RegisterKeyMapping('aiptt', 'AI NPCs — Push to Talk', 'keyboard', AINPC_Config.voice.pttKey or 'H')
        RegisterCommand('aiptt', function()
            -- This fires on key DOWN only (FiveM behavior for keyboard mappings)
            -- We handle both down and up via RegisterCommand + controls
        end)

        -- Use RegisterControlKey for proper hold detection
        -- We'll poll the key in a thread instead for reliability
        CreateThread(function()
            local pttKey = AINPC_Config.voice.pttKey or 'H'
            -- Convert key letter to control index is unreliable; use GetKeyFromName
            -- Instead, we'll use RegisterCommand with a + and - prefix
            -- which is the standard FiveM PTT pattern
        end)

        -- Standard FiveM push-to-talk: +aiptt (press) and -aiptt (release)
        RegisterCommand('+aiptt', function()
            if not VoiceState.sttEnabled then return end
            if VoiceState.isRecording then return end

            -- Get the NPC the player is currently targeting
            local npc = AINPC_Interaction and AINPC_Interaction.currentTargetNPC
            if not npc then
                AINPC_Utils.debug('PTT: No NPC targeted, not recording')
                return
            end

            VoiceState.currentTargetNPC = npc
            AINPC_Voice.startListening()
        end, false)

        RegisterCommand('-aiptt', function()
            if not VoiceState.isRecording then return end
            AINPC_Voice.stopListening()
        end, false)

        -- Register the keybind mapping
        RegisterKeyMapping('+aiptt', 'AI NPCs — Push to Talk (hold)', 'keyboard', AINPC_Config.voice.pttKey or 'H')

        AINPC_Utils.log('Push-to-talk bound to key: ' .. (AINPC_Config.voice.pttKey or 'H'))
    end
end)

-- ===========================
--  TEXT-TO-SPEECH (NPC speaks)
-- ===========================

function AINPC_Voice.speak(npc, text)
    if not VoiceState.enabled then return end
    if not npc or not text or text == '' then return end

    -- Check concurrent voice limit
    if VoiceState.voiceCount >= AINPC_Config.voice.maxConcurrentVoices then
        return
    end

    -- Determine voice based on personality
    local voice = AINPC_Voice._getVoiceForNPC(npc)

    -- Request TTS from server (keeps API key server-side)
    TriggerServerEvent('ai_npcs:server:requestTTS', npc.id, text, voice)
end

function AINPC_Voice._getVoiceForNPC(npc)
    if not npc.identity then return AINPC_Config.voice.voiceMap.default end

    local personalityType = npc.personalityType or 'friendly_civilian'
    local emotion = (npc.state and npc.state.emotion) or 'neutral'

    -- Map personality/emotion to voice
    local voiceKey = 'default'
    if personalityType == 'aggressive_civilian' or emotion == 'angry' then
        voiceKey = 'aggressive'
    elseif personalityType == 'nervous_civilian' or emotion == 'fearful' then
        voiceKey = 'nervous'
    elseif personalityType == 'friendly_civilian' or emotion == 'happy' then
        voiceKey = 'friendly'
    elseif npc.identity.age and npc.identity.age > 60 then
        voiceKey = 'elderly'
    end

    return AINPC_Config.voice.voiceMap[voiceKey] or AINPC_Config.voice.voiceMap.default
end

-- ===========================
--  AUDIO PLAYBACK
--  Server sends a filename; client loads it via NUI fetch
-- ===========================

RegisterNetEvent('ai_npcs:client:playVoice', function(npcId, filename, duration)
    if not VoiceState.enabled then return end
    if not filename or filename == '' then return end

    local npc = AINPC_ClientNPCs and AINPC_ClientNPCs.npcs[npcId]
    if not npc then return end

    AINPC_Voice._playAudio(npc, filename, duration)
end)

function AINPC_Voice._playAudio(npc, filename, duration)
    -- Send to NUI for audio playback
    -- The NUI fetches the file from the resource's web directory
    SendNUIMessage({
        action = 'playVoice',
        filename = filename,
        npcId = npc.id,
    })

    -- Track active voice
    VoiceState.activeVoices[npc.id] = {
        startTime = GetGameTimer(),
        duration = (duration or 3) * 1000,
    }
    VoiceState.voiceCount = VoiceState.voiceCount + 1

    -- Decrement after duration
    SetTimeout((duration or 3) * 1000, function()
        if VoiceState.activeVoices[npc.id] then
            VoiceState.activeVoices[npc.id] = nil
            VoiceState.voiceCount = math.max(0, VoiceState.voiceCount - 1)
        end
    end)

    -- Play lip sync animation
    AINPC_Voice._playLipSync(npc, duration or 3)
end

function AINPC_Voice._playLipSync(npc, duration)
    if not npc.handle or not DoesEntityExist(npc.handle) then return end

    -- Use GTA's native lip sync
    PlayFacialAnim(npc.handle, 'mic_chatter', 'mp_facial')

    -- Stop after duration
    SetTimeout((duration or 3) * 1000, function()
        if DoesEntityExist(npc.handle) then
            PlayFacialAnim(npc.handle, 'mood_idle_normal', 'facials@gen_male@variations@normal')
        end
    end)
end

-- ===========================
--  SPEECH-TO-TEXT (Player speaks)
--  Records via NUI MediaRecorder, sends audio to server for transcription
-- ===========================

function AINPC_Voice.startListening()
    if not VoiceState.enabled or not VoiceState.sttEnabled then return end
    if VoiceState.isRecording then return end

    VoiceState.isRecording = true

    -- Start recording via NUI
    SendNUIMessage({
        action = 'startRecording',
    })

    AINPC_Utils.debug('Started voice recording')
end

function AINPC_Voice.stopListening()
    if not VoiceState.isRecording then return end

    VoiceState.isRecording = false

    -- Stop recording and get audio
    SendNUIMessage({
        action = 'stopRecording',
    })

    AINPC_Utils.debug('Stopped voice recording, waiting for transcript...')
end

-- NUI callback: receives the recorded audio from the browser
RegisterNUICallback('sttAudio', function(data, cb)
    if data and data.audio and #data.audio > 100 then
        -- Send audio to server for transcription via OpenAI Whisper
        TriggerServerEvent('ai_npcs:server:transcribeAudio', data.audio)
    else
        AINPC_Utils.debug('STT: no audio data received from NUI')
    end
    cb({ status = 'ok' })
end)

-- Server sends back the transcript
RegisterNetEvent('ai_npcs:client:sttResult', function(transcript)
    if not transcript or transcript == '' then
        AINPC_Utils.debug('STT: empty transcript')
        return
    end

    AINPC_Utils.debug(('STT transcript: "%s"'):format(transcript:sub(1, 80)))

    -- Send the transcript as a message to the current target NPC
    local npc = VoiceState.currentTargetNPC or
                (AINPC_Interaction and AINPC_Interaction.currentTargetNPC)

    if npc and AINPC_Interaction then
        AINPC_Interaction.sendMessage(npc, transcript)
    else
        AINPC_Utils.debug('STT: no target NPC to send message to')
    end

    -- Clear target
    VoiceState.currentTargetNPC = nil
end)

-- ===========================
--  STATUS
-- ===========================

function AINPC_Voice.isEnabled()
    return VoiceState.enabled
end

function AINPC_Voice.isRecording()
    return VoiceState.isRecording
end

function AINPC_Voice.getActiveVoiceCount()
    return VoiceState.voiceCount
end

-- ===========================
--  EXPORTS
-- ===========================

exports('Speak', function(npc, text)
    AINPC_Voice.speak(npc, text)
end)

exports('IsEnabled', function()
    return AINPC_Voice.isEnabled()
end)

exports('IsRecording', function()
    return AINPC_Voice.isRecording()
end)

exports('StartListening', function()
    AINPC_Voice.startListening()
end)

exports('StopListening', function()
    AINPC_Voice.stopListening()
end)

_G.AINPC_Voice = AINPC_Voice
