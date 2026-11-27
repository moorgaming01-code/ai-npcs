# AI NPCs — Living World Framework for FiveM

Transforms the GTA V NPC population into an AI-driven living world where NPCs perceive their surroundings, have personalities, make decisions, remember interactions, develop relationships, and create dynamic emergent situations.

## The NPC Brain — Simulation Engine

The core of this system is not an LLM attached to NPCs. It is a **simulation engine** that runs the following loop for every persistent NPC:

```
Perception → Beliefs → Memory → Needs → Goals → Emotion → Decision → Action → Consequence → Memory
```

### Key Principle: Game code = reflexes, LLM = reasoning

| Situation | Controller |
|-----------|-----------|
| Gunshot nearby | Local reflex (flee) |
| Car approaching | GTA/native AI |
| NPC walking to work | Local scheduler |
| Player asks "Do you know John?" | LLM |
| NPC decides whether to betray gang | LLM |
| NPC remembers player robbed them | Memory system |
| NPC chooses destination | Decision engine (local) |
| NPC physically walks there | GTA navigation |
| NPC speaks | LLM + TTS |

This makes the system far cheaper and more reliable than sending every decision to an LLM.

### Needs System

Every persistent NPC has needs that decay over time:

- **Hunger** — drives food-seeking behavior
- **Energy** — drives rest/sleep
- **Money** — drives work/crime
- **Safety** — drops when danger is detected; drives flee/hide
- **Social** — drives conversation/meetings
- **Status/Respect** — especially important for gang members and criminals

When a need crosses an urgency threshold, it generates a goal. Critical needs override almost everything.

**Example chain:**
```
NPC was already late for work
→ player pulls gun
→ NPC decides safety is more important than work
→ flees
→ misses work
→ loses money
→ becomes stressed
→ remembers the player
→ later recognizes the player
```

### Goals System

Goals are generated from needs, events, schedules, and relationships. They compete for priority based on:

- Need urgency (critical needs dominate)
- Personality modifiers (aggressive NPCs prioritize status; nervous NPCs prioritize safety)
- Context (if in danger, safety goals double in priority)

Goals include: find_food, sleep, find_safety, flee, earn_money, keep_job, pay_rent, socialize, gain_status, defend_territory, protect_loved_one, get_revenge, avoid_police, investigate_crime, and more.

### Beliefs System (Partial Knowledge)

NPCs don't know everything. Each NPC has its own **belief set** that may be incomplete, outdated, or wrong.

```
PLAYER: John

NPC A:
  knows John stole a car (witnessed, 95% confident)
  believes John is dangerous
  has actually seen John

NPC B:
  heard John stole a car (told by stranger, 35% confident)
  isn't sure

NPC C:
  has never heard of John
```

This enables:
- **Witnesses** — NPCs who saw a crime
- **Rumors** — information that spreads with decreasing accuracy
- **Misinformation** — NPCs can be told false things
- **Gossip** — NPCs near each other share notable information
- **Reputation** — players build reputation among NPCs over time
- **Investigations** — police piece together beliefs from witnesses

### Knowledge Propagation

Information spreads between NPCs through several pathways:

- **Witness → Police**: NPC reports crime directly to nearby officer
- **Witness → Friend → Friend**: Rumor spread (confidence decreases each hop)
- **Police Broadcast**: Officers share crime info with all other officers
- **Auto-spread**: NPCs near each other have a chance to share notable beliefs
- **Rumor distortion**: After 5+ hops, information becomes 'rumor' (low confidence)

### Emotions

Emotions are derived from needs, beliefs, and recent events:

- Safety critical → panicked/fearful
- Hunger critical → stressed
- Energy critical → tired
- Money critical → stressed
- Social critical → sad/lonely
- Status low (for status-driven NPCs) → angry
- All needs satisfied → calm/happy

Emotions influence dialogue and decision-making.

### Planner System (Multi-Step Plans)

