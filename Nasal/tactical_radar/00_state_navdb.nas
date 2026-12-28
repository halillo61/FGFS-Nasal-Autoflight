# ==============================================================================
# Birlesik Kokpit Taktik Radari - Cekirdek & Normal Radar Modulu (Alt+M)
# - Normal (Sag Alt), Buyutulmus ([MAP]) ve Yer/Park Krokisi ([PARK/YER])
# - Buyuk mod fonksiyonlari: tactical_radar_expanded.nas
# - Pist secim & Yer/Park krokisi: tactical_radar_kroki.nas
# ==============================================================================

# --- Radar Boyutlari ---
var WIN_W         = 316;
var WIN_H         = 346;
var CX            = 158.0;
var CY            = 170.0;
var RADAR_R       = 114.0;
var EXP_SCALE     = 1.85;
var RANGES_NM     = [10.0, 20.0, 40.0, 80.0, 120.0, 180.0, 300.0, 500.0, 800.0];

var DRAW_DT       = 0.20;
var DATA_DT       = 3.0;

var M_TO_NM       = 1.0 / 1852.0;
var D2R           = math.pi / 180.0;
var TARGET_PROP   = "/sim/approach-assist/manual-target-apt";
var RWY_TGT_PROP  = "/sim/approach-assist/manual-target-rwy";
var AL_ACT_PROP   = "/sim/autoland/active";
var AL_PHASE_PROP = "/sim/autoland/phase";
var VNAV_PROP     = "/sim/autoland/vnav-enabled";
var SEARCH_PROP   = "/sim/autoflight-mouse/radar-map/search-icao";

# --- Genel Durum ---
var initialized            = 0;
var enabled                = 1;
var manualPin              = 0;
var lastNonGlanceMode      = 0;
var isOpen                 = 0;
var expanded               = 0;
var krokiMode              = 0;
var groundMode             = 0;
var userDismissedGroundMap = 0;
var gndWasAirborne         = 0;
var rangeIdx               = 1;      # Varsayilan: 20 NM

# --- Radar Bilesenleri ---
var radarWin          = nil;
var radarCanvas       = nil;
var radarRoot         = nil;
var radarStatic       = nil;
var dynGroup          = nil;
var kStaticCompact    = nil;
var kDynCompact       = nil;
var topZoomGrp        = nil;
var topBackGrp        = nil;
var topGroundGrp      = nil;
var parkBtnGrp        = nil;
var txtRange          = nil;
var txtTarget         = nil;
var btnMapTxt         = nil;
var btnGndSizeTxt     = nil;
var btnVnavBox        = nil;
var btnVnavTxt        = nil;
var btnTogaBox        = nil;
var btnTogaTxt        = nil;
var btnCruiseBox      = nil;
var btnCruiseTxt      = nil;
var btnAutoBox        = nil;
var btnAutoTxt        = nil;
var btnCancelBox      = nil;
var btnCancelTxt      = nil;

var cachedApts        = [];
var cachedVors        = [];
var plottedApts       = [];     # [id, x, y, distNM]
var lastDataTime      = -100.0;
var lastRmDest        = "";
var radarTimer        = nil;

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

var isPavedSurface = func(s) {
    if (s == nil) return 1;
    if (s == 1 or s == 2) return 1;
    if (s >= 20 and s <= 38) return 1;
    if (s >= 50 and s <= 57) return 1;
    return 0;
};

var surfTag = func(s) {
    if (s == 1 or (s >= 20 and s <= 38)) return "ASP";
    if (s == 2 or (s >= 50 and s <= 57)) return "CON";
    if (s == 3) return "GRASS";
    if (s == 4 or s == 5) return "DIRT";
    return "SFC";
};

var safeField = func(obj, fn, defVal) {
    var err = [];
    var res = call(fn, [obj], nil, nil, err);
    if (size(err) > 0 or res == nil) return defVal;
    return res;
};

var isOnGround = func {
    return (getprop("/gear/gear[0]/wow") or
            getprop("/gear/gear[1]/wow") or
            getprop("/gear/gear[2]/wow")) ? 1 : 0;
};

var isYokeContext = func {
    var mode = getprop("/devices/status/mice/mouse[0]/mode") or 0;
    if (mode != 3) lastNonGlanceMode = mode;
    if (mode == 1) return 1;
    if (mode == 3 and lastNonGlanceMode == 1) return 1;
    return 0;
};

var isAutolandActive = func {
    return getprop(AL_ACT_PROP) ? 1 : 0;
};

var isAutotaxiActive = func {
    return getprop("/sim/autotaxi/active") ? 1 : 0;
};

var isStandby = func {
    var v = getprop("/sim/autoflight/enabled");
    return (v != nil and !v) ? 1 : 0;
};

