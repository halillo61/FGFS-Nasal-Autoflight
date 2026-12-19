# ==============================================================================
# Kokpit Ici Akilli & Angajmanli Kesintisiz 3D Yaklasma Tuneli + HUD Paneli
# - Simulasyon baslarken (Mode 0) kapalidir; Mouse Yoke moduna (Mode 1) gecince
#   Aviyonik Yoke HUD gibi otomatik acilir. Alt + G ile manuel kapatilip acilir.
# - Yerdeyken veya seyir halindeyken 3D tunel GORUNMEZ; yalnizca havada bir
#   havaalanina ve belirli bir piste inis icin hizalanip angaje olununca acilir.
# - Cok pistli / paralel pistli havaalanlarinda hangi piste yonelindigini algilar.
# - Dis kameralarda (/sim/current-view/internal == 0) 3D tunel tamamen gizlenir.
# ==============================================================================

# --- Ayarlanabilir Parametreler ---
var MAX_SCAN_NM         = 80.0;   # Pusula icin taranacak maksimum menzil (NM)
var ENGAGE_MIN_NM       = 0.25;   # Pist esigi ustunde tunel temizlenir (NM)
var ENGAGE_DROP_MIN_NM  = 0.18;
var ENGAGE_MAX_NM       = 13.0;   # Inis angajmani maksimum mesafesi (NM)
var ENGAGE_DROP_MAX_NM  = 14.5;
var MIN_TUNNEL_AGL_FT   = 60.0;   # Yerdeyken / 60 ft altindayken tunel gorunmez
var DEPARTURE_HOLD_SEC  = 25.0;   # Kalkistan sonra tunel kilidi suresi (sn)
var ENGAGE_MAX_VS_FPM   = 350.0;  # Bu degerin ustunde tirmanirken yeni tunel acilmaz (ft/dk)
var DROP_MAX_VS_FPM     = 650.0;  # Pas gecme (go-around) tirmanisinda tunel kapanir (ft/dk)
var ENGAGE_MIN_GS_DEG   = 0.9;    # 1.2 NM oteden asiri alcak acida sahte angajmani onler
var DROP_MIN_GS_DEG     = 0.45;
var GLIDE_ANGLE_DEG     = 3.0;    # Ideal suzulus acisi (3 derece)
var TOUCHDOWN_OFFSET_M  = 274.0;  # Pist basindan dokunma noktasina mesafe (~900 ft)
var TUNNEL_ALT_OFFSET_M = 4.0;    # Suzulus hattinin tunel alt-orta tatli noktasina oturma payi
var SCAN_INTERVAL_SEC   = 1.2;    # Angajman ve pist tarama periyodu (sn)
var HUD_INTERVAL_SEC    = 0.10;   # HUD ve pusula guncelleme periyodu (10 Hz)

# 13 adet uc uca 1000m kesintisiz tunel parcasi (250m -> 13250m / ~7.2 NM)
var TUNNEL_SEG_CENTERS_M = [
    750, 1750, 2750, 3750, 4750, 5750, 6750,
    7750, 8750, 9750, 10750, 11750, 12750
];

var M_TO_FT   = 3.28084;
var M_TO_NM   = 1.0 / 1852.0;
var D2R       = math.pi / 180.0;
var TAN_GS    = math.sin(GLIDE_ANGLE_DEG * math.pi / 180.0) /
                math.cos(GLIDE_ANGLE_DEG * math.pi / 180.0);

var PANEL_W   = 316;
var PANEL_H   = 228;
var COMP_CX   = 268.0;
var COMP_CY   = 56.0;
var COMP_R    = 22.0;

var LOC_BAR_X = 68;
var LOC_BAR_W = 166;
var LOC_BAR_Y = 172;

