# ==============================================================================
# tactical_radar.nas - Modular Loader (deterministic order into "tactical_radar" namespace)
# Parts live in ~/.fgfs/Nasal_modules/tactical_radar/ (outside Nasal/ to prevent double-load)
# ==============================================================================
(func {
    var fgHome = getprop("/sim/fg-home") or "";
    if (size(fgHome) == 0) {
        print("tactical_radar: ERROR /sim/fg-home is empty, aborting load");
        return;
    }
    var modDir = fgHome ~ "/Nasal_modules/tactical_radar/";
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
