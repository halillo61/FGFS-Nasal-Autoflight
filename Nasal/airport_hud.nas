# ==============================================================================
# Kokpit Ici 3D HUD-Yesili Havaalani & Pist Sinir Vurgulayici (Synthetic Vision)
# - Uzaktan secilmesi zor havaalanlarinin sinirlarini ve pistlerini 3D dunyada
#   parlak HUD yesili olarak isler (45 NM menzil, ayni anda 4 havaalani + 4 pist).
# - Alt + H (Yoke HUD) ile entegre calisir; kokpit icerisinde surekli gorunur,
#   dis kameralarda (/sim/current-view/internal == 0) tamamen gizlenir.
# ==============================================================================

var MAX_APT_SLOTS       = 4;
var MAX_RWY_SLOTS       = 4;
var SCAN_RANGE_NM       = 45.0;
var OCEAN_MAX_NM        = 65.0;
var APT_MIN_SHOW_NM     = 1.5;    # Bu mesafeden yakin havaalaninin dis duvari tamamen gizlenir
var APT_FADE_START_NM   = 3.0;    # Havaalani cercevesi ve etiketi bu mesafede sonmeye baslar
var APT_PRIO_LBL_HIDE_NM = 4.0;   # Secili havaalani 3D etiketi 4 NM altinda tamamen kapanir
var APT_PRIO_LBL_FADE_NM = 5.0;   # Secili havaalani 3D etiketi 5 -> 4 NM arasi yumusakca soner
var RWY_MIN_SHOW_NM     = 0.35;   # Pist cercevesi bu mesafeden yakin tamamen gizlenir (90ft AGL kesintisinden once solar)
var RWY_FADE_START_NM   = 1.40;   # Pist cercevesi bu mesafede yumusakca sonmeye baslar
var TAKEOFF_SHOW_AGL_FT = 400.0;  # Kalkista bu irtifayi gecmeden yakin havaalani duvarlari acilmaz
var LANDING_HIDE_AGL_FT = 90.0;   # Iniste bu irtifanin altinda tamamen gizlenir
var SCAN_DT             = 0.5;
var FADE_LERP_SEC       = 1.0;

var M_TO_FT             = 3.28084;
var M_TO_NM             = 1.0 / 1852.0;
var D2R                 = math.pi / 180.0;

var ROOT_PROP           = "/sim/airport-hud";
var CFG_PROP            = "/sim/autoflight-mouse/airport-bounds-enabled";
var LABEL_CFG_PROP      = "/sim/autoflight-mouse/airport-labels-enabled";
var MANUAL_TARGET_PROP  = "/sim/approach-assist/manual-target-apt";
var MANUAL_RWY_PROP     = "/sim/approach-assist/manual-target-rwy";
var ENGAGED_PROP        = "/sim/approach-assist/engaged";
var ENGAGED_APT_PROP    = "/sim/approach-assist/engaged-apt";
var ENGAGED_RWY_PROP    = "/sim/approach-assist/engaged-rwy";

var initialized         = 0;
var modelsLoaded        = 0;
var reachedClimbAgl     = 0;
var scanTimer           = nil;
var activeAptIds        = {};
var slotModelNodes      = [];

# --- Yardimci Fonksiyonlar ---

var normdeg180 = func(a) {
    while (a >= 180.0) a -= 360.0;
    while (a < -180.0) a += 360.0;
    return a;
};

var isCockpitView = func {
    if (getprop("/sim/current-view/internal")) return 1;
    return (getprop("/sim/current-view/view-number") or -1) == 0;
};

var isOnGroundRaw = func {
    return (getprop("/gear/gear[0]/wow") or
            getprop("/gear/gear[1]/wow") or
            getprop("/gear/gear[2]/wow")) ? 1 : 0;
};

var isAirborne = func {
    if (isOnGroundRaw()) {
        reachedClimbAgl = 0;
        return 0;
    }
    var agl = getprop("/position/altitude-agl-ft") or 0.0;
    if (!reachedClimbAgl) {
        if (agl >= TAKEOFF_SHOW_AGL_FT) {
            reachedClimbAgl = 1;
        } else {
            return 0;
        }
    }
    return agl >= LANDING_HIDE_AGL_FT;
};

var isEnabled = func {
    var yokeOn = getprop("/sim/yoke-hud/enabled");
    if (yokeOn == nil) yokeOn = 1;
    var cfgOn = getprop(CFG_PROP);
    if (cfgOn == nil) cfgOn = 1;
    return (yokeOn ? 1 : 0) and (cfgOn ? 1 : 0);
};

