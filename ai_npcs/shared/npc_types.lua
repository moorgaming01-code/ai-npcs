-- ============================================================
--  AI NPCs — Personality Types & Profiles
--  Defines personality archetypes that influence NPC behavior
-- ============================================================

AINPC_Personalities = {}

-- ===========================
--  PERSONALITY ARCHETYPES
--  Each archetype defines baseline traits (0-100) and
--  behavioral tendencies that the decision engine uses.
-- ===========================

AINPC_Personalities.types = {
    -- ====================
    --  CIVILIANS
    -- ====================
    friendly_civilian = {
        label = 'Friendly Civilian',
        traits = {
            aggression = 15, intelligence = 60, sociability = 75,
            loyalty = 50, morality = 70, courage = 40,
        },
        fears = { 'violence', 'guns', 'gangs' },
        ambitions = { 'live peacefully', 'make friends' },
        reactionBias = {
            gunshot = 'flee',
            threat = 'comply',
            friendly = 'respond_friendly',
            crime = 'ignore_or_report',
        },
    },

    nervous_civilian = {
        label = 'Nervous Civilian',
        traits = {
            aggression = 10, intelligence = 55, sociability = 30,
            loyalty = 40, morality = 65, courage = 15,
        },
        fears = { 'everything', 'strangers', 'police', 'gangs' },
        ambitions = { 'stay safe', 'avoid trouble' },
        reactionBias = {
            gunshot = 'panic_flee',
            threat = 'comply_immediately',
            friendly = 'suspicious',
            crime = 'hide',
        },
    },

    aggressive_civilian = {
        label = 'Aggressive Civilian',
        traits = {
            aggression = 75, intelligence = 45, sociability = 40,
            loyalty = 30, morality = 35, courage = 70,
        },
        fears = { 'losing face', 'being disrespected' },
        ambitions = { 'be respected', 'prove strength' },
        reactionBias = {
            gunshot = 'take_cover_then_fight',
            threat = 'fight_back',
            friendly = 'dismissive',
            crime = 'join_or_watch',
        },
    },

    businessman = {
        label = 'Businessman',
        traits = {
            aggression = 25, intelligence = 80, sociability = 60,
            loyalty = 55, morality = 50, courage = 35,
        },
        fears = { 'losing money', 'scandal', 'bankruptcy' },
        ambitions = { 'get rich', 'build empire' },
        reactionBias = {
            gunshot = 'flee_call_police',
            threat = 'negotiate',
            friendly = 'network',
            crime = 'report_if_safe',
        },
    },

    -- ====================
    --  CRIMINALS
    -- ====================
    criminal = {
        label = 'Street Criminal',
        traits = {
            aggression = 60, intelligence = 50, sociability = 50,
            loyalty = 45, morality = 20, courage = 55,
        },
        fears = { 'police', 'rival gangs', 'prison' },
        ambitions = { 'make money', 'gain power' },
        reactionBias = {
            gunshot = 'fight_or_flee',
            threat = 'fight_back',
            friendly = 'cautious',
            crime = 'join',
        },
    },

    gang_member = {
        label = 'Gang Member',
        traits = {
            aggression = 70, intelligence = 45, sociability = 60,
            loyalty = 80, morality = 15, courage = 65,
        },
        fears = { 'betrayal', 'rival gangs' },
        ambitions = { 'protect territory', 'rise in gang' },
        reactionBias = {
            gunshot = 'fight',
            threat = 'fight_back',
            friendly = 'territorial',
            crime = 'participate',
        },
    },

    -- ====================
    --  LAW ENFORCEMENT
    -- ====================
    police_officer = {
        label = 'Police Officer',
        traits = {
            aggression = 40, intelligence = 65, sociability = 50,
            loyalty = 75, morality = 70, courage = 70,
        },
        fears = { 'failing duty', 'corruption exposure' },
        ambitions = { 'uphold law', 'get promoted' },
        reactionBias = {
            gunshot = 'respond_code3',
            threat = 'arrest',
            friendly = 'professional',
            crime = 'intervene',
        },
    },

    corrupt_officer = {
        label = 'Corrupt Officer',
        traits = {
            aggression = 55, intelligence = 70, sociability = 55,
            loyalty = 30, morality = 25, courage = 50,
        },
        fears = { 'getting caught', 'IA investigation' },
        ambitions = { 'make money on the side', 'stay under radar' },
        reactionBias = {
            gunshot = 'assess_profit',
            threat = 'extort',
            friendly = 'manipulate',
            crime = 'ignore_or_extort',
        },
    },

    -- ====================
    --  EMERGENCY SERVICES
    -- ====================
    paramedic = {
        label = 'Paramedic',
        traits = {
            aggression = 15, intelligence = 75, sociability = 65,
            loyalty = 60, morality = 80, courage = 60,
        },
        fears = { 'losing patient', 'making mistake' },
        ambitions = { 'save lives', 'help community' },
        reactionBias = {
            gunshot = 'wait_for_safe',
            threat = 'retreat',
            friendly = 'helpful',
            crime = 'treat_injured',
        },
    },

    firefighter = {
        label = 'Firefighter',
        traits = {
            aggression = 30, intelligence = 65, sociability = 60,
            loyalty = 70, morality = 75, courage = 85,
        },
        fears = { 'failing to save someone' },
        ambitions = { 'put out fires', 'rescue people' },
        reactionBias = {
            gunshot = 'ignore_focus_fire',
            threat = 'stand_ground',
            friendly = 'friendly',
            crime = 'ignore_if_not_fire',
        },
    },

    -- ====================
    --  SERVICE WORKERS
    -- ====================
    taxi_driver = {
        label = 'Taxi Driver',
        traits = {
            aggression = 25, intelligence = 55, sociability = 70,
            loyalty = 45, morality = 55, courage = 40,
        },
        fears = { 'robbery', 'bad fares', 'accidents' },
        ambitions = { 'make tips', 'finish shift' },
        reactionBias = {
            gunshot = 'drive_away',
            threat = 'give_money',
            friendly = 'chat',
            crime = 'drive_away',
        },
    },

    mechanic = {
        label = 'Mechanic',
        traits = {
            aggression = 30, intelligence = 65, sociability = 55,
            loyalty = 50, morality = 50, courage = 45,
        },
        fears = { 'losing business', 'expensive mistakes' },
        ambitions = { 'fix cars', 'grow shop' },
        reactionBias = {
            gunshot = 'hide_in_shop',
            threat = 'comply',
            friendly = 'helpful',
            crime = 'ignore',
        },
    },

    shopkeeper = {
        label = 'Shopkeeper',
        traits = {
            aggression = 20, intelligence = 60, sociability = 65,
            loyalty = 50, morality = 60, courage = 35,
        },
        fears = { 'robbery', 'shoplifting', 'going_out_of_business' },
        ambitions = { 'run successful shop', 'serve community' },
        reactionBias = {
            gunshot = 'duck_call_police',
            threat = 'comply',
            friendly = 'welcoming',
            crime = 'call_police_if_safe',
        },
    },

    bartender = {
        label = 'Bartender',
        traits = {
            aggression = 35, intelligence = 60, sociability = 85,
            loyalty = 55, morality = 50, courage = 50,
        },
        fears = { 'bar_fights', 'losing_liquor_license' },
        ambitions = { 'good tips', 'fun atmosphere' },
        reactionBias = {
            gunshot = 'duck_call_police',
            threat = 'comply',
            friendly = 'chatty',
            crime = 'kick_out_or_ignore',
        },
    },

    security_guard = {
        label = 'Security Guard',
        traits = {
            aggression = 45, intelligence = 50, sociability = 45,
            loyalty = 60, morality = 55, courage = 50,
        },
        fears = { 'failing job', 'real criminals' },
        ambitions = { 'do the job', 'get promoted' },
        reactionBias = {
            gunshot = 'call_police_take_cover',
            threat = 'warn_then_retreat',
            friendly = 'professional',
            crime = 'confront_or_report',
        },
    },

    -- ====================
    --  MARGINALIZED
    -- ====================
    homeless = {
        label = 'Homeless Person',
        traits = {
            aggression = 30, intelligence = 45, sociability = 40,
            loyalty = 25, morality = 45, courage = 30,
        },
        fears = { 'violence', 'cold', 'hunger', 'police_harassment' },
        ambitions = { 'survive', 'find food', 'get shelter' },
        reactionBias = {
            gunshot = 'flee',
            threat = 'beg',
            friendly = 'grateful',
            crime = 'ignore',
        },
    },

    -- ====================
    --  ELITE
    -- ====================
    wealthy_resident = {
        label = 'Wealthy Resident',
        traits = {
            aggression = 20, intelligence = 75, sociability = 50,
            loyalty = 40, morality = 45, courage = 25,
        },
        fears = { 'kidnapping', 'losing wealth', 'scandal' },
        ambitions = { 'maintain status', 'enjoy life' },
        reactionBias = {
            gunshot = 'flee_call_security',
            threat = 'pay_off',
            friendly = 'condescending',
            crime = 'call_police',
        },
    },

    -- ====================
    --  SPECIAL
    -- ====================
    journalist = {
        label = 'Journalist',
        traits = {
            aggression = 30, intelligence = 80, sociability = 70,
            loyalty = 50, morality = 60, courage = 55,
        },
        fears = { 'missing story', 'being silenced' },
        ambitions = { 'break news', 'expose truth' },
        reactionBias = {
            gunshot = 'film_from_distance',
            threat = 'bargain',
            friendly = 'interview',
            crime = 'document',
        },
    },

    informant = {
        label = 'Criminal Informant',
        traits = {
            aggression = 35, intelligence = 70, sociability = 60,
            loyalty = 20, morality = 30, courage = 30,
        },
        fears = { 'being_exposed', 'retaliation' },
        ambitions = { 'survive', 'profit from information' },
        reactionBias = {
            gunshot = 'flee',
            threat = 'offer_info',
            friendly = 'trade_information',
            crime = 'sell_info_to_police',
        },
    },
}

