-- ============================================================
--  AI NPCs — Planner System
--  Upgrades the Brain from:
--    Goal → Decision → Action
--  to:
--    Goal → Planner → Plan → Step → Action → Observation → Re-plan
--
--  This enables long-running, multi-step NPC behavior.
--
--  Example:
--    GOAL: Get revenge on player
--    PLAN:
--      1. Find out where player is
--      2. Acquire weapon
--      3. Follow player
--      4. Wait for opportunity
--      5. Attack
--      6. Escape
--      7. Remember outcome
--
--  Each step is executed one at a time. After each step,
--  the NPC observes the result and decides whether to
--  continue the plan, modify it, or abandon it.
-- ============================================================

AINPC_Planner = {}

-- ===========================
--  PLAN TEMPLATES
--  Pre-defined plans for common complex goals
--  The LLM can also generate custom plans at runtime
-- ===========================

AINPC_Planner.templates = {
    get_revenge = {
        label = 'Get Revenge',
        steps = {
            { action = 'investigate', description = 'Find out where target is', requiresLLM = false },
            { action = 'acquire_weapon', description = 'Get a weapon', requiresLLM = false },
            { action = 'follow', description = 'Follow target', requiresLLM = false },
            { action = 'wait', description = 'Wait for opportunity', requiresLLM = true },
            { action = 'attack', description = 'Attack target', requiresLLM = false },
            { action = 'flee', description = 'Escape', requiresLLM = false },
            { action = 'remember', description = 'Remember outcome', requiresLLM = false },
        },
    },

    investigate_crime = {
        label = 'Investigate Crime',
        steps = {
            { action = 'go_to_scene', description = 'Go to crime scene', requiresLLM = false },
            { action = 'observe', description = 'Examine the scene', requiresLLM = false },
            { action = 'question_witness', description = 'Question witnesses', requiresLLM = true },
            { action = 'identify_suspect', description = 'Identify suspect', requiresLLM = true },
            { action = 'pursue_suspect', description = 'Pursue suspect', requiresLLM = false },
            { action = 'arrest', description = 'Make arrest', requiresLLM = false },
            { action = 'report', description = 'File report', requiresLLM = false },
        },
    },

    commit_robbery = {
        label = 'Commit Robbery',
        steps = {
            { action = 'scout', description = 'Scout the target', requiresLLM = false },
            { action = 'acquire_weapon', description = 'Get a weapon', requiresLLM = false },
            { action = 'approach', description = 'Approach target', requiresLLM = false },
            { action = 'threaten', description = 'Threaten victim', requiresLLM = true },
            { action = 'take_money', description = 'Take the money', requiresLLM = false },
            { action = 'flee', description = 'Escape', requiresLLM = false },
            { action = 'lay_low', description = 'Lay low', requiresLLM = false },
        },
    },

    go_to_work_full = {
        label = 'Go to Work (Full Routine)',
        steps = {
            { action = 'wake_up', description = 'Wake up', requiresLLM = false },
            { action = 'commute', description = 'Commute to work', requiresLLM = false },
            { action = 'work', description = 'Work shift', requiresLLM = false },
            { action = 'lunch', description = 'Lunch break', requiresLLM = false },
            { action = 'work', description = 'Continue working', requiresLLM = false },
            { action = 'leave_work', description = 'Leave work', requiresLLM = false },
            { action = 'commute_home', description = 'Commute home', requiresLLM = false },
        },
    },

    help_injured_person = {
        label = 'Help Injured Person',
        steps = {
            { action = 'approach', description = 'Approach the injured person', requiresLLM = false },
            { action = 'assess', description = 'Assess injuries', requiresLLM = false },
            { action = 'call_911', description = 'Call for help', requiresLLM = false },
            { action = 'assist', description = 'Provide first aid', requiresLLM = false },
            { action = 'wait_for_help', description = 'Wait for help to arrive', requiresLLM = false },
        },
    },

    defend_territory = {
        label = 'Defend Territory',
        steps = {
            { action = 'patrol', description = 'Patrol territory', requiresLLM = false },
            { action = 'detect_intruder', description = 'Detect intruder', requiresLLM = false },
            { action = 'confront', description = 'Confront intruder', requiresLLM = true },
            { action = 'call_reinforcements', description = 'Call reinforcements', requiresLLM = false },
            { action = 'attack', description = 'Attack if needed', requiresLLM = false },
            { action = 'report', description = 'Report to leader', requiresLLM = false },
        },
    },

    meet_friend = {
        label = 'Meet a Friend',
        steps = {
            { action = 'contact', description = 'Contact friend', requiresLLM = false },
            { action = 'travel', description = 'Travel to meeting spot', requiresLLM = false },
            { action = 'meet', description = 'Meet and talk', requiresLLM = true },
            { action = 'socialize', description = 'Spend time together', requiresLLM = false },
            { action = 'go_home', description = 'Go home', requiresLLM = false },
        },
    },

    flee_city = {
        label = 'Flee the City',
        steps = {
            { action = 'pack', description = 'Pack belongings', requiresLLM = false },
            { action = 'get_vehicle', description = 'Get a vehicle', requiresLLM = false },
            { action = 'drive_away', description = 'Drive out of city', requiresLLM = false },
            { action = 'lay_low', description = 'Lay low elsewhere', requiresLLM = false },
        },
    },
}

