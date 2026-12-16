# ==============================================================================
# approach_hud.nas - Modular Loader (deterministic order into "approach_hud" namespace)
# Parts live in ~/.fgfs/Nasal_modules/approach_hud/ (outside Nasal/ to prevent double-load)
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
        print("approach_hud: ERROR neither addon.basePath nor /sim/fg-home is available, aborting load");
        return;
    }
    var modDir = baseRoot ~ "/Nasal_modules/approach_hud/";
    foreach (var f; [
        "00_state_aircraft.nas",
        "10_target_tunnel.nas",
        "20_canvas_hud.nas"
    ]) {
        if (!io.load_nasal(modDir ~ f, "approach_hud")) {
            print("approach_hud: ERROR failed to load " ~ f ~ ", aborting");
            break;
        }
    }
})();
