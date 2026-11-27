-- ============================================================
--  AI NPCs — Master Configuration
--  All tunable parameters for the AI NPC system
-- ============================================================

AINPC_Config = {}

-- ===========================
--  GENERAL
-- ===========================
AINPC_Config.debugMode = false              -- enable verbose logging
AINPC_Config.resourceName = 'ai_npcs'
AINPC_Config.version = '1.1.0'

-- ===========================
--  LLM / AI PROVIDER
--  API keys are NEVER stored in client files.
--  Set the API key via server.cfg convar or environment variable.
-- ===========================
AINPC_Config.llm = {
    -- Provider: 'openai', 'anthropic', 'local', 'custom'
    provider = 'openai',

    -- API endpoint (override for local/custom providers)
    endpoint = 'https://api.openai.com/v1/chat/completions',

    -- Model to use
    model = 'gpt-4o-mini',

    -- API key — set via convar `ai_npcs:apiKey` in server.cfg, NOT here
    -- The server reads it from GetConvar('ai_npcs:apiKey', '')
    apiKeyConvar = 'ai_npcs:apiKey',

    -- Rate limiting
    maxRequestsPerSecond = 10,
    maxRequestsPerMinute = 200,
    maxConcurrentRequests = 5,

    -- Request settings
    maxTokens = 300,                         -- keep responses short for performance
    temperature = 0.8,                       -- creativity vs consistency
    timeout = 10000,                         -- ms before request fails

    -- Fallback behavior when LLM is unavailable
    fallbackToRules = true,                  -- use rule-based AI if LLM fails
    cacheResponses = true,                   -- cache similar prompts
    cacheTTL = 300,                          -- seconds before cache entry expires

    -- Context window management
    maxMemoriesInContext = 5,                -- max memories sent to LLM
    maxRelationshipsInContext = 3,           -- max relationships sent to LLM
    maxConversationHistory = 12,

    -- Autonomous world conversations
    npcToNpcEnabled = true,
    npcToNpcChance = 0.35,
    npcToNpcCooldown = 45000,
}

-- ===========================
--  NPC TIER SYSTEM
--  NPCs are promoted/demoted based on relevance
-- ===========================
AINPC_Config.tiers = {
    -- Tier 0: Native GTA behavior (no AI overhead)
    tier0 = {
        enabled = true,
        description = 'Native GTA behavior',
    },

    -- Tier 1: Enhanced (lightweight rule-based reactions)
    tier1 = {
        enabled = true,
        description = 'Enhanced perception + rule-based reactions',
        updateInterval = 5000,               -- ms between updates
        perceptionRadius = 20.0,
    },

    -- Tier 2: Interactive (AI reasoning on interaction)
    tier2 = {
        enabled = true,
        description = 'AI reasoning when player interacts',
        updateInterval = 2000,
        perceptionRadius = 30.0,
    },

    -- Tier 3: Persistent (memory, relationships, schedules)
    tier3 = {
        enabled = true,
        description = 'Persistent AI character with memory',
        updateInterval = 1000,
        perceptionRadius = 40.0,
    },

    -- Tier 4: Full AI (advanced reasoning, voice, long-term)
    tier4 = {
        enabled = true,
        description = 'Full AI character with voice',
        updateInterval = 500,
        perceptionRadius = 50.0,
    },

    -- Promotion thresholds
    promotion = {
        -- NPC becomes Tier 1 if player within this distance for X seconds
        tier1Distance = 50.0,
        tier1Time = 3,                       -- seconds

        -- NPC becomes Tier 2 if player interacts
        tier2OnInteraction = true,

        -- NPC becomes Tier 3 if it has had > X interactions
        tier3InteractionCount = 3,

        -- NPC becomes Tier 4 if explicitly promoted by admin or story event
        tier4Manual = true,
    },

    -- Demotion: return to lower tier after inactivity
    demotionTimeout = 300,                   -- seconds of no interaction before demotion
}

