# ==============================================================================
# autotaxi.nas - Modular Loader (deterministic order into "autotaxi" namespace)
# Parts live in ~/.fgfs/Nasal_modules/autotaxi/ (outside Nasal/ to prevent double-load)
# ==============================================================================
(func {
    var fgHome = getprop("/sim/fg-home") or "";
    if (size(fgHome) == 0) {
        print("autotaxi: ERROR /sim/fg-home is empty, aborting load");
        return;
    }
    var modDir = fgHome ~ "/Nasal_modules/autotaxi/";
    foreach (var f; [
        "00_state_surface.nas",
        "10_ground_data.nas",
        "20_grid_scanner.nas",
        "30_dijkstra_route.nas",
        "40_controller_api.nas"
    ]) {
        if (!io.load_nasal(modDir ~ f, "autotaxi")) {
            print("autotaxi: ERROR failed to load " ~ f ~ ", aborting");
            break;
        }
    }
})();
