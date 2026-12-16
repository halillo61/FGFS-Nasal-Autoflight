# FGFS Nasal Autoflight & Avionics Suite

A modular, aircraft-agnostic **FlightGear** Nasal avionics, flight-assistance, and autoflight suite designed to run across aircraft without modifying aircraft files.

![Full Cockpit Overview](Previews/01_cockpit_full_suite_overview.jpg)

---

## Why This Suite?

Every aircraft in FlightGear uses a different cockpit layout, HUD style, and autopilot logic. Learning a completely different autopilot workflow for every jet or GA aircraft creates friction — and flying manually on low-end graphics settings can make runway depth and distance perception difficult.

**FGFS Nasal Autoflight & Avionics Suite** solves both problems with a clean, low-clutter, unified interface:

- **Not Only Automation — Built for Manual Flying Too:** During manual flights, the suite automatically locks onto your engaged/approaching airport and displays a live glideslope (PAPI lights, centerline deviation, 3D approach tunnel, and 3D runway perimeter outline) without cluttering the cockpit.
- **Enhanced Depth & Distance Perception on Low Graphics:** Crisp world-space 3D runway bounds, approach tunnels, and floating ICAO distance labels make spatial orientation effortless even on modest hardware with low scenery/graphics settings.
- **Standardized, Transparent Pilot Telemetry:** Unifies flight telemetry across aircraft with completely different native HUDs — showing you *exactly* how much throttle, trim, roll, pitch, and yaw you (or the autopilot) are applying at every moment, alongside where you are in the world and every nearby airport, runway, and parking stand around you.
- **One Consistent Workflow Across Diverse Aircraft:** Overcoming the complexity of aircraft-specific autopilots, every verified aircraft below can execute **Takeoff (TO/GA), Cruise/Hold/VNAV, Approach/Autoland/Flare/Rollout, and Ground Autotaxi** with the exact same interface and controls.
- **100% Modular & Individually Toggleable:** Every single overlay, warning, and assist function can be evaluated, enabled, disabled, or tuned independently from the in-sim **`Alt + J`** Settings menu — or hidden/restored all at once with **`Alt + P`** (including the live Autoland/Auto-Cruise status banner).

---

## Verified & Tested Aircraft

Tested end-to-end across GA piston trainers, jet trainers, classic swept-wing fighters, delta interceptors, and 5th-gen jets (plus automatic runtime system identification via `25_aircraft_sysid.nas` for other aircraft):

- **Cessna 172P** (`c172p`)
- **F-16 Fighting Falcon** (`f16` — Block 30 / Block 52)
- **F-15C Eagle** (`F-15` / `f15c`)
- **F-14B Tomcat** (`f-14b`)
- **F-35B Lightning II** (`F-35B` & `F-35B-Pro`)
- **A-10 Thunderbolt II** (`A-10`)
- **Mirage 2000-5** (`Mirage-2000` / `m2000-5`)
- **Saab JA 37 Viggen** (`JA37` / `ja37-viggen`)
- **BAE Systems Hawk T1** (`HawkT1`)
- **Mikoyan-Gurevich MiG-15bis** (`MiG-15`)
- **Mikoyan-Gurevich MiG-21bis** (`MiG-21bis`)

---

## Modules Overview

| Module | Files | Description |
| :--- | :--- | :--- |
| **Autoland & Auto-Cruise** | `Nasal/autoland.nas`, `Nasal_modules/autoland/` | End-to-end automated TO/GA takeoff, cruise/hold, VNAV descent, adaptive terrain clearance, ILS/visual approach, flare, touchdown, and rollout — with automatic aircraft system identification (`25_aircraft_sysid.nas`). |
| **Autotaxi & Ground Map** | `Nasal/autotaxi.nas`, `Nasal_modules/autotaxi/` | Interactive zoom/pan airport ground chart with Dijkstra pavement routing, `geodinfo` centerline tracking, grass-strip blocking, one-click `VACATE RWY`, and parking stand selection. |
| **Tactical Radar & Kroki** | `Nasal/tactical_radar.nas`, `Nasal/tactical_radar_kroki.nas`, `Nasal_modules/tactical_radar*` | Compact & expanded airborne/ground tactical radar with ICAO navdb search, route preview, and in-place ground view switching. |
| **Approach & 3D Airport HUD** | `Nasal/approach_hud.nas`, `Nasal/airport_hud.nas`, `Nasal_modules/approach_hud/` | Automatic glideslope & PAPI HUD, 3D target approach tunnel, 3D runway/airport perimeter overlays, and floating ICAO distance labels. |
| **Flight Assist ("Butter Meter")** | `Nasal/flight_assist.nas` | Touchdown landing quality analysis card (vertical speed in fpm, peak G-force, touchdown IAS, centerline offset), gear/altitude callouts, minimalist top cruise strip, and `Alt+P` master panel toggle. |
| **MSFS Mouse Yoke & Camera Engine** | `msfs-mice.xml`, `Nasal/msfs_mouse.nas`, `Nasal/msfs_settings.nas`, `Nasal/yoke_hud.nas`, `Nasal_modules/msfs_mouse/` | Unconstrained full-screen mouse yoke with anti-snap pickup guard, screen-edge stabilized camera, auto-centering cockpit glance, TrackIR-style head lean, Force Trim, and unified `Alt+J` settings panel. |

