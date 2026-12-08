# ==============================================================================
# Evrensel Otomatik Taksi Motoru (Nasal/autotaxi.nas)
# - 3 Katmanli Park/Ag Kesfi: groundnet.xml -> parking.xml -> apt.parking()
# - 10 m Adimli Sinir Kutusu Tarayici (ETA/Mesafe Uyarlamali Hiz + maketimer)
# - Scenery Zemin Dogrulamali Dijkstra + Sert Zemin Taksi Yolu Tespiti
# - Cross-track (serit merkezi) takipli 20 Hz NWS + Rudder + Diferansiyel Fren
# - Pist basinda uzun hizalama bacagi + aci dogrulamali durus (<= 4 deg)
# - AI / Multiplayer / Helicopter dolu park yeri tespiti (35 m yaricap)
# ==============================================================================

var DT               = 0.05;      # 20 Hz yer surus dongusu
var SCAN_DT          = 0.05;      # 20 Hz arka plan sinir kutusu tarama adimi
var GRID_STEP_M      = 10.0;      # 10 m hassas izgara tarama adimi
var D2R              = math.pi / 180.0;
var R2D              = 180.0 / math.pi;
var M_TO_NM          = 1.0 / 1852.0;

var ACTIVE_PROP      = "/sim/autotaxi/active";
var STATUS_PROP      = "/sim/autotaxi/status";
var TARGET_PROP      = "/sim/approach-assist/manual-target-apt";

var HARD_MAT_KEYS    = ["asphalt", "concrete", "tarmac", "taxi", "apron", "pa_", "pc_", "runway"];
var TAXI_APRON_KEYS  = ["taxi", "apron", "tarmac"];

# --- Dahili Durum ---
var initialized      = 0;
var active           = 0;
var stopping         = 0;
var statusText       = "HAZIR";
var modeType         = "";        # "PARKING" / "RUNWAY" / "VACATE"
var activeAptId      = "";
var activeTargetLbl  = "";
var targetAlignHdg   = nil;
var targetRwyThr     = nil;
var lineupLatched    = 0;
var offPavementSec   = 0.0;
var activeRoute      = [];        # [{ lat, lon, coord, idx }]
var routeIdx         = 0;
var lastStepSec      = 0.0;
var lastProbeSec     = 0.0;
var cachedObsHold    = 0;
var cachedObsDist    = 999.0;
var cachedLeftOff    = 0;
var cachedRightOff   = 0;
var lastWatchRetry   = 0.0;
var thrInt           = 0.0;
var smoothThr        = 0.0;
var smoothRud        = 0.0;
var prevAcHdg        = nil;
var smoothYawRate    = 0.0;
var smoothBrkL       = 0.0;
var smoothBrkR       = 0.0;
var xteInt           = 0.0;
var lastRouteIdx     = -1;
var wpMinDist        = 1e9;
var taxiTimer        = nil;
var scanTimer        = nil;
var airportCache     = {};
var lastWatchedTgt   = "";

# --- Arka Plan Izgara Tarayici Durumu ---
var scanState        = {
    running:      0,
    aptId:        "",
    data:         nil,
    ref:          nil,
    minX:         0.0,
    maxX:         0.0,
    minY:         0.0,
    maxY:         0.0,
    cols:         0,
    rows:         0,
    stepX:        10.0,
    stepY:        10.0,
    curCol:       0,
    curRow:       0,
    hits:         [],       # [xM, yM, lat, lon, isRwy, isApron, col, row]
    gridKeyMap:   {},       # "c:r" -> nodeIdx
    scannedCount: 0,
    totalCount:   0,
    batchPerTick: 32,
    urgentMode:   0
};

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

var containsAny = func(str, list) {
    if (str == nil) return 0;
    var low = string.lc(str);
    foreach (var k; list) {
        if (find(k, low) >= 0) return 1;
    }
    return 0;
};

var isOnGround = func {
    return (getprop("/gear/gear[0]/wow") or
            getprop("/gear/gear[1]/wow") or
            getprop("/gear/gear[2]/wow")) ? 1 : 0;
};

var setStatus = func(txt) {
    statusText = txt;
    setprop(STATUS_PROP, txt);
};

# Donus [isHard, isTaxiOrApron, hasTerrain]
var inspectSurfaceAt = func(lat, lon) {
    var g = geodinfo(lat, lon);
    if (g == nil or g[1] == nil) return [0, 0, 0];
    if (contains(g[1], "names")) {
        var hard = 0;
        var txAp = 0;
        foreach (var nm; g[1].names) {
            if (containsAny(nm, HARD_MAT_KEYS)) hard = 1;
            if (containsAny(nm, TAXI_APRON_KEYS)) txAp = 1;
        }
        return [hard, txAp, 1];
    }
    return [0, 0, 1];
};

