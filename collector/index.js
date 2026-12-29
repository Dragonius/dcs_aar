'use strict';

require('dotenv').config();

const dgram = require('node:dgram');
const mysql = require('mysql2/promise');


const UDP_HOST =
    process.env.UDP_HOST || '0.0.0.0';

const UDP_PORT =
    Number(process.env.UDP_PORT || 30100);


const pool = mysql.createPool({
    host: process.env.MYSQL_HOST || '127.0.0.1',
    port: Number(process.env.MYSQL_PORT || 3306),

    user: process.env.MYSQL_USER,
    password: process.env.MYSQL_PASSWORD,

    database: process.env.MYSQL_DATABASE || 'dcs_aar',

    waitForConnections: true,

    connectionLimit:
        Number(process.env.MYSQL_CONNECTION_LIMIT || 10),

    queueLimit: 0,

    timezone: 'Z',

    charset: 'utf8mb4'
});


const udp = dgram.createSocket('udp4');


let activeMission = null;

let packetCount = 0;
let packetBytes = 0;
let invalidPacketCount = 0;
let duplicatePacketCount = 0;

let lastSequence = null;
let lostSequenceCount = 0;


const unitCache = new Map();
const weaponCache = new Map();


function utcDate() {
    return new Date();
}


function missionCacheKey(missionKey) {
    return String(missionKey);
}


async function getOrCreateMission(msg, receivedAt) {

    if (!msg.mission_key) {
        throw new Error('message has no mission_key');
    }

    const key =
        missionCacheKey(msg.mission_key);

    if (
        activeMission &&
        activeMission.key === key
    ) {
        return activeMission.id;
    }


    const [result] = await pool.execute(
        `
        INSERT INTO missions (
            mission_key,
            dcs_mission_name,
            started_at_utc,
            started_sim_time
        )
        VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE
            id = LAST_INSERT_ID(id)
        `,
        [
            key,
            msg.mission_name || 'unknown',
            receivedAt,
            msg.sim_time ?? null
        ]
    );


    const missionId =
        result.insertId;


    activeMission = {
        id: missionId,
        key: key,
        name: msg.mission_name || 'unknown'
    };


    unitCache.clear();
    weaponCache.clear();


    console.log(
        `[MISSION] id=${missionId} `
        + `name="${activeMission.name}" `
        + `key="${key}"`
    );


    return missionId;
}


async function updateMissionEnd(msg, receivedAt) {

    if (!activeMission) {
        return;
    }

    await pool.execute(
        `
        UPDATE missions
        SET
            ended_at_utc = ?,
            ended_sim_time = ?
        WHERE id = ?
        `,
        [
            receivedAt,
            msg.sim_time ?? null,
            activeMission.id
        ]
    );


    console.log(
        `[MISSION END] id=${activeMission.id}`
    );
}


async function upsertPlayer(
    connection,
    missionId,
    playerName,
    receivedAt
) {

    if (!playerName) {
        return;
    }


    await connection.execute(
        `
        INSERT INTO players (
            mission_id,
            name,
            first_seen_utc,
            last_seen_utc
        )
        VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE
            last_seen_utc = VALUES(last_seen_utc)
        `,
        [
            missionId,
            playerName,
            receivedAt,
            receivedAt
        ]
    );
}


