# ==============================================================================
# addon-main.nas - Official FlightGear --addon Entry Point
# Loads FGFS Nasal Autoflight & Avionics Suite from addon.basePath into
# deterministic global namespaces without touching ~/.fgfs/Nasal.
# ==============================================================================

var _loadModuleList = func(baseDir, ns, files) {
    if (contains(globals, ns) and ishash(globals[ns]) and size(globals[ns]) > 0) {
        print("nasal-autoflight addon: namespace '" ~ ns ~ "' already loaded (skipping duplicate)");
        return 1;
    }
    foreach (var f; files) {
        var path = baseDir ~ "/" ~ f;
        if (!io.load_nasal(path, ns)) {
            print("nasal-autoflight addon: ERROR failed to load " ~ path);
            return 0;
        }
    }
    return 1;
};

var _loadSingle = func(baseDir, file, ns) {
    return _loadModuleList(baseDir, ns, [file]);
};

var main = func(addon) {
    var root = addon.basePath;
    var nasalDir = root ~ "/Nasal";
    var modRoot  = root ~ "/Nasal";
    # Non-intrusive defaults: addon UI/hotkeys available, custom mouse OFF until toggled
    if (getprop("/sim/autoflight/enabled") == nil) setprop("/sim/autoflight/enabled", 1);
    if (getprop("/sim/autoflight-mouse/enabled") == nil) setprop("/sim/autoflight-mouse/enabled", 0);

    globals["nasal_autoflight_base_path"] = root;
    print("nasal-autoflight addon: loading from " ~ root);

    # 1. Load addon_mouse first so yoke_hud / mouse_settings / flight_assist see its symbols immediately
    _loadModuleList(modRoot ~ "/addon_mouse", "addon_mouse", [
        "00_profile_physics.nas",
        "10_modes_input.nas"
    ]);

    # 2. Core standalone modules
    _loadSingle(nasalDir, "mouse_settings.nas", "mouse_settings");
    _loadSingle(nasalDir, "yoke_hud.nas",      "yoke_hud");
    _loadSingle(nasalDir, "airport_hud.nas",   "airport_hud");
    _loadSingle(nasalDir, "flight_assist.nas", "flight_assist");

    # 3. Remaining multi-part modular suites (deterministic load order)

    _loadModuleList(modRoot ~ "/approach_hud", "approach_hud", [
        "00_state_aircraft.nas",
        "10_target_tunnel.nas",
        "20_canvas_hud.nas"
    ]);

    _loadModuleList(modRoot ~ "/autotaxi", "autotaxi", [
        "00_state_surface.nas",
        "10_ground_data.nas",
        "20_grid_scanner.nas",
        "25_chart_raster.nas",
        "30_dijkstra_route.nas",
        "40_controller_api.nas"
    ]);

    _loadModuleList(modRoot ~ "/autoland", "autoland", [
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
    ]);

    _loadModuleList(modRoot ~ "/tactical_radar_kroki", "tactical_radar_kroki", [
        "00_autoland_kroki.nas",
        "10_ground_view.nas"
    ]);

    _loadModuleList(modRoot ~ "/tactical_radar", "tactical_radar", [
        "00_state_navdb.nas",
        "10_events_window.nas",
        "15_expanded_search.nas",
        "20_draw_api.nas"
    ]);

    print("nasal-autoflight addon: all modules loaded.");
};
