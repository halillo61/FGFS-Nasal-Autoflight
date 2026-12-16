# ==============================================================================
# msfs_mouse.nas - Modular Loader (deterministic order into "msfs_mouse" namespace)
# Parts live in ~/.fgfs/Nasal_modules/msfs_mouse/ (outside Nasal/ to prevent double-load)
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
        print("msfs_mouse: ERROR neither addon.basePath nor /sim/fg-home is available, aborting load");
        return;
    }
    var modDir = baseRoot ~ "/Nasal_modules/msfs_mouse/";
    foreach (var f; [
        "00_profile_physics.nas",
        "10_modes_input.nas"
    ]) {
        if (!io.load_nasal(modDir ~ f, "msfs_mouse")) {
            print("msfs_mouse: ERROR failed to load " ~ f ~ ", aborting");
            break;
        }
    }
})();
