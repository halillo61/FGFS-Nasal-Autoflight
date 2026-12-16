# ==============================================================================
# autotaxi.nas - Modular Loader (deterministic order into "autotaxi" namespace)
# Parts live in ~/.fgfs/Nasal_modules/autotaxi/ (outside Nasal/ to prevent double-load)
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
        print("autotaxi: ERROR neither addon.basePath nor /sim/fg-home is available, aborting load");
        return;
    }
    var modDir = baseRoot ~ "/Nasal_modules/autotaxi/";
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