-- ===========================
--  PERCEPTION
-- ===========================
AINPC_Config.perception = {
    -- Scan settings
    scanInterval = 2000,                     -- ms between perception scans
    maxEntitiesPerScan = 50,                 -- cap to avoid performance hits

    -- Detection radii (world units / meters)
    playerDetectionRadius = 30.0,
    npcDetectionRadius = 20.0,
    vehicleDetectionRadius = 25.0,
    gunshotDetectionRadius = 100.0,
    explosionDetectionRadius = 200.0,
    crimeDetectionRadius = 50.0,

    -- What events NPCs can perceive
    detectGunshots = true,
    detectExplosions = true,
    detectFights = true,
    detectCrashes = true,
    detectDeadBodies = true,
    detectWeapons = true,
    detectStolenVehicles = true,
    detectPoliceActivity = true,
    detectFires = true,
    detectInjured = true,

    -- Spatial partitioning grid
    gridSize = 100.0,                        -- cell size for spatial grid
    maxCellsPerScan = 9,                     -- 3x3 grid around NPC

    -- FOV settings (for realistic perception)
    useFOV = true,
    fovDegrees = 220,                        -- wider than human (gameplay > realism)
    fovCheckInterval = 3,                    -- check FOV every Nth scan
}

-- ===========================
--  PERSONALITY
-- ===========================
AINPC_Config.personality = {
    -- Procedural generation settings
    proceduralNames = true,
    namePool = {
        first = { 'James', 'Mary', 'John', 'Patricia', 'Robert', 'Jennifer', 'Michael', 'Linda',
                  'William', 'Elizabeth', 'David', 'Barbara', 'Richard', 'Susan', 'Joseph', 'Jessica',
                  'Thomas', 'Sarah', 'Chris', 'Karen', 'Daniel', 'Nancy', 'Matt', 'Lisa',
                  'Tony', 'Betty', 'Frank', 'Helen', 'Greg', 'Sandra', 'Joe', 'Donna',
                  'Carlos', 'Maria', 'Diego', 'Sofia', 'Ricardo', 'Carmen', 'Javier', 'Lucia' },
        last = { 'Smith', 'Johnson', 'Williams', 'Brown', 'Jones', 'Garcia', 'Miller', 'Davis',
                 'Rodriguez', 'Martinez', 'Hernandez', 'Lopez', 'Gonzalez', 'Wilson', 'Anderson',
                 'Thomas', 'Taylor', 'Moore', 'Jackson', 'Martin', 'Lee', 'Perez', 'Thompson',
                 'White', 'Harris', 'Sanchez', 'Clark', 'Ramirez', 'Lewis', 'Robinson', 'Walker',
                 'Young', 'Allen', 'King', 'Wright', 'Scott', 'Torres', 'Nguyen', 'Hill', 'Flores' },
    },

    -- Trait ranges (0-100 scale)
    traitRange = { min = 10, max = 90 },

    -- How many NPCs to promote to Tier 3+ (cap)
    maxPersistentNPCs = 250,
    maxFullAINPCs = 50,
}

-- ===========================
--  MEMORY
-- ===========================
AINPC_Config.memory = {
    -- Short-term memory
    shortTermMaxEvents = 20,                 -- events kept in RAM
    shortTermDecay = 60,                     -- seconds before events fade

    -- Episodic memory (database)
    episodicEnabled = true,
    episodicMaxPerNPC = 50,                  -- max stored episodes per NPC
    episodicImportanceThreshold = 0.3,       -- only store events above this importance

    -- Long-term memory (summarized)
    longTermEnabled = true,
    longTermMaxPerNPC = 10,                  -- max summarized long-term memories
    longTermSummarizeInterval = 3600,        -- seconds between summarization runs

    -- Relationship memory
    relationshipMemoryEnabled = true,

    -- Database
    useDatabase = true,
    tableName = 'ai_npc_memory',
    relationshipTable = 'ai_npc_relationships',
    npcTable = 'ai_npc_entities',

    -- Cleanup
    cleanupInterval = 3600,                  -- seconds between cleanup runs
    maxAgeDays = 30,                         -- delete memories older than this
}

