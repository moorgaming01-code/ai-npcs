-- ============================================================
-- AI NPCs — Autonomous NPC-to-NPC social brain
-- ============================================================

AINPC_Social = {}
local cooldowns = {}

local function now() return GetGameTimer() end
local function canTalk(a, b)
    local key = tostring(a) .. ':' .. tostring(b)
    if (cooldowns[key] or 0) > now() then return false end
    cooldowns[key] = now() + ((AINPC_Config.autonomy and AINPC_Config.autonomy.socialCooldownSeconds or 45) * 1000)
    return true
end

local function owner(npc)
    return npc and npc.ownerId
end

local function fallback(a, b)
    local lines = {
        {"Hey, how's it going?", "Can't complain. You?"},
        {"Busy day today.", "Yeah, I've got work in a minute."},
        {"You seen anything interesting around here?", "Not really. Same old city."},
        {"Take care.", "You too."},
    }
    local pair = lines[math.random(1, #lines)]
    return pair
end

function AINPC_Social.start(aId, bId)
    if not AINPC_Config.autonomy or not AINPC_Config.autonomy.enabled or AINPC_Config.llm.npcToNpcEnabled == false then return end
    local a = AINPC_Manager and AINPC_Manager.getNPC(aId)
    local b = AINPC_Manager and AINPC_Manager.getNPC(bId)
    if not a or not b or aId == bId then return end
    if not a.brain or not b.brain then return end
    if not canTalk(aId, bId) then return end

    local aOwner, bOwner = owner(a), owner(b)
    if not aOwner and not bOwner then return end

    local function send(pair)
        local lineA, lineB = pair[1], pair[2]
        if aOwner then
            TriggerClientEvent('ai_npcs:client:npcConversation', aOwner, aId, bId, lineA)
        end
        if bOwner then
            TriggerClientEvent('ai_npcs:client:npcConversation', bOwner, bId, aId, lineB)
        end
        if AINPC_Memory then
            AINPC_Memory.storeEvent(aId, { type='npc_conversation', involvedNPC=true, data={otherNpcId=bId, dialogue=lineA}, })
            AINPC_Memory.storeEvent(bId, { type='npc_conversation', involvedNPC=true, data={otherNpcId=aId, dialogue=lineB}, })
        end
        if AINPC_Relationships then
            AINPC_Relationships.applyInteraction(aId, 'npc', bId, 'talked_neutral', {})
            AINPC_Relationships.applyInteraction(bId, 'npc', aId, 'talked_neutral', {})
        end
    end

    if AINPC_LLM and exports['ai_npcs']:IsAvailable() then
        local context = {
            npc = a,
            otherNPC = b,
            isNPCConversation = true,
            playerAction = 'talk_npc',
            memories = {},
            perception = a.perception,
            needs = a.brain.needs,
            beliefs = a.brain.beliefs,
            emotions = a.brain.emotions,
        }
        AINPC_LLM.requestNPCConversation(aId, context, function(response)
            if response and response.dialogue then
                send({response.dialogue, response.reply or fallback(a,b)[2]})
            else
                send(fallback(a,b))
            end
        end)
    else
        send(fallback(a,b))
    end
end

RegisterNetEvent('ai_npcs:server:npcConversation', function(aId, bId)
    local src = source
    local a = AINPC_Manager and AINPC_Manager.getNPC(aId)
    if not a or a.ownerId ~= src then return end
    AINPC_Social.start(aId, bId)
end)

exports('StartNPCConversation', function(aId,bId) return AINPC_Social.start(aId,bId) end)
_G.AINPC_Social = AINPC_Social
