-- ============================================================
--  AI NPCs — Occupation System
--  Infers and generates occupations for NPCs based on
--  ped model, location, context, and faction
-- ============================================================

AINPC_Occupations = {}

-- ===========================
--  OCCUPATION CATEGORIES
-- ===========================

AINPC_Occupations.categories = {
    -- Law enforcement
    police_officer = { label = 'Police Officer', sector = 'law_enforcement', income = 'medium' },
    sheriff = { label = 'Sheriff Deputy', sector = 'law_enforcement', income = 'medium' },
    highway_patrol = { label = 'Highway Patrol', sector = 'law_enforcement', income = 'medium' },
    fbi_agent = { label = 'FBI Agent', sector = 'law_enforcement', income = 'high' },
    security_guard = { label = 'Security Guard', sector = 'law_enforcement', income = 'low' },

    -- Medical
    paramedic = { label = 'Paramedic', sector = 'medical', income = 'medium' },
    nurse = { label = 'Nurse', sector = 'medical', income = 'medium' },
    doctor = { label = 'Doctor', sector = 'medical', income = 'high' },
    surgeon = { label = 'Surgeon', sector = 'medical', income = 'high' },

    -- Emergency
    firefighter = { label = 'Firefighter', sector = 'emergency', income = 'medium' },

    -- Service
    taxi_driver = { label = 'Taxi Driver', sector = 'service', income = 'low' },
    mechanic = { label = 'Mechanic', sector = 'service', income = 'medium' },
    truck_driver = { label = 'Truck Driver', sector = 'service', income = 'medium' },
    garbage_collector = { label = 'Garbage Collector', sector = 'service', income = 'low' },
    postal_worker = { label = 'Postal Worker', sector = 'service', income = 'low' },
    pilot = { label = 'Pilot', sector = 'service', income = 'high' },
    bartender = { label = 'Bartender', sector = 'service', income = 'low' },
    barista = { label = 'Barista', sector = 'service', income = 'low' },
    lifeguard = { label = 'Lifeguard', sector = 'service', income = 'low' },
    transit_worker = { label = 'Transit Worker', sector = 'service', income = 'low' },

    -- Retail
    shopkeeper = { label = 'Shopkeeper', sector = 'retail', income = 'medium' },
    cashier = { label = 'Cashier', sector = 'retail', income = 'low' },
    clerk = { label = 'Store Clerk', sector = 'retail', income = 'low' },

    -- Business
    businessman = { label = 'Businessman', sector = 'business', income = 'high' },
    businesswoman = { label = 'Businesswoman', sector = 'business', income = 'high' },
    office_worker = { label = 'Office Worker', sector = 'business', income = 'medium' },
    real_estate_agent = { label = 'Real Estate Agent', sector = 'business', income = 'medium' },
    socialite = { label = 'Socialite', sector = 'business', income = 'high' },

    -- Labor
    construction_worker = { label = 'Construction Worker', sector = 'labor', income = 'medium' },
    gardener = { label = 'Gardener', sector = 'labor', income = 'low' },
    farmer = { label = 'Farmer', sector = 'labor', income = 'low' },
    fisherman = { label = 'Fisherman', sector = 'labor', income = 'low' },

    -- Criminal
    criminal = { label = 'Criminal', sector = 'criminal', income = 'variable' },
    gang_member = { label = 'Gang Member', sector = 'criminal', income = 'variable' },
    drug_dealer = { label = 'Drug Dealer', sector = 'criminal', income = 'variable' },
    thief = { label = 'Thief', sector = 'criminal', income = 'variable' },

    -- Media
    journalist = { label = 'Journalist', sector = 'media', income = 'medium' },
    photographer = { label = 'Photographer', sector = 'media', income = 'low' },

    -- Other
    tourist = { label = 'Tourist', sector = 'none', income = 'variable' },
    retired = { label = 'Retired', sector = 'none', income = 'variable' },
    homeless = { label = 'Homeless', sector = 'none', income = 'none' },
    unemployed = { label = 'Unemployed', sector = 'none', income = 'none' },
    student = { label = 'Student', sector = 'education', income = 'none' },
}

-- ===========================
--  WEIGHTED CIVILIAN OCCUPATIONS
--  Used when occupation can't be inferred from model/location
-- ===========================

