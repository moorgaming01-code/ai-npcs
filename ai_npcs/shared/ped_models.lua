-- ============================================================
--  AI NPCs — Ped Model Database
--  Categorizes GTA V's ambient ped models into personality types
--  and provides contextual model selection for new NPC spawns.
--
--  CRITICAL: This system PRESERVES existing ambient ped models.
--  It does NOT replace peds' models. It only categorizes them
--  for personality/occupation inference and provides model pools
--  for when new NPCs need to be spawned.
-- ============================================================

AINPC_PedModels = {}

-- ===========================
--  MODEL → CATEGORY MAPPING
--  Maps GTA V ped model hashes to categories
--  This is used to infer personality/occupation from existing peds
-- ===========================

-- Build the mapping lazily (GetHashKey is a native, only available at runtime)
local modelMapBuilt = false
local modelToCategory = {}

local function buildModelMap()
    if modelMapBuilt then return end
    modelMapBuilt = true

    -- Format: model_name = { category, personalityType, gender, occupation }
    local mappings = {
        -- POLICE
        ['s_m_y_cop_01']        = { 'police', 'police_officer', 'male', 'police_officer' },
        ['s_f_y_cop_01']        = { 'police', 'police_officer', 'female', 'police_officer' },
        ['s_m_y_sheriff_01']    = { 'police', 'police_officer', 'male', 'police_officer' },
        ['s_f_y_sheriff_01']    = { 'police', 'police_officer', 'female', 'police_officer' },
        ['s_m_y_hwaycop_01']    = { 'police', 'police_officer', 'male', 'police_officer' },
        ['s_f_y_hwaycop_01']    = { 'police', 'police_officer', 'female', 'police_officer' },
        ['s_m_m_fibsec_01']     = { 'police', 'police_officer', 'male', 'fbi_agent' },
        ['s_m_m_fbi_01']        = { 'police', 'police_officer', 'male', 'fbi_agent' },
        ['s_m_m_highsec_01']    = { 'security', 'security_guard', 'male', 'security_guard' },
        ['s_m_m_gardpat_01']    = { 'security', 'security_guard', 'male', 'security_guard' },

        -- EMERGENCY SERVICES
        ['s_m_m_paramedic_01']  = { 'medical', 'paramedic', 'male', 'paramedic' },
        ['s_f_m_mparamedic_01'] = { 'medical', 'paramedic', 'female', 'paramedic' },
        ['s_m_y_fireman_01']    = { 'emergency', 'firefighter', 'male', 'firefighter' },

        -- SERVICE WORKERS
        ['s_m_m_taxidriver_01'] = { 'service', 'taxi_driver', 'male', 'taxi_driver' },
        ['s_m_m_autoshop_01']   = { 'service', 'mechanic', 'male', 'mechanic' },
        ['s_m_m_trucker_01']    = { 'service', 'mechanic', 'male', 'truck_driver' },
        ['s_m_m_garbage_01']    = { 'service', 'mechanic', 'male', 'garbage_collector' },
        ['s_m_m_postal_01']     = { 'service', 'mechanic', 'male', 'postal_worker' },
        ['s_m_m_pilot_01']      = { 'service', 'mechanic', 'male', 'pilot' },

        -- SHOPKEEPERS / RETAIL
        ['s_m_m_shop_low_01']   = { 'shop', 'shopkeeper', 'male', 'shopkeeper' },
        ['s_m_m_shop_high_01']  = { 'shop', 'shopkeeper', 'male', 'shopkeeper' },
        ['s_f_m_shop_low_01']   = { 'shop', 'shopkeeper', 'female', 'shopkeeper' },
        ['s_f_m_shop_high_01']  = { 'shop', 'shopkeeper', 'female', 'shopkeeper' },
        ['s_f_y_shop_low_01']   = { 'shop', 'shopkeeper', 'female', 'shopkeeper' },
        ['s_f_y_shop_high_01']  = { 'shop', 'shopkeeper', 'female', 'shopkeeper' },

        -- BUSINESS / OFFICE
        ['s_m_m_fiboffice_01']  = { 'business', 'businessman', 'male', 'office_worker' },
        ['s_m_m_fiboffice_02']  = { 'business', 'businessman', 'male', 'office_worker' },
        ['a_m_y_business_01']   = { 'business', 'businessman', 'male', 'businessman' },
        ['a_m_y_business_02']   = { 'business', 'businessman', 'male', 'businessman' },
        ['a_f_y_business_01']   = { 'business', 'businessman', 'female', 'businesswoman' },

        -- CONSTRUCTION / LABOR
        ['s_m_m_gardener_01']   = { 'worker', 'mechanic', 'male', 'gardener' },
        ['s_m_m_dirthaul_01']   = { 'worker', 'mechanic', 'male', 'construction_worker' },
        ['s_m_m_roadworker_01'] = { 'worker', 'mechanic', 'male', 'construction_worker' },

        -- HOMELESS
        ['ig_tramp_01']         = { 'homeless', 'homeless', 'male', 'homeless' },
        ['s_m_m_tramp_01']      = { 'homeless', 'homeless', 'male', 'homeless' },
        ['s_m_m_tramp_02']      = { 'homeless', 'homeless', 'male', 'homeless' },
        ['a_m_o_tramp_01']      = { 'homeless', 'homeless', 'male', 'homeless' },

        -- GANG MEMBERS (Ballas, Families, Vagos, Marabunta, Lost MC)
        ['ig_ballasog']         = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['ig_fam1']             = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['ig_fam2']             = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['ig_vagos_01']         = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_ballape_01']    = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_ballaeast_01']  = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_famca_01']      = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_famdnf_01']     = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_vagos_01']      = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_mexgoon_01']    = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_korean_01']     = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_korean_02']     = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_lost_01']       = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_lost_02']       = { 'gang', 'gang_member', 'male', 'gang_member' },
        ['g_m_y_lost_03']       = { 'gang', 'gang_member', 'male', 'gang_member' },

        -- CRIMINALS (non-gang)
        ['a_m_y_stlat_01']      = { 'criminal', 'criminal', 'male', 'criminal' },
        ['a_m_y_stwhi_02']      = { 'criminal', 'criminal', 'male', 'criminal' },

        -- YOUNG ADULTS / STREET
        ['a_m_y_stwhi_01']      = { 'civilian_male', 'friendly_civilian', 'male', 'unemployed' },
        ['a_m_y_stwhi_02']      = { 'civilian_male', 'friendly_civilian', 'male', 'unemployed' },
        ['a_m_y_acult_01']      = { 'civilian_male', 'aggressive_civilian', 'male', 'unemployed' },
        ['a_m_y_acult_02']      = { 'civilian_male', 'aggressive_civilian', 'male', 'unemployed' },
        ['a_f_y_stwhi_01']      = { 'civilian_female', 'friendly_civilian', 'female', 'unemployed' },
        ['a_f_y_stwhi_02']      = { 'civilian_female', 'friendly_civilian', 'female', 'unemployed' },
        ['a_f_y_genhot_01']     = { 'civilian_female', 'friendly_civilian', 'female', 'unemployed' },
        ['a_f_y_tourist_01']    = { 'civilian_female', 'friendly_civilian', 'female', 'tourist' },
        ['a_m_y_tourist_01']    = { 'civilian_male', 'friendly_civilian', 'male', 'tourist' },

        -- HIPSTERS
        ['a_m_y_hipster_01']    = { 'civilian_male', 'friendly_civilian', 'male', 'barista' },
        ['a_m_y_hipster_02']    = { 'civilian_male', 'friendly_civilian', 'male', 'barista' },
        ['a_f_y_hipster_01']    = { 'civilian_female', 'friendly_civilian', 'female', 'barista' },
        ['a_f_y_hipster_02']    = { 'civilian_female', 'friendly_civilian', 'female', 'barista' },

        -- BEACH / FITNESS
        ['a_m_y_beach_01']      = { 'civilian_male', 'friendly_civilian', 'male', 'lifeguard' },
        ['a_m_y_beach_02']      = { 'civilian_male', 'friendly_civilian', 'male', 'unemployed' },
        ['a_f_y_beach_01']      = { 'civilian_female', 'friendly_civilian', 'female', 'lifeguard' },

        -- ELDERLY
        ['a_m_m_skater_01']     = { 'civilian_male', 'friendly_civilian', 'male', 'unemployed' },
        ['a_m_o_acult_01']      = { 'elderly', 'friendly_civilian', 'male', 'retired' },
        ['a_f_o_soucent_01']    = { 'elderly', 'friendly_civilian', 'female', 'retired' },
        ['a_f_o_soucent_02']    = { 'elderly', 'friendly_civilian', 'female', 'retired' },

        -- WEALTHY
        ['a_m_m_eastsa_01']     = { 'wealthy', 'wealthy_resident', 'male', 'real_estate_agent' },
        ['a_m_m_eastsa_02']     = { 'wealthy', 'wealthy_resident', 'male', 'businessman' },
        ['a_f_m_eastsa_01']     = { 'wealthy', 'wealthy_resident', 'female', 'socialite' },
        ['a_f_y_eastsa_01']     = { 'wealthy', 'wealthy_resident', 'female', 'socialite' },

        -- JOURNALISTS
        ['ig_journalist_01']    = { 'civilian_male', 'journalist', 'male', 'journalist' },

        -- BARTENDERS / SERVICE
        ['s_f_y_bartender_01']  = { 'service', 'bartender', 'female', 'bartender' },
        ['s_m_y_bartender_01']  = { 'service', 'bartender', 'male', 'bartender' },

        -- GENERAL CIVILIANS (male)
        ['a_m_m_farmer_01']     = { 'civilian_male', 'friendly_civilian', 'male', 'farmer' },
        ['a_m_m_fisher_01']     = { 'civilian_male', 'friendly_civilian', 'male', 'fisherman' },
        ['a_m_m_polo_01']       = { 'wealthy', 'wealthy_resident', 'male', 'retired' },
        ['a_m_m_prol_01']       = { 'civilian_male', 'friendly_civilian', 'male', 'unemployed' },
        ['a_m_m_prol_02']       = { 'civilian_male', 'friendly_civilian', 'male', 'unemployed' },
        ['a_m_m_socenlat_01']   = { 'civilian_male', 'friendly_civilian', 'male', 'unemployed' },
        ['a_m_m_socenlat_02']   = { 'civilian_male', 'friendly_civilian', 'male', 'unemployed' },
        ['a_m_m_salton_01']     = { 'civilian_male', 'friendly_civilian', 'male', 'unemployed' },
        ['a_m_m_salton_02']     = { 'civilian_male', 'friendly_civilian', 'male', 'unemployed' },
        ['a_m_m_skidrow_01']    = { 'civilian_male', 'nervous_civilian', 'male', 'unemployed' },
        ['a_m_m_tranmet_01']    = { 'civilian_male', 'friendly_civilian', 'male', 'transit_worker' },

        -- GENERAL CIVILIANS (female)
        ['a_f_m_prol_01']       = { 'civilian_female', 'friendly_civilian', 'female', 'unemployed' },
        ['a_f_m_prol_02']       = { 'civilian_female', 'friendly_civilian', 'female', 'unemployed' },
        ['a_f_m_socenlat_01']   = { 'civilian_female', 'friendly_civilian', 'female', 'unemployed' },
        ['a_f_m_socenlat_02']   = { 'civilian_female', 'friendly_civilian', 'female', 'unemployed' },
        ['a_f_m_skidrow_01']    = { 'civilian_female', 'nervous_civilian', 'female', 'unemployed' },
        ['a_f_m_eastsa_01']     = { 'civilian_female', 'friendly_civilian', 'female', 'unemployed' },
    }

    for modelName, data in pairs(mappings) do
        local hash = GetHashKey(modelName)
        if hash and hash ~= 0 then
            modelToCategory[hash] = {
                category = data[1],
                personalityType = data[2],
                gender = data[3],
                occupation = data[4],
                modelName = modelName,
            }
        end
    end