Goals that require complex behavior are upgraded to multi-step plans:

```
GOAL: Get revenge on player
PLAN:
  1. Find out where player is
  2. Acquire weapon
  3. Follow player
  4. Wait for opportunity
  5. Attack
  6. Escape
  7. Remember outcome
```

Each step is executed one at a time. After each step, the NPC observes the result and decides whether to continue, modify, or abandon the plan. Safety-critical situations automatically abort plans and trigger flee behavior.

### Authoritative World Time

The server does NOT use `GetClockHours()` (unreliable server-side) or `GetGameTimer()` (real milliseconds, not GTA time). Instead, a client reports the authoritative GTA clock to the server, which distributes it to all simulation systems. This ensures need decay, schedules, and time-of-day logic use the correct in-game time.

### Server-Side Validation

All client reports are validated server-side:
- **Ownership**: Does this client actually own this NPC?
- **Proximity**: Is the NPC/player actually near the reported location?
- **Sanity**: Are coordinates within GTA V map bounds?
- **Rate limiting**: Max 30 reports per client per minute
- **Deduplication**: Identical reports within 5 seconds are rejected
- **Type validation**: Crime types, interaction types, and coordinate formats are checked

### Full Brain Persistence

Tier 3+ NPCs save their complete brain state to the database:
- Needs (current values and weights)
- Beliefs (all beliefs with confidence and source)
- Active goals (with priorities and status)
- Emotions (current state and cause)
- Life goals (persistent personality-driven goals)

On server restart, the brain is reconstructed from the saved state. A Tier 3 NPC wakes up knowing who it is, what it believes, what it needs, and what it was doing.

### Knowledge Propagation Limits

To prevent chain reactions across hundreds of NPCs:
- **Max propagation depth**: 5 hops (then info becomes 'rumor' and stops)
- **Max recipients per event**: 3 NPCs per exchange
- **Max updates per NPC per minute**: 5 (rate limiting)
- **Deduplication**: Same info can't be exchanged twice within 10 seconds
- **Police broadcast cooldown**: 30 seconds between radio calls
- **Global cap**: 200 pending exchanges maximum
- **Auto-spread cap**: 5 NPCs can share info per tick

## Features

- **NPC Brain**: Full simulation loop (needs, goals, beliefs, emotions, plans, decisions)
- **Planner**: Multi-step plans for complex goals (revenge, investigation, robbery)
- **Authoritative World Time**: Client-synced GTA clock (not GetClockHours or GetGameTimer)
- **Server-Side Validation**: All client reports validated (ownership, proximity, rate limits)
- **Full Brain Persistence**: Needs, beliefs, goals, emotions saved to database across restarts
- **Knowledge Limits**: Hard caps on propagation depth, rate, and dedup to prevent chain reactions
- **Tiered AI System**: NPCs are promoted/demoted based on relevance (Tier 0-4)
- **Perception System**: NPCs detect players, gunshots, crimes, emergencies, and more
- **Personality System**: 20+ personality archetypes that influence behavior
- **Decision Engine**: Local rules first, LLM reasoning second (cheaper, more reliable)
- **Memory System**: Short-term, episodic, and long-term memory with importance scoring
- **Relationship System**: Trust, fear, friendship, hatred, and more (with decay)
- **Belief System**: Partial knowledge, uncertainty, misinformation, reputation
- **Knowledge Propagation**: Rumors, gossip, witness reports, police broadcasts
- **Dynamic Events**: Emergent situations (robberies, fights, gang conflicts, etc.)
- **Police AI**: Investigative police behavior with force escalation
- **Gang AI**: Territory-based gang system with rivalries
- **NPC Economy**: Lightweight income/spending simulation
- **Daily Schedules**: NPCs follow time-based routines
- **Natural Conversation**: Talk to NPCs via LLM with full brain context
- **Voice Support**: Optional TTS/STT integration
- **Multiplayer-Safe**: Server-authoritative NPC ownership
- **Framework-Agnostic**: Works standalone, with ESX, QBCore, or Qbox
- **Admin Tools**: Full suite of admin commands including brain inspection
- **Performance-Optimized**: Spatial partitioning, rate limiting, caching, batching