-- ===========================
--  RELATIONSHIPS
-- ===========================
AINPC_Config.relationships = {
    -- Relationship dimensions (each tracked -100 to +100)
    dimensions = { 'trust', 'fear', 'respect', 'friendship', 'hatred', 'loyalty', 'suspicion' },

    -- How much each interaction type changes relationships
    modifiers = {
        helped = { trust = 15, friendship = 10, fear = -5 },
        robbed = { trust = -20, fear = 15, hatred = 10 },
        attacked = { trust = -15, fear = 10, hatred = 15 },
        talked_neutral = { trust = 2, friendship = 1 },
        talked_friendly = { trust = 5, friendship = 5 },
        threatened = { trust = -10, fear = 10, suspicion = 10 },
        gifted = { trust = 10, friendship = 8 },
        witnessed_crime = { suspicion = 5, fear = 5 },
    },

    -- Decay over time (per hour)
    decayPerHour = 1,

    -- Thresholds for behavior
    hostileThreshold = -30,                  -- below this = hostile
    friendlyThreshold = 30,                  -- above this = friendly
}

-- ===========================
--  DYNAMIC EVENTS
-- ===========================
AINPC_Config.events = {
    enabled = true,
    -- Min/max time between spontaneous events (seconds)
    minInterval = 300,
    maxInterval = 1800,
    -- Max concurrent events
    maxConcurrent = 5,
    -- Event types that can spawn
    types = {
        'robbery', 'fight', 'accident', 'gang_conflict',
        'police_investigation', 'missing_person', 'suspicious_vehicle',
        'business_dispute', 'npc_emergency', 'random_encounter',
    },
    -- Probability weights (higher = more likely)
    weights = {
        robbery = 10, fight = 15, accident = 15, gang_conflict = 8,
        police_investigation = 10, missing_person = 5, suspicious_vehicle = 10,
        business_dispute = 7, npc_emergency = 10, random_encounter = 20,
    },
}

-- ===========================
--  POLICE AI
-- ===========================
AINPC_Config.police = {
    enabled = true,
    -- Don't replace native police until stable
    replaceNative = false,
    -- How cops respond
    responseTime = 30,                       -- seconds to arrive after report
    investigationTime = 120,                 -- seconds spent investigating
    -- Officer personality distribution
    personalities = {
        { type = 'by_the_book', weight = 40 },
        { type = 'aggressive_cop', weight = 20 },
        { type = 'corrupt_cop', weight = 10 },
        { type = 'veteran', weight = 15 },
        { type = 'rookie', weight = 15 },
    },
    -- Force escalation
    forceLevels = {
        verbal = 0,                          -- just talk
        chase = 1,                           -- pursue on foot/vehicle
        taser = 2,                           -- non-lethal
        lethal = 3,                          -- firearms
    },
    -- Memory: remember repeat offenders
    rememberOffenders = true,
    maxRememberedOffenders = 50,
}

-- ===========================
--  GANG AI
-- ===========================
AINPC_Config.gangs = {
    enabled = true,
    -- Predefined gang definitions
    gangs = {
        {
            id = 'ballas',
            name = 'Ballas',
            color = { r = 140, g = 60, b = 200 },
            territory = { center = vector3(105.0, -1950.0, 20.0), radius = 400.0 },
            rivalries = { 'families', 'vagos' },
        },
        {
            id = 'families',
            name = 'Families',
            color = { r = 70, g = 180, b = 70 },
            territory = { center = vector3(-180.0, -1600.0, 30.0), radius = 350.0 },
            rivalries = { 'ballas', 'vagos' },
        },
        {
            id = 'vagos',
            name = 'Vagos',
            color = { r = 220, g = 180, b = 50 },
            territory = { center = vector3(340.0, -2100.0, 20.0), radius = 350.0 },
            rivalries = { 'ballas', 'families' },
        },
        {
            id = 'lost',
            name = 'Lost MC',
            color = { r = 60, g = 60, b = 60 },
            territory = { center = vector3(1100.0, -3100.0, 5.0), radius = 300.0 },
            rivalries = { 'ballas' },
        },
    },
    -- Gang activity settings
    conflictChance = 0.15,                   -- chance of conflict per encounter
    recruitmentEnabled = true,
}

