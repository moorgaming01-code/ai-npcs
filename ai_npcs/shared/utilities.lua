-- ============================================================
--  AI NPCs — Shared Utilities
--  Helper functions used across client and server
-- ============================================================

AINPC_Utils = {}

-- ===========================
--  LOGGING
-- ===========================

function AINPC_Utils.log(msg, level)
    level = level or 'info'
    local prefix = '[AI NPCs]'
    if level == 'error' then
        print(('^1%s [%s]^7 %s'):format(prefix, level:upper(), msg))
    elseif level == 'warn' then
        print(('^3%s [%s]^7 %s'):format(prefix, level:upper(), msg))
    elseif level == 'debug' then
        if AINPC_Config and AINPC_Config.debugMode then
            print(('^5%s [%s]^7 %s'):format(prefix, level:upper(), msg))
        end
    else
        print(('^2%s^7 %s'):format(prefix, msg))
    end
end

function AINPC_Utils.debug(msg)
    AINPC_Utils.log(msg, 'debug')
end

function AINPC_Utils.warn(msg)
    AINPC_Utils.log(msg, 'warn')
end

function AINPC_Utils.error(msg)
    AINPC_Utils.log(msg, 'error')
end

-- ===========================
--  DISTANCE / SPATIAL
-- ===========================

function AINPC_Utils.distance(a, b)
    if not a or not b then return math.huge end
    if a.x and b.x then
        return #(vector3(a.x, a.y, a.z or 0.0) - vector3(b.x, b.y, b.z or 0.0))
    end
    return math.huge
end

function AINPC_Utils.isWithinRadius(a, b, radius)
    return AINPC_Utils.distance(a, b) <= radius
end

-- Spatial grid for efficient proximity queries
local SpatialGrid = {}
SpatialGrid.__index = SpatialGrid

function AINPC_Utils.createGrid(cellSize)
    return setmetatable({
        cellSize = cellSize or 100.0,
        cells = {},
    }, SpatialGrid)
end

function SpatialGrid:getCellKey(x, y)
    return math.floor(x / self.cellSize) .. ',' .. math.floor(y / self.cellSize)
end

function SpatialGrid:insert(key, coords)
    local cellKey = self:getCellKey(coords.x, coords.y)
    if not self.cells[cellKey] then
        self.cells[cellKey] = {}
    end
    self.cells[cellKey][key] = coords
end

function SpatialGrid:remove(key, coords)
    local cellKey = self:getCellKey(coords.x, coords.y)
    if self.cells[cellKey] then
        self.cells[cellKey][key] = nil
        if not next(self.cells[cellKey]) then
            self.cells[cellKey] = nil
        end
    end
end

function SpatialGrid:queryRadius(coords, radius)
    local results = {}
    local minCellX = math.floor((coords.x - radius) / self.cellSize)
    local maxCellX = math.floor((coords.x + radius) / self.cellSize)
    local minCellY = math.floor((coords.y - radius) / self.cellSize)
    local maxCellY = math.floor((coords.y + radius) / self.cellSize)

    for cx = minCellX, maxCellX do
        for cy = minCellY, maxCellY do
            local cellKey = cx .. ',' .. cy
            local cell = self.cells[cellKey]
            if cell then
                for key, c in pairs(cell) do
                    if AINPC_Utils.distance(coords, c) <= radius then
                        results[key] = c
                    end
                end
            end
        end
    end
    return results
end

function SpatialGrid:clear()
    self.cells = {}
end

AINPC_Utils.SpatialGrid = SpatialGrid

-- ===========================
--  ID GENERATION
-- ===========================

local idCounter = 0

function AINPC_Utils.generateId(prefix)
    idCounter = idCounter + 1
    local time = math.floor(GetGameTimer() / 1000)
    return string.format('%s_%d_%d_%d', prefix or 'npc', time, idCounter, math.random(1000, 9999))
end

function AINPC_Utils.generateNPCId()
    return AINPC_Utils.generateId('npc')
end

-- ===========================
--  BASE64 DECODE
--  Decodes a base64 string to binary (for STT audio)
-- ===========================