var getAircraftHeading = func {
    var gs = getprop("/velocities/groundspeed-kt") or 0.0;
    if (gs > 15.0) {
        var trk = getprop("/orientation/track-deg");
        if (trk != nil) return trk;
    }
    return getprop("/orientation/heading-deg") or 0.0;
};

var safeElevM = func(lat, lon, fallbackM) {
    var g = geodinfo(lat, lon);
    if (g != nil and g[0] != nil) {
        if (fallbackM == nil or math.abs(g[0] - fallbackM) < 90.0) {
            return g[0];
        }
    }
    return fallbackM or 0.0;
};

# --- Pistleri Ciftlemeden (Reciprocal Haric) Topla ---

var getUniqueRunways = func(apt) {
    var out = [];
    if (apt == nil) return out;

    # 1) Oncelikle FlightGear yerlesik runwaysWithoutReciprocals() metodu
    var err = [];
    var raw = call(func { return apt.runwaysWithoutReciprocals(); }, [], nil, nil, err);
    if (size(err) == 0 and raw != nil and typeof(raw) == "vector") {
        foreach (var rw; raw) {
            if (rw == nil or rw.id == nil or size(rw.id) == 0) continue;
            if (rw.id[0] == `H`) continue;
            if (rw.lat == nil or rw.lon == nil) continue;
            append(out, rw);
        }
        return out;
    }

    # 2) Yedek: apt.runways uzerinden geometrik merkezle ciftleri ele
    if (apt.runways == nil) return out;
    var centers = [];
    foreach (var rId; keys(apt.runways)) {
        if (rId == nil or size(rId) == 0 or rId[0] == `H`) continue;
        var rw = apt.runways[rId];
        if (rw == nil or rw.lat == nil or rw.lon == nil) continue;

        var lenM = rw.length or 1000.0;
        var mid = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        mid.apply_course_distance(rw.heading or 0.0, lenM * 0.5);

        var dup = 0;
        foreach (var c; centers) {
            if (mid.distance_to(c) < 120.0) {
                dup = 1;
                break;
            }
        }
        if (!dup) {
            append(centers, mid);
            append(out, rw);
        }
    }
    return out;
};

# --- Havaalani Yonlendirilmis Sinir Kutusu Hesabi ---

var computeAirportBounds = func(apt, rwys) {
    if (size(rwys) == 0) return nil;

    # En uzun pisti ana yon ekseni sec
    var longest = rwys[0];
    var maxLen = longest.length or 0.0;
    foreach (var rw; rwys) {
        if ((rw.length or 0.0) > maxLen) {
            longest = rw;
            maxLen = rw.length or 0.0;
        }
    }

    var baseHdg = longest.heading or 0.0;
    var ref = geo.Coord.new().set_latlon(longest.lat, longest.lon);

    var minFwd =  1e9;
    var maxFwd = -1e9;
    var minRgt =  1e9;
    var maxRgt = -1e9;

    foreach (var rw; rwys) {
        var rLen = math.max(120.0, rw.length or 800.0);
        var rWid = math.max(15.0, rw.width or 30.0);
        var rHdg = rw.heading or 0.0;
        var halfW = rWid * 0.5;

        var pStart = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        var pEnd   = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        pEnd.apply_course_distance(rHdg, rLen);

        var corners = [
            geo.Coord.new(pStart).apply_course_distance(rHdg - 90.0, halfW),
            geo.Coord.new(pStart).apply_course_distance(rHdg + 90.0, halfW),
            geo.Coord.new(pEnd).apply_course_distance(rHdg - 90.0, halfW),
            geo.Coord.new(pEnd).apply_course_distance(rHdg + 90.0, halfW)
        ];

        foreach (var pt; corners) {
            var d = ref.distance_to(pt);
            var brg = (d > 0.1) ? ref.course_to(pt) : baseHdg;
            var ang = (brg - baseHdg) * D2R;
            var fwd = d * math.cos(ang);
            var rgt = d * math.sin(ang);
            if (fwd < minFwd) minFwd = fwd;
            if (fwd > maxFwd) maxFwd = fwd;
            if (rgt < minRgt) minRgt = rgt;
            if (rgt > maxRgt) maxRgt = rgt;
        }
    }

    # Taksi yollari ve apronu kapsayacak temiz havaalani sinir payi
    var spanRgt = maxRgt - minRgt;
    var padFwd  = 180.0;
    var padRgt  = math.max(160.0, spanRgt * 0.25);

    minFwd -= padFwd;
    maxFwd += padFwd;
    minRgt -= padRgt;
    maxRgt += padRgt;

    var centerFwd = (minFwd + maxFwd) * 0.5;
    var centerRgt = (minRgt + maxRgt) * 0.5;
    var lenM = math.max(420.0, maxFwd - minFwd);
    var widM = math.max(260.0, maxRgt - minRgt);

    var center = geo.Coord.new(ref);
    if (math.abs(centerFwd) > 0.1) {
        center.apply_course_distance(baseHdg, centerFwd);
    }
    if (math.abs(centerRgt) > 0.1) {
        center.apply_course_distance(baseHdg + 90.0, centerRgt);
    }

    var elevM = safeElevM(center.lat(), center.lon(), apt.elevation or 0.0) + 3.0;

    return {
        lat:   center.lat(),
        lon:   center.lon(),
        elevM: elevM,
        hdg:   baseHdg,
        lenM:  lenM,
        widM:  widM,
        coord: center
    };
};

