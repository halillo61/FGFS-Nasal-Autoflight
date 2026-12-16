# ==============================================================================
# autoland.nas - Modular Loader (deterministic order into "autoland" namespace)
# Parts live in ~/.fgfs/Nasal_modules/autoland/ (outside Nasal/ to prevent double-load)
# ==============================================================================
(func {
    var baseRoot = "";
    if (contains(globals, "addons") and contains(addons, "getAddon")) {
        var err = [];
        var a = call(addons.getAddon, ["org.flightgear.addons.nasal-autoflight"], nil, nil, err);
        if (size(err) == 0 and a != nil and size(a.basePath) > 0) baseRoot = a.basePath;
    }
    if (size(baseRoot) == 0) baseRoot = getprop("/sim/fg-home") or "";
    if (size(baseRoot) == 0) {
        print("autoland: ERROR neither addon.basePath nor /sim/fg-home is available, aborting load");
        return;
    }
    var modDir = baseRoot ~ "/Nasal_modules/autoland/";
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
