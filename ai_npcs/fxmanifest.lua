-- ============================================================
--  AI NPCs — Living World Framework
--  Transforms GTA V NPC population into AI-driven characters
-- ============================================================

fx_version 'cerulean'
game 'gta5'
lua54 'yes'

author 'moorgaming'
description 'AI-driven NPC simulation layer for FiveM'
version '1.0.0'

-- Shared modules (loaded on both client and server)
shared_scripts {
    'shared/config.lua',
    'shared/npc_types.lua',
    'shared/names.lua',
    'shared/ped_models.lua',
    'shared/occupations.lua',
    'shared/utilities.lua',
    'shared/needs.lua',
    'shared/goals.lua',
    'shared/beliefs.lua',
    'shared/planner.lua',
}

-- Server scripts
-- Load oxmysql's MySQL global first so all server scripts can use MySQL.query, MySQL.insert, etc.
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/ai_manager.lua',
    'server/world_time.lua',
    'server/validation.lua',
    'server/llm.lua',
    'server/memory.lua',
    'server/relationships.lua',
    'server/world_state.lua',
    'server/jobs.lua',
    'server/events.lua',
    'server/riot.lua',
    'server/brain.lua',
    'server/brain_persistence.lua',
    'server/knowledge.lua',
    'server/social.lua',
    'server/admin.lua',
}

-- Client scripts
client_scripts {
    'client/population_manager.lua',
    'client/npc_manager.lua',
    'client/perception.lua',
    'client/behavior.lua',
    'client/navigation.lua',
    'client/interaction.lua',
    'client/combat.lua',
    'client/driving.lua',
    'client/voice.lua',
}

-- UI files (voice playback + STT recording)
files {
    'web/index.html',
    'web/app.js',
    'web/style.css',
    'web/audio/**',
}

ui_page 'web/index.html'

-- Dependencies
dependencies {
    'oxmysql',
}

-- Convars are set in server.cfg:
-- set ai_npcs:apiKey "your-key"
-- set ai_npcs:model "gpt-4o-mini"
-- set ai_npcs:provider "openai"
-- set ai_npcs:debugMode "false"