var WIND_Y    = 205;
var WARN_W    = 240;
var WARN_H    = 36;
var CARRIER_GLIDE_DEG = 3.5;
var TAN_CARRIER_GS    = math.sin(CARRIER_GLIDE_DEG * math.pi / 180.0) /
                        math.cos(CARRIER_GLIDE_DEG * math.pi / 180.0);
var CARRIER_SEG_M     = [650, 1650, 2650, 3650, 4650, 5650];

var MANUAL_TARGET_PROP = "/sim/approach-assist/manual-target-apt";
var MANUAL_RWY_PROP    = "/sim/approach-assist/manual-target-rwy";
var CALLOUT_CFG_PROP   = "/sim/autoflight-mouse/callouts-enabled";
var CALLOUT_GATES_FT   = [500, 400, 300, 200, 100, 50, 30, 20, 10];

# --- Dahili Durum ---
var initialized       = 0;
var enabled           = 1;
var manualPin         = 0;     # Alt+G / Alt+P ile tum mod ve dis kameralarda sabitleme
var lastNonGlanceMode = 0;
var tunnelEngaged     = 0;
var engagedKey        = "";
var lockedIsCarrier   = 0;
var lockedTargetTag   = "";
var carrierLastBuild  = 0.0;
var wasOnGround       = 1;
var departureActive   = 0;
var liftoffTimeSec    = 0.0;
var approachSpeedCat  = "ga";
var engageMaxIasKt    = 115.0;
var dropMaxIasKt      = 132.0;
var isFixedGearAc     = 0;
var modelPath         = "";
var tunnelNodes       = [];
var tunnelBuiltFor    = "";

var lockedAptId    = nil;
var lockedAptName  = "";
var lockedRwyId    = nil;
var lockedRwyObj   = nil;
var lockedAptElevM = 0.0;
var lockedRwyHdg   = 0.0;
var lockedRwyLenM  = 0.0;
var lockedRwyElevM = 0.0;
var lockedThrCoord = nil;
var lockedTdCoord  = nil;

var hudWin         = nil;
var hudCanvas      = nil;
var hudRoot        = nil;
var txtHeader      = nil;
var txtSub         = nil;
var txtDist        = nil;
var txtElev        = nil;
var txtBrg         = nil;
var txtTurn        = nil;
var txtGsInfo      = nil;
var txtLocHint     = nil;
var txtPapiLbl     = nil;
var txtWindInfo    = nil;
var windArrow      = nil;
var papiLights     = [];
var locDiamond     = nil;
var homingArrow    = nil;

# Inis takimi uyarisi & Radar Altimetre Callout bandi
var warnWin        = nil;
var warnBg         = nil;
var warnTxt        = nil;
var warnShown      = 0;
var warnFlashPhase = 0.0;
var prevCalloutAgl = 9999.0;
var calloutText    = "";
var calloutTimer   = 0.0;

var scanTimer      = nil;
var hudTimer       = nil;

# --- Yardimci Fonksiyonlar ---

var normdeg180 = func(a) {
    while (a >= 180.0) a -= 360.0;
    while (a < -180.0) a += 360.0;
    return a;
};

var normdeg360 = func(a) {
    var m = math.mod(a, 360.0);
    return (m < 0.0) ? (m + 360.0) : m;
};

var isCockpitView = func {
    if (getprop("/sim/current-view/internal")) return 1;
    return (getprop("/sim/current-view/view-number") or -1) == 0;
};

var isYokeContext = func {
    var mode = getprop("/devices/status/mice/mouse[0]/mode") or 0;
    if (mode != 3) lastNonGlanceMode = mode;
    if (mode == 1) return 1;
    # Yoke modundan anlik sag-tik yan bakisa (Mode 3) gecince tunel/HUD kirpmasin
    if (mode == 3 and lastNonGlanceMode == 1) return 1;
    return 0;
};

var isOnGroundRaw = func {
    return (getprop("/gear/gear[0]/wow") or
            getprop("/gear/gear[1]/wow") or
            getprop("/gear/gear[2]/wow")) ? 1 : 0;
};

