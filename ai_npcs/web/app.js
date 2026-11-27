// ============================================================
//  AI NPCs — Web UI / NUI Handler
//  Handles:
//    1. TTS playback (loads MP3 from resource web/audio/ dir)
//    2. STT recording (MediaRecorder → base64 → NUI callback)
// ============================================================

// Audio player for TTS playback
const audioPlayer = document.getElementById('audio-player');
const voiceContainer = document.getElementById('voice-container');
const recordingIndicator = document.getElementById('recording-indicator');

// Recording state
let mediaRecorder = null;
let audioChunks = [];
let recordingStream = null;

// ===========================
//  NUI MESSAGE LISTENER
// ===========================

window.addEventListener('message', (event) => {
    const data = event.data;
    switch (data.action) {
        case 'playVoice':
            playVoice(data.filename, data.npcId);
            break;
        case 'startRecording':
            startRecording();
            break;
        case 'stopRecording':
            stopRecording();
            break;
    }
});

// ===========================
//  TEXT-TO-SPEECH PLAYBACK
//  Loads MP3 file from the resource's web/audio/ directory
// ===========================

function playVoice(filename, npcId) {
    if (!filename) return;

    // Build URL to the audio file in the resource's web directory
    // NUI can access resource files via the resource path
    const resourceName = GetParentResourceName();
    const audioUrl = `https://${resourceName}/audio/${filename}`;

    // Set as audio source and play
    audioPlayer.src = audioUrl;
    audioPlayer.volume = 0.8;

    audioPlayer.play().catch(err => {
        console.error('[AI NPCs] Audio playback failed:', err);
        // Retry with a cache-busting query param
        audioPlayer.src = audioUrl + '?t=' + Date.now();
        audioPlayer.play().catch(err2 => {
            console.error('[AI NPCs] Audio retry failed:', err2);
        });
    });
}

// ===========================
//  SPEECH-TO-TEXT RECORDING
//  Records microphone audio, converts to base64, sends to Lua
// ===========================

async function startRecording() {
    try {
        const stream = await navigator.mediaDevices.getUserMedia({
            audio: {
                echoCancellation: true,
                noiseSuppression: true,
                autoGainControl: true,
            }
        });
        recordingStream = stream;
        mediaRecorder = new MediaRecorder(stream, {
            mimeType: 'audio/webm;codecs=opus',
        });
        audioChunks = [];

        mediaRecorder.addEventListener('dataavailable', (event) => {
            if (event.data.size > 0) {
                audioChunks.push(event.data);
            }
        });

        mediaRecorder.start();
        recordingIndicator.style.display = 'flex';
    } catch (err) {
        console.error('[AI NPCs] Recording failed:', err);
        // Send empty result back so client can recover
        fetchNuiCallback('sttAudio', { audio: '' });
    }
}

function stopRecording() {
    if (!mediaRecorder || mediaRecorder.state === 'inactive') {
        recordingIndicator.style.display = 'none';
        // Still send empty result so client knows we're done
        if (audioChunks.length === 0) {
            fetchNuiCallback('sttAudio', { audio: '' });
        }
        return;
    }

    // Wait for the stop event to fire, then process audio
    mediaRecorder.addEventListener('stop', () => {
        const audioBlob = new Blob(audioChunks, { type: 'audio/webm' });

        // Check if we got meaningful audio
        if (audioBlob.size < 500) {
            // Too small — probably just noise or no speech
            fetchNuiCallback('sttAudio', { audio: '' });
            recordingIndicator.style.display = 'none';
            return;
        }

        const reader = new FileReader();
        reader.onloadend = () => {
            // Extract base64 data (strip the data:audio/webm;base64, prefix)
            const base64Audio = reader.result.split(',')[1];
            fetchNuiCallback('sttAudio', { audio: base64Audio });
            recordingIndicator.style.display = 'none';
        };
        reader.readAsDataURL(audioBlob);
    });

    mediaRecorder.stop();

    // Stop all audio tracks
    if (recordingStream) {
        recordingStream.getTracks().forEach(track => track.stop());
        recordingStream = null;
    }
}

// ===========================
//  NUI CALLBACK HELPER
// ===========================

function fetchNuiCallback(callbackName, data) {
    const resourceName = GetParentResourceName();
    fetch(`https://${resourceName}/${callbackName}`, {
        method: 'POST',
        headers: {
            'Content-Type': 'application/json; charset=UTF-8',
        },
        body: JSON.stringify(data),
    }).catch(err => {
        console.error('[AI NPCs] NUI callback failed:', err);
    });
}

// ===========================
//  INITIALIZATION
// ===========================

console.log('[AI NPCs] Web UI initialized (TTS + STT ready)');