async function upsertUnit(
    connection,
    missionId,
    unit,
    receivedAt
) {

    if (
        unit.dcs_unit_id === null ||
        unit.dcs_unit_id === undefined
    ) {
        return null;
    }


    const cacheKey =
        `${missionId}:${unit.dcs_unit_id}`;


    const cached =
        unitCache.get(cacheKey);


    if (cached) {

        await connection.execute(
            `
            UPDATE units
            SET
                dcs_object_id = ?,
                unit_name = ?,
                type_name = ?,
                display_name = ?,
                group_name = ?,
                callsign = ?,
                coalition_id = ?,
                country_id = ?,
                player_name = ?,
                last_seen_utc = ?
            WHERE id = ?
            `,
            [
                unit.dcs_object_id ?? null,
                unit.unit_name ?? null,
                unit.type_name ?? null,
                unit.display_name ?? null,
                unit.group_name ?? null,
                unit.callsign ?? null,
                unit.coalition_id ?? null,
                unit.country_id ?? null,
                unit.player_name ?? null,
                receivedAt,
                cached
            ]
        );


        return cached;
    }


    const [result] =
        await connection.execute(
            `
            INSERT INTO units (
                mission_id,
                dcs_unit_id,
                dcs_object_id,
                unit_name,
                type_name,
                display_name,
                group_name,
                callsign,
                coalition_id,
                country_id,
                player_name,
                first_seen_utc,
                last_seen_utc
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE
                id = LAST_INSERT_ID(id),
                dcs_object_id = VALUES(dcs_object_id),
                unit_name = VALUES(unit_name),
                type_name = VALUES(type_name),
                display_name = VALUES(display_name),
                group_name = VALUES(group_name),
                callsign = VALUES(callsign),
                coalition_id = VALUES(coalition_id),
                country_id = VALUES(country_id),
                player_name = VALUES(player_name),
                last_seen_utc = VALUES(last_seen_utc)
            `,
            [
                missionId,
                unit.dcs_unit_id,
                unit.dcs_object_id ?? null,
                unit.unit_name ?? null,
                unit.type_name ?? null,
                unit.display_name ?? null,
                unit.group_name ?? null,
                unit.callsign ?? null,
                unit.coalition_id ?? null,
                unit.country_id ?? null,
                unit.player_name ?? null,
                receivedAt,
                receivedAt
            ]
        );


    const unitId =
        result.insertId;


    unitCache.set(
        cacheKey,
        unitId
    );


    await upsertPlayer(
        connection,
        missionId,
        unit.player_name,
        receivedAt
    );


    return unitId;
}


async function upsertWeapon(
    connection,
    missionId,
    weapon,
    receivedAt
) {

    if (!weapon) {
        return null;
    }


    const objectId =
        weapon.dcs_weapon_object_id;


    if (
        objectId === null ||
        objectId === undefined
    ) {
        return null;
    }


    const cacheKey =
        `${missionId}:${objectId}`;


    const cached =
        weaponCache.get(cacheKey);


    if (cached) {

        await connection.execute(
            `
            UPDATE weapons
            SET
                type_name = ?,
                display_name = ?,
                last_seen_utc = ?
            WHERE id = ?
            `,
            [
                weapon.type_name ?? null,
                weapon.display_name ?? null,
                receivedAt,
                cached
            ]
        );


        return cached;
    }


    const [result] =
        await connection.execute(
            `
            INSERT INTO weapons (
                mission_id,
                dcs_weapon_object_id,
                type_name,
                display_name,
                first_seen_utc,
                last_seen_utc
            )
            VALUES (?, ?, ?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE
                id = LAST_INSERT_ID(id),
                type_name = VALUES(type_name),
                display_name = VALUES(display_name),
                last_seen_utc = VALUES(last_seen_utc)
            `,
            [
                missionId,
                String(objectId),
                weapon.type_name ?? null,
                weapon.display_name ?? null,
                receivedAt,
                receivedAt
            ]
        );


    const weaponId =
        result.insertId;


    weaponCache.set(
        cacheKey,
        weaponId
    );


    return weaponId;
}