AINPC_Occupations.civilianPool = {
    { occupation = 'unemployed', weight = 15 },
    { occupation = 'office_worker', weight = 12 },
    { occupation = 'cashier', weight = 10 },
    { occupation = 'clerk', weight = 8 },
    { occupation = 'taxi_driver', weight = 5 },
    { occupation = 'mechanic', weight = 5 },
    { occupation = 'bartender', weight = 5 },
    { occupation = 'barista', weight = 5 },
    { occupation = 'construction_worker', weight = 5 },
    { occupation = 'shopkeeper', weight = 4 },
    { occupation = 'nurse', weight = 4 },
    { occupation = 'student', weight = 4 },
    { occupation = 'real_estate_agent', weight = 3 },
    { occupation = 'journalist', weight = 2 },
    { occupation = 'photographer', weight = 2 },
    { occupation = 'truck_driver', weight = 2 },
    { occupation = 'gardener', weight = 2 },
    { occupation = 'lifeguard', weight = 1 },
    { occupation = 'retired', weight = 3 },
}

-- ===========================
--  OCCUPATION DETECTION
-- ===========================

-- Infer occupation from ped model, location, and context
-- @param modelHash number — GetEntityModel(ped)
-- @param coords table — NPC's current position
-- @param personalityType string — NPC's personality type
-- @return string occupation key, string label
function AINPC_Occupations.detect(modelHash, coords, personalityType)
    -- 1. Check ped model first (most reliable)
    if AINPC_PedModels then
        local modelOcc = AINPC_PedModels.getOccupationForModel(modelHash)
        if modelOcc then
            return modelOcc, AINPC_Occupations.getLabel(modelOcc)
        end
    end

    -- 2. Check personality type
    local personalityOccupations = {
        police_officer = 'police_officer',
        paramedic = 'paramedic',
        firefighter = 'firefighter',
        taxi_driver = 'taxi_driver',
        mechanic = 'mechanic',
        shopkeeper = 'shopkeeper',
        bartender = 'bartender',
        security_guard = 'security_guard',
        businessman = 'businessman',
        gang_member = 'gang_member',
        criminal = 'criminal',
        homeless = 'homeless',
        wealthy_resident = 'retired',
        journalist = 'journalist',
    }

    if personalityOccupations[personalityType] then
        local occ = personalityOccupations[personalityType]
        return occ, AINPC_Occupations.getLabel(occ)
    end

    -- 3. Check location context
    if coords and AINPC_PedModels then
        local context = AINPC_PedModels.getContextForCoords(coords)
        local contextOccupations = {
            hospital = { 'nurse', 'doctor', 'paramedic', 'surgeon' },
            police_station = { 'police_officer', 'security_guard' },
            construction = { 'construction_worker' },
            beach = { 'lifeguard', 'tourist', 'unemployed' },
            business = { 'businessman', 'office_worker', 'real_estate_agent' },
            gang_territory = { 'gang_member', 'criminal', 'unemployed' },
            tourist = { 'tourist', 'photographer', 'unemployed' },
            industrial = { 'truck_driver', 'mechanic', 'construction_worker' },
        }

        if contextOccupations[context] then
            local pool = contextOccupations[context]
            local occ = pool[math.random(1, #pool)]
            return occ, AINPC_Occupations.getLabel(occ)
        end
    end

    -- 4. Fallback: weighted civilian occupation
    local occ = AINPC_Occupations.generateCivilian()
    return occ, AINPC_Occupations.getLabel(occ)
end

-- Generate a random civilian occupation using weighted pool
function AINPC_Occupations.generateCivilian()
    local totalWeight = 0
    for _, entry in ipairs(AINPC_Occupations.civilianPool) do
        totalWeight = totalWeight + entry.weight
    end

    local roll = math.random(1, totalWeight)
    local cumulative = 0

    for _, entry in ipairs(AINPC_Occupations.civilianPool) do
        cumulative = cumulative + entry.weight
        if roll <= cumulative then
            return entry.occupation
        end
    end

    return 'unemployed'
end

-- Get the human-readable label for an occupation
function AINPC_Occupations.getLabel(occupation)
    local occ = AINPC_Occupations.categories[occupation]
    if occ then return occ.label end
    return occupation or 'Unknown'
end

-- Get the sector for an occupation
function AINPC_Occupations.getSector(occupation)
    local occ = AINPC_Occupations.categories[occupation]
    if occ then return occ.sector end
    return 'none'
end

-- Get the income level for an occupation
function AINPC_Occupations.getIncome(occupation)
    local occ = AINPC_Occupations.categories[occupation]
    if occ then return occ.income end
    return 'none'
end

_G.AINPC_Occupations = AINPC_Occupations