var shouldShowRadar = func {
    if (isStandby()) return 0;
    return (enabled and (isYokeContext() or isAutolandActive() or isAutotaxiActive() or manualPin)) or krokiMode or groundMode or expanded;
};

var updateRadarVisibility = func {
    var want = shouldShowRadar();
    if (want) {
        if (!isOpen) {
            isOpen = 1;
            refreshNavData(1);
            if (radarWin != nil) radarWin.show();
        }
    } else {
        if (isOpen) {
            isOpen = 0;
            if (radarWin != nil) radarWin.hide();
        }
    }
};

var getHeading = func {
    var gs = getprop("/velocities/groundspeed-kt") or 0.0;
    if (gs > 15.0) {
        var trk = getprop("/orientation/track-deg");
        if (trk != nil) return trk;
    }
    return getprop("/orientation/heading-deg") or 0.0;
};

var getUniqueRunways = func(apt) {
    var out = [];
    if (apt == nil) return out;
    var err = [];
    var raw = call(func { return apt.runwaysWithoutReciprocals(); }, [], nil, nil, err);
    if (size(err) == 0 and raw != nil and typeof(raw) == "vector") {
        foreach (var rw; raw) {
            if (rw == nil or rw.id == nil or size(rw.id) == 0 or rw.id[0] == `H`) continue;
            if (rw.lat == nil or rw.lon == nil) continue;
            append(out, rw);
        }
        return out;
    }
    if (apt.runways == nil) return out;
    var centers = [];
    foreach (var rId; keys(apt.runways)) {
        if (rId == nil or size(rId) == 0 or rId[0] == `H`) continue;
        var rw = apt.runways[rId];
        if (rw == nil or rw.lat == nil or rw.lon == nil) continue;
        var mid = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        mid.apply_course_distance(rw.heading or 0.0, (rw.length or 1000.0) * 0.5);
        var dup = 0;
        foreach (var c; centers) {
            if (mid.distance_to(c) < 120.0) { dup = 1; break; }
        }
        if (!dup) {
            append(centers, mid);
            append(out, rw);
        }
    }
    return out;
};

var inspectRunwaysOf = func(aptObj) {
    var bestLen   = 0.0;
    var bestHdg   = 0.0;
    var bestSurf  = 1;
    var pavedLen  = 0.0;
    var pavedHdg  = 0.0;
    var pavedSurf = 1;
    var hasRwy    = 0;

    if (aptObj == nil) return nil;

    var errR = [];
    var rwyList = call(func(a) { return a.runwaysWithoutReciprocals(); }, [aptObj], nil, nil, errR);
    if (size(errR) == 0 and rwyList != nil and typeof(rwyList) == "vector") {
        foreach (var rw; rwyList) {
            if (rw == nil) continue;
            var rLen = safeField(rw, func(r) { return r.length; }, nil);
            if (rLen == nil or rLen <= 10.0) continue;
            hasRwy = 1;
            var rHdg = safeField(rw, func(r) { return r.heading; }, 0.0);
            var rSrf = safeField(rw, func(r) { return r.surface; }, 1);
            var isP  = isPavedSurface(rSrf);
            if (rLen > bestLen) { bestLen = rLen; bestHdg = rHdg; bestSurf = rSrf; }
            if (isP and rLen > pavedLen) { pavedLen = rLen; pavedHdg = rHdg; pavedSurf = rSrf; }
        }
    }

    if (!hasRwy) {
        var rHash = safeField(aptObj, func(a) { return a.runways; }, nil);
        if (rHash != nil and typeof(rHash) == "hash") {
            foreach (var rId; keys(rHash)) {
                if (rId == nil or size(rId) == 0 or rId[0] == `H`) continue;
                var rw = rHash[rId];
                if (rw == nil) continue;
                var rLen = safeField(rw, func(r) { return r.length; }, nil);
                if (rLen == nil or rLen <= 10.0) continue;
                hasRwy = 1;
                var rHdg = safeField(rw, func(r) { return r.heading; }, 0.0);
                var rSrf = safeField(rw, func(r) { return r.surface; }, 1);
                var isP  = isPavedSurface(rSrf);
                if (rLen > bestLen) { bestLen = rLen; bestHdg = rHdg; bestSurf = rSrf; }
                if (isP and rLen > pavedLen) { pavedLen = rLen; pavedHdg = rHdg; pavedSurf = rSrf; }
            }
        }
    }

    if (!hasRwy) return nil;
    return [bestLen, bestHdg, bestSurf, pavedLen, pavedHdg, pavedSurf];
};

var projectToRadar = func(ac, acHdg, coord, rangeNM) {
    var dNM = ac.distance_to(coord) * M_TO_NM;
    var brg = (dNM > 0.01) ? ac.course_to(coord) : acHdg;
    var rel = normdeg180(brg - acHdg) * D2R;
    var rPx = (dNM / rangeNM) * RADAR_R;
    return [CX + (math.sin(rel) * rPx), CY - (math.cos(rel) * rPx), dNM, rel];
};