---

## MSFS-Style Mouse Yoke & Camera Engine (`msfs-mice.xml`)

Mouse-flying in FlightGear is completely overhauled via a non-destructive user config (`msfs-mice.xml` — survives FlightGear updates without touching `/usr/share/flightgear/data/mice.xml`):

- **Unconstrained Full-Screen Yoke Range:** Removes the default mouse-box constraint so your yoke spans the entire screen for dramatically finer pitch and roll resolution.
- **Anti-Snap Yoke Pickup Guard:** After looking around in camera mode or unlocking throttle/yoke hold, the aircraft holds its exact attitude until your cursor smoothly aligns with ("picks up") the previous stick position — zero sudden snaps or roll jerks.
- **Screen-Edge Stabilized Camera (No Overspin):** Mode 2 and Right-Click Mode 3 map camera look smoothly to screen bounds (`±150°` heading, `±70°` pitch with deadzone & edge margin), preventing unwanted 360° camera overspin and jitter.
- **Auto-Center Cockpit View & TrackIR-Style Lean:** Releasing right-click in the cockpit smoothly auto-centers your view (`0.18s`), paired with TrackIR-style lateral head lean and cockpit-isolated G-force/touchdown head motion.
- **FPS-Independent Hydraulic Smoothing (~60 Hz) & Auto Profiles:** Real-`dt` hydraulic input filter, cubic sensitivity curve, speed-sensitive ground rudder for taxi/takeoff, and automatic GA / Fighter Jet / Helicopter presets.
- **Smart Middle-Click, Scroll Wheel & Force Trim:**
  - **Middle-click (tap):** Lock yoke + toggle Throttle mode | **Hold & drag:** Live throttle | **`Ctrl + Middle`:** Reset zoom | **`Shift + Middle` or `Alt + T`:** Force Trim (transfers stick pitch to elevator trim; `Ctrl + Alt + T` resets trim).
  - **Scroll wheel:** Elevator trim in normal flight, precision throttle in throttle mode (`±2%`, `Alt` = `±0.5%`, `Shift` = `±5%`), and `Ctrl + Wheel` for smooth Zoom In/Out.

---

## Visual Walkthrough & Screenshots

### 1. Standardized Cockpit HUD Components & Unified Settings

Each overlay stays clean and unobtrusive at the edges of the screen, and every feature can be toggled individually via **`Alt + J`**:

| Tactical Radar (`Alt+M`) | Approach & Glideslope HUD (`Alt+G`) |
| :---: | :---: |
| ![Tactical Radar Panel](Previews/02_tactical_radar_panel.png) | ![Approach HUD Panel](Previews/03_approach_hud_panel.png) |
| *Nearby airports, range zoom, `VNAV`, `MAP`, `PARK/GND`, `TO/GA`, `AUTOLAND`* | *Auto-locked runway, distance/ETA, bearing arrow, live PAPI, centerline & wind* |

| Control Input Monitor (`Alt+H`) | Unified Settings Menu (`Alt+J`) |
| :---: | :---: |
| ![Yoke Control Monitor](Previews/04_yoke_control_monitor.png) | ![Settings Panel](Previews/06_settings_panel_alt_j.png) |
| *Exact real-time `THR`, `TRM`, stick deflection, rudder & `R/P/Y %`* | *Auto/GA/Fighter/Heli profiles, smoothing curves & per-module toggles* |