# --- Slot Modellerini Bir Kez Yukle (Sifir Takilma) ---

var initSlotProps = func(base, defLen, defWid, defHgt, withLabel = 0) {
    var lat = getprop("/position/latitude-deg") or 0.0;
    var lon = getprop("/position/longitude-deg") or 0.0;
    props.globals.initNode(base ~ "/active", 0, "BOOL");
    props.globals.initNode(base ~ "/lat", lat, "DOUBLE");
    props.globals.initNode(base ~ "/lon", lon, "DOUBLE");
    props.globals.initNode(base ~ "/elev-ft", 0.0, "DOUBLE");
    props.globals.initNode(base ~ "/hdg", 0.0, "DOUBLE");
    props.globals.initNode(base ~ "/len-m", defLen, "DOUBLE");
    props.globals.initNode(base ~ "/wid-m", defWid, "DOUBLE");
    props.globals.initNode(base ~ "/hgt-m", defHgt, "DOUBLE");
    props.globals.initNode(base ~ "/r", 0.20, "DOUBLE");
    props.globals.initNode(base ~ "/g", 1.00, "DOUBLE");
    props.globals.initNode(base ~ "/b", 0.52, "DOUBLE");
    props.globals.initNode(base ~ "/wall-alpha", withLabel ? 0.07 : 0.12, "DOUBLE");
    props.globals.initNode(base ~ "/wire-alpha", withLabel ? 0.85 : 0.92, "DOUBLE");
    if (withLabel) {
        props.globals.initNode(base ~ "/label", "", "STRING");
        props.globals.initNode(base ~ "/label-scale", 1.0, "DOUBLE");
        props.globals.initNode(base ~ "/label-z", 80.0, "DOUBLE");
        props.globals.initNode(base ~ "/label-alpha", 1.0, "DOUBLE");
        props.globals.initNode(base ~ "/priority", 0, "BOOL");
    }
};

var smoothTo = func(propPath, target, alphaRate) {
    var cur = getprop(propPath);
    if (cur == nil) cur = target;
    setprop(propPath, cur + ((target - cur) * alphaRate));
};

var applyVisual = func(base, tr, tg, tb, twa, twia, tla, alphaRate) {
    smoothTo(base ~ "/r", tr, alphaRate);
    smoothTo(base ~ "/g", tg, alphaRate);
    smoothTo(base ~ "/b", tb, alphaRate);
    smoothTo(base ~ "/wall-alpha", twa, alphaRate);
    smoothTo(base ~ "/wire-alpha", twia, alphaRate);
    if (tla != nil) {
        smoothTo(base ~ "/label-alpha", tla, alphaRate);
    }
};

var getPriorityAirportId = func {
    var manual = getprop(MANUAL_TARGET_PROP) or "";
    if (size(manual) >= 3) return string.uc(manual);
    var rmDest = getprop("/autopilot/route-manager/destination/airport") or "";
    if (size(rmDest) >= 3) return string.uc(rmDest);
    var eng = getprop(ENGAGED_PROP) ? 1 : 0;
    if (eng) {
        var engApt = getprop(ENGAGED_APT_PROP) or "";
        if (size(engApt) >= 3) return string.uc(engApt);
    }
    return "";
};

