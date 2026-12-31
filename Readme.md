"Minor EDIT 2"

[!WARNING]
EXPERIMENTAL SOFTWARE — USE AT YOUR OWN RISK
dcs_aar is currently in active, experimental development. By downloading, compiling, running, or modifying any part of this code, you acknowledge and agree that you are solely responsible for what you do with it and whatever happens as a result.
Whether this software causes a system crash, corrupts your files, triggers World War III, or causes your refrigerator to go ballistic, the author(s) assume zero responsibility and accept no liability whatsoever for any direct, indirect, incidental, or catastrophic damages.
This software is provided "AS IS", without warranties of any kind. See the LICENSE file for full legal terms and non-commercial restrictions.

======================================================

DCS Real-Time Telemetry and After-Action Review System

======================================================

1\. System design
-----------------

The system has three parts.

                             DCS DEDICATED SERVER
                        ┌──────────────────────────┐
                        │                          │
                        │     DCS Mission Lua      │
                        │                          │
                        │  - aircraft discovery    │
                        │  - position              │
                        │  - heading               │
                        │  - velocity              │
                        │  - player                │
                        │  - weapon events         │
                        │  - hitevents             │
                        │  - kill/death events     │
                        │  - takeoff/landing       │
                        │                          │
                        └────────────┬─────────────┘
                                     │
                                     │ UDP
                                     │ port 30100
                                     ▼
                        ┌──────────────────────────┐
                        │      Node.js Collector   │
                        │                          │
                        │  - receive UDP           │
                        │  - validate JSON         │
                        │  - identify mission      │
                        │  - map DCS unit IDs      │
                        │  - map weapon IDs        │
                        │  - batch SQL writes      │
                        │  - calculate packet loss │
                        └────────────┬─────────────┘
                                     │
                                     │ MySQL protocol
                                     ▼
                        ┌──────────────────────────┐
                        │        MariaDB           │
                        │                          │
                        │  missions                │
                        │  units                   │
                        │  players                 │
                        │  weapons                 │
                        │  weapon_events           │
                        │  unit_state              │
                        │  unit_state_history      │
                        └────────────┬─────────────┘
                                     │
                                     │ TCP 3306
                                     ▼
                        ┌──────────────────────────┐
                        │         Grafana          │
                        │                          │
                        │  live aircraft map       │
                        │  aircraft tracks         │
                        │  weapons                 │
                        │  hits                    │
                        │  kills                   │
                        │  player AAR              │
                        │  mission statistics      │
                        └──────────────────────────┘
    

Grafana has built-in MySQL support. It also supports MariaDB. The Geomap panel can use latitude and longitude data and can draw routes.

The DCS server only sends UDP packets.

The database and Grafana can run on another computer.

Example network:

    DCS SERVER
    192.168.10.10
    
            UDP 30100
                 │
                 ▼
    
    DATA SERVER
    192.168.10.20
    
    MariaDB :3306
    Node.js UDP :30100
    Grafana :3000
    

* * *