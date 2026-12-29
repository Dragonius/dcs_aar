DCS Real-Time Telemetry and After-Action Review System

======================================================

Experimental software -> use at your own risk"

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