var isAirborne = func {
    if (isOnGroundRaw()) return 0;
    var agl = getprop("/position/altitude-agl-ft") or 0.0;
    return agl >= MIN_TUNNEL_AGL_FT;
};

var updateFlightPhase = func {
    var now = getprop("/sim/time/elapsed-sec") or 0.0;
    if (isOnGroundRaw()) {
        wasOnGround = 1;
        departureActive = 0;
        return 0;
    }
    if (wasOnGround) {
        wasOnGround = 0;
        departureActive = 1;
        liftoffTimeSec = now;
    }
    if (departureActive) {
        if ((now - liftoffTimeSec) >= DEPARTURE_HOLD_SEC) {
            departureActive = 0;
        }
    }
    return isAirborne() and !departureActive;
};

var containsAnyKey = func(str, list) {
    if (str == nil) return 0;
    var low = string.lc(str);
    foreach (var k; list) {
        if (find(k, low) >= 0) return 1;
    }
    return 0;
};

# Ucak tipine gore gercekci yaklasma hizi cercevesi (yuksek hizli alcak geciste tunel acilmaz)
var detectApproachSpeedLimits = func {
    var ac   = getprop("/sim/aircraft") or "";
    var desc = getprop("/sim/description") or "";
    var comb = ac ~ " " ~ desc;

    # 1) Helikopter
    var tagsNode = props.globals.getNode("/sim/tags");
    var isAirlinerTag = 0;
    var isFighterTag  = 0;
    if (tagsNode != nil) {
        foreach (var t; tagsNode.getChildren("tag")) {
            var tv = string.lc(t.getValue() or "");
            if (tv == "helicopter" or tv == "rotorcraft") {
                approachSpeedCat = "heli";
                engageMaxIasKt   = 95.0;
                dropMaxIasKt     = 112.0;
                return;
            }
            if (tv == "airliner" or tv == "transport") isAirlinerTag = 1;
            if (tv == "fighter") isFighterTag = 1;
        }
    }

    var isJetLike = (isFighterTag or isAirlinerTag or
                     props.globals.getNode("/engines/engine[0]/afterburner") != nil or
                     containsAnyKey(comb, ["ja37", "ajs37", "viggen", "mirage", "m2000", "f16", "f-16",
                                           "f15", "f-15", "f14", "f-14", "f35", "f-35", "su33", "mig",
                                           "hawk", "t-45", "t45", "jaguar", "ea-6b", "b-1b", "a-10",
                                           "sf260", "sf.260", "yak", "c172", "cessna"]));
    if (!isJetLike and
        (containsAnyKey(comb, ["uh60", "uh-60", "ch53", "ch-53", "bo105", "ec135",
                               "r44", "r22", "bell", "huey", "uh1", "uh-1", "ah1",
                               "as350", "alouette", "s76", "h145", "mi-8", "mi-24", "helicopter"]) or
         props.globals.getNode("/rotors/main/rpm") != nil)) {
        approachSpeedCat = "heli";
        engageMaxIasKt   = 95.0;
        dropMaxIasKt     = 112.0;
        return;
    }

    # 2) Egitim / Hafif Jet / Saldiri / Hizli Turboprop (ja37/ajs37'yi a37 ile, skyhawk/c172'yi hawk ile karistirma!)
    if (!containsAnyKey(comb, ["ja37", "ajs37", "viggen", "skyhawk", "c172", "cessna"]) and
        containsAnyKey(comb, ["a-10", "a10", "t-38", "t38", "t-45", "t45", "hawk",
                              "alphajet", "g91", "g-91", "a37", "a-37", "pc-9", "pc9",
                              "ia36", "stiletto"])) {
        approachSpeedCat = "light_jet";
        engageMaxIasKt   = 205.0;
        dropMaxIasKt     = 230.0;
        return;
    }

    # 3) Savas Jeti
    if (isFighterTag or
        containsAnyKey(comb, ["f16", "f-16", "f15", "f-15", "f14", "f-14", "f18", "f-18",
                              "f22", "f-22", "f35", "f-35", "f4", "f-4", "f-104", "f104",
                              "mig", "su-27", "su27", "su30", "su33", "su-33",
                              "typhoon", "eurofighter", "rafale", "viggen", "ja37", "ajs37",
                              "jas39", "mirage", "m2000", "jaguar", "vigilante", "ea-6b", "fighter"]) or
        props.globals.getNode("/engines/engine[0]/afterburner") != nil) {
        approachSpeedCat = "fighter";
        engageMaxIasKt   = 265.0;
        dropMaxIasKt     = 295.0;
        return;
    }

    # 4) Yolcu Ucagi / Agir Jet
    if (isAirlinerTag or
        containsAnyKey(comb, ["777", "737", "747", "757", "767", "787", "a320", "a319",
                              "a321", "a330", "a340", "a350", "a380", "md-11", "md11",
                              "b-1b", "b1b", "crj", "e190", "e170", "citation", "learjet"])) {
        approachSpeedCat = "heavy";
        engageMaxIasKt   = 245.0;
        dropMaxIasKt     = 270.0;
        return;
    }

    # 5) Genel Havacilik (Prop / Hafif Ucak)
    approachSpeedCat = "ga";
    engageMaxIasKt   = 115.0;
    dropMaxIasKt     = 132.0;

    # Ucak kendi flap hiz limitini tanimladiysa daha hizli GA ucaklara uyum sagla
    var vfe = getprop("/limits/max-flap-extension-speed/speed");
    if (vfe != nil and vfe > 110.0 and vfe <= 240.0) {
        engageMaxIasKt = math.max(engageMaxIasKt, vfe * 1.10);
        dropMaxIasKt   = engageMaxIasKt + 20.0;
    }
};