-- ===========================
--  ECONOMY (lightweight)
-- ===========================
AINPC_Config.economy = {
    enabled = true,
    -- NPC income brackets
    incomeBrackets = {
        poor = { min = 50, max = 200 },
        working = { min = 200, max = 800 },
        middle = { min = 800, max = 2000 },
        wealthy = { min = 2000, max = 5000 },
    },
    -- Spending categories (simplified)
    spendingCategories = { 'food', 'rent', 'entertainment', 'savings', 'crime' },
    -- Update interval (seconds)
    updateInterval = 3600,                   -- hourly
}

-- ===========================
--  DAILY SCHEDULES
-- ===========================
AINPC_Config.schedules = {
    enabled = true,
    -- Default schedule template (24h clock)
    defaultSchedule = {
        { time = 7,  action = 'wake_up',    location = 'home' },
        { time = 8,  action = 'commute',    location = 'work' },
        { time = 9,  action = 'work',       location = 'work' },
        { time = 12, action = 'lunch',      location = 'nearby' },
        { time = 13, action = 'work',       location = 'work' },
        { time = 17, action = 'leave_work', location = 'transit' },
        { time = 18, action = 'social',     location = 'nearby' },
        { time = 21, action = 'go_home',    location = 'home' },
        { time = 23, action = 'sleep',      location = 'home' },
    },
    -- Variation: NPCs don't follow schedule exactly
    timeVariation = 30,                      -- +/- minutes
    -- Override on emergency
    emergencyOverrides = true,
}

-- ===========================
--  VOICE (optional)
-- ===========================
AINPC_Config.voice = {
    enabled = true,                          -- TTS: NPC speaks out loud
    -- TTS provider
    ttsProvider = 'openai',                  -- 'openai', 'elevenlabs', 'azure', 'local'
    ttsEndpoint = 'https://api.openai.com/v1/audio/speech',
    ttsModel = 'tts-1',
    -- Voice mapping by personality
    voiceMap = {
        aggressive = 'onyx',
        nervous = 'fable',
        friendly = 'shimmer',
        elderly = 'nova',
        default = 'alloy',
    },
    -- STT for player voice input
    sttEnabled = true,                       -- Player can speak to NPCs
    sttEndpoint = 'https://api.openai.com/v1/audio/transcriptions',
    sttModel = 'whisper-1',
    -- Push-to-talk key (hold to speak)
    pttKey = 'H',                            -- hold H to talk to nearby NPC
    -- Audio settings
    audioDistance = 15.0,                    -- how far NPC voice can be heard
    maxConcurrentVoices = 3,
}

-- ===========================
--  PERFORMANCE
-- ===========================
AINPC_Config.performance = {
    -- Max NPCs managed by AI at once (per client)
    maxManagedNPCs = 50,
    -- Max LLM requests per minute (global server)
    maxLLMPerMinute = 200,
    -- Batch size for database operations
    dbBatchSize = 20,
    -- Throttle: skip AI updates if server tick time exceeds this
    maxTickTime = 50,                        -- ms
    -- Spatial grid cell size
    gridCellSize = 100.0,
    -- Max NPCs per grid cell
    maxNPCsPerCell = 10,
}