var getPriorityRunwayId = func {
    var manual = getprop(MANUAL_RWY_PROP) or "";
    if (size(manual) >= 1) return string.uc(manual);
    var eng = getprop(ENGAGED_PROP) ? 1 : 0;
    if (eng) {
        var engRwy = getprop(ENGAGED_RWY_PROP) or "";
        if (size(engRwy) >= 1) return string.uc(engRwy);
    }
    return "";
};

var rwyMatchesId = func(rw, targetId) {
    if (rw == nil or size(targetId) == 0) return 0;
    var rid = string.uc(rw.id or "");
    if (rid == targetId) return 1;
    # Reciprocal runway check (e.g. stored 07R vs engaged 25L)
    if (size(rid) >= 2 and size(targetId) >= 2) {
        var n1 = num(substr(rid, 0, 2));
        var n2 = num(substr(targetId, 0, 2));
        if (n1 != nil and n2 != nil) {
            var recip = math.mod(n1 + 17, 36) + 1;
            if (recip == n2) {
                var s1 = size(rid) > 2 ? substr(rid, 2, 1) : "";
                var s2 = size(targetId) > 2 ? substr(targetId, 2, 1) : "";
                if ((s1 == "" and s2 == "") or
                    (s1 == "C" and s2 == "C") or
                    (s1 == "L" and s2 == "R") or
                    (s1 == "R" and s2 == "L")) {
                    return 1;
                }
            }
        }
    }
    return 0;
};

var attachSlotModel = func(xmlPath, base) {
    var n = props.Node.new({
        "path": xmlPath,
        "latitude-deg-prop": base ~ "/lat",
        "longitude-deg-prop": base ~ "/lon",
        "elevation-ft-prop": base ~ "/elev-ft",
        "heading-deg-prop": base ~ "/hdg",
        "pitch-deg": 0.0,
        "roll-deg": 0.0,
    });
    var err = [];
    call(fgcommand, ["add-model", n], nil, nil, err);
    if (size(err) > 0) {
        print("airport_hud: failed to load model: ", xmlPath, " -> ", err[0]);
        return;
    }
    var p = n.getNode("property");
    if (p != nil) {
        append(slotModelNodes, props.globals.getNode(p.getValue()));
    }
};

var loadAllSlots = func {
    if (modelsLoaded) return;
    var baseRoot = "";
    if (contains(globals, "nasal_autoflight_base_path") and size(globals["nasal_autoflight_base_path"]) > 0 and
        io.stat(globals["nasal_autoflight_base_path"] ~ "/Models/hud_apt_0.xml") != nil) {
        baseRoot = globals["nasal_autoflight_base_path"];
    } else {
        baseRoot = getprop("/sim/fg-home") or "";
    }
    if (size(baseRoot) == 0) {
        print("airport_hud: model root not found, slot models could not be loaded");
        return;
    }
    modelsLoaded = 1;

    for (var i = 0; i < MAX_APT_SLOTS; i += 1) {
        var base = ROOT_PROP ~ "/apt[" ~ i ~ "]";
        initSlotProps(base, 1000.0, 600.0, 30.0, 1);
        attachSlotModel(baseRoot ~ "/Models/hud_apt_" ~ i ~ ".xml", base);
    }
    for (var j = 0; j < MAX_RWY_SLOTS; j += 1) {
        var rbase = ROOT_PROP ~ "/rwy[" ~ j ~ "]";
        initSlotProps(rbase, 1500.0, 45.0, 4.0);
        attachSlotModel(baseRoot ~ "/Models/hud_rwy_" ~ j ~ ".xml", rbase);
    }
};

var setSlotValues = func(base, active, lat, lon, elevM, hdg, lenM, widM, hgtM) {
    if (!active) {
        setprop(base ~ "/active", 0);
        return;
    }
    setprop(base ~ "/lat", lat);
    setprop(base ~ "/lon", lon);
    setprop(base ~ "/elev-ft", elevM * M_TO_FT);
    setprop(base ~ "/hdg", hdg);
    setprop(base ~ "/len-m", lenM);
    setprop(base ~ "/wid-m", widM);
    setprop(base ~ "/hgt-m", hgtM);
    setprop(base ~ "/active", 1);
};

# --- Yakin Havaalanlarini & Pistlerini Tara ve Guncelle ---