var getAirspeedKt = func {
    var ias = getprop("/velocities/airspeed-kt");
    if (ias != nil) return ias;
    return getprop("/velocities/groundspeed-kt") or 0.0;
};

var getVerticalSpeedFpm = func {
    return (getprop("/velocities/vertical-speed-fps") or 0.0) * 60.0;
};

var detectFixedGear = func {
    var ac   = getprop("/sim/aircraft") or "";
    var desc = getprop("/sim/description") or "";
    var comb = ac ~ " " ~ desc;

    var tagsNode = props.globals.getNode("/sim/tags");
    if (tagsNode != nil) {
        foreach (var t; tagsNode.getChildren("tag")) {
            var tv = string.lc(t.getValue() or "");
            if (tv == "fixed-gear") return 1;
            if (tv == "retractable-gear") return 0;
        }
    }
    if (containsAnyKey(comb, ["c172", "j3cub", "cub", "ercoupe", "dhc6", "superguepard",
                              "cap10", "uh60", "uh-60", "bo105", "ec135", "r44", "r22",
                              "bell", "huey", "helicopter"])) {
        return 1;
    }
    return 0;
};

var getPriorityTargetInfo = func {
    var manual = getprop(MANUAL_TARGET_PROP) or "";
    if (size(manual) >= 3) {
        return { id: string.uc(manual), tag: "TGT", strict: 1 };
    }
    var rmDest = getprop("/autopilot/route-manager/destination/airport") or "";
    if (size(rmDest) >= 3) {
        return { id: string.uc(rmDest), tag: "RTE", strict: 0 };
    }
    return nil;
};

