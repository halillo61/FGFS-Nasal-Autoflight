# FGFS Nasal Autoflight Suite

A modular **FlightGear** Nasal autoflight, ground navigation, and cockpit avionics suite that works across aircraft without modifying aircraft files.

## What Does It Do?

| Module | Files | Description |
| :--- | :--- | :--- |
| **Autoland** | `Nasal/autoland.nas`, `Nasal_modules/autoland/` | End-to-end automated takeoff/TOGA, cruise/hold, VNAV descent, ILS/visual approach, flare, touchdown, and rollout — with adaptive terrain awareness and automatic aircraft system identification (`25_aircraft_sysid.nas`). |
| **Autotaxi** | `Nasal/autotaxi.nas`, `Nasal_modules/autotaxi/` | Automated ground taxiing with Dijkstra routing, `geodinfo` real-pavement centerline tracking, grass-strip blocking, runway-to-taxiway bridging, and a sparse-airport pavement scanner with disk cache. |
| **Tactical Radar & Kroki** | `Nasal/tactical_radar.nas`, `Nasal/tactical_radar_kroki.nas`, `Nasal_modules/tactical_radar*` | Interactive airborne/ground tactical radar with navdb search, autoland kroki preview, and in-place ground view switch for Autotaxi. |
| **Approach & Airport HUD** | `Nasal/approach_hud.nas`, `Nasal/airport_hud.nas`, `Nasal_modules/approach_hud/` | 3D target approach tunnel, Canvas approach HUD, and airport boundary overlays. |
| **Flight Assist ("Butter Meter")** | `Nasal/flight_assist.nas` | Touchdown landing quality analysis card (vertical speed in fpm, G-force, touchdown speed) + minimalist top cruise strip. |
| **MSFS Mouse Yoke & Settings** | `Nasal/msfs_mouse.nas`, `Nasal/msfs_settings.nas`, `Nasal/yoke_hud.nas`, `Nasal_modules/msfs_mouse/` | Smooth MSFS-style mouse yoke physics, AeroSlate Pastel Yoke HUD, and a unified in-sim settings panel. |

---

## Quick Auto-Install (Recommended)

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
1. Download `FGFS-Nasal-Autoflight-v1.0.zip` from [Releases](https://github.com/halillo61/FGFS-Nasal-Autoflight/releases).
2. Extract both `Nasal/` and `Nasal_modules/` into your FlightGear home directory (`~/.fgfs/` on Linux/macOS, `%APPDATA%\flightgear.org\` on Windows).
3. Restart FlightGear.

---

## How to Use in FlightGear

Once installed, FlightGear automatically loads the deterministic loaders in `Nasal/` on startup.

### Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **`Alt + J`** | Open **MSFS Mouse Yoke & Suite Settings** panel (also under *View → MSFS Mouse Yoke Settings...*) |
| **`Alt + L`** | Toggle **Autoland** panel / controller |
| **`Alt + M`** | Toggle **Tactical Radar** (includes ground view & Autotaxi controls) |
| **`Alt + G`** | Toggle **Approach Tunnel & HUD** |
| **`Alt + H`** | Toggle **Yoke HUD & Airport Boundaries** (active in Mouse Yoke mode) |
| **`Alt + K`** | Toggle **Minimalist Top Cruise Strip** |
| **`Alt + P`** | Master toggle for **all avionics panels** at once |

---

## Uninstall

On Linux/macOS:

```bash
./install.sh --uninstall
```

Or simply remove the installed files from `~/.fgfs/Nasal/` and `~/.fgfs/Nasal_modules/`.

## Architecture
- `Nasal/*.nas` — Lightweight, deterministic IIFE loaders that verify `$FG_HOME` and load modules in strict numeric order (`00_` → `90_`).
- `Nasal_modules/<module>/*.nas` — Modular implementation files separated by responsibility.

## License
GNU General Public License v2.0 or later (`GPL-2.0-or-later`) — compatible with FlightGear and FGAddon. See [LICENSE](LICENSE) for details.
