
#!/usr/bin/env python3

import socket
import json
import time
import random

# UDP destination
HOST = "127.0.0.1"
PORT = 30100

# Generator settings
INTERVAL = 1.0       # Seconds between packets
SIM_TIME_STEP = 1.0  # Increase sim_time by this amount

# Message types to randomize
MESSAGE_TYPES = [
    "mission_start",
    "mission_update",
    "telemetry",
    "mission_end",
]

# Initial values
sequence = 1
sim_time = 0.0

# UDP socket
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

print(f"DCS telemetry generator started")
print(f"Destination: {HOST}:{PORT}")
print("Press CTRL+C to stop.\n")

try:
    while True:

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

        # Convert dictionary to JSON
        packet = json.dumps(data).encode("utf-8")

        # Send UDP packet
        sock.sendto(packet, (HOST, PORT))

        # Print sent data
        print(
            f"SEQ={sequence:05d} | "
            f"SIM_TIME={sim_time:.1f} | "
            f"TYPE={message_type}"
        )

        # Increment values
        sequence += 1
        sim_time += SIM_TIME_STEP

        time.sleep(INTERVAL)

except KeyboardInterrupt:
    print("\nGenerator stopped.")

finally:
    sock.close()
