# ==============================================================================
# tactical_radar.nas - Modular Loader (deterministic order into "tactical_radar" namespace)
# Parts live in ~/.fgfs/Nasal_modules/tactical_radar/ (outside Nasal/ to prevent double-load)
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
        print("tactical_radar: ERROR neither addon.basePath nor /sim/fg-home is available, aborting load");
        return;
    }
    var modDir = baseRoot ~ "/Nasal_modules/tactical_radar/";
    foreach (var f; [
        "00_state_navdb.nas",
        "10_events_window.nas",
        "15_expanded_search.nas",
        "20_draw_api.nas"
    ]) {
        if (!io.load_nasal(modDir ~ f, "tactical_radar")) {
            print("tactical_radar: ERROR failed to load " ~ f ~ ", aborting");
            break;
        }
    }
})();
