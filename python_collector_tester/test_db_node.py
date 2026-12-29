
#!/usr/bin/env python3

import socket
import json
import time
import random

# UDP destination
HOST = "127.0.0.1"
PORT = 30100

# Generator settings
INTERVAL = 1.0
SIM_TIME_STEP = 1.0

# All supported message types
MESSAGE_TYPES = [
    "shot",
    "hit",
    "takeoff",
    "land",
    "crash",
    "ejection",
    "refueling",
    "dead",
    "pilot_dead",
    "base_captured",
    "took_control",
    "refueling_stop",
    "birth",
    "human_failure",
    "detailed_failure",
    "engine_startup",
    "engine_shutdown",
    "player_enter_unit",
    "player_leave_unit",
    "player_comment",
    "shooting_start",
    "shooting_end",
    "mark_added",
    "mark_change",
    "mark_remove",
    "kill",
    "score",
    "unit_lost",
    "landing_after_ejection",
    "discard_chair_after_ejection",
    "weapon_add",
    "landing_quality_mark",
    "ai_abort_mission",
    "weapon_drop",
    "runway_takeoff",
    "runway_touch",
]

# Initial values
sequence = 1
sim_time = 0.0

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

print("DCS telemetry generator started")
print(f"Destination: {HOST}:{PORT}")
print("First message: mission_start")
print("mission_end: disabled")
print("Press CTRL+C to stop.\n")

try:
    while True:

        # First packet MUST be mission_start
        if sequence == 1:
            message_type = "mission_start"
        else:
            message_type = random.choice(MESSAGE_TYPES)

        data = {
            "protocol": "dcs-telemetry",
            "protocol_version": 1,
            "message_type": message_type,
            "mission_key": "TEST-1",
            "mission_name": "LOCAL TEST",
            "sequence": sequence,
            "sim_time": sim_time
        }

        packet = json.dumps(data).encode("utf-8")

        sock.sendto(packet, (HOST, PORT))

        print(
            f"SEQ={sequence:05d} | "
            f"SIM_TIME={sim_time:.1f} | "
            f"TYPE={message_type}"
        )

        sequence += 1
        sim_time += SIM_TIME_STEP

        time.sleep(INTERVAL)

except KeyboardInterrupt:
    print("\nGenerator stopped.")

finally:
    sock.close()
