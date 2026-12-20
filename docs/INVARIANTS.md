# FGFS-Nasal-Autoflight — Invariants & Regression Contract

This document defines **what** the suite does, **how** it does it, and the **non-negotiable rules** verified by `scripts/check_invariants.py` before every sync/commit.

---

## 1. Non-Intrusive AddOn & Standby Architecture (`wlbragg`)
- **Stock mouse untouched at startup:** `addon-config.xml` must NOT contain `<mice>` overrides. Custom mouse modes live exclusively in `Systems/addon-mouse-modes.xml`.
- **No legacy `msfs` references:** All identifiers, paths, and property roots use `addon_mouse`, `mouse_settings`, and `/sim/autoflight-mouse`.
- **Master Standby (`AddOn Active / Standby`):** Disabling `/sim/autoflight/enabled` hides panels, stops timers/head-motion, and restores stock mouse modes (`Mouse (Default)`).
- **`Alt+P` first-open rule:** Only the first `Alt+P` open enables `Mouse (AddOn)`; subsequent toggles only show/hide UI panels.
- **Toast style:** `showSuiteToast` uses `"overlay"` (when `canvas.Window._CLASS` exists) with `capture-events: 0` — never a framed `"dialog"`.
- **Live Yoke HUD badge:** `txtMouseBadge` displays `Mouse (Default)` / `Mouse (AddOn)` / `AddOn: Standby` independent of `state != lastState` caching.

## 2. AddOn Mouse Yoke, Camera & Input Safety (`Nasal/addon_mouse/`)
- **Preserve stock `button[0]` and `button[2]`:** `applyCustomMouseModes()` MUST copy from `stockMouseBackup` first and overwrite only child nodes defined in `Systems/addon-mouse-modes.xml`.
- **Input subsystem reload:** Both `applyCustomMouseModes()` and `restoreStockMouseModes()` MUST call `fgcommand("reinit", props.Node.new({"subsystem": "input"}))` so C++ reloads bindings immediately.
- **Scoped RMB glance auto-center (`863e2aa`):** Auto-centering on right-click release (`resetCockpitViewSmooth()`) MUST run **only** when `fromYoke` is true (Mode 1 Yoke mode). In Mode 0 (pointer/click mode), the camera stays where the user placed it.
- **Head-lean / head-motion defaults:** Disabled by default unless enabled in settings; never conflicts with aircraft built-in `pilot_view_limiter`.
- **STOVL / Auto-Hover safety (`59bb3cf`):** Rudder auto-center and yoke-lock rudder zeroing are disabled during active STOVL/Auto-Hover.
- **Autopilot release handoff:** `autoland.stop()` MUST unconditionally call `addon_mouse.onAutopilotReleased()` (clearing `yokeLocked` and `yokePickup`) even on the ground so `Tab` immediately restores yoke control.

## 3. 3D HUD Visuals, Two-Layer Coloring & Fade (`Models/hud_*.xml`, `Nasal/airport_hud.nas`, `Nasal/approach_hud/`)
- **Asset transparency separation:** Because FlightGear `<alpha-prop>` overrides base `.ac` `trans` values, ALL semi-transparent walls and wires MUST have separate properties:
  - `Models/hud_tunnel.xml`: `/sim/approach-assist/tunnel-wall-alpha` & `tunnel-line-alpha`
  - `Models/hud_apt_0..3.xml`: `/sim/airport-hud/apt[i]/wall-alpha`, `wire-alpha`, `label-alpha`
  - `Models/hud_rwy_0..3.xml`: `/sim/airport-hud/rwy[i]/wall-alpha` & `wire-alpha`
- **No opaque walls:** `tunnel-wall-alpha` capped at `<= 0.10`, `apt` `wall-alpha` capped at `<= 0.12`, `rwy` `wall-alpha` capped at `<= 0.15`.
- **Two-layer color semantics:**
  - **Layer 1 (Airport/Runway = "Where am I going?"):** Active airport = bright green (`0.20, 1.00, 0.50`) + label visible; inactive airports = dim pale blue (`0.10, 0.24, 0.42`, `wall=0.02`, `wire=0.24`) + label faded to `0.0`. On the active airport, target runway = bright green; non-target runways = very dim pale blue (`wall=0.015`, `wire=0.20`).
  - **Layer 2 (Glideslope tunnel = "Am I on path?"):** Green (on path), Amber/Orange (near limit), Red (large deviation), suppressed to green during `FLARE`/`ROLLOUT` or close aligned final (`distNM < 0.25 and absLoc < 3.0`).
