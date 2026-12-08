# FGFS Nasal Autoflight Suite

Modular FlightGear Nasal autoflight, ground navigation, and cockpit HUD suite.

## Included Modules
- **Autoland (`autoland`)**: Full approach, flare, touchdown, rollout, and aircraft system identification (`25_aircraft_sysid.nas`).
- **Autotaxi (`autotaxi`)**: Ground taxi routing with geodinfo pavement centering, grass-strip blocking, runway-to-taxiway bridging, and sparse-airport pavement scanner.
- **Approach & Airport HUD (`approach_hud`, `airport_hud`)**: In-sim approach guidance and airport overlays.
- **Tactical Radar & Kroki (`tactical_radar`, `tactical_radar_kroki`)**: Airborne/ground tactical radar and airport layout view.
- **Flight Assist & Controls (`flight_assist`, `msfs_mouse`, `msfs_settings`, `yoke_hud`)**: Flight assistance, MSFS-style mouse/camera controls, and AeroSlate Pastel yoke HUD.

## Installation
Copy both `Nasal/` and `Nasal_modules/` into your FlightGear home directory (`$FG_HOME`, typically `~/.fgfs/` on Linux):

```bash
cp -r Nasal Nasal_modules ~/.fgfs/
```

Restart FlightGear. The deterministic loaders in `Nasal/` automatically load their corresponding modules from `Nasal_modules/`.
