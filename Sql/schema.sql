CREATE DATABASE IF NOT EXISTS dcs_aar
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

USE dcs_aar;


CREATE TABLE IF NOT EXISTS missions (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,

    mission_key VARCHAR(160) NOT NULL,
    dcs_mission_name VARCHAR(255) NOT NULL,

    started_at_utc DATETIME(6) NOT NULL,
    ended_at_utc DATETIME(6) NULL,

    started_sim_time DOUBLE NULL,
    ended_sim_time DOUBLE NULL,

    created_at_utc DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),

    PRIMARY KEY (id),

    UNIQUE KEY uq_missions_mission_key (
        mission_key
    ),

    KEY idx_missions_started (
        started_at_utc
    )
) ENGINE=InnoDB;


CREATE TABLE IF NOT EXISTS players (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,

    mission_id BIGINT UNSIGNED NOT NULL,

    name VARCHAR(255) NOT NULL,

    first_seen_utc DATETIME(6) NOT NULL,
    last_seen_utc DATETIME(6) NOT NULL,

    PRIMARY KEY (id),

    UNIQUE KEY uq_player_mission_name (
        mission_id,
        name
    ),

    CONSTRAINT fk_players_mission
        FOREIGN KEY (mission_id)
        REFERENCES missions(id)
        ON DELETE CASCADE
) ENGINE=InnoDB;


CREATE TABLE IF NOT EXISTS units (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,

    mission_id BIGINT UNSIGNED NOT NULL,

    dcs_unit_id BIGINT NULL,
    dcs_object_id BIGINT NULL,

    unit_name VARCHAR(255) NULL,
    type_name VARCHAR(255) NULL,
    display_name VARCHAR(255) NULL,

    group_name VARCHAR(255) NULL,
    callsign VARCHAR(255) NULL,

    coalition_id INT NULL,
    country_id INT NULL,

    player_name VARCHAR(255) NULL,

    first_seen_utc DATETIME(6) NOT NULL,
    last_seen_utc DATETIME(6) NOT NULL,

    PRIMARY KEY (id),

    UNIQUE KEY uq_unit_mission_dcs_id (
        mission_id,
        dcs_unit_id
    ),

    KEY idx_units_dcs_object (
        mission_id,
        dcs_object_id
    ),

    KEY idx_units_player (
        mission_id,
        player_name
    ),

    CONSTRAINT fk_units_mission
        FOREIGN KEY (mission_id)
        REFERENCES missions(id)
        ON DELETE CASCADE
) ENGINE=InnoDB;


CREATE TABLE IF NOT EXISTS weapons (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,

    mission_id BIGINT UNSIGNED NOT NULL,

    dcs_weapon_object_id VARCHAR(64) NULL,

    type_name VARCHAR(255) NULL,
    display_name VARCHAR(255) NULL,

    first_seen_utc DATETIME(6) NOT NULL,
    last_seen_utc DATETIME(6) NOT NULL,

    PRIMARY KEY (id),

    UNIQUE KEY uq_weapon_mission_object (
        mission_id,
        dcs_weapon_object_id
    ),

    KEY idx_weapon_type (
        mission_id,
        type_name
    ),

    CONSTRAINT fk_weapons_mission
        FOREIGN KEY (mission_id)
        REFERENCES missions(id)
        ON DELETE CASCADE
) ENGINE=InnoDB;


