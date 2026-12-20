#!/usr/bin/env python3
"""Automated regression & invariant gate for FGFS-Nasal-Autoflight.

Checks XML validity, asset transparency separation, mouse/camera contracts,
3D HUD fade/anti-flash guards, tactical radar UX rules, and Property Rules /
FBW stability invariants defined in docs/INVARIANTS.md.
"""
from __future__ import annotations

import glob
import os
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
    # 1. XML syntax validity for all addon/system/model XML files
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

    # 2. Non-intrusive startup & no legacy msfs references
    addon_cfg = read("addon-config.xml")
    check("<mice>" not in addon_cfg, "addon-config.xml must NOT override <mice> at startup")
    check('<autopilot n="950">' in addon_cfg, "addon-config.xml must register <autopilot n=\"950\">")
    check('<autopilot n="100">' not in addon_cfg, "addon-config.xml must NOT collide with n=\"100\"")

    # 3. Property Rules inner loops invariants
    pr_xml = read("Systems/autoflight-inner-loops.xml")
    check("<u_min>" not in pr_xml and "<u_max>" not in pr_xml, "Use <min>/<max>, not <u_min>/<u_max>, in autoflight-inner-loops.xml")
    # Ensure aileron-out and elevator-out are gated by xml-roll-closed / xml-pitch-closed
    ail_out = re.search(r"<name>autoflight-inner-aileron-out</name>.*?</filter>", pr_xml, re.S)
    elv_out = re.search(r"<name>autoflight-inner-elevator-out</name>.*?</filter>", pr_xml, re.S)
    check(ail_out is not None and "xml-roll-closed" in ail_out.group(0), "autoflight-inner-aileron-out must require xml-roll-closed")
    check(elv_out is not None and "xml-pitch-closed" in elv_out.group(0), "autoflight-inner-elevator-out must require xml-pitch-closed")

    # 4. 3D HUD XML wall/wire alpha separation (prevents opaque wall flashes)
    tunnel_xml = read("Models/hud_tunnel.xml")
    check("tunnel-wall-alpha" in tunnel_xml and "tunnel-line-alpha" in tunnel_xml, "hud_tunnel.xml must separate tunnel-wall-alpha and tunnel-line-alpha")
    for i in range(4):
        apt_xml = read(f"Models/hud_apt_{i}.xml")
        rwy_xml = read(f"Models/hud_rwy_{i}.xml")
        check(f"apt[{i}]/wall-alpha" in apt_xml and f"apt[{i}]/wire-alpha" in apt_xml and f"apt[{i}]/label-alpha" in apt_xml,
              f"hud_apt_{i}.xml must separate wall-alpha, wire-alpha, and label-alpha")
        check(f"rwy[{i}]/wall-alpha" in rwy_xml and f"rwy[{i}]/wire-alpha" in rwy_xml,
              f"hud_rwy_{i}.xml must separate wall-alpha and wire-alpha")

    # 5. Mouse / camera / autopilot handoff invariants
    mouse_in = read("Nasal/addon_mouse/10_modes_input.nas")
    check("stockMouseBackup" in mouse_in and 'fgcommand("reinit"' in mouse_in and '"subsystem": "input"' in mouse_in,
          "10_modes_input.nas must preserve stockMouseBackup and reinit input subsystem")
    check(mouse_in.count("if (fromYoke and cfgGlanceReset.getBoolValue() and isCockpitView())") == 2,
          "10_modes_input.nas must scope RMB glance auto-center strictly to fromYoke (both listeners)")
    check("var onAutopilotReleased = func" in mouse_in, "10_modes_input.nas must define onAutopilotReleased()")

    route_pl = read("Nasal/autoland/40_route_planner.nas")
    check("addon_mouse.onAutopilotReleased()" in route_pl, "autoland.stop() must call addon_mouse.onAutopilotReleased()")
    check('setprop("/sim/autoflight/inner/active", 0)' in route_pl, "autoland.stop() must clear /sim/autoflight/inner/active")

    # 6. 3D HUD Nasal anti-flash, two-layer coloring & panel-independent tunnel updates
    apt_hud = read("Nasal/airport_hud.nas")
    check("var wasAct" in apt_hud and "maxWA" in apt_hud and "maxWi" in apt_hud,
          "airport_hud.nas must guard slot reuse against alpha flash (wasAct/maxWA/maxWi)")
    check("ENGAGED_PROP" in apt_hud and "ENGAGED_APT_PROP" in apt_hud and "ENGAGED_RWY_PROP" in apt_hud,
          "airport_hud.nas must read shared /sim/approach-assist/engaged* properties")

    app_hud = read("Nasal/approach_hud/20_canvas_hud.nas")
    check("var updateTunnelVisuals = func" in app_hud and "updateTunnelVisuals();" in app_hud,
          "20_canvas_hud.nas must run updateTunnelVisuals() before isPanelShown() early return")
    hud_step_idx = app_hud.index("var hudStep = func")
    hud_step_body = app_hud[hud_step_idx:hud_step_idx + 220]
    check(hud_step_body.index("updateTunnelVisuals();") < hud_step_body.index("if (!isPanelShown()"),
          "updateTunnelVisuals() must execute before isPanelShown() return in hudStep()")
    check("tunnel-wall-alpha" in app_hud and "tunnel-line-alpha" in app_hud,
          "20_canvas_hud.nas must drive tunnel-wall-alpha and tunnel-line-alpha separately")

    # 7. Tactical radar UX invariants
    rad_ev = read("Nasal/tactical_radar/10_events_window.nas")
    check("if (expanded) {" in rad_ev, "10_events_window.nas X button must collapse expanded view before closing")
    check(rad_ev.count('setManualTarget("");') >= 3, "Cancel Cruise / Cancel AL / Clear must call setManualTarget(\"\")")

    # 8. FBW / F-16 & c172p autoland stability invariants
    inner = read("Nasal/autoland/80_inner_loops.nas")
    check("!prof.fbw and phase != \"FLARE\"" in inner, "bankPitchFf must be disabled when prof.fbw is true")
    check("applyStickCurve(smoothAil" in inner and "applyStickCurve(smoothElev" in inner,
          "80_inner_loops.nas must smooth BEFORE applyStickCurve() for deadzone/FBW aircraft")

    appr = read("Nasal/autoland/70_phase_approach.nas")
    check("isFastJetXtrk" in appr and "0.0015" in appr, "70_phase_approach.nas must damp xtrackInt for fast jets")

    sysid = read("Nasal/autoland/25_aircraft_sysid.nas")
    check("!prof.fbw and math.abs(ail)" in sysid and "!prof.fbw and math.abs(elv)" in sysid,
          "25_aircraft_sysid.nas must skip rollAuth/pitchAuth updates for prof.fbw aircraft")

    if ERRORS:
        print(f"INVARIANTS FAILED ({len(ERRORS)} failures, {PASSED} passed):")
        for e in ERRORS:
            print(f"  [FAIL] {e}")
        return 1

    print(f"INVARIANTS OK ({PASSED} checks passed)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
