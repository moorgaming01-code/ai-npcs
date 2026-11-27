-- ============================================================
--  AI NPCs — Name Generation System
--  Large weighted name pools for diverse NPC identities
--  Names are categorized by gender and cultural background
--  to match GTA V's diverse population
-- ============================================================

AINPC_Names = {}

-- ===========================
--  FIRST NAMES — MALE
-- ===========================

AINPC_Names.maleFirst = {
    -- Common American
    'James', 'John', 'Robert', 'Michael', 'William', 'David', 'Richard', 'Joseph',
    'Thomas', 'Charles', 'Christopher', 'Daniel', 'Matthew', 'Anthony', 'Mark', 'Donald',
    'Steven', 'Paul', 'Andrew', 'Joshua', 'Kenneth', 'Kevin', 'Brian', 'George',
    'Edward', 'Ronald', 'Timothy', 'Jason', 'Jeffrey', 'Ryan', 'Jacob', 'Gary',
    'Nicholas', 'Eric', 'Jonathan', 'Stephen', 'Larry', 'Justin', 'Scott', 'Brandon',
    'Benjamin', 'Samuel', 'Gregory', 'Frank', 'Alexander', 'Raymond', 'Patrick', 'Jack',
    'Dennis', 'Jerry', 'Tyler', 'Aaron', 'Jose', 'Adam', 'Henry', 'Douglas',
    'Nathan', 'Peter', 'Zachary', 'Kyle', 'Walter', 'Harold', 'Jeremy', 'Keith',
    -- African American
    'Marcus', 'Darius', 'Malik', 'Trevon', 'DeShawn', 'Andre', 'Tyrone', 'Jamal',
    'Terrell', 'Xavier', 'Demetrius', 'Reginald', 'Curtis', 'Maurice', 'Cedric', 'Leroy',
    -- Hispanic
    'Carlos', 'Diego', 'Ricardo', 'Javier', 'Miguel', 'Alejandro', 'Fernando', 'Rafael',
    'Eduardo', 'Roberto', 'Sebastian', 'Mateo', 'Emilio', 'Pablo', 'Victor', 'Hector',
    -- Italian American
    'Anthony', 'Vincent', 'Frank', 'Dominic', 'Salvatore', 'Anthony', 'Giovanni', 'Marco',
    -- Asian American
    'Kevin', 'Brian', 'Jason', 'Eric', 'David', 'Michael', 'Steve', 'Alan',
    -- Younger/modern
    'Aiden', 'Caden', 'Brayden', 'Hayden', 'Jaxon', 'Liam', 'Noah', 'Ethan',
    'Mason', 'Logan', 'Lucas', 'Oliver', 'Elijah', 'Carter', 'Jayden', 'Caleb',
}

-- ===========================
--  FIRST NAMES — FEMALE
-- ===========================

AINPC_Names.femaleFirst = {
    -- Common American
    'Mary', 'Patricia', 'Jennifer', 'Linda', 'Elizabeth', 'Barbara', 'Susan', 'Jessica',
    'Sarah', 'Karen', 'Nancy', 'Lisa', 'Betty', 'Helen', 'Sandra', 'Donna',
    'Carol', 'Ruth', 'Sharon', 'Michelle', 'Laura', 'Emily', 'Kimberly', 'Deborah',
    'Dorothy', 'Amy', 'Angela', 'Ashley', 'Brenda', 'Emma', 'Olivia', 'Sophia',
    'Isabella', 'Charlotte', 'Amelia', 'Mia', 'Harper', 'Evelyn', 'Abigail', 'Ella',
    'Avery', 'Scarlett', 'Grace', 'Chloe', 'Camila', 'Aria', 'Luna', 'Layla',
    -- African American
    'Jasmine', 'Aaliyah', 'Zuri', 'Imani', 'Nia', 'Ebony', 'Shanice', 'Kiara',
    'Brianna', 'Tiana', 'Maya', 'Aisha', 'Keisha', 'Latoya', 'Renee', 'Chantel',
    -- Hispanic
    'Maria', 'Sofia', 'Carmen', 'Lucia', 'Isabella', 'Valentina', 'Camila', 'Gabriela',
    'Elena', 'Adriana', 'Rosa', 'Ana', 'Daniela', 'Victoria', 'Mariana', 'Carolina',
    -- Italian American
    'Maria', 'Angela', 'Gina', 'Rosa', 'Carmela', 'Antoinette', 'Lucia', 'Vincenza',
    -- Asian American
    'Emily', 'Sarah', 'Michelle', 'Lisa', 'Jennifer', 'Amy', 'Christine', 'Grace',
    -- Younger/modern
    'Ava', 'Riley', 'Zoe', 'Nora', 'Lily', 'Hannah', 'Lila', 'Stella',
    'Hazel', 'Aurora', 'Bella', 'Claire', 'Skylar', 'Piper', 'Ruby', 'Ivy',
}

-- ===========================
--  LAST NAMES
-- ===========================