var scanStep = func {
    var visible = isEnabled() and isCockpitView() and isAirborne();
    setprop(ROOT_PROP ~ "/visible", visible ? 1 : 0);
    if (!visible) return;

    var ac = geo.aircraft_position();
    if (ac == nil) return;
    var acHdg = getAircraftHeading();

    var prioId = getPriorityAirportId();
    var airports = findAirportsWithinRange(SCAN_RANGE_NM);
    if (airports == nil) airports = [];

    # Oncelikli havaalani (Radar secimi veya Route Manager varis) 45 NM disindaysa bile listeye ekle
    if (size(prioId) >= 3) {
        var foundPrio = 0;
        foreach (var a; airports) {
            if (a != nil and a.id == prioId) {
                foundPrio = 1;
                break;
            }
        }
        if (!foundPrio) {
            var pErr = [];
            var pApt = call(airportinfo, [prioId], nil, nil, pErr);
            if (size(pErr) == 0 and pApt != nil) {
                append(airports, pApt);
            }
        }
    }

    if (size(airports) == 0) {
        var nearest = airportinfo();
        if (nearest != nil) airports = [nearest];
    }

    var candidates = [];
    foreach (var apt; airports) {
        if (apt == nil or apt.lat == nil or apt.lon == nil) continue;
        var rwys = getUniqueRunways(apt);
        if (size(rwys) == 0) continue;

        var aco = geo.Coord.new().set_latlon(apt.lat, apt.lon);
        var distNM = ac.distance_to(aco) * M_TO_NM;
        var isPrio = (size(prioId) >= 3 and apt.id == prioId);
        if (!isPrio and distNM > OCEAN_MAX_NM) continue;
        if (isPrio and distNM > 80.0) continue;

        var brg = (distNM > 0.02) ? ac.course_to(aco) : acHdg;
        var aheadErr = math.abs(normdeg180(brg - acHdg));

        var maxLen = 0.0;
        foreach (var rw; rwys) {
            if ((rw.length or 0.0) > maxLen) maxLen = rw.length or 0.0;
        }

        var score = distNM;
        if (distNM > 3.0 and aheadErr > 85.0) {
            score += 22.0 + ((aheadErr - 85.0) * 0.25);
        } else {
            score += aheadErr * 0.12;
        }
        if (maxLen >= 1200.0) score -= 3.0;
        if (contains(activeAptIds, apt.id)) score -= 2.0;
        if (isPrio) score -= 500.0;

        append(candidates, {
            apt:    apt,
            rwys:   rwys,
            distNM: distNM,
            isPrio: isPrio,
            score:  score
        });
    }

    # Skora gore en iyi ilk 4 havaalanini sec (basit secme siralamasi)
    var nCand = size(candidates);
    var pickCount = math.min(MAX_APT_SLOTS, nCand);
    var selected = [];
    for (var k = 0; k < pickCount; k += 1) {
        var bestIdx = k;
        for (var m = k + 1; m < nCand; m += 1) {
            if (candidates[m].score < candidates[bestIdx].score) {
                bestIdx = m;
            }
        }
        if (bestIdx != k) {
            var tmp = candidates[k];
            candidates[k] = candidates[bestIdx];
            candidates[bestIdx] = tmp;
        }
        append(selected, candidates[k]);
    }

    var nextIds = {};
    var rwyQueue = [];
    var prioApt = getPriorityAirportId();
    var prioRwy = getPriorityRunwayId();
    var hasActiveApt = (size(prioApt) >= 3);
    var alAct = getprop("/sim/autoland/active") ? 1 : 0;
    var alPh  = getprop("/sim/autoland/phase") or "";
    var isEng = getprop(ENGAGED_PROP) ? 1 : 0;
    var onGlideslope = alAct ? (alPh == "APPROACH" or alPh == "FLARE" or alPh == "ROLLOUT") : isEng;
    var lerpK   = 1.0 - math.exp(-SCAN_DT / FADE_LERP_SEC);
    var gsFadeK = 1.0 - math.exp(-SCAN_DT / 1.8);

    for (var i = 0; i < MAX_APT_SLOTS; i += 1) {
        var base = ROOT_PROP ~ "/apt[" ~ i ~ "]";
        if (i >= size(selected)) {
            setSlotValues(base, 0, 0, 0, 0, 0, 1000, 600, 30);
            continue;
        }

        var item = selected[i];
        nextIds[item.apt.id] = 1;

        var b = computeAirportBounds(item.apt, item.rwys);
        if (b == nil) {
            setSlotValues(base, 0, 0, 0, 0, 0, 1000, 600, 30);
            continue;
        }

        # Mesafeye duyarli yukseklik + 3D okunabilir mesafe/ICAO etiketi + yumusak sonumleme
        var distM = ac.distance_to(b.coord);
        var dNM   = distM * M_TO_NM;
        if (dNM >= APT_MIN_SHOW_NM) {
            var hgtM = math.clamp(16.0 + (dNM * 2.2), 16.0, 90.0);
            var lblScale = math.clamp(distM / 10500.0, 0.28, 5.5);
            var lblZ = hgtM + 45.0 + (distM * 0.010);
            var showPrioLbl = (item.isPrio and dNM > APT_PRIO_LBL_HIDE_NM);
            var prioLblAlpha = showPrioLbl ? math.clamp((dNM - APT_PRIO_LBL_HIDE_NM) / (APT_PRIO_LBL_FADE_NM - APT_PRIO_LBL_HIDE_NM), 0.0, 1.0) : 0.0;
            var lblTxt = (item.isPrio and !showPrioLbl) ? "" : sprintf("%s %.0fNM", item.apt.id, dNM);
            var distFade = math.clamp((dNM - APT_MIN_SHOW_NM) / (APT_FADE_START_NM - APT_MIN_SHOW_NM), 0.0, 1.0);
            var wasAptAct = getprop(base ~ "/active") ? 1 : 0;
            var aptK = (!wasAptAct) ? 1.0 : lerpK;
            setprop(base ~ "/label", lblTxt);
            setprop(base ~ "/label-scale", lblScale);
            setprop(base ~ "/label-z", lblZ);
            setprop(base ~ "/priority", item.isPrio ? 1 : 0);
            if (!hasActiveApt) {
                applyVisual(base, 0.20, 1.00, 0.52, distFade * 0.07, distFade * 0.85, distFade, aptK);
                setSlotValues(base, 1, b.lat, b.lon, b.elevM, b.hdg, b.lenM, b.widM, hgtM);
            } elsif (item.isPrio) {
                if (onGlideslope) {
                    # Suzulus / glideslope fazina girince dis cerceve yavasca silinir; 3D etiket 4 NM ustunde gorunur kalir
                    applyVisual(base, 0.20, 1.00, 0.50, 0.0, 0.0, prioLblAlpha, wasAptAct ? gsFadeK : 1.0);
                    var remW = getprop(base ~ "/wire-alpha") or 0.0;
                    var remL = getprop(base ~ "/label-alpha") or 0.0;
                    if (remW < 0.01 and remL < 0.01 and !showPrioLbl) {
                        setprop(base ~ "/wall-alpha", 0.0);
                        setprop(base ~ "/wire-alpha", 0.0);
                        setprop(base ~ "/label-alpha", 0.0);
                        setSlotValues(base, 0, 0, 0, 0, 0, 1000, 600, 30);
                    } else {
                        setSlotValues(base, 1, b.lat, b.lon, b.elevM, b.hdg, b.lenM, b.widM, hgtM);
                    }
                } else {
                    applyVisual(base, 0.20, 1.00, 0.50, distFade * 0.08, distFade * 0.90, prioLblAlpha, aptK);
                    setSlotValues(base, 1, b.lat, b.lon, b.elevM, b.hdg, b.lenM, b.widM, hgtM);
                }
            } else {
                # Diger havaalanlari soluk kehribar/turuncu (yesilden ve gokyuzunden net ayrilir) & etiketsiz
                applyVisual(base, 0.75, 0.42, 0.12, distFade * 0.018, distFade * 0.26, 0.0, aptK);
                setSlotValues(base, 1, b.lat, b.lon, b.elevM, b.hdg, b.lenM, b.widM, hgtM);
            }
        } else {
            setprop(base ~ "/priority", 0);
            applyVisual(base, 0.20, 1.00, 0.52, 0.0, 0.0, 0.0, 1.0);
            setSlotValues(base, 0, 0, 0, 0, 0, 1000, 600, 30);
        }

        # Pistleri uzunluga gore sirala
        var rwList = item.rwys;
        var nr = size(rwList);
        for (var a = 0; a < nr; a += 1) {
            var big = a;
            for (var c = a + 1; c < nr; c += 1) {
                if ((rwList[c].length or 0.0) > (rwList[big].length or 0.0)) big = c;
            }
            if (big != a) {
                var t = rwList[a];
                rwList[a] = rwList[big];
                rwList[big] = t;
            }
        }

        # Birincil havaalaninin tum pistleri oncelikli; kalan slotlara yakin havaalanlarinin ana pisti
        if (i == 0) {
            foreach (var rw; rwList) {
                append(rwyQueue, { apt: item.apt, rwy: rw, isPrioApt: item.isPrio });
            }
        } elsif (nr > 0) {
            append(rwyQueue, { apt: item.apt, rwy: rwList[0], isPrioApt: item.isPrio });
        }
    }

    activeAptIds = nextIds;

    # Pist sinir slotlarini guncelle
    for (var j = 0; j < MAX_RWY_SLOTS; j += 1) {
        var rbase = ROOT_PROP ~ "/rwy[" ~ j ~ "]";
        if (j >= size(rwyQueue)) {
            if (getprop(rbase ~ "/active")) {
                smoothTo(rbase ~ "/wall-alpha", 0.0, lerpK);
                smoothTo(rbase ~ "/wire-alpha", 0.0, lerpK);
                if ((getprop(rbase ~ "/wire-alpha") or 0.0) < 0.01) {
                    setprop(rbase ~ "/wall-alpha", 0.0);
                    setprop(rbase ~ "/wire-alpha", 0.0);
                    setSlotValues(rbase, 0, 0, 0, 0, 0, 1500, 45, 4);
                }
            }
            continue;
        }

        var entry = rwyQueue[j];
        var rw = entry.rwy;
        var aptElev = entry.apt.elevation or 0.0;
        var lenM = math.max(150.0, rw.length or 1000.0);
        var widM = math.max(15.0, rw.width or 30.0);
        var hdg  = rw.heading or 0.0;

        var pStart = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        var pMid   = geo.Coord.new(pStart).apply_course_distance(hdg, lenM * 0.5);
        var pEnd   = geo.Coord.new(pStart).apply_course_distance(hdg, lenM);

        var e1 = safeElevM(pStart.lat(), pStart.lon(), aptElev);
        var e2 = safeElevM(pMid.lat(), pMid.lon(), aptElev);
        var e3 = safeElevM(pEnd.lat(), pEnd.lon(), aptElev);
        var elevM = math.max(e1, math.max(e2, e3)) + 1.8;

        var dRwyNM = ac.distance_to(pMid) * M_TO_NM;
        if (dRwyNM >= RWY_MIN_SHOW_NM) {
            var rwyHgtM = math.clamp(1.6 + (dRwyNM * 0.45), 1.6, 15.0);
            var rwyFade = math.clamp((dRwyNM - RWY_MIN_SHOW_NM) / (RWY_FADE_START_NM - RWY_MIN_SHOW_NM), 0.0, 1.0);
            var wasAct  = getprop(rbase ~ "/active") ? 1 : 0;
            var rwyK    = (!wasAct) ? 1.0 : lerpK;
            var isTargetRwy = (size(prioRwy) > 0 and entry.isPrioApt and rwyMatchesId(rw, prioRwy));
            if (size(prioRwy) > 0 and entry.isPrioApt) {
                if (isTargetRwy) {
                    applyVisual(rbase, 0.20, 1.00, 0.50, rwyFade * 0.12, rwyFade * 0.92, nil, rwyK);
                } else {
                    # Aktif alanda hedeflenmeyen diger pistler (yesilden net ayrilan ikincil kehribar/turuncu)
                    applyVisual(rbase, 1.00, 0.58, 0.12, rwyFade * 0.032, rwyFade * 0.48, nil, rwyK);
                }
            } elsif (hasActiveApt and !entry.isPrioApt) {
                applyVisual(rbase, 0.75, 0.42, 0.12, rwyFade * 0.018, rwyFade * 0.24, nil, rwyK);
            } else {
                applyVisual(rbase, 0.20, 1.00, 0.52, rwyFade * 0.12, rwyFade * 0.90, nil, rwyK);
            }
            # Inise yakin slot yeniden kullanildiginda parlama yapmamasi icin alpha'yi tavanla
            var maxWA = rwyFade * 0.12;
            var maxWi = rwyFade * 0.92;
            if ((getprop(rbase ~ "/wall-alpha") or 0.0) > maxWA) setprop(rbase ~ "/wall-alpha", maxWA);
            if ((getprop(rbase ~ "/wire-alpha") or 0.0) > maxWi) setprop(rbase ~ "/wire-alpha", maxWi);
            setSlotValues(rbase, 1, pMid.lat(), pMid.lon(), elevM, hdg, lenM, widM, rwyHgtM);
        } else {
            if (getprop(rbase ~ "/active")) {
                smoothTo(rbase ~ "/wall-alpha", 0.0, lerpK);
                smoothTo(rbase ~ "/wire-alpha", 0.0, lerpK);
                if ((getprop(rbase ~ "/wire-alpha") or 0.0) < 0.01) {
                    setprop(rbase ~ "/wall-alpha", 0.0);
                    setprop(rbase ~ "/wire-alpha", 0.0);
                    setSlotValues(rbase, 0, 0, 0, 0, 0, 1500, 45, 4);
                }
            } else {
                applyVisual(rbase, 0.20, 1.00, 0.52, 0.0, 0.0, nil, 1.0);
                setSlotValues(rbase, 0, 0, 0, 0, 0, 1500, 45, 4);
            }
        }
    }
};