-- Map goal IDs to plan templates
AINPC_Planner.goalToPlan = {
    get_revenge = 'get_revenge',
    investigate_crime = 'investigate_crime',
    earn_money = nil,           -- depends on personality (could be robbery or work)
    defend_territory = 'defend_territory',
    meet_friend = 'meet_friend',
    find_safety = nil,          -- simple reflex, no plan needed
    flee = 'flee_city',         -- only if fleeing the city entirely
    keep_job = 'go_to_work_full',
}

-- ===========================
--  PLAN CREATION
-- ===========================

-- Create a plan from a template
function AINPC_Planner.createPlan(planId, goal)
    local template = AINPC_Planner.templates[planId]
    if not template then return nil end

    local plan = {
        id = planId,
        label = template.label,
        goalId = goal and goal.id or nil,
        steps = {},
        currentStep = 1,
        status = 'active',       -- 'active', 'completed', 'failed', 'abandoned'
        createdAt = GetGameTimer(),
        startedAt = nil,
        completedAt = nil,
        targetId = goal and goal.targetId or nil,
        observations = {},        -- results from each step
    }

    -- Copy steps
    for i, step in ipairs(template.steps) do
        plan.steps[i] = {
            action = step.action,
            description = step.description,
            requiresLLM = step.requiresLLM,
            status = 'pending',   -- 'pending', 'in_progress', 'completed', 'failed', 'skipped'
            startedAt = nil,
            completedAt = nil,
            result = nil,
        }
    end

    return plan
end

-- Create a plan from a goal (auto-selects template)
function AINPC_Planner.fromGoal(goal)
    if not goal then return nil end

    local planId = AINPC_Planner.goalToPlan[goal.id]
    if not planId then
        -- No template for this goal — it's a simple goal, no plan needed
        return nil
    end

    return AINPC_Planner.createPlan(planId, goal)
end

-- Create a custom plan (from LLM output)
function AINPC_Planner.createCustomPlan(label, steps, goal)
    if not steps or #steps == 0 then return nil end

    local plan = {
        id = 'custom_' .. GetGameTimer(),
        label = label or 'Custom Plan',
        goalId = goal and goal.id or nil,
        steps = {},
        currentStep = 1,
        status = 'active',
        createdAt = GetGameTimer(),
        startedAt = nil,
        completedAt = nil,
        targetId = goal and goal.targetId or nil,
        observations = {},
    }

    for i, step in ipairs(steps) do
        plan.steps[i] = {
            action = step.action or 'idle',
            description = step.description or step.action or 'unknown',
            requiresLLM = step.requiresLLM or false,
            status = 'pending',
            startedAt = nil,
            completedAt = nil,
            result = nil,
        }
    end

    return plan
end

-- ===========================
--  PLAN EXECUTION
-- ===========================

-- Get the current step to execute
function AINPC_Planner.getCurrentStep(plan)
    if not plan or plan.status ~= 'active' then return nil end
    if plan.currentStep > #plan.steps then return nil end  -- plan complete

    local step = plan.steps[plan.currentStep]
    if step.status == 'pending' or step.status == 'failed' then
        return step, plan.currentStep
    end

    return nil  -- current step is in progress
end

-- Mark the current step as started
function AINPC_Planner.startStep(plan)
    if not plan then return false end
    local step, stepIdx = AINPC_Planner.getCurrentStep(plan)
    if not step then return false end

    step.status = 'in_progress'
    step.startedAt = GetGameTimer()
    plan.startedAt = plan.startedAt or GetGameTimer()

    return true, step, stepIdx
