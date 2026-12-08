# ==============================================================================
# msfs_mouse.nas - Modular Loader (deterministic order into "msfs_mouse" namespace)
# Parts live in ~/.fgfs/Nasal_modules/msfs_mouse/ (outside Nasal/ to prevent double-load)
# ==============================================================================
(func {
    var fgHome = getprop("/sim/fg-home") or "";
    if (size(fgHome) == 0) {
        print("msfs_mouse: ERROR /sim/fg-home is empty, aborting load");
        return;
    }
    var modDir = fgHome ~ "/Nasal_modules/msfs_mouse/";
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
