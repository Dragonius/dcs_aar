-- ============================================================
-- DCS TELEMETRY
-- DCS Mission Scripting Environment
-- ============================================================

local Telemetry = {}

Telemetry.CONFIG = {
    HOST = "192.168.10.20",
    PORT = 30100,

    -- Position update rate.
    -- 0.5 = two updates per second.
    SAMPLE_INTERVAL = 0.5,

    -- Keep UDP packets below normal LAN MTU limits.
    MAX_PACKET_BYTES = 1200,

    SERVER_NAME = "Hanzu2",

    DEBUG = true
}

Telemetry.sequence = 0
Telemetry.socket = nil
Telemetry.mission_key = nil
Telemetry.mission_name = "unknown"
Telemetry.started = false


-- ============================================================
-- JSON ENCODER
-- Minimal JSON encoder.
-- It is enough for the telemetry data used here.
-- ============================================================

local function json_escape(s)
    s = tostring(s)

    s = string.gsub(s, "\\", "\\\\")
    s = string.gsub(s, "\"", "\\\"")
    s = string.gsub(s, "\b", "\\b")
    s = string.gsub(s, "\f", "\\f")
    s = string.gsub(s, "\n", "\\n")
    s = string.gsub(s, "\r", "\\r")
    s = string.gsub(s, "\t", "\\t")

    return "\"" .. s .. "\""
end


local function is_array(t)
    local count = 0
    local max_index = 0

    for k, _ in pairs(t) do
        if type(k) ~= "number" then
            return false
        end

        count = count + 1

        if k > max_index then
            max_index = k
        end
    end

    return count == max_index
end