end

-- Complete the current step and advance
function AINPC_Planner.completeStep(plan, success, observation)
    if not plan then return false end

    local step = plan.steps[plan.currentStep]
    if not step or step.status ~= 'in_progress' then return false end

    step.status = success and 'completed' or 'failed'
    step.completedAt = GetGameTimer()
    step.result = observation

    -- Store observation
    plan.observations[#plan.observations + 1] = {
        step = plan.currentStep,
        action = step.action,
        success = success,
        observation = observation,
        timestamp = GetGameTimer(),
    }

    -- Decide whether to continue
    if not success then
        -- Step failed — should we replan?
        -- For now: skip the step and continue
        -- (the brain can decide to abandon the plan entirely)
        AINPC_Utils.debug(('Plan step %d failed (%s) — skipping'):format(
            plan.currentStep, step.action))
    end

    -- Advance to next step
    plan.currentStep = plan.currentStep + 1

    -- Check if plan is complete
    if plan.currentStep > #plan.steps then
        plan.status = 'completed'
        plan.completedAt = GetGameTimer()
        AINPC_Utils.debug(('Plan completed: %s'):format(plan.label))
        return true, 'plan_completed'
    end

    return true, 'step_completed'
end

-- Abandon the plan
function AINPC_Planner.abandon(plan, reason)
    if not plan then return end
    plan.status = 'abandoned'
    plan.completedAt = GetGameTimer()
    plan.abandonReason = reason or 'unknown'
    AINPC_Utils.debug(('Plan abandoned: %s (%s)'):format(plan.label, reason or ''))
end

-- ===========================
--  PLAN EVALUATION
--  After each step, evaluate whether to continue
-- ===========================

function AINPC_Planner.shouldContinue(plan, npc)
    if not plan or plan.status ~= 'active' then return false end

    -- If safety is critical, abandon all plans and flee
    if npc and npc.brain and npc.brain.needs then
        local safety = npc.brain.needs.safety
        if safety and safety.value < 20 then
            AINPC_Planner.abandon(plan, 'safety critical')
            return false
        end
    end

    -- If too many steps failed, abandon
    local failedCount = 0
    for _, step in ipairs(plan.steps) do
        if step.status == 'failed' then
            failedCount = failedCount + 1
        end
    end

    if failedCount >= 3 then
        AINPC_Planner.abandon(plan, 'too many failures')
        return false
    end

    -- If plan has been running too long, abandon
    if plan.startedAt and (GetGameTimer() - plan.startedAt) > 600000 then  -- 10 minutes
        AINPC_Planner.abandon(plan, 'timeout')
        return false
    end

    return true
end

-- ===========================
--  PLAN SUMMARY (for AI context)
-- ===========================

function AINPC_Planner.getSummary(plan)
    if not plan then return 'No active plan' end

    local parts = {}
    parts[#parts + 1] = string.format('Plan: %s (step %d/%d, status: %s)',
        plan.label, plan.currentStep, #plan.steps, plan.status)

    -- Current step
    local step = plan.steps[plan.currentStep]
    if step then
        parts[#parts + 1] = string.format('Current step: %s — %s', step.action, step.description)
    end

    -- Recent observations
    if #plan.observations > 0 then
        local lastObs = plan.observations[#plan.observations]
        parts[#parts + 1] = string.format('Last result: %s (%s)',
            lastObs.success and 'success' or 'failed',
            tostring(lastObs.observation or 'no data'))
    end

    return table.concat(parts, '\n')
end

-- ===========================
--  EXPORTS
-- ===========================

exports('CreatePlan', function(planId, goal)
    return AINPC_Planner.createPlan(planId, goal)
end)

exports('FromGoal', function(goal)
    return AINPC_Planner.fromGoal(goal)
end)

exports('CreateCustomPlan', function(label, steps, goal)
    return AINPC_Planner.createCustomPlan(label, steps, goal)
end)

exports('GetCurrentStep', function(plan)
    return AINPC_Planner.getCurrentStep(plan)
end)

exports('CompleteStep', function(plan, success, observation)
    return AINPC_Planner.completeStep(plan, success, observation)
end)

exports('ShouldContinue', function(plan, npc)
    return AINPC_Planner.shouldContinue(plan, npc)
end)

exports('GetSummary', function(plan)
    return AINPC_Planner.getSummary(plan)
end)

_G.AINPC_Planner = AINPC_Planner