-- ===========================
--  POPULATION MANAGER
--  Controls how ambient GTA peds are discovered and registered
-- ===========================
AINPC_Config.population = {
    -- How often to scan for nearby ambient peds (ms)
    scanInterval = 2000,
    -- How long a ped must be near the player before being registered (ms)
    promotionTime = 3000,
    -- Max peds to register per scan cycle (prevents burst registration)
    maxRegistrationPerScan = 5,
    -- Radius around player to scan for ambient peds
    scanRadius = 60.0,
    -- Max peds to track in the pending list
    maxTrackedPeds = 100,
    -- Whether to skip peds in moving vehicles
    skipMovingDrivers = true,
    -- Whether to register peds in parked vehicles
    allowParkedDrivers = true,
    -- Protect mission/story/resource-controlled characters from takeover.
    skipMissionEntities = true,
    -- Retry a client registration if the server never acknowledges it.
    pendingRegistrationTimeout = 15000,
}

-- ===========================
--  AUTONOMOUS LIFE
-- ===========================
AINPC_Config.autonomy = {
    enabled = true,
    -- Job NPCs are given a real brain as soon as they are registered.
    jobNPCsArePersistent = true,
    -- Small chance every brain cycle to do something non-work related.
    idleDecisionChance = 0.22,
    -- Optional ambient activities.
    smokingEnabled = true,
    smokingChance = 0.12,
    smokingMinSeconds = 18,
    smokingMaxSeconds = 42,
    socialRadius = 12.0,
    socialChance = 0.35,
    socialCooldownSeconds = 45,
    memoryConversationImportance = 0.65,
}

-- ===========================
--  MULTIPLAYER
-- ===========================
AINPC_Config.multiplayer = {
    -- Server-authoritative NPC ownership
    serverAuthoritative = true,
    -- How often to sync NPC state (ms)
    syncInterval = 5000,
    -- Max NPCs to sync per packet
    maxSyncPerPacket = 20,
    -- Ownership transfer distance
    ownershipTransferDistance = 60.0,
}

-- ===========================
--  FRAMEWORK INTEGRATION
-- ===========================
AINPC_Config.framework = {
    -- 'standalone', 'esx', 'qbcore', 'qbox'
    type = 'standalone',
    -- Auto-detect framework
    autoDetect = true,
    -- Integration points
    useFrameworkMoney = false,               -- use framework money system
    useFrameworkJobs = false,                -- use framework job system
}

-- ===========================
--  DATABASE
-- ===========================
AINPC_Config.database = {
    -- Uses oxmysql (already present on most servers)
    useOxmysql = true,
    -- Table names
    tables = {
        npcs = 'ai_npc_entities',
        memory = 'ai_npc_memory',
        relationships = 'ai_npc_relationships',
        world_events = 'ai_npc_world_events',
        gangs = 'ai_npc_gangs',
    },
    -- Auto-create tables on startup
    autoMigrate = true,
}

-- ===========================
--  ADMIN COMMANDS
-- ===========================
AINPC_Config.admin = {
    -- Command prefix
    prefix = '/ai',
    -- Required ace permission
    permission = 'ai_npcs.admin',
    -- Commands
    commands = {
        status = true,                       -- /ai status
        debug = true,                        -- /ai debug
        npc = true,                          -- /ai npc [id]
        memory = true,                       -- /ai memory [npcId]
        reset = true,                        -- /ai reset
        reload = true,                       -- /ai reload
        event = true,                        -- /ai event [type]
        promote = true,                      -- /ai promote [npcId] [tier]
    },
}

-- ===========================
--  RIOT SYSTEM
--  NPCs can riot when area anger reaches a threshold
-- ===========================
AINPC_Config.riots = {
    enabled = true,
    -- Area anger threshold (0-100) before a riot triggers
    angerThreshold = 70,
    -- How fast anger decays naturally (per minute)
    angerDecayRate = 5,
    -- How fast anger spreads between nearby NPCs (per minute)
    contagionRate = 15,
    -- Radius for anger contagion (meters)
    contagionRadius = 40.0,
    -- Min NPCs angry in an area to trigger a riot
    minRioters = 4,
    -- Max NPCs that can join a riot
    maxRioters = 20,
    -- How long a riot lasts before dispersing (seconds)
    maxDuration = 600,            -- 10 minutes
    -- How much anger an NPC gains from witnessing violence
    violenceAngerGain = 20,
    -- How much anger an NPC gains from being threatened
    threatAngerGain = 15,
    -- How much anger an NPC gains from seeing police brutality
    policeBrutalityAngerGain = 30,
    -- How much anger an NPC gains from poverty/desperation (per need tick)
    desperationAngerGain = 2,
    -- Chance per tick that a rioter will throw something
    throwChance = 0.15,
    -- Chance per tick that a rioter will clash with police
    clashChance = 0.10,
    -- Personalities more likely to riot (weighted)
    riotPronePersonalities = {
        aggressive_civilian = 3.0,
        gang_member = 2.5,
        criminal = 2.0,
        homeless = 1.5,
        nervous_civilian = 0.5,
        friendly_civilian = 0.3,
        businessman = 0.1,
        police_officer = 0.0,      -- police don't riot, they respond
    },
}

