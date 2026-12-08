# ==============================================================================
# tactical_radar_kroki.nas - Modular Loader (deterministic order into "tactical_radar_kroki" namespace)
# Parts live in ~/.fgfs/Nasal_modules/tactical_radar_kroki/ (outside Nasal/ to prevent double-load)
# ==============================================================================
(func {
    var fgHome = getprop("/sim/fg-home") or "";
    if (size(fgHome) == 0) {
        print("tactical_radar_kroki: ERROR /sim/fg-home is empty, aborting load");
        return;
    }
    var modDir = fgHome ~ "/Nasal_modules/tactical_radar_kroki/";
    foreach (var f; [
        "00_autoland_kroki.nas",
        "10_ground_view.nas"
    ]) {
        if (!io.load_nasal(modDir ~ f, "tactical_radar_kroki")) {
            print("tactical_radar_kroki: ERROR failed to load " ~ f ~ ", aborting");
            break;
        }
    }
})();