var mapEventXY = func(e) {
    return [e.clientX, e.clientY];
};

# --- NavDB Sorgulama ---

var syncRouteManagerDest = func {
    var rmDest = string.uc(getprop("/autopilot/route-manager/destination/airport") or "");
    if (size(rmDest) >= 3 and rmDest != lastRmDest) {
        lastRmDest = rmDest;
        if (!isAutolandActive()) {
            setprop(TARGET_PROP, rmDest);
            setprop(RWY_TGT_PROP, "");
        }
    }
};

var rwyMetaCache = {};

var refreshNavData = func(force = 0) {
    var now = getprop("/sim/time/elapsed-sec") or 0.0;
    var rng = RANGES_NM[rangeIdx];
    var effDt = (rng >= 250.0) ? 12.0 : DATA_DT;
    if (!force and now >= lastDataTime and (now - lastDataTime) < effDt) return;
    lastDataTime = now;

    syncRouteManagerDest();

    var ac = geo.aircraft_position();
    if (ac == nil) return;

    var rawApts = findAirportsWithinRange(rng * 1.15);
    var list = [];
    if (rawApts != nil) {
        foreach (var apt; rawApts) {
            if (apt == nil or apt.lat == nil or apt.lon == nil) continue;
            var rInfo = contains(rwyMetaCache, apt.id) ? rwyMetaCache[apt.id] : nil;
            if (rInfo == nil) {
                rInfo = inspectRunwaysOf(apt);
                if (rInfo != nil) rwyMetaCache[apt.id] = rInfo;
            }
            if (rInfo == nil) continue;
            var maxLen   = (rInfo[3] >= 400.0) ? rInfo[3] : rInfo[0];
            var mainHdg  = (rInfo[3] >= 400.0) ? rInfo[4] : rInfo[1];
            var hasPaved = (rInfo[3] >= 750.0) ? 1 : 0;
            if (rng >= 450.0 and (!hasPaved or maxLen < 2400.0)) continue;
            elsif (rng >= 250.0 and (!hasPaved or maxLen < 1800.0)) continue;
            elsif (rng >= 115.0 and (!hasPaved or maxLen < 1100.0)) continue;
            var c = geo.Coord.new().set_latlon(apt.lat, apt.lon);
            append(list, {
                id: apt.id,
                coord: c,
                hdg: mainHdg,
                maxLen: maxLen,
                hasPaved: hasPaved,
                distNM: ac.distance_to(c) * M_TO_NM
            });
        }
    }

    var n = size(list);
    var maxCap = getAirportCap();
    var cap = math.min(maxCap, n);
    var sorted = [];
    for (var i = 0; i < cap; i += 1) {
        var best = i;
        for (var j = i + 1; j < n; j += 1) {
            if (list[j].distNM < list[best].distNM) best = j;
        }
        if (best != i) {
            var t = list[i];
            list[i] = list[best];
            list[best] = t;
        }
        append(sorted, list[i]);
    }
    cachedApts = sorted;

    cachedVors = [];
    if (rng <= 40.0) {
        var err = [];
        var vors = call(findNavaidsWithinRange, [rng, "vor"], nil, nil, err);
        if (size(err) == 0 and vors != nil) {
            var vCap = math.min(10, size(vors));
            for (var k = 0; k < vCap; k += 1) {
                var v = vors[k];
                if (v == nil or v.lat == nil or v.lon == nil) continue;
                append(cachedVors, {
                    id: v.id or "",
                    coord: geo.Coord.new().set_latlon(v.lat, v.lon)
                });
            }
        }
    }
};

# --- Pencere Konumlandirma ---

var positionWindows = func {
    applyWindowGeometry();
    return;
    var w = getprop("/sim/startup/xsize") or 1920;
    var h = getprop("/sim/startup/ysize") or 1080;
    if (radarWin != nil) {
        radarWin.setSize(WIN_W, WIN_H);
        radarWin.setPosition(int(math.max(18, w - WIN_W - 18)), int(math.max(280, h - WIN_H - 22)));
    }
};

# --- Hedef Secimi ---

var setManualTarget = func(icao) {
    setprop(TARGET_PROP, icao);
    setprop(RWY_TGT_PROP, "");
    if (size(icao) >= 3) {
        if (contains(globals, "autotaxi") and contains(autotaxi, "startAirportBoundaryScan")) {
            autotaxi.startAirportBoundaryScan(icao, 0);
        }
        gui.popupTip("Priority Target: " ~ icao ~ " (10m ground scan started)", 2.2);
    } else {
        gui.popupTip("Target Cleared (Auto Mode)", 1.8);
    }
    redrawActive();
};