local b64chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
local b64lookup = {}
for i = 1, #b64chars do
    b64lookup[b64chars:byte(i)] = i - 1
end

function AINPC_Utils.fromBase64(str)
    if not str or str == '' then return '' end

    local data = {}
    local len = #str
    local i = 1

    while i <= len do
        -- Read 4 base64 chars
        local c1, c2, c3, c4
        c1 = b64lookup[str:byte(i)] or 0
        i = i + 1
        if i <= len then c2 = b64lookup[str:byte(i)] or 0 else c2 = 0 end
        i = i + 1
        if i <= len then c3 = b64lookup[str:byte(i)] or 0 else c3 = 0 end
        i = i + 1
        if i <= len then c4 = b64lookup[str:byte(i)] or 0 else c4 = 0 end
        i = i + 1

        -- Decode to 3 bytes
        local b1 = (c1 << 2) | (c2 >> 4)
        local b2 = ((c2 & 0x0F) << 4) | (c3 >> 2)
        local b3 = ((c3 & 0x03) << 6) | c4

        data[#data + 1] = string.char(b1)
        if c3 ~= 64 then data[#data + 1] = string.char(b2) end
        if c4 ~= 64 then data[#data + 1] = string.char(b3) end
    end

    return table.concat(data)
end

-- ===========================
--  TABLE UTILITIES
-- ===========================

function AINPC_Utils.shallowCopy(t)
    local copy = {}
    for k, v in pairs(t) do
        copy[k] = v
    end
    return copy
end

function AINPC_Utils.deepCopy(t)
    if type(t) ~= 'table' then return t end
    local copy = {}
    for k, v in pairs(t) do
        copy[k] = AINPC_Utils.deepCopy(v)
    end
    return copy
end

function AINPC_Utils.merge(a, b)
    local result = AINPC_Utils.shallowCopy(a or {})
    for k, v in pairs(b or {}) do
        if type(v) == 'table' and type(result[k]) == 'table' then
            result[k] = AINPC_Utils.merge(result[k], v)
        else
            result[k] = v
        end
    end
    return result
end

function AINPC_Utils.tableLength(t)
    local count = 0
    for _ in pairs(t) do count = count + 1 end
    return count
end

function AINPC_Utils.tableContains(t, value)
    for _, v in pairs(t) do
        if v == value then return true end
    end
    return false
end

function AINPC_Utils.randomFromTable(t)
    if not t or #t == 0 then return nil end
    return t[math.random(1, #t)]
end

function AINPC_Utils.weightedChoice(choices, weights)
    local totalWeight = 0
    for _, w in ipairs(weights) do
        totalWeight = totalWeight + w
    end
    local r = math.random() * totalWeight
    local cumulative = 0
    for i, choice in ipairs(choices) do
        cumulative = cumulative + weights[i]
        if r <= cumulative then
            return choice
        end
    end
    return choices[#choices]
end

-- ===========================
--  MATH UTILITIES
-- ===========================

function AINPC_Utils.clamp(value, min, max)
    return math.max(min, math.min(max, value))
end

function AINPC_Utils.lerp(a, b, t)
    return a + (b - a) * t
end

function AINPC_Utils.normalize(value, min, max)
    return (value - min) / (max - min)
end

function AINPC_Utils.formatTime(seconds)
    if seconds <= 0 then return 'EXPIRED' end
    local hours = math.floor(seconds / 3600)
    local mins = math.floor((seconds % 3600) / 60)
    local secs = seconds % 60
    if hours > 0 then
        return string.format('%02d:%02d:%02d', hours, mins, secs)
    end
    return string.format('%02d:%02d', mins, secs)
end

-- ===========================
--  IMPORTANCE SCORING
--  Used by memory system to decide what to persist
-- ===========================

function AINPC_Utils.scoreEventImportance(event)
    local score = 0
    -- Violent events are important
    if event.type == 'gunshot' or event.type == 'explosion' then score = score + 0.5 end
    if event.type == 'attacked' or event.type == 'robbed' then score = score + 0.7 end
    if event.type == 'witnessed_crime' then score = score + 0.4 end
    -- Interactions with players are moderately important
    if event.type == 'player_interaction' then score = score + 0.3 end
    if event.type == 'helped' then score = score + 0.5 end
    -- Relationship changes are important
    if event.relationshipChange then
        for _, delta in pairs(event.relationshipChange) do
            score = score + math.abs(delta) * 0.01
        end
    end
    -- Involving the NPC directly is more important
    if event.involvedNPC then score = score + 0.2 end
    return AINPC_Utils.clamp(score, 0, 1)
end

-- ===========================
--  VALIDATION
-- ===========================

function AINPC_Utils.isValidAction(action)
    if not action then return false end
    if not AINPC_Config.safety or not AINPC_Config.safety.validActions then return false end
    for _, valid in ipairs(AINPC_Config.safety.validActions) do
        if action == valid then return true end
    end
    return false
end

function AINPC_Utils.sanitizeDialogue(text)
    if not text or type(text) ~= 'string' then return '' end
    -- Limit length
    local maxLen = AINPC_Config.safety.maxDialogueLength or 500
    if #text > maxLen then
        text = text:sub(1, maxLen)
    end
    -- Remove potential system prompt leaks
    text = text:gsub('system%s*:', '')
    text = text:gsub('API%s*key', '')
    text = text:gsub('prompt', '')
    return text
end

function AINPC_Utils.validateAIResponse(response)
    if not response or type(response) ~= 'table' then
        return nil, 'Invalid response format'
    end

    -- Validate action
    if response.intent and not AINPC_Utils.isValidAction(response.intent) then
        AINPC_Utils.warn('AI returned invalid action: ' .. tostring(response.intent))
        response.intent = 'idle'  -- fallback to safe action
    end

    -- Sanitize dialogue
    if response.dialogue then
        response.dialogue = AINPC_Utils.sanitizeDialogue(response.dialogue)
    end

    -- Clamp confidence
    if response.confidence then
        response.confidence = AINPC_Utils.clamp(tonumber(response.confidence) or 0.5, 0, 1)
    end

    return response
end

-- ===========================
--  3D TEXT DRAWING (client-side helper)
--  Draws text at a world position
-- ===========================

function AINPC_Utils.drawText3D(x, y, z, text, scale, r, g, b, a)
    scale = scale or 0.35
    r = r or 255
    g = g or 255
    b = b or 255
    a = a or 255

    SetTextScale(scale, scale)
    SetTextFont(4)
    SetTextProportional(1)
    SetTextColour(r, g, b, a)
    SetTextOutline()
    SetTextEntry('STRING')
    SetTextCentre(1)
    AddTextComponentSubstringPlayerName(text)
    SetDrawOrigin(x, y, z, 0)

    -- Draw a dark background rectangle behind the text for readability
    local textLen = #text
    local bgWidth = 0.008 + (textLen * 0.0011) * scale
    local bgHeight = 0.025 * scale
    DrawRect(0.0, 0.0 - 0.012 * scale, bgWidth, bgHeight, 0, 0, 0, 180)

    DrawText(0.0, 0.0)
    ClearDrawOrigin()
end

-- ===========================
--  FRAMEWORK DETECTION
-- ===========================

function AINPC_Utils.detectFramework()
    if not AINPC_Config.framework.autoDetect then
        return AINPC_Config.framework.type
    end

    -- Check for QBCore/Qbox
    if GetResourceState('qbx_core') == 'started' then return 'qbox' end
    if GetResourceState('qb-core') == 'started' then return 'qbcore' end

    -- Check for ESX
    if GetResourceState('es_extended') == 'started' then return 'esx' end

    return 'standalone'
end

-- ===========================
--  TIME HELPERS
--
--  NOTE: These functions use AINPC_WorldTime on the server (client-synced
--  authoritative clock) and GetClockHours() on the client (where it works).
--  Do NOT call GetClockHours() directly in shared code — it is unreliable
--  server-side. Always use these wrappers.
--
--  On the server: AINPC_WorldTime is the authoritative source.
--  On the client: GetClockHours() works and is used directly.
-- ===========================

function AINPC_Utils.getGameTime()
    -- Server: use World Time service (client-synced, validated)
    if AINPC_WorldTime then
        return AINPC_WorldTime.getHours(), AINPC_WorldTime.getMinutes()
    end
    -- Client: use native directly (works on client side)
    return GetClockHours(), GetClockMinutes()
end

function AINPC_Utils.getTimeString()
    local h, m = AINPC_Utils.getGameTime()
    return string.format('%02d:%02d', h, m)
end

function AINPC_Utils.isNight()
    local h = AINPC_Utils.getGameTime()
    return h < 6 or h >= 22
end

function AINPC_Utils.isDay()
    local h = AINPC_Utils.getGameTime()
    return h >= 6 and h < 22
end

-- ===========================
--  COOLDOWN MANAGER
--  Prevents rapid repeated actions
-- ===========================

local Cooldowns = {}
Cooldowns.__index = Cooldowns

function AINPC_Utils.createCooldown()
    return setmetatable({ timers = {} }, Cooldowns)
end

function Cooldowns:set(key, durationMs)
    self.timers[key] = GetGameTimer() + durationMs
end

function Cooldowns:isOnCooldown(key)
    local expiry = self.timers[key]
    if not expiry then return false end
    if GetGameTimer() >= expiry then
        self.timers[key] = nil
        return false
    end
    return true
end

function Cooldowns:getRemaining(key)
    local expiry = self.timers[key]
    if not expiry then return 0 end
    return math.max(0, expiry - GetGameTimer())
end

function Cooldowns:clear(key)
    self.timers[key] = nil
end

function Cooldowns:clearAll()
    self.timers = {}
end

AINPC_Utils.Cooldowns = Cooldowns

-- ===========================
--  RATE LIMITER
--  Limits API calls / expensive operations
-- ===========================

local RateLimiter = {}
RateLimiter.__index = RateLimiter

function AINPC_Utils.createRateLimiter(maxPerSecond, maxPerMinute)
    return setmetatable({
        maxPerSecond = maxPerSecond or 10,
        maxPerMinute = maxPerMinute or 200,
        secondCount = 0,
        minuteCount = 0,
        secondStart = GetGameTimer(),
        minuteStart = GetGameTimer(),
    }, RateLimiter)
end

function RateLimiter:canRequest()
    local now = GetGameTimer()
    -- Reset second counter
    if now - self.secondStart >= 1000 then
        self.secondStart = now
        self.secondCount = 0
    end
    -- Reset minute counter
    if now - self.minuteStart >= 60000 then
        self.minuteStart = now
        self.minuteCount = 0
    end
    -- Check limits
    if self.secondCount >= self.maxPerSecond then return false end
    if self.minuteCount >= self.maxPerMinute then return false end
    -- Increment
    self.secondCount = self.secondCount + 1
    self.minuteCount = self.minuteCount + 1
    return true
end

function RateLimiter:getStatus()
    return {
        secondCount = self.secondCount,
        minuteCount = self.minuteCount,
        maxPerSecond = self.maxPerSecond,
        maxPerMinute = self.maxPerMinute,
    }
end

AINPC_Utils.RateLimiter = RateLimiter

-- ===========================
--  REQUEST QUEUE
--  Async queue for LLM requests with batching
-- ===========================

local RequestQueue = {}
RequestQueue.__index = RequestQueue

function AINPC_Utils.createQueue(processor, maxConcurrent)
    return setmetatable({
        queue = {},
        processing = 0,
        maxConcurrent = maxConcurrent or 5,
        processor = processor,
    }, RequestQueue)
end

function RequestQueue:enqueue(item, callback)
    self.queue[#self.queue + 1] = {
        item = item,
        callback = callback,
    }
    self:processNext()
end

function RequestQueue:processNext()
    if self.processing >= self.maxConcurrent then return end
    if #self.queue == 0 then return end

    local next = table.remove(self.queue, 1)
    self.processing = self.processing + 1

    self.processor(next.item, function(result, err)
        self.processing = self.processing - 1
        if next.callback then next.callback(result, err) end
        self:processNext()
    end)
end

function RequestQueue:getQueueSize()
    return #self.queue
end

function RequestQueue:getActiveCount()
    return self.processing
end

AINPC_Utils.RequestQueue = RequestQueue