async function saveUnitSnapshot(
    missionId,
    msg,
    receivedAt
) {

    if (!Array.isArray(msg.units)) {
        return;
    }


    const connection =
        await pool.getConnection();


    try {

        await connection.beginTransaction();


        for (const unit of msg.units) {

            const unitId =
                await upsertUnit(
                    connection,
                    missionId,
                    unit,
                    receivedAt
                );


            if (!unitId) {
                continue;
            }


            await connection.execute(
                `
                INSERT INTO unit_state_history (
                    unit_id,
                    mission_id,

                    latitude,
                    longitude,
                    altitude,

                    x,
                    y,
                    z,

                    heading_rad,
                    heading_deg,

                    vx,
                    vy,
                    vz,

                    speed_mps,

                    in_air,

                    fuel,

                    life,
                    life0,
                    life_percent,

                    sim_time,
                    recorded_at_utc
                )
                VALUES (
                    ?, ?,
                    ?, ?, ?,
                    ?, ?, ?,
                    ?, ?,
                    ?, ?, ?,
                    ?,
                    ?,
                    ?,
                    ?, ?, ?,
                    ?, ?
                )
                `,
                [
                    unitId,
                    missionId,

                    unit.latitude ?? null,
                    unit.longitude ?? null,
                    unit.altitude ?? null,

                    unit.x ?? null,
                    unit.y ?? null,
                    unit.z ?? null,

                    unit.heading_rad ?? null,
                    unit.heading_deg ?? null,

                    unit.vx ?? null,
                    unit.vy ?? null,
                    unit.vz ?? null,

                    unit.speed_mps ?? null,

                    unit.in_air ?? null,

                    unit.fuel ?? null,

                    unit.life ?? null,
                    unit.life0 ?? null,
                    unit.life_percent ?? null,

                    unit.sim_time ?? 0,
                    receivedAt
                ]
            );


            await connection.execute(
                `
                INSERT INTO unit_state (
                    unit_id,
                    mission_id,

                    latitude,
                    longitude,
                    altitude,

                    x,
                    y,
                    z,

                    heading_rad,
                    heading_deg,

                    vx,
                    vy,
                    vz,

                    speed_mps,

                    in_air,

                    fuel,

                    life,
                    life0,
                    life_percent,

                    sim_time,
                    updated_at_utc
                )
                VALUES (
                    ?, ?,
                    ?, ?, ?,
                    ?, ?, ?,
                    ?, ?,
                    ?, ?, ?,
                    ?,
                    ?,
                    ?,
                    ?, ?, ?,
                    ?, ?
                )
                ON DUPLICATE KEY UPDATE
                    mission_id = VALUES(mission_id),

                    latitude = VALUES(latitude),
                    longitude = VALUES(longitude),
                    altitude = VALUES(altitude),

                    x = VALUES(x),
                    y = VALUES(y),
                    z = VALUES(z),

                    heading_rad = VALUES(heading_rad),
                    heading_deg = VALUES(heading_deg),

                    vx = VALUES(vx),
                    vy = VALUES(vy),
                    vz = VALUES(vz),

                    speed_mps = VALUES(speed_mps),

                    in_air = VALUES(in_air),

                    fuel = VALUES(fuel),

                    life = VALUES(life),
                    life0 = VALUES(life0),
                    life_percent = VALUES(life_percent),

                    sim_time = VALUES(sim_time),
                    updated_at_utc = VALUES(updated_at_utc)
                `,
                [
                    unitId,
                    missionId,

                    unit.latitude ?? null,
                    unit.longitude ?? null,
                    unit.altitude ?? null,

                    unit.x ?? null,
                    unit.y ?? null,
                    unit.z ?? null,

                    unit.heading_rad ?? null,
                    unit.heading_deg ?? null,

                    unit.vx ?? null,
                    unit.vy ?? null,
                    unit.vz ?? null,

                    unit.speed_mps ?? null,

                    unit.in_air ?? null,

                    unit.fuel ?? null,

                    unit.life ?? null,
                    unit.life0 ?? null,
                    unit.life_percent ?? null,

                    unit.sim_time ?? 0,
                    receivedAt
                ]
            );
        }


        await connection.commit();

    } catch (error) {

        await connection.rollback();

        throw error;

    } finally {

        connection.release();
    }
}


async function saveEvent(
    missionId,
    msg,
    receivedAt,
    rawJson
) {

    const connection =
        await pool.getConnection();


    try {

        await connection.beginTransaction();


        let shooterUnitId = null;


        if (msg.initiator) {

            shooterUnitId =
                await upsertUnit(
                    connection,
                    missionId,
                    msg.initiator,
                    receivedAt
                );
        }


        let weaponId = null;


        if (msg.weapon) {

            weaponId =
                await upsertWeapon(
                    connection,
                    missionId,
                    msg.weapon,
                    receivedAt
                );
        }


        let targetUnitId = null;


        if (
            msg.target &&
            msg.target.dcs_unit_id !== null &&
            msg.target.dcs_unit_id !== undefined
        ) {

            targetUnitId =
                await upsertUnit(
                    connection,
                    missionId,
                    msg.target,
                    receivedAt
                );
        }


        await connection.execute(
            `
            INSERT INTO weapon_events (
                mission_id,
                source_sequence,
                event_type,

                event_time_utc,
                sim_time,

                weapon_id,

                shooter_unit_id,
                target_unit_id,

                target_object_id,
                target_name,
                target_type_name,

                weapon_name,

                latitude,
                longitude,
                altitude,

                raw_json
            )
            VALUES (
                ?, ?, ?,
                ?, ?,
                ?,
                ?, ?,
                ?, ?, ?,
                ?,
                ?, ?, ?,
                ?
            )
            ON DUPLICATE KEY UPDATE
                id = id
            `,
            [
                missionId,
                msg.sequence ?? null,
                msg.event_type || 'UNKNOWN',

                receivedAt,
                msg.event_time ?? msg.sim_time ?? 0,

                weaponId,

                shooterUnitId,
                targetUnitId,

                msg.target?.object_id
                    ? String(msg.target.object_id)
                    : null,

                msg.target?.name ?? null,
                msg.target?.type_name ?? null,

                msg.weapon_name
                    ?? msg.weapon?.display_name
                    ?? msg.weapon?.type_name
                    ?? null,

                msg.target?.latitude
                    ?? msg.weapon?.latitude
                    ?? null,

                msg.target?.longitude
                    ?? msg.weapon?.longitude
                    ?? null,

                msg.target?.altitude
                    ?? msg.weapon?.altitude
                    ?? null,

                rawJson
            ]
        );


        await connection.commit();

    } catch (error) {

        await connection.rollback();

        throw error;

    } finally {

        connection.release();
    }
}