end

-- ===========================
--  LOOKUP FUNCTIONS
-- ===========================

-- Get category info for a ped model hash
-- @param modelHash number — GetEntityModel(ped)
-- @return table or nil { category, personalityType, gender, occupation, modelName }
function AINPC_PedModels.lookup(modelHash)
    buildModelMap()
    return modelToCategory[modelHash]
end

-- Get personality type for a ped
function AINPC_PedModels.getPersonalityForModel(modelHash)
    local info = AINPC_PedModels.lookup(modelHash)
    if info then return info.personalityType end
    return nil
end

-- Get gender for a ped model
function AINPC_PedModels.getGenderForModel(modelHash)
    local info = AINPC_PedModels.lookup(modelHash)
    if info then return info.gender end
    -- Try to infer from model name prefix
    -- a_m_* = adult male, a_f_* = adult female, s_m_* = service male, s_f_* = service female
    return 'male'  -- default
end

-- Get occupation for a ped model
function AINPC_PedModels.getOccupationForModel(modelHash)
    local info = AINPC_PedModels.lookup(modelHash)
    if info then return info.occupation end
    return nil
end

-- ===========================
--  CONTEXTUAL MODEL SELECTION
--  For when a new NPC needs to be spawned
--  Selects an appropriate model based on location context
-- ===========================

