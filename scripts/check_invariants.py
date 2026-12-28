#!/usr/bin/env python3
"""Automated regression & invariant gate for FGFS-Nasal-Autoflight.

Verifies machine-checkable rules across ALL subsystems documented in
docs/INVARIANTS.md (addon config, mouse/camera, approach engagement & tunnel,
3D airport/runway HUD, radar/kroki, autotaxi, autoland/terrain/VNAV/TO-GA,
and Property Rules / FBW inner loops).
"""
from __future__ import annotations

import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ERRORS: list[str] = []
PASSED = 0


def check(cond: bool, msg: str) -> None:
    global PASSED
    if cond:
        PASSED += 1
    else:
        ERRORS.append(msg)


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def main() -> int:
    # 1. XML validity (all addon/system/model XML)
    xml_files = sorted(
        list(ROOT.glob("*.xml"))
        + list((ROOT / "Systems").glob("*.xml"))
        + list((ROOT / "Models").glob("*.xml"))
    )
    for xf in xml_files:
        try:
            ET.parse(xf)
            check(True, "")
        except ET.ParseError as exc:
            check(False, f"XML parse error in {xf.relative_to(ROOT)}: {exc}")

    # 2. AddOn non-intrusive config & load order
    addon_cfg = read("addon-config.xml")
    check("<mice>" not in addon_cfg, "addon-config.xml must NOT override <mice>")
    check('<autopilot n="950">' in addon_cfg, 'addon-config.xml must register <autopilot n="950">')
    check('<autopilot n="100">' not in addon_cfg, 'addon-config.xml must NOT collide with n="100"')

    addon_main = read("addon-main.nas")
    check('"/sim/autoflight-mouse/enabled"' in addon_main, "addon-main.nas must default mouse enabled prop")
    check(addon_main.index("addon_mouse") < addon_main.index("yoke_hud"), "addon_mouse must load before yoke_hud")

    # 3. Property Rules inner loops
    pr_xml = read("Systems/autoflight-inner-loops.xml")
    check("<u_min>" not in pr_xml and "<u_max>" not in pr_xml, "No <u_min>/<u_max> in autoflight-inner-loops.xml")
    ail_out = re.search(r"<name>autoflight-inner-aileron-out</name>.*?</filter>", pr_xml, re.S)
    elv_out = re.search(r"<name>autoflight-inner-elevator-out</name>.*?</filter>", pr_xml, re.S)
    check(ail_out is not None and "xml-roll-closed" in ail_out.group(0), "aileron-out must require xml-roll-closed")
    check(elv_out is not None and "xml-pitch-closed" in elv_out.group(0), "elevator-out must require xml-pitch-closed")

    # 4. 3D HUD wall/wire alpha separation
    tunnel_xml = read("Models/hud_tunnel.xml")
    check("tunnel-wall-alpha" in tunnel_xml and "tunnel-line-alpha" in tunnel_xml, "hud_tunnel.xml must split wall/line alpha")
    for i in range(4):
        apt_xml = read(f"Models/hud_apt_{i}.xml")
        rwy_xml = read(f"Models/hud_rwy_{i}.xml")
        check(all(k in apt_xml for k in (f"apt[{i}]/wall-alpha", f"apt[{i}]/wire-alpha", f"apt[{i}]/label-alpha")),
              f"hud_apt_{i}.xml must split wall/wire/label alpha")
        check(f"rwy[{i}]/wall-alpha" in rwy_xml and f"rwy[{i}]/wire-alpha" in rwy_xml,
              f"hud_rwy_{i}.xml must split wall/wire alpha")

    # 5. Mouse, camera, STOVL & autopilot release
    mouse_phys = read("Nasal/addon_mouse/00_profile_physics.nas")
    check("auto-hover-cmd" in mouse_phys and "stovl-blend" in mouse_phys, "STOVL/Auto-Hover guard missing in addon_mouse")
    check("YOKE_PICKUP_RADIUS" in mouse_phys, "Anti-snap pickup guard missing in addon_mouse")

    mouse_in = read("Nasal/addon_mouse/10_modes_input.nas")
    check("stockMouseBackup" in mouse_in and 'fgcommand("reinit"' in mouse_in and '"subsystem": "input"' in mouse_in,
          "10_modes_input.nas must preserve stockMouseBackup and reinit input")
    check(mouse_in.count("if (fromYoke and cfgGlanceReset.getBoolValue() and isCockpitView())") == 2,
          "RMB glance auto-center must stay scoped to fromYoke in both listeners")
    check("var onAutopilotReleased = func" in mouse_in, "onAutopilotReleased() missing in 10_modes_input.nas")

    check("var isRelativeLook = func" in mouse_in and mouse_in.count("if (isRelativeLook())") == 2,
          "RMB look from Mode 0 must be relative (mode property never becomes 3 in spring-loaded look)")
    check(mouse_in.count("cancelViewReset(") >= 3, "Glance reset must be cancelled by new looks / view changes")
    check(mouse_in.count('fgcommand("reinit"') == 1 and mouse_in.count("scheduleInputReinit();") == 2,
          "Input reinit must go through the deferred scheduleInputReinit()")
    check("io.read_properties(xmlPath)" in mouse_in and "io.read_properties(xmlPath, tmp)" not in mouse_in,
          "applyCustomMouseModes() must not pass detached props.Node to io.read_properties()")
    check("var isMouseActive = func" in mouse_in and mouse_in.count("if (!isMouseActive()) return;") >= 3,
          "Mouse listeners must be gated by isMouseActive() (enabled + customMouseApplied)")

    # 5b. Standby must hide panels (listener + visibility gate), not just stop timers
    for rel in ("flight_assist.nas", "yoke_hud.nas", "airport_hud.nas", "approach_hud/20_canvas_hud.nas",
                "tactical_radar/20_draw_api.nas", "autoland/90_controller.nas", "autotaxi/40_controller_api.nas",
                "addon_mouse/10_modes_input.nas"):
        check('setlistener("/sim/autoflight/enabled"' in read(f"Nasal/{rel}"), f"Standby listener missing in {rel}")
    for rel, gate in (("flight_assist.nas", "shouldShowCruiseStrip"), ("yoke_hud.nas", "shouldShowHud"),
                      ("airport_hud.nas", "isEnabled"), ("approach_hud/20_canvas_hud.nas", "isPanelShown"),
                      ("tactical_radar/00_state_navdb.nas", "shouldShowRadar")):
        body = read(f"Nasal/{rel}").split(f"var {gate} = func", 1)[-1][:120]
        check("isStandby()" in body, f"{gate}() must be gated by isStandby() in {rel}")

    # 6. Approach HUD engagement thresholds & tunnel
    app_state = read("Nasal/approach_hud/00_state_aircraft.nas")
    for const in ("ENGAGE_MIN_NM", "ENGAGE_DROP_MIN_NM", "ENGAGE_MAX_NM", "ENGAGE_DROP_MAX_NM",
                  "MIN_TUNNEL_AGL_FT", "DEPARTURE_HOLD_SEC", "CARRIER_GLIDE_DEG", "TOUCHDOWN_OFFSET_M"):
        check(const in app_state, f"Missing engagement constant {const} in approach_hud/00_state_aircraft.nas")

    app_tun = read("Nasal/approach_hud/10_target_tunnel.nas")
    check("findEngagedRunway" in app_tun and "findEngagedCarrier" in app_tun, "Missing land/carrier engagement functions")
    check('lockedTargetTag = "AUTO"' in app_tun, "Missing Autoland bypass engagement marker")

    app_hud = read("Nasal/approach_hud/20_canvas_hud.nas")
    hud_step_idx = app_hud.index("var hudStep = func")
    hud_step_body = app_hud[hud_step_idx:hud_step_idx + 220]
    check(hud_step_body.index("updateTunnelVisuals();") < hud_step_body.index("if (!isPanelShown()"),
          "updateTunnelVisuals() must run before isPanelShown() return")
    check("tunnel-wall-alpha" in app_hud and "tunnel-line-alpha" in app_hud, "Tunnel wall/line alpha props missing in 20_canvas_hud.nas")
    check("inFlare" in app_hud, "Flare tunnel-color suppression missing in 20_canvas_hud.nas")

    # 7. Airport 3D HUD & anti-flash
    apt_hud = read("Nasal/airport_hud.nas")
    for const in ("APT_MIN_SHOW_NM", "APT_FADE_START_NM", "RWY_MIN_SHOW_NM", "RWY_FADE_START_NM",
                  "TAKEOFF_SHOW_AGL_FT", "LANDING_HIDE_AGL_FT", "ENGAGED_PROP", "ENGAGED_APT_PROP", "ENGAGED_RWY_PROP"):
        check(const in apt_hud, f"Missing {const} in airport_hud.nas")
    check("var wasAct" in apt_hud and "maxWA" in apt_hud and "maxWi" in apt_hud, "Slot reuse anti-flash guard missing in airport_hud.nas")
    check("onGlideslope" in apt_hud and "gsFadeK" in apt_hud, "Glideslope airport-perimeter fade missing in airport_hud.nas")
    check("APT_PRIO_LBL_HIDE_NM" in apt_hud and "prioLblAlpha" in apt_hud, "Priority airport 4 NM label gate missing in airport_hud.nas")
    check("createDistLabelOverlay" not in apt_hud and "apt-dist-label" not in apt_hud,
          "2D Canvas distance label overlay must stay removed")
    check("1.00, 0.58, 0.12" in apt_hud and "0.75, 0.42, 0.12" in apt_hud, "Amber secondary color contrast missing in airport_hud.nas")
    check("rwyMatchesId" in apt_hud, "Reciprocal runway matching missing in airport_hud.nas")

    # 8. Yoke HUD, Flight Assist & Alt+P
    yoke = read("Nasal/yoke_hud.nas")
    check("txtMouseBadge" in yoke and "AUTOPILOT" in yoke, "Yoke HUD live badge or AUTOPILOT state missing")
    check("isMouseActive" in yoke, "yoke_hud.nas must gate pickup reticle on addon_mouse.isMouseActive()")
    fa = read("Nasal/flight_assist.nas")
    check("firstPanelOpenDone" not in fa, "Alt+P must not auto-enable AddOn mouse")
    check("var stripEnabled" in fa and "setprop(CRUISE_CFG_PROP, on ? 1 : 0)" not in fa,
          "flight_assist setPanelMaster(0) must not overwrite archived CRUISE_CFG_PROP")

    # 9. Tactical radar & kroki
    rad_ev = read("Nasal/tactical_radar/10_events_window.nas")
    check('.setText("X")' not in rad_ev, "Radar panel X close button must stay removed")
    check(rad_ev.count('setManualTarget("");') >= 3, "Cancel Cruise / Cancel AL / Clear must call setManualTarget(\"\")")
    check("Otomatik yer/park krokisi acilisi kaldirildi" in rad_ev, "Auto ground-map popup must stay disabled")

    # 10. Autotaxi invariants
    tx_state = read("Nasal/autotaxi/00_state_surface.nas")
    check("HARD_MAT_KEYS" in tx_state and "isParkingOccupied" in tx_state, "Surface/occupancy guards missing in autotaxi")
    tx_ctrl = read("Nasal/autotaxi/40_controller_api.nas")
    check("primerThrottleWindow" in tx_ctrl and "offPavementSec" in tx_ctrl, "Primer/off-pavement guards missing in autotaxi")
    check("applyNwsAndSteering" in tx_ctrl, "NWS/steering helper missing in autotaxi")

    # 11. Autoland: terrain, deep valley, Dijkstra, VNAV, primer, FBW/F-16, speed-up
    sys_nas = read("Nasal/autoland/10_aircraft_systems.nas")
    check("primerThrottleWindow" in sys_nas and "triggerUniversalAutostart" in sys_nas, "Primer/autostart helpers missing")

    terr = read("Nasal/autoland/30_adaptive_terrain_banner.nas")
    check("scanTerrainAhead" in terr and "terminalMode" in terr and "clearHoldSec" in terr, "Terrain scanner invariants missing")

    route_pl = read("Nasal/autoland/40_route_planner.nas")
    check("ringsNm" in route_pl and "stepRouteJob" in route_pl and "isMountainApproach" in route_pl, "30NM Dijkstra/mtnMode missing")
    check("addon_mouse.onAutopilotReleased()" in route_pl, "autoland.stop() must call addon_mouse.onAutopilotReleased()")
    check('setprop("/sim/autoflight/inner/active", 0)' in route_pl, "autoland.stop() must clear inner/active")

    vnav = read("Nasal/autoland/50_vnav_starts.nas")
    check("planVnavCruise" in vnav and "terrainFloorAlt" in vnav, "VNAV terrain floor planning missing")

    ctrl = read("Nasal/autoland/90_controller.nas")
    check("ctrlTimer.simulatedTime = 1" in ctrl, "ctrlTimer must use simulatedTime = 1")
    check("approachRouteUnloaded" in ctrl, "Unloaded tile rebuild trigger missing in 90_controller.nas")
    check("HIGH SINK RATE" in ctrl and "OFF CENTERLINE" in ctrl, "Go-Around safety triggers missing in 90_controller.nas")

    inner = read("Nasal/autoland/80_inner_loops.nas")
    check('!prof.fbw and phase != "FLARE"' in inner, "bankPitchFf must be skipped for prof.fbw")
    check("applyStickCurve(smoothAil" in inner and "applyStickCurve(smoothElev" in inner,
          "80_inner_loops.nas must smooth BEFORE applyStickCurve() for FBW/deadzone aircraft")

    appr = read("Nasal/autoland/70_phase_approach.nas")
    check("isFastJetXtrk" in appr and "0.0015" in appr, "Fast-jet xtrackInt damping missing")
    check("var velLead" in appr and "var fEffOff" in appr, "APPROACH/FLARE lateral velocity lead damping missing")
    check("flareVsBase" in appr and "flareVsMin" in appr, "Taxonomy-based flare VS wiring missing in 70_phase_approach.nas")

    sysid = read("Nasal/autoland/25_aircraft_sysid.nas")
    check("call(io.read_properties, [path]" in sysid and "[path, tmp]" not in sysid,
          "sysidLoad() must not pass detached props.Node to io.read_properties()")
    check("!prof.fbw and math.abs(ail)" in sysid and "!prof.fbw and math.abs(elv)" in sysid,
          "FBW SysID roll/pitch guard missing")
    check("speed-up" in sysid, "speed-up guard missing in sysidObserve()")

    if ERRORS:
        print(f"INVARIANTS FAILED ({len(ERRORS)} failures, {PASSED} passed):")
        for e in ERRORS:
            print(f"  [FAIL] {e}")
        return 1

    print(f"INVARIANTS OK ({PASSED} checks passed)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