local function json_encode(value)
    local value_type = type(value)

    if value_type == "nil" then
        return "null"

    elseif value_type == "boolean" then
        return value and "true" or "false"

    elseif value_type == "number" then
        if value ~= value then
            return "null"
        end

        if value == math.huge or value == -math.huge then
            return "null"
        end

        return string.format("%.10g", value)

    elseif value_type == "string" then
        return json_escape(value)

    elseif value_type == "table" then

        local output = {}

        if is_array(value) then

            for i = 1, #value do
                output[#output + 1] = json_encode(value[i])
            end

            return "[" .. table.concat(output, ",") .. "]"

        else

            for k, v in pairs(value) do
                if v ~= nil then
                    output[#output + 1] =
                        json_escape(k) .. ":" .. json_encode(v)
                end
            end

            return "{" .. table.concat(output, ",") .. "}"
        end
    end

    return "null"
end


-- ============================================================
-- SAFE FUNCTION CALL
-- ============================================================

local function safe_call(fn, default, ...)
    if not fn then
        return default
    end

    local ok, result = pcall(fn, ...)

    if ok then
        return result
    end

    return default
end


-- ============================================================
-- LUA SOCKET
-- ============================================================

local function init_socket()

    local ok, socket_or_error = pcall(require, "socket")

    if not ok then
        env.error(
            "[DCS TELEMETRY] LuaSocket load failed: "
            .. tostring(socket_or_error)
        )

        return false
    end

    Telemetry.socket = socket_or_error.udp()

    Telemetry.socket:settimeout(0)

    env.info("[DCS TELEMETRY] UDP socket ready")

    return true
end


-- ============================================================
-- SEND UDP
-- ============================================================

local function send_packet(message)

    if not Telemetry.socket then
        return false
    end

    if #message > Telemetry.CONFIG.MAX_PACKET_BYTES then
        env.warning(
            "[DCS TELEMETRY] Packet too large: "
            .. tostring(#message)
            .. " bytes"
        )

        return false
    end

    local ok, result = pcall(
        Telemetry.socket.sendto,
        Telemetry.socket,
        message,
        Telemetry.CONFIG.HOST,
        Telemetry.CONFIG.PORT
    )

    if not ok then
        env.warning(
            "[DCS TELEMETRY] UDP send error: "
            .. tostring(result)
        )

        return false
    end

    return true
end


-- ============================================================
-- COMMON MESSAGE DATA
-- ============================================================

local function common_message(message_type)

    Telemetry.sequence = Telemetry.sequence + 1

    return {
        protocol = "dcs-telemetry",
        protocol_version = 1,

        message_type = message_type,

        server_name = Telemetry.CONFIG.SERVER_NAME,

        mission_key = Telemetry.mission_key,
        mission_name = Telemetry.mission_name,

        sequence = Telemetry.sequence,

        sim_time = timer.getTime()
    }
end


-- ============================================================
-- MISSION NAME
-- ============================================================

local function get_mission_name()

    local name = nil

    if DCS and DCS.getMissionName then
        local ok, value = pcall(DCS.getMissionName)

        if ok then
            name = value
        end
    end

    if not name and env and env.mission then
        name =
            env.mission.missionName
            or env.mission.name
    end

    if not name then
        name = "unknown"
    end

    return tostring(name)
end


-- ============================================================
-- MISSION KEY
-- ============================================================

local function create_mission_key()

    local unix_time = os.time()

    local mission_time0 = 0

    if timer.getTime0 then
        mission_time0 = timer.getTime0()
    end

    return string.format(
        "%s-%d-%d",
        Telemetry.CONFIG.SERVER_NAME,
        unix_time,
        math.floor(mission_time0 * 1000)
    )
end


-- ============================================================
-- UNIT DATA
-- ============================================================

local function unit_to_record(unit)

    if not unit then
        return nil
    end

    local exists = safe_call(unit.isExist, false, unit)

    if not exists then
        return nil
    end

    local point = safe_call(unit.getPoint, nil, unit)

    if not point then
        return nil
    end

    local position = safe_call(unit.getPosition, nil, unit)

    if not position then
        return nil
    end

    local velocity =
        safe_call(unit.getVelocity, nil, unit)
        or { x = 0, y = 0, z = 0 }

    local heading = 0

    if position.x then
        heading =
            math.atan2(
                position.x.z,
                position.x.x
            )

        if heading < 0 then
            heading = heading + (2 * math.pi)
        end
    end

    local latitude
    local longitude
    local altitude

    local ok_ll, lat, lon, alt =
        pcall(coord.LOtoLL, point)

    if ok_ll then
        latitude = lat
        longitude = lon
        altitude = alt
    end

    local desc =
        safe_call(unit.getDesc, nil, unit)

    local display_name = nil

    if desc then
        display_name = desc.displayName
    end

    local unit_id =
        safe_call(unit.getID, nil, unit)

    local object_id = nil

    if unit.id_ then
        object_id = unit.id_
    elseif unit.getObjectID then
        object_id =
            safe_call(unit.getObjectID, nil, unit)
    end

    local player_name =
        safe_call(unit.getPlayerName, nil, unit)

    local coalition_id =
        safe_call(unit.getCoalition, nil, unit)

    local country_id =
        safe_call(unit.getCountry, nil, unit)

    local group_name = nil

    local group =
        safe_call(unit.getGroup, nil, unit)

    if group then
        group_name =
            safe_call(group.getName, nil, group)
    end

    local callsign =
        safe_call(unit.getCallsign, nil, unit)

    local fuel =
        safe_call(unit.getFuel, nil, unit)

    local life =
        safe_call(unit.getLife, nil, unit)

    local life0 =
        safe_call(unit.getLife0, nil, unit)

    local life_percent = nil

    if life and life0 and life0 > 0 then
        life_percent = life / life0
    end

    return {
        dcs_unit_id = unit_id,
        dcs_object_id = object_id,

        unit_name =
            safe_call(unit.getName, nil, unit),

        type_name =
            safe_call(unit.getTypeName, nil, unit),

        display_name = display_name,

        group_name = group_name,
        callsign = callsign,

        coalition_id = coalition_id,
        country_id = country_id,

        player_name = player_name,

        x = point.x,
        y = point.y,
        z = point.z,

        latitude = latitude,
        longitude = longitude,
        altitude = altitude,

        heading_rad = heading,
        heading_deg = math.deg(heading),

        vx = velocity.x or 0,
        vy = velocity.y or 0,
        vz = velocity.z or 0,

        speed_mps =
            math.sqrt(
                (velocity.x or 0) * (velocity.x or 0)
                +
                (velocity.y or 0) * (velocity.y or 0)
                +
                (velocity.z or 0) * (velocity.z or 0)
            ),

        in_air =
            safe_call(unit.inAir, false, unit),

        fuel = fuel,
        life = life,
        life0 = life0,
        life_percent = life_percent,

        sim_time = timer.getTime()
    }
end


-- ============================================================
-- AIRCRAFT DISCOVERY
-- ============================================================

local function get_aircraft_units()

    local result = {}

    local sides = {
        coalition.RED,
        coalition.BLUE
    }

    for _, side in ipairs(sides) do

        local groups =
            coalition.getGroups(
                side,
                Group.Category.AIRPLANE
            )

        for _, group in pairs(groups) do

            if group and group:isExist() then

                local units =
                    group:getUnits()

                for _, unit in pairs(units) do

                    local record =
                        unit_to_record(unit)

                    if record then
                        result[#result + 1] = record
                    end

                end
            end
        end
    end

    return result
end


-- ============================================================
-- SEND UNIT SNAPSHOT
-- ============================================================

local function send_unit_snapshot()

    local units = get_aircraft_units()

    if #units == 0 then
        return
    end

    local chunk = {}
    local chunk_number = 1

    for index = 1, #units do

        chunk[#chunk + 1] = units[index]

        local test_message =
            common_message("unit_snapshot")

        test_message.snapshot_sequence =
            Telemetry.sequence

        test_message.chunk = chunk_number
        test_message.units = chunk

        local encoded =
            json_encode(test_message)

        if #encoded > Telemetry.CONFIG.MAX_PACKET_BYTES then

            table.remove(chunk)

            local final_message =
                common_message("unit_snapshot")

            final_message.snapshot_sequence =
                Telemetry.sequence

            final_message.chunk = chunk_number
            final_message.units = chunk

            send_packet(
                json_encode(final_message)
            )

            chunk_number = chunk_number + 1
            chunk = {
                units[index]
            }
        end
    end

    if #chunk > 0 then

        local final_message =
            common_message("unit_snapshot")

        final_message.snapshot_sequence =
            Telemetry.sequence

        final_message.chunk = chunk_number
        final_message.units = chunk

        send_packet(
            json_encode(final_message)
        )
    end
end


-- ============================================================
-- WEAPON DATA
-- ============================================================

local function weapon_to_record(weapon)

    if not weapon then
        return nil
    end

    local exists =
        safe_call(weapon.isExist, true, weapon)

    if not exists then
        return nil
    end

    local desc =
        safe_call(weapon.getDesc, nil, weapon)

    local display_name = nil

    if desc then
        display_name = desc.displayName
    end

    local weapon_object_id = nil

    -- DCS objects contain the runtime object ID as id_.
    if weapon.id_ then
        weapon_object_id = weapon.id_
    end

    local point =
        safe_call(weapon.getPoint, nil, weapon)

    local latitude = nil
    local longitude = nil
    local altitude = nil

    if point then

        local ok_ll, lat, lon, alt =
            pcall(coord.LOtoLL, point)

        if ok_ll then
            latitude = lat
            longitude = lon
            altitude = alt
        end
    end

    return {
        dcs_weapon_object_id =
            weapon_object_id,

        type_name =
            safe_call(
                weapon.getTypeName,
                nil,
                weapon
            ),

        display_name = display_name,

        latitude = latitude,
        longitude = longitude,
        altitude = altitude,

        x = point and point.x or nil,
        y = point and point.y or nil,
        z = point and point.z or nil
    }
end


-- ============================================================
-- UNIT REFERENCE
-- ============================================================

local function unit_reference(unit)

    if not unit then
        return nil
    end

    local result = {
        dcs_unit_id =
            safe_call(unit.getID, nil, unit),

        dcs_object_id =
            unit.id_,

        unit_name =
            safe_call(unit.getName, nil, unit),

        type_name =
            safe_call(unit.getTypeName, nil, unit),

        player_name =
            safe_call(unit.getPlayerName, nil, unit)
    }

    return result
end


-- ============================================================
-- TARGET REFERENCE
-- ============================================================

local function target_reference(target)

    if not target then
        return nil
    end

    local result = {
        object_id = target.id_,

        name =
            safe_call(
                target.getName,
                nil,
                target
            ),

        type_name =
            safe_call(
                target.getTypeName,
                nil,
                target
            )
    }

    -- Object.Category.UNIT = 1.
    local category =
        safe_call(
            target.getCategory,
            nil,
            target
        )

    if category == Object.Category.UNIT then

        result.dcs_unit_id =
            safe_call(
                target.getID,
                nil,
                target
            )
    end

    local point =
        safe_call(
            target.getPoint,
            nil,
            target
        )

    if point then

        result.x = point.x
        result.y = point.y
        result.z = point.z

        local ok_ll, lat, lon, alt =
            pcall(coord.LOtoLL, point)

        if ok_ll then
            result.latitude = lat
            result.longitude = lon
            result.altitude = alt
        end
    end

    return result
end


-- ============================================================
-- EVENT NAME
-- ============================================================

local function event_name(event_id)

    local map = {
        [world.event.S_EVENT_SHOT] = "SHOT",
        [world.event.S_EVENT_HIT] = "HIT",
        [world.event.S_EVENT_TAKEOFF] = "TAKEOFF",
        [world.event.S_EVENT_LAND] = "LAND",
        [world.event.S_EVENT_CRASH] = "CRASH",
        [world.event.S_EVENT_EJECTION] = "EJECTION",
        [world.event.S_EVENT_DEAD] = "DEAD",
        [world.event.S_EVENT_PILOT_DEAD] = "PILOT_DEAD",
        [world.event.S_EVENT_MISSION_START] = "MISSION_START",
        [world.event.S_EVENT_MISSION_END] = "MISSION_END",
        [world.event.S_EVENT_BIRTH] = "BIRTH",
        [world.event.S_EVENT_ENGINE_STARTUP] = "ENGINE_STARTUP",
        [world.event.S_EVENT_ENGINE_SHUTDOWN] = "ENGINE_SHUTDOWN",
        [world.event.S_EVENT_SHOOTING_START] = "SHOOTING_START",
        [world.event.S_EVENT_SHOOTING_END] = "SHOOTING_END",
        [world.event.S_EVENT_KILL] = "KILL",
        [world.event.S_EVENT_UNIT_LOST] = "UNIT_LOST",
        [world.event.S_EVENT_WEAPON_DROP] = "WEAPON_DROP"
    }

    return map[event_id]
end


-- ============================================================
-- EVENT HANDLER
-- ============================================================

local EventHandler = {}

function EventHandler:onEvent(event)

    if not event then
        return
    end

    local name =
        event_name(event.id)

    if not name then
        return
    end

    local message =
        common_message("event")

    message.event_type = name
    message.event_id = event.id
    message.event_time = event.time or timer.getTime()

    if event.initiator then
        message.initiator =
            unit_reference(event.initiator)
    end

    if event.weapon then

        message.weapon =
            weapon_to_record(event.weapon)

        local launcher =
            safe_call(
                event.weapon.getLauncher,
                nil,
                event.weapon
            )

        if launcher then
            message.weapon_launcher =
                unit_reference(launcher)
        end
    end

    if event.target then
        message.target =
            target_reference(event.target)
    end

    if event.weapon_name then
        message.weapon_name =
            event.weapon_name
    end

    send_packet(
        json_encode(message)
    )
end


-- ============================================================
-- MISSION START
-- ============================================================

local function mission_start()

    Telemetry.mission_name =
        get_mission_name()

    Telemetry.mission_key =
        create_mission_key()

    local message =
        common_message("mission_start")

    message.mission_name =
        Telemetry.mission_name

    message.mission_key =
        Telemetry.mission_key

    message.mission_time0 =
        timer.getTime0()

    message.mission_abs_time =
        timer.getAbsTime()

    message.utc_unix =
        os.time()

    send_packet(
        json_encode(message)
    )

    env.info(
        "[DCS TELEMETRY] Mission started: "
        .. Telemetry.mission_name
    )
end


-- ============================================================
-- MISSION END
-- ============================================================

local function mission_end()

    local message =
        common_message("mission_end")

    message.mission_name =
        Telemetry.mission_name

    message.mission_key =
        Telemetry.mission_key

    send_packet(
        json_encode(message)
    )
end


-- ============================================================
-- START
-- ============================================================

function Telemetry.start()

    if Telemetry.started then
        return
    end

    Telemetry.started = true

    if not init_socket() then
        Telemetry.started = false
        return
    end

    mission_start()

    world.addEventHandler(EventHandler)

    timer.scheduleFunction(
        function(_, time)

            send_unit_snapshot()

            return time + Telemetry.CONFIG.SAMPLE_INTERVAL
        end,
        {},
        timer.getTime() + 1
    )

    env.info(
        "[DCS TELEMETRY] Started"
    )
end


Telemetry.start()

return Telemetry