AINPC_PedModels.contextModels = {
    -- Near hospital
    hospital = {
        's_m_m_paramedic_01', 's_f_m_mparamedic_01', 'a_f_y_genhot_01', 'a_m_y_stwhi_01',
    },
    -- Near police station
    police_station = {
        's_m_y_cop_01', 's_f_y_cop_01', 's_m_y_sheriff_01', 's_m_m_highsec_01',
    },
    -- Construction site
    construction = {
        's_m_m_roadworker_01', 's_m_m_dirthaul_01', 'a_m_m_prol_01', 'a_m_m_prol_02',
    },
    -- Beach
    beach = {
        'a_m_y_beach_01', 'a_m_y_beach_02', 'a_f_y_beach_01', 'a_m_y_tourist_01',
        'a_f_y_tourist_01', 'a_m_y_hipster_01',
    },
    -- Business district
    business = {
        'a_m_y_business_01', 'a_m_y_business_02', 'a_f_y_business_01',
        's_m_m_fiboffice_01', 'a_m_m_eastsa_01',
    },
    -- Gang territory
    gang_territory = {
        'g_m_y_ballape_01', 'g_m_y_ballaeast_01', 'g_m_y_famca_01',
        'g_m_y_vagos_01', 'g_m_y_mexgoon_01', 'a_m_y_stlat_01',
    },
    -- Residential
    residential = {
        'a_m_m_prol_01', 'a_m_m_prol_02', 'a_f_m_prol_01', 'a_f_m_prol_02',
        'a_m_y_stwhi_01', 'a_f_y_stwhi_01', 'a_m_m_socenlat_01', 'a_f_m_socenlat_01',
    },
    -- Tourist area
    tourist = {
        'a_m_y_tourist_01', 'a_f_y_tourist_01', 'a_m_y_hipster_01', 'a_f_y_hipster_01',
        'a_m_y_beach_01', 'a_f_y_genhot_01',
    },
    -- Industrial
    industrial = {
        's_m_m_trucker_01', 's_m_m_garbage_01', 's_m_m_autoshop_01',
        'a_m_m_prol_01', 'a_m_m_tranmet_01',
    },
    -- Default (any civilian)
    default = {
        'a_m_m_prol_01', 'a_m_m_prol_02', 'a_f_m_prol_01', 'a_f_m_prol_02',
        'a_m_y_stwhi_01', 'a_m_y_stwhi_02', 'a_f_y_stwhi_01', 'a_f_y_stwhi_02',
        'a_m_m_socenlat_01', 'a_f_m_socenlat_01', 'a_m_y_hipster_01', 'a_f_y_hipster_01',
        'a_m_m_eastsa_01', 'a_f_m_eastsa_01', 'a_m_y_acult_01', 'a_f_y_genhot_01',
    },
}