- **Panel-independent tunnel updates:** `updateTunnelVisuals()` runs unconditionally inside `hudStep()` before any `isPanelShown()` early return.
- **Shared engaged bridge:** `approach_hud` publishes `/sim/approach-assist/engaged`, `engaged-apt`, `engaged-rwy` for `airport_hud` consumption (including reciprocal runway matching).
- **Slot reuse & anti-flash guard (`0→1`):** When an airport/runway slot transitions from `active == 0` to `active == 1`, alpha snaps immediately (`rwyK = 1.0`) instead of lerping from stale values; hidden runway slots snap alpha to `0.0`; active runway alphas are hard-capped to `rwyFade * maxAlpha`.
- **Fade order:** Airport frame (`3.0 → 1.5 NM`) → Runway frame (`0.90 → 0.15 NM`) → Tunnel (`0.60 → 0.08 NM` / `250 → 35 ft AGL`).

## 4. Tactical Radar & Kroki UX (`Nasal/tactical_radar/`)
- **`Cancel AL` / `Cancel Cruise` clears target:** Clicking cancel calls `autoland.stop(...)` AND `setManualTarget("")` so nearby airports immediately return to normal in one click.
- **Expanded `X` shrinks instead of closing:** When `expanded == 1` (`MAP`, `KROKI`, or `PARK/TAXI`), clicking the top-right `X` collapses back to compact mode instead of hiding the radar window.
- **No auto ground-map popup (`7184029`):** Ground/parking map opens manually via button, never pops up unprompted on landing.
- **Banner linked to `Alt+P` (`4857dc1`):** Autoland/Auto-Cruise status banner respects the `Alt+P` master toggle.

## 5. Property Rules Inner Loops & FBW / F-16 Stability (`Systems/autoflight-inner-loops.xml`, `Nasal/autoland/`)
- **No slot collision:** `<autopilot n="950">` in `addon-config.xml` (never `n="100"` which collides with `c172p`).
- **Valid FG 2024.1 filter tags:** No `<u_min>` / `<u_max>` tags in `Systems/autoflight-inner-loops.xml` (use `<min>` / `<max>`).
- **Safety gate:** All XML filters require `/sim/autoflight/enabled`, `/sim/autoflight/inner/active`, and `/sim/autoflight/inner/xml-enabled`.
- **Deadzone / FBW lag guard:** `autoflight-inner-aileron-out` requires `xml-roll-closed` and `autoflight-inner-elevator-out` requires `xml-pitch-closed`. Deadzone/FBW aircraft (e.g., F-16) smooth **before** `applyStickCurve()` in Nasal and write directly to `/controls/flight/*`, avoiding 100–145 ms deadzone-smearing phase lag.
- **FBW `bankPitchFf` guard:** `bankPitchFf` is skipped when `prof.fbw` is true (FLCS already holds 1G flight path in turns).
- **Fast-jet `xtrackInt` damping:** Aircraft with `prof.vApp >= 100.0` use conservative `xtrackInt` (`0.0015`, `±1.8°`, `40m/6°`) to prevent S-turns on final.
- **FBW SysID guard:** `sysidObserve()` skips `rollAuth`/`pitchAuth` updates when `prof.fbw` is true (`qScale` corrupts rate-demand FLCS gains).
- **Primer & engine-start guard (`c172p`):** `primerThrottleWindow()` keeps throttle inside `[0.12, 0.45]` while `use-primer == 1` and oil temp `<= 75°F`; `TOGA_START` waits until engine is running and primer window clears.
- **Speed-up (`> 1.5x`) safety:** `ctrlTimer.simulatedTime = 1`, SysID/adaptive learning paused when `speed-up > 1.5` or `simDt > 0.12`, bank limits clamped in `BASE`/`TURNIN`/`CRUISE`.
- **Rollout / stop cleanup:** `ROLLOUT`, `TOGA_START`, and `stop()` explicitly set `/sim/autoflight/inner/active`, `xml-roll-closed`, and `xml-pitch-closed` to `0`.

## 6. Deferred / Planned (Not Yet Implemented)
- **Paket B (scheduled 2026-12-23):** Unified aircraft taxonomy (`piston/turboprop/jet`, engine count, gear type, class-specific flare VS) and `togaMenuTriggered` double-toggle + multi-engine autostart fixes.