async function savePacket(
    missionId,
    msg,
    receivedAt,
    rawJson,
    packetLength
) {

    await pool.execute(
        `
        INSERT INTO telemetry_packets (
            mission_id,
            source_sequence,
            message_type,
            received_at_utc,
            packet_bytes,
            raw_json
        )
        VALUES (?, ?, ?, ?, ?, ?)
        `,
        [
            missionId,
            msg.sequence ?? null,
            msg.message_type ?? null,
            receivedAt,
            packetLength,
            rawJson
        ]
    );
}


function validateMessage(msg) {

    if (!msg) {
        return false;
    }

    if (
        msg.protocol !==
        'dcs-telemetry'
    ) {
        return false;
    }

    if (
        msg.protocol_version !== 1
    ) {
        return false;
    }

    if (!msg.message_type) {
        return false;
    }

    if (!msg.mission_key) {
        return false;
    }

    return true;
}


function checkSequence(msg) {

    if (
        typeof msg.sequence !== 'number'
    ) {
        return;
    }


    if (lastSequence === null) {
        lastSequence =
            msg.sequence;

        return;
    }


    if (msg.sequence <= lastSequence) {
        duplicatePacketCount++;
        return;
    }


    const difference =
        msg.sequence - lastSequence - 1;


    if (difference > 0) {
        lostSequenceCount += difference;

        console.warn(
            `[UDP LOSS] `
            + `${difference} message(s) missing. `
            + `previous=${lastSequence} `
            + `current=${msg.sequence}`
        );
    }


    lastSequence =
        msg.sequence;
}


async function processMessage(
    msg,
    rawJson,
    packetLength
) {

    const receivedAt =
        utcDate();


    if (!validateMessage(msg)) {

        invalidPacketCount++;

        return;
    }


    checkSequence(msg);


    let missionId =
        await getOrCreateMission(
            msg,
            receivedAt
        );


    if (
        msg.message_type ===
        'mission_end'
    ) {

        await updateMissionEnd(
            msg,
            receivedAt
        );

    } else if (
        msg.message_type ===
        'unit_snapshot'
    ) {

        await saveUnitSnapshot(
            missionId,
            msg,
            receivedAt
        );

    } else if (
        msg.message_type ===
        'event'
    ) {

        await saveEvent(
            missionId,
            msg,
            receivedAt,
            rawJson
        );
    }


    await savePacket(
        missionId,
        msg,
        receivedAt,
        rawJson,
        packetLength
    );
}


udp.on(
    'message',
    async (buffer, remote) => {

        packetCount++;
        packetBytes += buffer.length;


        const rawJson =
            buffer.toString('utf8');


        let msg;

        try {

            msg =
                JSON.parse(rawJson);

        } catch (error) {

            invalidPacketCount++;

            console.error(
                `[JSON ERROR] ${error.message}`
            );

            return;
        }


        try {

            await processMessage(
                msg,
                rawJson,
                buffer.length
            );

        } catch (error) {

            console.error(
                '[DATABASE ERROR]',
                error
            );
        }
    }
);


udp.on(
    'error',
    error => {

        console.error(
            '[UDP ERROR]',
            error
        );
    }
);


udp.bind(
    UDP_PORT,
    UDP_HOST,
    () => {

        console.log(
            `DCS telemetry collector `
            + `listening on `
            + `${UDP_HOST}:${UDP_PORT}`
        );
    }
);


setInterval(
    () => {

        console.log(
            `[STATUS] `
            + `packets=${packetCount} `
            + `bytes=${packetBytes} `
            + `invalid=${invalidPacketCount} `
            + `duplicates=${duplicatePacketCount} `
            + `sequence_loss=${lostSequenceCount}`
        );

    },
    10000
);


async function shutdown() {

    console.log(
        'Stopping collector...'
    );

    udp.close();

    await pool.end();

    process.exit(0);
}


process.on(
    'SIGINT',
    shutdown
);

process.on(
    'SIGTERM',
    shutdown
);