var updateVisibility = func {
    var visible = isEnabled() and isCockpitView() and isAirborne();
    var prev = getprop(ROOT_PROP ~ "/visible") ? 1 : 0;
    setprop(ROOT_PROP ~ "/visible", visible ? 1 : 0);
    var lblOn = getprop(LABEL_CFG_PROP);
    if (lblOn == nil) lblOn = 1;
    setprop(ROOT_PROP ~ "/labels-enabled", lblOn ? 1 : 0);
    if (visible and !prev) {
        scanStep();
    }
};

# --- Baslatma ---

var init = func {
    if (initialized) return;
    initialized = 1;

    var cfgNode = props.globals.getNode(CFG_PROP);
    if (cfgNode == nil or cfgNode.getValue() == nil) {
        cfgNode = props.globals.initNode(CFG_PROP, 1, "BOOL");
    }
    cfgNode.setAttribute("userarchive", 1);

    var lblNode = props.globals.getNode(LABEL_CFG_PROP);
    if (lblNode == nil or lblNode.getValue() == nil) {
        lblNode = props.globals.initNode(LABEL_CFG_PROP, 1, "BOOL");
    }
    lblNode.setAttribute("userarchive", 1);

    props.globals.initNode("/sim/yoke-hud/enabled", 1, "BOOL");
    props.globals.initNode(ROOT_PROP ~ "/visible", 0, "BOOL");
    props.globals.initNode(ROOT_PROP ~ "/labels-enabled", lblNode.getBoolValue() ? 1 : 0, "BOOL");
    props.globals.initNode(MANUAL_TARGET_PROP, "", "STRING");
    props.globals.initNode(MANUAL_RWY_PROP, "", "STRING");
    props.globals.initNode(ENGAGED_PROP, 0, "BOOL");
    props.globals.initNode(ENGAGED_APT_PROP, "", "STRING");
    props.globals.initNode(ENGAGED_RWY_PROP, "", "STRING");

    # Havada dogrudan baslatildiysa (orn. 10 NM final) beklemeden aktif et
    var initAgl = getprop("/position/altitude-agl-ft") or 0.0;
    reachedClimbAgl = (!isOnGroundRaw() and initAgl >= 200.0) ? 1 : 0;

    loadAllSlots();
    updateVisibility();
    scanStep();

    setlistener("/sim/yoke-hud/enabled", func { updateVisibility(); }, 0, 0);
    setlistener(CFG_PROP, func { updateVisibility(); }, 0, 0);
    setlistener(LABEL_CFG_PROP, func { updateVisibility(); }, 0, 0);
    setlistener(MANUAL_TARGET_PROP, func { scanStep(); }, 0, 0);
    setlistener("/sim/current-view/internal", func { updateVisibility(); }, 0, 0);
    setlistener("/sim/current-view/view-number", func { updateVisibility(); }, 0, 0);
    setlistener("/gear/gear[0]/wow", func { updateVisibility(); }, 0, 0);
    setlistener("/gear/gear[1]/wow", func { updateVisibility(); }, 0, 0);
    setlistener("/gear/gear[2]/wow", func { updateVisibility(); }, 0, 0);
    setlistener("/sim/signals/reinit", func(n) {
        if (n.getValue()) {
            reachedClimbAgl = 0;
            activeAptIds = {};
        }
    }, 0, 0);

    scanTimer = maketimer(SCAN_DT, scanStep);
    scanTimer.start();

    print("airport_hud: loaded (range=", SCAN_RANGE_NM, " NM + 3D ICAO labels | Alt+H)");
};

setlistener("/sim/signals/fdm-initialized", func(n) {
    if (n.getValue()) init();
}, 1, 0);