CREATE TABLE IF NOT EXISTS unit_state (
    unit_id BIGINT UNSIGNED NOT NULL,

    mission_id BIGINT UNSIGNED NOT NULL,

    latitude DOUBLE NULL,
    longitude DOUBLE NULL,
    altitude DOUBLE NULL,

    x DOUBLE NULL,
    y DOUBLE NULL,
    z DOUBLE NULL,

    heading_rad DOUBLE NULL,
    heading_deg DOUBLE NULL,

    vx DOUBLE NULL,
    vy DOUBLE NULL,
    vz DOUBLE NULL,

    speed_mps DOUBLE NULL,

    in_air BOOLEAN NULL,

    fuel DOUBLE NULL,

    life DOUBLE NULL,
    life0 DOUBLE NULL,
    life_percent DOUBLE NULL,

    sim_time DOUBLE NOT NULL,

    updated_at_utc DATETIME(6) NOT NULL,

    PRIMARY KEY (unit_id),

    KEY idx_state_mission (
        mission_id
    ),

    KEY idx_state_updated (
        updated_at_utc
    ),

    CONSTRAINT fk_unit_state_unit
        FOREIGN KEY (unit_id)
        REFERENCES units(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_unit_state_mission
        FOREIGN KEY (mission_id)
        REFERENCES missions(id)
        ON DELETE CASCADE
) ENGINE=InnoDB;


CREATE TABLE IF NOT EXISTS unit_state_history (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,

    unit_id BIGINT UNSIGNED NOT NULL,
    mission_id BIGINT UNSIGNED NOT NULL,

    latitude DOUBLE NULL,
    longitude DOUBLE NULL,
    altitude DOUBLE NULL,

    x DOUBLE NULL,
    y DOUBLE NULL,
    z DOUBLE NULL,

    heading_rad DOUBLE NULL,
    heading_deg DOUBLE NULL,

    vx DOUBLE NULL,
    vy DOUBLE NULL,
    vz DOUBLE NULL,

    speed_mps DOUBLE NULL,

    in_air BOOLEAN NULL,

    fuel DOUBLE NULL,

    life DOUBLE NULL,
    life0 DOUBLE NULL,
    life_percent DOUBLE NULL,

    sim_time DOUBLE NOT NULL,

    recorded_at_utc DATETIME(6) NOT NULL,

    PRIMARY KEY (id),

    KEY idx_history_unit_time (
        unit_id,
        recorded_at_utc
    ),

    KEY idx_history_mission_time (
        mission_id,
        recorded_at_utc
    ),

    KEY idx_history_sim_time (
        mission_id,
        sim_time
    ),

    CONSTRAINT fk_history_unit
        FOREIGN KEY (unit_id)
        REFERENCES units(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_history_mission
        FOREIGN KEY (mission_id)
        REFERENCES missions(id)
        ON DELETE CASCADE
) ENGINE=InnoDB;


CREATE TABLE IF NOT EXISTS weapon_events (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,

    mission_id BIGINT UNSIGNED NOT NULL,

    source_sequence BIGINT UNSIGNED NULL,

    event_type VARCHAR(64) NOT NULL,

    event_time_utc DATETIME(6) NOT NULL,
    sim_time DOUBLE NOT NULL,

    weapon_id BIGINT UNSIGNED NULL,

    shooter_unit_id BIGINT UNSIGNED NULL,
    target_unit_id BIGINT UNSIGNED NULL,

    target_object_id VARCHAR(64) NULL,
    target_name VARCHAR(255) NULL,
    target_type_name VARCHAR(255) NULL,

    weapon_name VARCHAR(255) NULL,

    latitude DOUBLE NULL,
    longitude DOUBLE NULL,
    altitude DOUBLE NULL,

    raw_json JSON NULL,

    PRIMARY KEY (id),

    UNIQUE KEY uq_event_sequence (
        mission_id,
        source_sequence
    ),

    KEY idx_weapon_events_time (
        mission_id,
        event_time_utc
    ),

    KEY idx_weapon_events_type (
        mission_id,
        event_type
    ),

    KEY idx_weapon_events_shooter (
        shooter_unit_id
    ),

    KEY idx_weapon_events_target (
        target_unit_id
    ),

    KEY idx_weapon_events_weapon (
        weapon_id
    ),

    CONSTRAINT fk_weapon_events_mission
        FOREIGN KEY (mission_id)
        REFERENCES missions(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_weapon_events_weapon
        FOREIGN KEY (weapon_id)
        REFERENCES weapons(id)
        ON DELETE SET NULL,

    CONSTRAINT fk_weapon_events_shooter
        FOREIGN KEY (shooter_unit_id)
        REFERENCES units(id)
        ON DELETE SET NULL,

    CONSTRAINT fk_weapon_events_target
        FOREIGN KEY (target_unit_id)
        REFERENCES units(id)
        ON DELETE SET NULL
) ENGINE=InnoDB;


CREATE TABLE IF NOT EXISTS telemetry_packets (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,

    mission_id BIGINT UNSIGNED NULL,

    source_sequence BIGINT UNSIGNED NULL,
    message_type VARCHAR(64) NULL,

    received_at_utc DATETIME(6) NOT NULL,

    packet_bytes INT NOT NULL,

    raw_json JSON NOT NULL,

    PRIMARY KEY (id),

    KEY idx_packets_mission_time (
        mission_id,
        received_at_utc
    ),

    KEY idx_packets_sequence (
        mission_id,
        source_sequence
    )
) ENGINE=InnoDB;