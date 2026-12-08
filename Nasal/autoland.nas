# ==============================================================================
# autoland.nas - Modular Loader (deterministic order into "autoland" namespace)
# Parts live in ~/.fgfs/Nasal_modules/autoland/ (outside Nasal/ to prevent double-load)
# ==============================================================================
(func {
    var fgHome = getprop("/sim/fg-home") or "";
    if (size(fgHome) == 0) {
        print("autoland: ERROR /sim/fg-home is empty, aborting load");
        return;
    }
    var modDir = fgHome ~ "/Nasal_modules/autoland/";
    foreach (var f; [
        "00_state.nas",
        "10_aircraft_systems.nas",
        "20_aircraft_profile.nas",
        "25_aircraft_sysid.nas",
        "30_adaptive_terrain_banner.nas",
        "40_route_planner.nas",
        "50_vnav_starts.nas",
        "60_phase_toga.nas",
        "65_phase_cruise_hold.nas",
        "70_phase_approach.nas",
        "80_inner_loops.nas",
        "90_controller.nas"
    ]) {
        if (!io.load_nasal(modDir ~ f, "autoland")) {
            print("autoland: ERROR failed to load " ~ f ~ ", aborting");
            break;
        }
    }
})();