-- ===========================
--  PERSONALITY GENERATION
--  Generates a procedural identity for an NPC
-- ===========================

function AINPC_Personalities.generate(personalityType, opts)
    opts = opts or {}
    local archetype = AINPC_Personalities.types[personalityType] or AINPC_Personalities.types.friendly_civilian

    -- Generate name
    local name = opts.name
    if not name and AINPC_Config.personality.proceduralNames then
        local pool = AINPC_Config.personality.namePool
        local first = pool.first[math.random(1, #pool.first)]
        local last = pool.last[math.random(1, #pool.last)]
        name = first .. ' ' .. last
    end

    -- Generate age based on type
    local age = opts.age or math.random(18, 75)
    if personalityType == 'gang_member' then age = math.random(16, 35) end
    if personalityType == 'wealthy_resident' then age = math.random(35, 70) end

    -- Generate traits with variation around archetype baseline
    local traits = {}
    local range = AINPC_Config.personality.traitRange
    for trait, baseline in pairs(archetype.traits or {}) do
        local variation = math.random(-15, 15)
        traits[trait] = math.max(range.min, math.min(range.max, baseline + variation))
    end

    -- Generate financial situation
    local financial = 'working'
    if personalityType == 'wealthy_resident' or personalityType == 'businessman' then
        financial = 'wealthy'
    elseif personalityType == 'homeless' then
        financial = 'poor'
    elseif personalityType == 'criminal' or personalityType == 'gang_member' then
        financial = math.random() > 0.5 and 'poor' or 'working'
    end

    -- Generate emotional state (starts neutral)
    local emotion = 'neutral'

    return {
        name = name,
        age = age,
        personalityType = personalityType,
        traits = traits,
        fears = archetype.fears or {},
        ambitions = archetype.ambitions or {},
        reactionBias = archetype.reactionBias or {},
        financial = financial,
        emotion = emotion,
        morality = traits.morality or 50,
        aggression = traits.aggression or 30,
        intelligence = traits.intelligence or 50,
        sociability = traits.sociability or 50,
        loyalty = traits.loyalty or 50,
    }
end

-- ===========================
--  EMOTION SYSTEM
--  Tracks and modifies NPC emotional states
-- ===========================

AINPC_Personalities.emotions = {
    neutral = { label = 'Neutral', modifiers = {} },
    happy = { label = 'Happy', modifiers = { sociability = 10, aggression = -5 } },
    angry = { label = 'Angry', modifiers = { aggression = 20, sociability = -10 } },
    fearful = { label = 'Fearful', modifiers = { courage = -15, aggression = -10 } },
    sad = { label = 'Sad', modifiers = { sociability = -10, aggression = -5 } },
    suspicious = { label = 'Suspicious', modifiers = { trust = -10, intelligence = 5 } },
    excited = { label = 'Excited', modifiers = { sociability = 10, aggression = 5 } },
    calm = { label = 'Calm', modifiers = {} },
    panicked = { label = 'Panicked', modifiers = { courage = -20, intelligence = -10 } },
    confident = { label = 'Confident', modifiers = { courage = 10, aggression = 5 } },
}

-- Transition emotion based on event
function AINPC_Personalities.emotionTransition(currentEmotion, event, personality)
    local transitions = {
        gunshot = function(p)
            if p.traits.courage and p.traits.courage < 30 then return 'panicked' end
            if p.traits.aggression and p.traits.aggression > 70 then return 'angry' end
            return 'fearful'
        end,
        threatened = function(p)
            if p.traits.aggression and p.traits.aggression > 60 then return 'angry' end
            return 'fearful'
        end,
        helped = function(p)
            return 'happy'
        end,
        robbed = function(p)
            if p.traits.aggression and p.traits.aggression > 60 then return 'angry' end
            return 'fearful'
        end,
        friendly_interaction = function(p)
            return 'happy'
        end,
        witnessed_violence = function(p)
            if p.traits.courage and p.traits.courage < 30 then return 'panicked' end
            return 'fearful'
        end,
    }

    local transition = transitions[event]
    if transition then
        return transition(personality)
    end
    return currentEmotion
end

-- ===========================
--  FACTION HOSTILITY MATRIX
--  Determines which factions are hostile to each other.
--  Used by perception and combat systems for NPC-vs-NPC combat.
-- ===========================

AINPC_Personalities.factions = {
    civilian = { label = 'Civilian' },
    police = { label = 'Police' },
    gang = { label = 'Gang' },
    criminal = { label = 'Criminal' },
}

-- Hostility matrix: [factionA][factionB] = true means A is hostile to B
-- This is the DEFAULT hostility; individual NPC relationships can override
AINPC_Personalities.hostilityMatrix = {
    -- Police are hostile to gangs and criminals
    police = { gang = true, criminal = true },
    -- Gangs are hostile to police and rival gangs
    gang = { police = true, gang = true, criminal = false },
    -- Criminals are hostile to police
    criminal = { police = true },
    -- Civilians are not hostile to anyone by default
    civilian = {},
}

-- Check if two factions are hostile to each other
-- @param factionA string
-- @param factionB string
-- @return boolean
function AINPC_Personalities.areFactionsHostile(factionA, factionB)
    if not factionA or not factionB then return false end
    if factionA == factionB then return false end
    local matrix = AINPC_Personalities.hostilityMatrix[factionA]
    if not matrix then return false end
    return matrix[factionB] == true
end

-- Get an NPC's faction from their personality type or identity
-- @param npc table — NPC state object
-- @return string faction
function AINPC_Personalities.getFaction(npc)
    if not npc then return 'civilian' end
    -- Check top-level faction field first (set by ai_manager and client sync)
    if npc.faction then
        return npc.faction
    end
    -- Check identity (set by ai_manager)
    if npc.identity and npc.identity.faction then
        return npc.identity.faction
    end
    -- Fall back to personalityType
    local pType = npc.personalityType
    if pType == 'police_officer' or pType == 'corrupt_officer' then
        return 'police'
    elseif pType == 'gang_member' then
        return 'gang'
    elseif pType == 'criminal' then
        return 'criminal'
    end
    return 'civilian'
end