-- ===========================
--  NPC-VS-NPC COMBAT CONFIG
-- ===========================
AINPC_Config.npcCombat = {
    -- Enable NPC-vs-NPC combat (faction-based hostility)
    enabled = true,
    -- Range at which NPCs will detect hostile NPCs and engage (meters)
    -- Uses the NPC's perception radius by default, but can be capped
    maxEngagementRange = 40.0,
    -- Range at which NPCs will flee from hostile NPCs if they're not combat-oriented
    fleeRange = 15.0,
    -- Personalities that always engage in combat with hostile factions
    combatPersonalities = {
        police_officer = true,
        gang_member = true,
        criminal = true,
    },
    -- Personalities that may engage if aggressive enough
    conditionalCombatPersonalities = {
        aggressive_civilian = true,
        security_guard = true,
        corrupt_officer = true,
    },
    -- How often to re-evaluate combat targets (ms)
    reevaluateInterval = 5000,
}

-- ===========================
--  DEBUG VISUALIZATION
-- ===========================
AINPC_Config.debugViz = {
    enabled = false,
    -- Show perception radius
    showPerceptionRadius = true,
    -- Show NPC info above head
    showNPCInfo = true,
    -- Show relationship lines
    showRelationships = false,
    -- Info to display
    infoFields = { 'tier', 'goal', 'action', 'emotion', 'name' },
    -- Refresh rate (ms)
    refreshRate = 500,
    -- Max NPCs to visualize
    maxVisualized = 20,
}

-- ===========================
--  SAFETY
-- ===========================
AINPC_Config.safety = {
    -- Valid AI actions (anything else is rejected)
    validActions = {
        'idle', 'walk_away', 'run', 'hide', 'call_police', 'help',
        'attack', 'defend', 'talk', 'talk_npc', 'smoke', 'work', 'follow', 'investigate',
        'enter_vehicle', 'drive_away', 'go_to_work', 'go_home',
        'shop', 'eat', 'drink', 'meet_npc', 'report_crime',
        'lie', 'negotiate', 'threaten', 'flee_city', 'join_group',
        'change_relationship', 'new_goal', 'surrender', 'beg',
        'observe', 'patrol', 'guard', 'socialize',
        -- Riot actions
        'riot_protest', 'riot_chant', 'riot_throw', 'riot_clash',
        'riot_flee', 'riot_incite',
        -- NPC-vs-NPC combat actions
        'attack_npc',
    },
    -- Max dialogue length (characters)
    maxDialogueLength = 500,
    -- Block AI from revealing system info
    systemPromptProtection = true,
    -- Rate limit per player for interactions
    playerInteractionCooldown = 2,           -- seconds between interactions
}

