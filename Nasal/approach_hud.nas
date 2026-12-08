# ==============================================================================
# approach_hud.nas - Modular Loader (deterministic order into "approach_hud" namespace)
# Parts live in ~/.fgfs/Nasal_modules/approach_hud/ (outside Nasal/ to prevent double-load)
# ==============================================================================
(func {
    var fgHome = getprop("/sim/fg-home") or "";
    if (size(fgHome) == 0) {
        print("approach_hud: ERROR /sim/fg-home is empty, aborting load");
        return;
    }
    var modDir = fgHome ~ "/Nasal_modules/approach_hud/";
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