## Installation

### 1. Install Dependencies

- [oxmysql](https://github.com/overextended/oxmysql) (required for memory/relationships)

### 2. Add the Resource

Place the `ai_npcs` folder in your `resources/[standalone]` directory.

### 3. Configure server.cfg

Add the following to your `server.cfg`:

```cfg
# Required: oxmysql
ensure oxmysql

# AI NPCs resource
ensure ai_npcs

# Set your LLM API key (REQUIRED for AI conversations)
setr ai_npcs:apiKey "your-openai-api-key-here"

# Optional: Override defaults
setr ai_npcs:model "gpt-4o-mini"
setr ai_npcs:provider "openai"
setr ai_npcs:maxRequestsPerSecond 10
setr ai_npcs:activationDistance 30.0
setr ai_npcs:debugMode false
```

### 4. Database Setup

The resource auto-creates tables on startup (if `autoMigrate = true` in config).

To manually create tables, run `sql/migrations.sql` in your database.

### 5. Restart Server

Restart your server. You should see:
```
[AI NPCs] AI NPC Manager initialized successfully
[AI NPCs] Framework detected: qbcore
[AI NPCs] Database migrations complete
```

## Configuration

All configuration is in `shared/config.lua`. Key settings:

### LLM / AI Provider

```lua
AINPC_Config.llm = {
    provider = 'openai',           -- 'openai', 'anthropic', 'local', 'custom'
    model = 'gpt-4o-mini',
    apiKeyConvar = 'ai_npcs:apiKey', -- Set in server.cfg, NOT here
    maxRequestsPerSecond = 10,
    fallbackToRules = true,        -- Use rule-based AI if LLM fails
}
```

**IMPORTANT**: Never put your API key in `config.lua`. Always use the convar:
```cfg
setr ai_npcs:apiKey "sk-..."
```

### NPC Tiers

| Tier | Description | Update Interval | Perception Radius |
|------|-------------|-----------------|-------------------|
| 0 | Native GTA behavior | N/A | N/A |
| 1 | Enhanced + rule-based | 5000ms | 20m |
| 2 | AI reasoning on interaction | 2000ms | 30m |
| 3 | Persistent memory + relationships | 1000ms | 40m |
| 4 | Full AI + voice | 500ms | 50m |

NPCs auto-promote when players are near or interact with them, and auto-demote after inactivity.

### Population Manager — Ambient Ped Discovery

The Population Manager (client-side) discovers existing GTA V ambient pedestrians and registers them with the AI system. It does NOT spawn new peds.

```
GTA ambient ped near player
      ↓ (scan every 2s, 60m radius)
Population Manager tracks ped
      ↓ (ped stays near for 3s)
Register with server (model, coords, heading, gender)
      ↓
Server generates identity (name, age, occupation, personality)
      ↓
Server sends full NPC data back to client
      ↓
Client links NPC to ped entity
      ↓
NPC appears in debug with real name, occupation, emotion
```

**Key features:**
- **Deduplication:** Each ped is only registered once (tracked by entity handle)
- **Model preservation:** The ped's existing GTA model is never replaced
- **Contextual personality:** Personality inferred from ped model (police model → police_officer, etc.)
- **Contextual occupation:** Occupation inferred from model + location (near hospital → medical worker)
- **Staggered registration:** Max 5 peds registered per scan cycle to prevent bursts
- **Cleanup:** Lost peds (despawned/left streaming) are detected and cleaned up

### NPC Identity Generation

Every registered NPC gets a unique identity:

| Field | Source |
|-------|--------|
| Name | Weighted name pool (200+ names, gender + occupation biased) |
| Age | Personality type (gang: 16-35, wealthy: 35-70, default: 18-75) |
| Gender | Ped model hash lookup |
| Occupation | Model + location + personality (40+ occupations) |
| Personality | Ped model category (16 archetypes) |
| Faction | Personality type (police, gang, criminal, civilian) |
| Home Area | Location context (hospital, beach, business, etc.) |
| Traits | Archetype baseline ± random variation |

### Performance

```lua
AINPC_Config.performance = {
    maxManagedNPCs = 50,          -- Max AI NPCs per client
    maxLLMPerMinute = 200,        -- Global LLM rate limit
    gridCellSize = 100.0,         -- Spatial partitioning cell size
}
AINPC_Config.population = {
    scanInterval = 2000,          -- ms between ambient ped scans
    promotionTime = 3000,         -- ms near player before registration
    maxRegistrationPerScan = 5,   -- stagger registration
    scanRadius = 60.0,            -- ped discovery radius
}
```

## Admin Commands

| Command | Description |
|---------|-------------|
| `/ai status` | Show system status and statistics |
| `/ai debug` | Toggle debug visualization (shows NPC info above heads) |
| `/ai npc [id]` | Show detailed info about a specific NPC |
| `/ai brain [npcId]` | Show NPC brain state (needs, goals, beliefs, emotions) |
| `/ai reputation [playerId]` | Show player reputation among NPCs |
| `/ai memory [npcId]` | Show memories for a specific NPC |
| `/ai population` | Show population statistics (tier breakdown, brain count, scan stats) |
| `/ai inspect` | Inspect the nearest AI NPC (shows full identity + state) |
| `/ai reset` | Reset all NPC state (preserves database) |
| `/ai reload` | Reload configuration from convars |
| `/ai event [type]` | Spawn a dynamic event (robbery, fight, etc.) |
| `/ai promote [id] [tier]` | Promote an NPC to a specific tier |

## Player Controls

| Key | Action |
|-----|--------|
| `E` | Talk to nearby AI NPC |
| `H` | Threaten nearby AI NPC |
| `/aigift` | Give gift to nearby NPC |
| `/aihelp` | Help nearby NPC |

## Architecture

```
ai_npcs/
├── fxmanifest.lua
├── client/
│   ├── population_manager.lua -- Ambient ped discovery, dedup, registration
│   ├── npc_manager.lua    -- NPC registration, tier management, sync, debug UI
│   ├── perception.lua     -- Environment scanning and event detection
│   ├── behavior.lua       -- Decision execution, action handlers, brain integration
│   ├── navigation.lua     -- Pathfinding and movement
│   ├── interaction.lua    -- Player-NPC conversations and interactions
│   ├── combat.lua         -- Combat behavior and force escalation
│   ├── driving.lua        -- Vehicle behavior and driving AI
│   └── voice.lua          -- TTS/STT (optional)
├── server/
│   ├── ai_manager.lua     -- Central NPC state, identity generation, ownership
│   ├── world_time.lua     -- Authoritative GTA clock (client-synced, not GetClockHours)
│   ├── validation.lua     -- Server-side validation of all client reports
│   ├── brain.lua          -- NPC Brain: lightweight (T1) + full (T2+) simulation
│   ├── brain_persistence.lua -- Save/load full brain state across restarts
│   ├── knowledge.lua      -- Knowledge propagation (rumors, witnesses, reputation)
│   ├── llm.lua            -- LLM gateway with caching and rate limiting
│   ├── memory.lua         -- Short-term, episodic, long-term memory
│   ├── relationships.lua  -- Relationship tracking and decay
│   ├── world_state.lua    -- Global world state and event tracking
│   ├── jobs.lua           -- Occupations, schedules, economy
│   ├── events.lua         -- Dynamic world event generation
│   └── admin.lua          -- Admin commands, population stats, TTS handler
├── shared/
│   ├── config.lua         -- All configuration
│   ├── npc_types.lua      -- Personality archetypes and generation
│   ├── names.lua          -- Large weighted name pools (gender/occupation biased)
│   ├── ped_models.lua     -- Ped model categorization + contextual selection
│   ├── occupations.lua    -- Occupation detection from model/location/personality
│   ├── utilities.lua      -- Helper functions, spatial grid, rate limiter
│   ├── needs.lua          -- Need system (hunger, energy, money, safety, etc.)
│   ├── goals.lua          -- Goal system (priorities, competition, completion)
│   ├── beliefs.lua        -- Belief system (partial knowledge, uncertainty)
│   └── planner.lua        -- Multi-step plan system (Goal→Plan→Step→Action→Observe)
├── web/
│   ├── index.html         -- NUI for voice playback
│   ├── app.js             -- Voice playback and STT recording
│   ├── style.css          -- UI styles
├── sql/
│   └── migrations.sql     -- Database schema (7 tables)
└── README.md
```

## How It Works

### NPC Lifecycle

1. **Spawn**: GTA V spawns NPCs natively (Tier 0)
2. **Detection**: Client scans for peds near the player
3. **Promotion to Tier 1**: After being near a player for 3+ seconds, a ped becomes an AI NPC
4. **Promotion to Tier 2**: When a player interacts (talks, threatens, etc.)
5. **Promotion to Tier 3**: After 3+ interactions, NPC gets persistent memory
6. **Promotion to Tier 4**: Manual promotion by admin or story events
7. **Demotion**: After 5 minutes of no interaction, NPC drops a tier

### Decision Flow

```
Perception → Personality → Memory → Relationships → Goals → World State
                                                              ↓
                                                          DECISION
                                                              ↓
                                                    Validated Action
                                                              ↓
                                              Behavior Handler (GTA Native)
```

### Memory System

- **Short-term**: Last 20 events, fades after 60 seconds (RAM only)
- **Episodic**: Important events stored in database (max 50 per NPC)
- **Long-term**: Summarized memories (max 10 per NPC)
- **Importance scoring**: Violent events > interactions > ambient events

### Safety

- LLM output is validated against a whitelist of allowed actions
- Dialogue is sanitized (length-limited, system prompt leaks removed)
- API keys never touch client-side code
- Rate limiting prevents API abuse
- Fallback to rule-based AI if LLM is unavailable

## Example AI Prompt

```
NPC: James Smith, age 34, friendly_civilian
Personality type: friendly_civilian
Traits: aggression=15, intelligence=60, sociability=75, loyalty=50, morality=70, courage=40
Fears: violence, guns, gangs
Ambitions: live peacefully, make friends
Current emotion: neutral
Financial situation: working

--- CURRENT SITUATION ---
Time: 14:30
Location: Legion Square
Players nearby: 1
  - Player 1: standing, distance: 5.2m

--- PLAYER ACTION ---
The player is: talk

--- RELEVANT MEMORIES ---
- Interacted with a player (talked_neutral)

--- RELATIONSHIPS WITH PLAYER ---
- Trust: 2, Fear: 0, Friendship: 1, Hatred: 0
```

## Example AI Response

```json
{
  "intent": "talk",
  "emotion": "happy",
  "dialogue": "Hey there! Nice day, isn't it? I was just heading to the store.",
  "target": "player",
  "confidence": 0.85
}
```

## Framework Integration

The system auto-detects your framework:
- **Qbox**: Detects `qbx_core`
- **QBCore**: Detects `qb-core`
- **ESX**: Detects `es_extended`
- **Standalone**: Default if no framework detected

To force a specific framework:
```lua
AINPC_Config.framework.type = 'qbcore'
AINPC_Config.framework.autoDetect = false
```

## Performance Notes

- **Spatial partitioning**: NPCs are organized in a grid for O(1) proximity queries
- **Rate limiting**: LLM requests are limited per second and per minute
- **Caching**: Similar LLM prompts return cached responses (5-minute TTL)
- **Batching**: Database operations and network events are batched
- **Proximity activation**: Only NPCs near players consume AI resources
- **Tier-based updates**: Higher-tier NPCs update more frequently
- **Fallback**: If LLM is unavailable, rule-based AI keeps NPCs functional

## Customization

### Adding Custom Personalities

```lua
-- In shared/npc_types.lua
AINPC_Personalities.types.my_custom_type = {
    label = 'My Custom Type',
    traits = {
        aggression = 50, intelligence = 70, sociability = 60,
        loyalty = 40, morality = 50, courage = 45,
    },
    fears = { 'failure', 'poverty' },
    ambitions = { 'succeed', 'help others' },
    reactionBias = {
        gunshot = 'flee',
        threat = 'negotiate',
        friendly = 'respond_friendly',
        crime = 'report_if_safe',
    },
}
```

### Adding Custom Events

```lua
-- In server/events.lua
AINPC_Events.definitions.my_event = {
    label = 'My Custom Event',
    minParticipants = 2,
    maxParticipants = 4,
    duration = 120,
    requiresNPCs = { 'friendly_civilian' },
    spawnLocations = 'any',
    severity = 2,
    onSpawn = function(event)
        return { dialogue = 'Something happened!' }
    end,
}
```

### Adding Custom Actions

1. Add to valid actions in config:
```lua
AINPC_Config.safety.validActions = {
    'idle', 'walk_away', 'run', -- ... existing ...
    'my_custom_action',
}
```

2. Add handler in behavior.lua:
```lua
AINPC_Behavior.handlers.my_custom_action = function(npc, decision)
    -- Your custom behavior code
end
```

## Database Schema

See `sql/migrations.sql` for the full schema. Tables:
- `ai_npc_entities`: Persistent NPC identities
- `ai_npc_memory`: Episodic and long-term memories
- `ai_npc_relationships`: NPC-to-target relationships
- `ai_npc_world_events`: Active and resolved world events
- `ai_npc_gangs`: Gang definitions

## Troubleshooting

### NPCs not appearing
- Check `/ai status` to see if NPCs are being registered
- Ensure `activationDistance` is reasonable (default 30m)
- Check that peds are spawning (GTA V native population)

### LLM not working
- Verify API key is set: `setr ai_npcs:apiKey "sk-..."`
- Check `/ai status` for "LLM Available: YES"
- Check server console for error messages
- NPCs will fall back to rule-based AI if LLM fails

### Performance issues
- Reduce `maxManagedNPCs` (default 30)
- Reduce `maxRequestsPerSecond` (default 10)
- Increase `scanInterval` (default 2000ms)
- Disable voice (`AINPC_Config.voice.enabled = false`)
- Reduce perception radii

### Database errors
- Ensure oxmysql is started before ai_npcs
- Run `sql/migrations.sql` manually
- Check database credentials in your oxmysql config

## Security

- **API keys**: Never stored in client files. Set via convar in server.cfg.
- **LLM output validation**: All AI responses are validated against allowed actions.
- **Dialogue sanitization**: System prompt leaks and excessive length are blocked.
- **Rate limiting**: Prevents API abuse and cost overruns.
- **No arbitrary execution**: LLM cannot directly call Lua natives.

## License

This resource is provided as-is for use on FiveM servers. Modify and distribute freely.

## Credits

Built as a complete AI NPC simulation framework for FiveM/GTA V.


## Living NPC behaviour (v1.1)

Job NPCs now receive a persistent brain automatically. They can follow their work routine, take small personal breaks such as smoking, notice other AI NPCs nearby, start short conversations, and retain important interactions in memory. Player conversations use the NPC's stored memories and player-specific relationship when available.

For first testing:
```cfg
set ai_npcs:apiKey "YOUR_OPENAI_API_KEY"
set ai_npcs:debugMode "true"
ensure oxmysql
ensure ai_npcs
```