-- ===========================
--  NPC BRAIN (Simulation Engine)
--  The brain runs the simulation loop:
--    Perception → Beliefs → Memory → Needs → Goals →
--    Emotion → Decision → Action → Consequence → Memory
-- ===========================
AINPC_Config.brain = {
    enabled = true,
    -- Tick interval: how often each NPC's brain updates (ms)
    tickInterval = 5000,
    -- Max NPCs to tick per second (staggered for performance)
    maxTicksPerSecond = 20,
    -- Initialize brain at Tier 2+ (lower tiers use reflexes only)
    minTierForBrain = 2,
    -- LLM cooldown per NPC (ms between LLM calls for the same NPC)
    llmCooldownPerNPC = 30000,
    -- Need decay rate multiplier (1.0 = normal, 0.5 = slower decay)
    needDecayMultiplier = 1.0,
    -- Belief decay rate multiplier
    beliefDecayMultiplier = 1.0,
    -- Auto-spread: chance for nearby NPCs to share information
    autoSpreadChance = 0.05,
    -- Auto-spread check interval (ms)
    autoSpreadInterval = 30000,
}

-- ===========================
--  NEEDS SYSTEM
-- ===========================
AINPC_Config.needs = {
    enabled = true,
    -- Decay needs based on in-game time (not real time)
    useGameTime = true,
    -- How often to decay needs (ms)
    decayInterval = 60000,
    -- Critical need override: if any need is critical, it overrides
    -- schedule and social goals
    criticalOverridesAll = true,
}

-- ===========================
--  GOALS SYSTEM
-- ===========================
AINPC_Config.goals = {
    enabled = true,
    -- Max active goals per NPC
    maxActiveGoals = 10,
    -- Goal completion timeout (ms): if a goal takes too long, it fails
    completionTimeout = 120000,
    -- Life goals: persistent goals that don't expire
    lifeGoalsEnabled = true,
}

-- ===========================
--  BELIEFS SYSTEM
-- ===========================
AINPC_Config.beliefs = {
    enabled = true,
    -- Max beliefs per NPC (prevents unbounded memory growth)
    maxBeliefsPerNPC = 100,
    -- Minimum confidence to keep a belief (below this, it's deleted)
    minConfidence = 0.05,
    -- Decay interval (ms)
    decayInterval = 60000,
}

-- ===========================
--  KNOWLEDGE PROPAGATION
-- ===========================
AINPC_Config.knowledge = {
    enabled = true,
    -- Max information exchanges per tick
    maxExchangesPerTick = 10,
    -- Exchange processing interval (ms)
    exchangeInterval = 2000,
    -- Proximity required for NPCs to share info (meters)
    exchangeProximity = 20.0,
    -- Auto-spread: NPCs near each other share info
    autoSpread = true,
    -- Rumor threshold: after this many hops, info becomes 'rumor'
    rumorHopThreshold = 5,
    -- Reputation cache update interval (ms)
    reputationUpdateInterval = 60000,
}

-- ===========================
--  CONVARS OVERRIDE
--  Values set in server.cfg override the defaults above
-- ===========================
function AINPC_Config.loadConvars()
    local function cv(key, default)
        return GetConvar('ai_npcs:' .. key, tostring(default))
    end

    AINPC_Config.debugMode = cv('debugMode', 'false') == 'true'
    AINPC_Config.llm.model = cv('model', AINPC_Config.llm.model)
    AINPC_Config.llm.provider = cv('provider', AINPC_Config.llm.provider)
    AINPC_Config.llm.maxRequestsPerSecond = tonumber(cv('maxRequestsPerSecond', AINPC_Config.llm.maxRequestsPerSecond)) or 10
    AINPC_Config.tiers.tier1.perceptionRadius = tonumber(cv('activationDistance', 30.0)) or 30.0

    -- Voice convars (can be toggled in server.cfg)
    AINPC_Config.voice.enabled = cv('voiceEnabled', 'true') == 'true'
    AINPC_Config.voice.sttEnabled = cv('sttEnabled', 'true') == 'true'
    AINPC_Config.voice.pttKey = cv('pttKey', AINPC_Config.voice.pttKey)
    AINPC_Config.voice.ttsModel = cv('ttsModel', AINPC_Config.voice.ttsModel)
    AINPC_Config.voice.sttModel = cv('sttModel', AINPC_Config.voice.sttModel or 'whisper-1')
end

-- Load convars on script start
AINPC_Config.loadConvars()