var buildCarrierTunnel = func(tdCoord, deckHdg, deckElevM, key) {
    clearTunnel();
    if (tdCoord == nil or modelPath == "") return;

    var backCourse = deckHdg + 180.0;
    foreach (var distM; CARRIER_SEG_M) {
        var pos = geo.Coord.new().set_latlon(tdCoord.lat(), tdCoord.lon());
        pos.apply_course_distance(backCourse, distM);
        pos.set_alt(deckElevM + (distM * TAN_CARRIER_GS) + 2.5);

        var err = [];
        var node = call(geo.put_model, [modelPath, pos, deckHdg, -CARRIER_GLIDE_DEG, 0.0], nil, nil, err);
        if (size(err) == 0 and node != nil) {
            append(tunnelNodes, node);
        }
    }
    tunnelBuiltFor = key;
    carrierLastBuild = getprop("/sim/time/elapsed-sec") or 0.0;
};

var findEngagedCarrier = func(ac, acHdg, acAltFt, iasKt, vsFpm) {
    var aiNode = props.globals.getNode("/ai/models");
    if (aiNode == nil) return nil;

    var bestDist = 1e9;
    var bestRes  = nil;

    foreach (var c; aiNode.getChildren("carrier")) {
        if (c == nil) continue;
        var latN = c.getNode("position/latitude-deg");
        var lonN = c.getNode("position/longitude-deg");
        var hdgN = c.getNode("orientation/true-heading-deg");
        if (latN == nil or lonN == nil or hdgN == nil) continue;
        var lat = latN.getValue();
        var lon = lonN.getValue();
        var shipHdg = hdgN.getValue();
        if (lat == nil or lon == nil or shipHdg == nil) continue;

        var cname = (c.getNode("name") != nil and c.getNode("name").getValue() != nil)
                    ? string.uc(c.getNode("name").getValue()) : "CARRIER";
        var deckHdg = normdeg360(shipHdg - 9.0);
        var deckElevM = 20.0;
        var td = geo.Coord.new().set_latlon(lat, lon, deckElevM);
        var distM = ac.distance_to(td);
        var distNM = distM * M_TO_NM;

        var key = "CVN:" ~ cname;
        var isCur = (engagedKey == key);

        var maxIas = isCur ? dropMaxIasKt : engageMaxIasKt;
        if (iasKt > maxIas) continue;
        var maxVs = isCur ? DROP_MAX_VS_FPM : ENGAGE_MAX_VS_FPM;
        if (vsFpm > maxVs) continue;
        if (distNM < (isCur ? 0.10 : 0.16) or distNM > (isCur ? 9.0 : 8.0)) continue;

        var backCourse = deckHdg + 180.0;
        var radial = td.course_to(ac);
        var locErr = math.abs(normdeg180(radial - backCourse));
        if (locErr > (isCur ? 30.0 : 24.0)) continue;

        var hdgErr   = math.abs(normdeg180(acHdg - deckHdg));
        var aheadErr = math.abs(normdeg180(ac.course_to(td) - acHdg));
        if (hdgErr > (isCur ? 46.0 : 38.0) or aheadErr > (isCur ? 42.0 : 32.0)) continue;

        var relAltFt = acAltFt - (deckElevM * M_TO_FT);
        var idealFt  = distM * TAN_CARRIER_GS * M_TO_FT;
        if (relAltFt < 40.0 or relAltFt > math.min(5000.0, idealFt + 2200.0)) continue;

        if (distNM < bestDist) {
            bestDist = distNM;
            bestRes = {
                isCarrier: 1,
                id: "CVN",
                name: cname,
                rwyId: "DECK",
                hdg: deckHdg,
                elevM: deckElevM,
                lenM: 220.0,
                coord: td,
                key: key
            };
        }
    }
    return bestRes;
};

var truncText = func(s, maxLen) {
    if (s == nil) return "";
    if (size(s) <= maxLen) return s;
    return substr(s, 0, maxLen - 2) ~ "..";
};

var getAircraftHeading = func {
    var gs = getprop("/velocities/groundspeed-kt") or 0.0;
    if (gs > 15.0) {
        var trk = getprop("/orientation/track-deg");
        if (trk != nil) return trk;
    }
    return getprop("/orientation/heading-deg") or 0.0;
};