AINPC_Names.lastNames = {
    -- Common American
    'Smith', 'Johnson', 'Williams', 'Brown', 'Jones', 'Garcia', 'Miller', 'Davis',
    'Rodriguez', 'Martinez', 'Hernandez', 'Lopez', 'Gonzalez', 'Wilson', 'Anderson',
    'Thomas', 'Taylor', 'Moore', 'Jackson', 'Martin', 'Lee', 'Perez', 'Thompson',
    'White', 'Harris', 'Sanchez', 'Clark', 'Ramirez', 'Lewis', 'Robinson', 'Walker',
    'Young', 'Allen', 'King', 'Wright', 'Scott', 'Torres', 'Nguyen', 'Hill', 'Flores',
    'Green', 'Adams', 'Nelson', 'Baker', 'Hall', 'Rivera', 'Campbell', 'Mitchell',
    'Carter', 'Roberts', 'Gomez', 'Phillips', 'Evans', 'Turner', 'Diaz', 'Parker',
    'Cruz', 'Edwards', 'Collins', 'Reyes', 'Stewart', 'Morris', 'Morales', 'Murphy',
    -- Italian American
    'Rossi', 'Russo', 'Ferrari', 'Esposito', 'Bianchi', 'Romano', 'Colombo', 'Ricci',
    'Marino', 'Greco', 'Bruno', 'Gallo', 'Conti', 'De Luca', 'Costa', 'Giordano',
    -- African American
    'Washington', 'Jefferson', 'Freeman', 'Jackson', 'Williams', 'Brown', 'Davis',
    'Harris', 'Robinson', 'Walker', 'Powell', 'Jenkins', 'Bryant', 'Russell', 'Griffin',
    -- Asian American
    'Chen', 'Wang', 'Li', 'Zhang', 'Liu', 'Yang', 'Huang', 'Wu',
    'Kim', 'Park', 'Lee', 'Choi', 'Jung', 'Cho', 'Yoon', 'Kang',
    -- Hispanic
    'Vargas', 'Castro', 'Ortiz', 'Rubio', 'Mendoza', 'Cruz', 'Reyes', 'Fuentes',
    'Aguilar', 'Castillo', 'Salazar', 'Pacheco', 'Delgado', 'Guerrero', 'Mendez', 'Soto',
    -- Additional variety
    'Hayes', 'Bennett', 'Barnes', 'Fisher', 'Cooper', 'Reed', 'Bailey', 'Howard',
    'Kelly', 'Sanders', 'Price', 'Bennett', 'Wood', 'Ross', 'Henderson', 'Coleman',
    'Jenkins', 'Perry', 'Powell', 'Long', 'Patterson', 'Brooks', 'Powell', 'Sullivan',
}

-- ===========================
--  OCCUPATION-BASED NAME WEIGHTING
--  Some names are more common in certain professions
-- ===========================

AINPC_Names.occupationBias = {
    police_officer = { 'Marcus', 'Robert', 'Daniel', 'Jason', 'Kevin', 'Michael', 'Brian', 'David' },
    businessman = { 'Richard', 'Charles', 'Edward', 'William', 'Alexander', 'Harrison', 'Preston', 'Sterling' },
    criminal = { 'Marcus', 'Darius', 'Diego', 'Carlos', 'Antonio', 'Vincenzo', 'Tyrone', 'Jamal' },
    gang_member = { 'Darius', 'Malik', 'Trevon', 'Diego', 'Carlos', 'Andre', 'Tyrone', 'Xavier' },
    homeless = { 'Robert', 'Donald', 'Frank', 'Harold', 'Walter', 'Larry', 'Ricky', 'Douglas' },
    shopkeeper = { 'Raj', 'Amir', 'Carlos', 'Tony', 'Frank', 'Mike', 'Sam', 'Lee' },
    medic = { 'Sarah', 'Emily', 'Jennifer', 'Lisa', 'Maria', 'Sofia', 'Angela', 'Rachel' },
}

-- ===========================
--  NAME GENERATION
-- ===========================

-- Generate a full name for an NPC
-- @param gender 'male' or 'female'
-- @param occupation optional — biases name selection
-- @return string "First Last"
function AINPC_Names.generate(gender, occupation)
    local firstPool
    if gender == 'female' then
        firstPool = AINPC_Names.femaleFirst
    else
        firstPool = AINPC_Names.maleFirst
    end

    -- Check for occupation-biased names
    local bias = occupation and AINPC_Names.occupationBias[occupation]
    if bias and math.random() < 0.3 then
        -- 30% chance to use occupation-biased first name
        local first = bias[math.random(1, #bias)]
        local last = AINPC_Names.lastNames[math.random(1, #AINPC_Names.lastNames)]
        return first .. ' ' .. last
    end

    local first = firstPool[math.random(1, #firstPool)]
    local last = AINPC_Names.lastNames[math.random(1, #AINPC_Names.lastNames)]
    return first .. ' ' .. last
end

-- Get just the first name
function AINPC_Names.generateFirst(gender)
    local pool = (gender == 'female') and AINPC_Names.femaleFirst or AINPC_Names.maleFirst
    return pool[math.random(1, #pool)]
end

-- Get just the last name
function AINPC_Names.generateLast()
    return AINPC_Names.lastNames[math.random(1, #AINPC_Names.lastNames)]
end

-- Split a full name into first and last
function AINPC_Names.split(fullName)
    if not fullName then return 'Unknown', 'Person' end
    local first, last = fullName:match('^(%S+)%s+(%S+)$')
    if not first then return fullName, '' end
    return first, last
end

_G.AINPC_Names = AINPC_Names