**Minimalist Top Cruise Telemetry Strip (`Alt+K`):**

![Minimalist Top Cruise Strip](Previews/05_top_cruise_strip.png)

---

### 2. Full Flight Flow: TO/GA Takeoff → 3D Spatial Awareness → Approach → Flare → Touchdown

- **Automated TO/GA Takeoff Roll** — Live `TO/GA [TAKEOFF ROLL]` status banner with real-time autopilot stick & throttle feedback (`THR 96%`, `P -38%`):
  ![TO/GA Takeoff Roll](Previews/07_toga_automated_takeoff_roll.jpg)

- **3D Airport Boundaries & Floating ICAO Labels** — Instant world orientation (`KHHR 2NM`, `[KLGB] 14NM`) and depth cues even on low graphics settings:
  ![3D Airport Bounds](Previews/08_autoland_base_3d_airport_bounds.jpg)

- **Enroute 3D Runway Overlays & Tactical Radar Routing** — Passing over `KCPM 3NM` with 3D runway frame and radar descent waypoint altitudes (`1796ft` → `1197ft`):
  ![Enroute 3D Runway Overlays](Previews/09_enroute_3d_runway_overlays_radar.jpg)

- **Final Approach Glideslope & 3D Approach Tunnel** — Centered on `2.9° ON GS` (`2 White / 2 Red PAPI`, `CTR`) with 3D runway framing ahead:
  ![Final Approach 3D Tunnel](Previews/10_final_approach_glideslope_3d_tunnel.jpg)

- **Seamless External Camera Support** — Full telemetry, PAPI/glideslope, and radar stay crisp in chase/external views (`3.0° ON GS`, gear down):
  ![External View Final Approach](Previews/11_external_view_autoland_final_approach.jpg)

- **Short Final Runway Perimeter Highlight** — Precision depth alignment over the threshold (`0.07 NM`, `-1m` centerline offset, `GS -3ft`):
  ![Short Final Runway Highlight](Previews/12_short_final_3d_runway_highlight_flare.jpg)

- **Autoland Flare & Radar Altitude Callout** — Smooth flare (`19ft AGL`, `VS -389`) with `RADAR ALT: 30 FT` callout badge:
  ![Autoland Flare & Callout](Previews/13_autoland_flare_radar_alt_callout.jpg)

- **Touchdown Rollout & Landing Quality Analysis ("Butter Meter")** — Automatic rollout centerline tracking (`XTRK +3m`) and instant touchdown scoring (`VS: -367 fpm | G: 1.49 G | IAS: 143 kt | CENTERLINE: 2.4m R`):
  ![Touchdown Rollout & Landing Analysis](Previews/14_touchdown_rollout_landing_analysis.jpg)

---

### 3. Expanded Radar, Interactive Airport Ground Map & Autotaxi

| Expanded Tactical Radar (`ICAO` Search & Actions) | Expanded Ground Map (`VACATE RWY` & Parking Stands) | Active Autotaxi (Dijkstra Pavement Route) |
| :---: | :---: | :---: |
| ![Expanded Tactical Radar](Previews/16_tactical_radar_expanded_icao_mode.png) | ![Expanded Ground Map](Previews/15_ground_map_expanded_autotaxi_stands.png) | ![Autotaxi Live Route](Previews/17_autotaxi_live_dijkstra_routing.png) |
| *`RDR 10NM`, `ICAO` lookup, `TO/GA`, `CRZ`, `LAND`, `CLR`* | *Zoom/pan airport layout, clickable runway ends & stands* | *Live cyan/yellow Dijkstra route to `West_Parking` (`970m`)* |

---

### 4. MSFS Mouse Yoke: Glance View & Anti-Snap Yoke Pickup Guard

- **Manual Flight Glance View & Auto-Engaged Glideslope** — Right-click TrackIR-style lateral glance looking at `KHHR 3NM` with 3D runway bounds while maintaining manual flight attitude (`P +11%`, `THR 100%`):
  ![Manual Flight Glance View](Previews/18_manual_flight_glance_view_3d_airport_bounds.jpg)

- **Anti-Snap Yoke Pickup Guard (`CENTER CURSOR`)** — After releasing camera look, the aircraft holds its exact pitch/roll attitude while the amber target reticle guides your cursor back to the active stick position — zero sudden snaps:
  ![Anti-Snap Yoke Pickup Guard](Previews/19_anti_snap_yoke_pickup_guard_center_cursor.jpg)