var isHardSurfaceAt = func(lat, lon) {
    return inspectSurfaceAt(lat, lon)[0];
};

var offsetLatLonM = func(refCoord, eastM, northM) {
    var d = math.sqrt((eastM * eastM) + (northM * northM));
    if (d < 0.05) return geo.Coord.new(refCoord);
    var brg = normdeg360(math.atan2(eastM, northM) * R2D);
    return geo.Coord.new(refCoord).apply_course_distance(brg, d);
};

var coordToLocalM = func(refCoord, c) {
    var d = refCoord.distance_to(c);
    var b = (d > 0.05) ? (refCoord.course_to(c) * D2R) : 0.0;
    return [d * math.sin(b), d * math.cos(b)];
};

var isPointOnAnyRunway = func(runways, c, padM = 28.0) {
    if (runways == nil or c == nil) return 0;
    foreach (var rw; runways) {
        var rLen = math.max(200.0, rw.length or 1200.0);
        var rWid = math.max(18.0, rw.width or 45.0) + (padM * 2.0);
        var rHdg = rw.heading or 0.0;
        var p0   = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        var dist = p0.distance_to(c);
        if (dist > (rLen + rWid + 60.0)) continue;
        var brg  = (dist > 0.1) ? p0.course_to(c) : rHdg;
        var rel  = normdeg180(brg - rHdg) * D2R;
        var along = dist * math.cos(rel);
        var cross = math.abs(dist * math.sin(rel));
        if (along >= -25.0 and along <= (rLen + 25.0) and cross <= (rWid * 0.5)) {
            return 1;
        }
    }
    return 0;
};

var parseCoord = func(raw) {
    if (raw == nil) return nil;
    var s = string.trim("" ~ raw);
    if (size(s) == 0) return nil;

    var ch0 = string.uc(substr(s, 0, 1));
    if (ch0 == "N" or ch0 == "S" or ch0 == "E" or ch0 == "W") {
        var sign = (ch0 == "S" or ch0 == "W") ? -1.0 : 1.0;
        var rest = string.trim(substr(s, 1));
        var parts = [];
        foreach (var tok; split(" ", rest)) {
            var t = string.trim(tok);
            if (size(t) > 0) append(parts, t);
        }
        if (size(parts) == 0) return nil;
        var deg = num(parts[0]);
        if (deg == nil) return nil;
        var val = deg;
        if (size(parts) >= 2) {
            var mn = num(parts[1]);
            if (mn != nil) val += (mn / 60.0);
        }
        if (size(parts) >= 3) {
            var sc = num(parts[2]);
            if (sc != nil) val += (sc / 3600.0);
        }
        return sign * val;
    }
    return num(s);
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

# --- AI / Multiplayer / Helicopter Trafik Onbellegi & Dolu Park Tespiti ---

var trafficCache    = [];
var trafficCacheSec = -10.0;

var getTrafficList = func(maxAgeSec = 0.4) {
    var now = getprop("/sim/time/elapsed-sec") or 0.0;
    if ((now - trafficCacheSec) >= 0.0 and (now - trafficCacheSec) < maxAgeSec) {
        return trafficCache;
    }
    trafficCacheSec = now;
    trafficCache    = [];

    var aiNode = props.globals.getNode("/ai/models");
    if (aiNode == nil) return trafficCache;

    var myCs = getprop("/sim/multiplay/callsign") or "";
    foreach (var kind; ["aircraft", "multiplayer", "helicopter", "tanker", "wingman", "groundvehicle"]) {
        foreach (var acNode; aiNode.getChildren(kind)) {
            var valN = acNode.getNode("valid");
            if (valN != nil and !valN.getValue()) continue;
            if (kind == "multiplayer" and size(myCs) > 0) {
                var csN = acNode.getNode("callsign");
                if (csN != nil and ("" ~ csN.getValue()) == myCs) continue;
            }
            var latN = acNode.getNode("position/latitude-deg");
            var lonN = acNode.getNode("position/longitude-deg");
            if (latN == nil or lonN == nil) continue;
            var la = latN.getValue();
            var lo = lonN.getValue();
            if (la == nil or lo == nil or (la == 0 and lo == 0)) continue;
            append(trafficCache, {
                lat: la,
                lon: lo,
                coord: geo.Coord.new().set_latlon(la, lo)
            });
        }
    }
    return trafficCache;
};

var isParkingOccupied = func(coord, radM = 38.0) {
    if (coord == nil) return 0;
    var cLat = coord.lat();
    var cLon = coord.lon();
    var degPad = (radM / 111000.0) * 1.5;
    foreach (var tr; getTrafficList(0.6)) {
        if (math.abs(cLat - tr.lat) > degPad) continue;
        if (math.abs(cLon - tr.lon) > (degPad * 2.0)) continue;
        if (coord.distance_to(tr.coord) < radM) return 1;
    }
    return 0;
};

