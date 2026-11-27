-- ============================================================
--  AI NPCs — Database Schema / Migrations
--  Run this manually or let the resource auto-migrate
--  (autoMigrate = true in config)
-- ============================================================

-- NPC entities table
CREATE TABLE IF NOT EXISTS `ai_npc_entities` (
    `id` VARCHAR(64) PRIMARY KEY,
    `name` VARCHAR(100) NOT NULL,
    `personality_type` VARCHAR(50) NOT NULL,
    `tier` INT DEFAULT 0,
    `traits` JSON,
    `fears` JSON,
    `ambitions` JSON,
    `financial` VARCHAR(20) DEFAULT 'working',
    `faction` VARCHAR(50),
    `home_coords` VARCHAR(100),
    `work_coords` VARCHAR(100),
    `occupation` VARCHAR(100),
    `criminal_history` JSON,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Memory table (episodic + long-term)
CREATE TABLE IF NOT EXISTS `ai_npc_memory` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `npc_id` VARCHAR(64) NOT NULL,
    `memory_type` VARCHAR(20) NOT NULL DEFAULT 'episodic',
    `event_type` VARCHAR(50),
    `description` TEXT,
    `importance` FLOAT DEFAULT 0.5,
    `involves_player` BOOLEAN DEFAULT FALSE,
    `player_identifier` VARCHAR(100),
    `metadata` JSON,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    INDEX `idx_npc` (`npc_id`),
    INDEX `idx_importance` (`importance`),
    INDEX `idx_type` (`memory_type`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Relationships table
CREATE TABLE IF NOT EXISTS `ai_npc_relationships` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `npc_id` VARCHAR(64) NOT NULL,
    `target_type` VARCHAR(20) NOT NULL DEFAULT 'player',
    `target_id` VARCHAR(100) NOT NULL,
    `trust` INT DEFAULT 0,
    `fear` INT DEFAULT 0,
    `respect` INT DEFAULT 0,
    `friendship` INT DEFAULT 0,
    `hatred` INT DEFAULT 0,
    `loyalty` INT DEFAULT 0,
    `suspicion` INT DEFAULT 0,
    `last_interaction` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `interaction_count` INT DEFAULT 0,
    UNIQUE KEY `uniq_rel` (`npc_id`, `target_type`, `target_id`),
    INDEX `idx_npc` (`npc_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- World events table
CREATE TABLE IF NOT EXISTS `ai_npc_world_events` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `event_type` VARCHAR(50) NOT NULL,
    `coords` VARCHAR(100),
    `status` VARCHAR(20) DEFAULT 'active',
    `participants` JSON,
    `metadata` JSON,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    `resolved_at` TIMESTAMP NULL,
    INDEX `idx_status` (`status`),
    INDEX `idx_type` (`event_type`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Gangs table
CREATE TABLE IF NOT EXISTS `ai_npc_gangs` (
    `id` VARCHAR(50) PRIMARY KEY,
    `name` VARCHAR(100) NOT NULL,
    `leader_npc_id` VARCHAR(64),
    `territory_center` VARCHAR(100),
    `territory_radius` FLOAT DEFAULT 300.0,
    `rivalries` JSON,
    `alliances` JSON,
    `resources` INT DEFAULT 100,
    `member_count` INT DEFAULT 0,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Brain state table (full simulation state for persistent NPCs)
-- Stores needs, beliefs, goals, emotions as a single JSON snapshot
CREATE TABLE IF NOT EXISTS `ai_npc_brain_state` (
    `npc_id` VARCHAR(64) PRIMARY KEY,
    `brain_state` LONGTEXT NOT NULL,
    `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (`npc_id`) REFERENCES `ai_npc_entities`(`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Knowledge propagation log (tracks how information spreads)
CREATE TABLE IF NOT EXISTS `ai_npc_knowledge_log` (
    `id` INT AUTO_INCREMENT PRIMARY KEY,
    `from_npc_id` VARCHAR(64),
    `to_npc_id` VARCHAR(64),
    `subject_type` VARCHAR(20) NOT NULL,
    `subject_id` VARCHAR(100) NOT NULL,
    `predicate` VARCHAR(50) NOT NULL,
    `spread_depth` INT DEFAULT 0,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    INDEX `idx_subject` (`subject_type`, `subject_id`),
    INDEX `idx_from` (`from_npc_id`),
    INDEX `idx_created` (`created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