---

## Installation (Official FlightGear Add-on — Recommended)

Zero file copying into `$FG_HOME`, zero `--config` flags, and instant enable/disable from the FlightGear Launcher.

### Option 1: FlightGear Launcher GUI
1. Clone or download this repository anywhere on your disk (e.g. `~/fgfs-workspace/Addons/FGFS-Nasal-Autoflight`):
   ```bash
   git clone https://github.com/halillo61/FGFS-Nasal-Autoflight.git
   ```
2. Open **FlightGear Launcher → Add-ons → Add-on Module folders** and click **Add (+)**.
3. Select the `FGFS-Nasal-Autoflight` folder. It will appear automatically as **FGFS Nasal Autoflight & Avionics Suite** with its checkbox enabled:

   ![FlightGear Launcher Add-on Setup](Previews/20_addon_launcher_setup.png)

4. Click **Fly!** — all hotkeys (`Alt+P`, `Alt+M`, `Alt+L`, `Alt+G`, `Alt+H`, `Alt+K`, `Alt+J`, `Alt+T`), `Tab` MSFS Mouse Yoke cycling, and the top **`Autoflight`** menu load automatically:

   | Top `Autoflight` Menubar | In-Flight Suite Loaded via `--addon` |
   | :---: | :---: |
   | ![Autoflight Menubar](Previews/21_addon_autoflight_menu.png) | ![In-Flight Add-on Suite](Previews/22_addon_inflight_f16_suite.jpg) |

### Option 2: Command Line (`--addon`)
```bash
fgfs --addon=/path/to/FGFS-Nasal-Autoflight
```

---

## Legacy `$FG_HOME` Install (Optional Fallback)

### Linux / macOS (One-Line Install)
Automatically backs up your existing `~/.fgfs/Nasal` files and installs everything into `$FG_HOME` (`~/.fgfs`):

```bash
curl -sSL https://raw.githubusercontent.com/halillo61/FGFS-Nasal-Autoflight/main/install.sh | bash
```

Or if you already cloned the repository:

```bash
git clone https://github.com/halillo61/FGFS-Nasal-Autoflight.git
cd FGFS-Nasal-Autoflight
./install.sh
```

### Windows (PowerShell)
Installs into `%APPDATA%\flightgear.org` (or `$env:FG_HOME` if set) with automatic backup:

```powershell
irm https://raw.githubusercontent.com/halillo61/FGFS-Nasal-Autoflight/main/install.ps1 | iex
```

### Manual Installation
1. Clone the repository or download a release archive from [Releases](https://github.com/halillo61/FGFS-Nasal-Autoflight/releases).
2. Copy both `Nasal/` and `Nasal_modules/` into your FlightGear home directory (`~/.fgfs/` on Linux/macOS, `%APPDATA%\flightgear.org\` on Windows).
3. Restart FlightGear.

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **`Alt + J`** | Open **MSFS Mouse Yoke & Suite Settings** panel (also under *View → MSFS Mouse Yoke Settings...*) |
| **`Alt + L`** | Toggle **Autoland** panel / controller |
| **`Alt + M`** | Toggle **Tactical Radar** (includes ground view & Autotaxi controls) |
| **`Alt + G`** | Toggle **Approach Tunnel & HUD** |
| **`Alt + H`** | Toggle **Control Monitor / Yoke HUD & Airport Boundaries** |
| **`Alt + K`** | Toggle **Minimalist Top Cruise Strip** |
| **`Alt + P`** | Master toggle for **all avionics panels & active status banner** at once |

---

## Uninstall

On Linux/macOS:

```bash
./install.sh --uninstall
```

Or remove the installed files from `~/.fgfs/Nasal/` and `~/.fgfs/Nasal_modules/`.

---

## Architecture
- `Nasal/*.nas` — Lightweight, deterministic IIFE loaders that verify `$FG_HOME` and load modules in strict numeric order (`00_` → `90_`).
- `Nasal_modules/<module>/*.nas` — Modular implementation files separated by responsibility.

## License
GNU General Public License v2.0 or later (`GPL-2.0-or-later`) — compatible with FlightGear and FGAddon. See [LICENSE](LICENSE) for details.

---

Enjoy your flights and happy landings!