-- Location zones for context detection (simplified GTA V area names)
AINPC_PedModels.areaContexts = {
    -- Hospital areas
    { name = 'Pillbox Hill', center = vector3(337.0, -584.0, 28.0), radius = 200.0, context = 'hospital' },
    { name = 'Sandy Shores Medical', center = vector3(1839.0, 3672.0, 34.0), radius = 150.0, context = 'hospital' },

    -- Police stations
    { name = 'Mission Row PD', center = vector3(428.0, -984.0, 30.0), radius = 150.0, context = 'police_station' },
    { name = 'Vespucci PD', center = vector3(-537.0, -174.0, 38.0), radius = 150.0, context = 'police_station' },
    { name = 'Sandy Shores PD', center = vector3(1855.0, 3681.0, 34.0), radius = 150.0, context = 'police_station' },

    -- Construction
    { name = 'Downtown Construction', center = vector3(-130.0, -1650.0, 30.0), radius = 200.0, context = 'construction' },

    -- Beach
    { name = 'Vespucci Beach', center = vector3(-1150.0, -1440.0, 10.0), radius = 300.0, context = 'beach' },
    { name = 'Del Perro Beach', center = vector3(-1700.0, -1100.0, 13.0), radius = 300.0, context = 'beach' },

    -- Business district
    { name = 'Pillbox Hill Business', center = vector3(100.0, -700.0, 45.0), radius = 250.0, context = 'business' },
    { name = 'Alta Street', center = vector3(-160.0, -200.0, 50.0), radius = 200.0, context = 'business' },

    -- Gang territories
    { name = 'Ballas Territory', center = vector3(100.0, -2000.0, 18.0), radius = 300.0, context = 'gang_territory' },
    { name = 'Families Territory', center = vector3(-200.0, -1500.0, 30.0), radius = 300.0, context = 'gang_territory' },
    { name = 'Vagos Territory', center = vector3(900.0, -2100.0, 30.0), radius = 300.0, context = 'gang_territory' },

    -- Tourist areas
    { name = 'Vinewood Blvd', center = vector3(300.0, 200.0, 100.0), radius = 300.0, context = 'tourist' },
    { name = 'Del Perro Pier', center = vector3(-1700.0, -500.0, 15.0), radius = 200.0, context = 'tourist' },

    -- Industrial
    { name = 'LSIA', center = vector3(-1100.0, -2700.0, 13.0), radius = 400.0, context = 'industrial' },
    { name = 'Cypress Flats', center = vector3(800.0, -200.0, 70.0), radius = 300.0, context = 'industrial' },
}

-- Detect the area context for a given position
function AINPC_PedModels.getContextForCoords(coords)
    if not coords then return 'default' end

    local x, y, z = coords.x or coords[1], coords.y or coords[2], coords.z or coords[3]
    local pos = vector3(x, y, z)

    for _, area in ipairs(AINPC_PedModels.areaContexts) do
        if #(pos - area.center) <= area.radius then
            return area.context, area.name
        end
    end

    -- Check if near beach (z is low and near coast)
    if z < 15.0 and (x < -1000 or y < -1300) then
        return 'beach'
    end

    return 'default'
end

-- Get a random model from a context pool
function AINPC_PedModels.getModelForContext(context)
    local pool = AINPC_PedModels.contextModels[context] or AINPC_PedModels.contextModels.default
    local modelName = pool[math.random(1, #pool)]
    return modelName, GetHashKey(modelName)
end

-- Get a random model appropriate for a location
function AINPC_PedModels.getModelForCoords(coords)
    local context = AINPC_PedModels.getContextForCoords(coords)
    return AINPC_PedModels.getModelForContext(context)
end

_G.AINPC_PedModels = AINPC_PedModels
