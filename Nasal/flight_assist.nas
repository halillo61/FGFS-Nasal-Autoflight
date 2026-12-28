# ==============================================================================
# Inis Kalitesi Analiz Karti ("Butter Meter") & Minimalist Ust Seyir Seridi (Alt+K)
# - Tekerlek piste degdiginde dikey inis hizi (fpm), G kuvveti, dokunma hizi
#   ve pist merkez hattindan sapmayi (m) 8.5 sn boyunca sik bir kartta gosterir.
# - Ust orta tek satirlik seffaf seyir seridi (IAS | ALT | AGL | HDG | VS | YAKIT)
#   Mouse Yoke modunda veya Autoland'de otomatik gorunur; Alt+K / Alt+P ile ac/kapa.
# ==============================================================================

var LANDING_CFG_PROP  = "/sim/autoflight-mouse/landing-card-enabled";
var CRUISE_CFG_PROP   = "/sim/autoflight-mouse/cruise-strip-enabled";

var STEP_DT           = 0.10;
var CARD_HOLD_SEC     = 8.5;
var CARD_W            = 376;
var CARD_H            = 88;
var CARD_Y            = 142;   # stripWin(30..62) + bannerWin(64..94) + warnWin(98..134) alti
var STRIP_W           = 815;
var STRIP_H           = 32;
var STRIP_Y           = 30;

var M_TO_NM           = 1.0 / 1852.0;
var D2R               = math.pi / 180.0;

var initialized       = 0;
var lastNonGlanceMode = 0;

# Inis takip durumu
var wasAirborne       = 0;
var airborneSec       = 0.0;
var maxFlightAgl      = 0.0;
var lastAirVsFpm      = 0.0;
var samplingPeakG     = 0;
var peakGTimer        = 0.0;
var peakGVal          = 1.0;
var cardTimer         = 0.0;
var cardShown         = 0;
var tdVsFpm           = 0.0;
var tdIasKt           = 0.0;
var tdRwyLabel        = "";
var tdOffsetTxt       = "";

var cardWin           = nil;
var cardBg            = nil;
var cardTitle         = nil;
var cardLine1         = nil;
var cardLine2         = nil;

var stripWin          = nil;
var stripShadow       = nil;
var stripTxt          = nil;
var stripShown        = 0;
var stripEnabled      = 1;
var stripManualPin    = 0;   # Alt+K ile Mouse Yoke disinda da goruntuleme kilidi

var mainTimer         = nil;

# --- Yardimci Fonksiyonlar ---

var isStandby = func {
    var v = getprop("/sim/autoflight/enabled");
    return (v != nil and !v) ? 1 : 0;
};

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
    if (mode == 3 and lastNonGlanceMode == 1) return 1;
    return 0;
};

var isOnGround = func {
    return (getprop("/gear/gear[0]/wow") or
            getprop("/gear/gear[1]/wow") or
            getprop("/gear/gear[2]/wow")) ? 1 : 0;
};

var getPilotG = func {
    var g = getprop("/accelerations/pilot-g");
    if (g != nil) return g;
    var az = getprop("/accelerations/pilot/z-accel-fps_sec");
    if (az != nil) return -az / 32.174;
    return 1.0;
};

var getFuelPct = func {
    var norm = getprop("/consumables/fuel/total-fuel-norm");
    if (norm != nil) return math.clamp(norm * 100.0, 0.0, 100.0);

    var fuelNode = props.globals.getNode("/consumables/fuel");
    if (fuelNode != nil) {
        var sum = 0.0;
        var cnt = 0;
        foreach (var t; fuelNode.getChildren("tank")) {
            var ln = t.getNode("level-norm");
            var cap = t.getNode("capacity-gal_us");
            if (ln != nil and ln.getValue() != nil and (cap == nil or (cap.getValue() or 0) > 0.1)) {
                sum += math.clamp(ln.getValue(), 0.0, 1.0);
                cnt += 1;
            }
        }
        if (cnt > 0) return (sum / cnt) * 100.0;
    }
    return -1.0;
};

var findTouchdownRunwayInfo = func {
    var ac = geo.aircraft_position();
    if (ac == nil) return ["OFF RUNWAY", "--"];
    var apts = findAirportsWithinRange(2.0);
    if (apts == nil or size(apts) == 0) return ["FREE LANDING", "--"];

    var bestOff = 1e9;
    var bestLbl = "FREE LANDING";
    var bestSigned = 0.0;

    foreach (var apt; apts) {
        if (apt == nil or apt.runways == nil) continue;
        foreach (var rId; keys(apt.runways)) {
            if (rId == nil or size(rId) == 0 or rId[0] == `H`) continue;
            var rw = apt.runways[rId];
            if (rw == nil or rw.lat == nil or rw.lon == nil) continue;
            var rLen = rw.length or 1000.0;
            var rHdg = rw.heading or 0.0;
            var thr = geo.Coord.new().set_latlon(rw.lat, rw.lon);
            var d = thr.distance_to(ac);
            if (d > rLen + 250.0) continue;
            var brg = (d > 0.1) ? thr.course_to(ac) : rHdg;
            var ang = normdeg180(brg - rHdg) * D2R;
            var along = d * math.cos(ang);
            var off   = d * math.sin(ang);
            if (along < -120.0 or along > rLen + 120.0) continue;
            if (math.abs(off) < bestOff) {
                bestOff = math.abs(off);
                bestSigned = off;
                bestLbl = apt.id ~ " RWY " ~ rId;
            }
        }
    }

    if (bestOff > 90.0) return ["FREE LANDING", "--"];
    if (bestOff < 1.2) return [bestLbl, "CENTERLINE"];
    return [bestLbl, sprintf("%.1fm %s", bestOff, (bestSigned >= 0) ? "R" : "L")];
};

# --- Canvas Pencereleri ---

var positionWindows = func {
    var w = getprop("/sim/startup/xsize") or 1920;
    if (stripWin != nil) {
        stripWin.setPosition(int((w - STRIP_W) / 2.0), STRIP_Y);
    }
    if (cardWin != nil) {
        cardWin.setPosition(int((w - CARD_W) / 2.0), CARD_Y);
    }
};

var createLandingCard = func {
    if (cardWin != nil) return;
    var winType = contains(canvas.Window, "_CLASS") ? "overlay" : nil;
    cardWin = canvas.Window.new([CARD_W, CARD_H], winType, "landing-score-card", 0, 0);
    cardWin.set("capture-events", 0);
    positionWindows();

    var c = cardWin.createCanvas();
    c.setColorBackground(0.0, 0.0, 0.0, 0.0);
    var r = c.createGroup();

    cardBg = r.createChild("path")
        .rect(1, 1, CARD_W - 2, CARD_H - 2, {"border-radius": 9})
        .setColorFill(0.02, 0.07, 0.05, 0.82)
        .setColor(0.20, 1.0, 0.50, 0.85)
        .setStrokeLineWidth(1.6);

    cardTitle = r.createChild("text")
        .setText("LANDING ANALYSIS")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(14)
        .setColor(0.22, 1.0, 0.52, 0.98)
        .setTranslation(CARD_W / 2.0, 10);

    cardLine1 = r.createChild("text")
        .setText("")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationMono-Bold.ttf")
        .setFontSize(11.5)
        .setColor(0.92, 1.0, 0.94, 0.96)
        .setTranslation(CARD_W / 2.0, 36);

    cardLine2 = r.createChild("text")
        .setText("")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationSans-Regular.ttf")
        .setFontSize(11)
        .setColor(0.75, 0.94, 0.84, 0.90)
        .setTranslation(CARD_W / 2.0, 60);

    cardWin.hide();
    cardShown = 0;
};

var createCruiseStrip = func {
    if (stripWin != nil) return;
    var winType = contains(canvas.Window, "_CLASS") ? "overlay" : nil;
    stripWin = canvas.Window.new([STRIP_W, STRIP_H], winType, "cruise-telemetry-strip", 0, 0);
    stripWin.set("capture-events", 0);
    positionWindows();

    var c = stripWin.createCanvas();
    c.setColorBackground(0.0, 0.0, 0.0, 0.0);
    var r = c.createGroup();

    r.createChild("path")
        .rect(1, 1, STRIP_W - 2, STRIP_H - 2, {"border-radius": 7})
        .setColorFill(0.01, 0.05, 0.03, 0.86)
        .setColor(0.22, 1.0, 0.54, 0.82)
        .setStrokeLineWidth(1.4);

    var defTxt = "IAS -- | ALT -- | AGL -- | HDG --- | BNK -- | VS -- | FUEL --";

    stripShadow = r.createChild("text")
        .setText(defTxt)
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationMono-Bold.ttf")
        .setFontSize(13.5)
        .setColor(0.0, 0.0, 0.0, 0.92)
        .setTranslation((STRIP_W / 2.0) + 1.0, (STRIP_H / 2.0) + 1.0);

    stripTxt = r.createChild("text")
        .setText(defTxt)
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationMono-Bold.ttf")
        .setFontSize(13.5)
        .setColor(0.95, 1.0, 0.96, 1.0)
        .setTranslation(STRIP_W / 2.0, STRIP_H / 2.0);

    stripWin.hide();
    stripShown = 0;
};

var renderLandingCard = func {
    var rate = math.abs(tdVsFpm);
    var grade = "SMOOTH LANDING";
    var cr = 0.20; var cg = 1.0; var cb = 0.50;

    if (rate <= 85.0) {
        grade = "BUTTER! (PERFECT)";
        cr = 0.15; cg = 1.0; cb = 0.60;
    } elsif (rate <= 165.0) {
        grade = "SMOOTH LANDING";
        cr = 0.25; cg = 1.0; cb = 0.48;
    } elsif (rate <= 265.0) {
        grade = "GOOD LANDING";
        cr = 0.32; cg = 0.94; cb = 1.0;
    } elsif (rate <= 420.0) {
        grade = "FIRM LANDING";
        cr = 1.0; cg = 0.78; cb = 0.20;
    } else {
        grade = "HARD LANDING!";
        cr = 1.0; cg = 0.25; cb = 0.22;
    }

    cardBg.setColor(cr, cg, cb, 0.88);
    cardTitle.setColor(cr, cg, cb, 0.98)
             .setText("LANDING ANALYSIS  -  " ~ grade);
    cardLine1.setText(sprintf("VS: -%.0f fpm  |  G: %.2f G  |  IAS: %.0f kt",
                              rate, peakGVal, tdIasKt));
    cardLine2.setText(sprintf("%s   |   CENTERLINE: %s", tdRwyLabel, tdOffsetTxt));
};

var isAutolandActive = func {
    return getprop("/sim/autoland/active") ? 1 : 0;
};

var shouldShowCruiseStrip = func {
    if (isStandby() or !stripEnabled) return 0;
    var on = getprop(CRUISE_CFG_PROP);
    if (on == nil) on = 1;
    if (!on) return 0;
    # Dis kamerada da acik kalir (kullanici kapatana kadar!)
    return (isYokeContext() or isAutolandActive() or stripManualPin) ? 1 : 0;
};

var updateCruiseStrip = func {
    if (stripWin == nil) return;
    var show = shouldShowCruiseStrip();
    if (!show) {
        if (stripShown) { stripWin.hide(); stripShown = 0; }
        return;
    }
    if (!stripShown) { stripWin.show(); stripShown = 1; }

    var ias = getprop("/velocities/airspeed-kt") or 0.0;
    var alt = getprop("/position/altitude-ft") or 0.0;
    var agl = math.max(0.0, getprop("/position/altitude-agl-ft") or 0.0);
    var hdg = normdeg360(getprop("/orientation/heading-deg") or 0.0);
    var roll = getprop("/orientation/roll-deg") or 0.0;
    var rollStr = (math.abs(roll) < 0.5) ? "0.0°" : sprintf("%.1f°%s", math.abs(roll), (roll > 0.0) ? "R" : "L");
    var vs  = (getprop("/velocities/vertical-speed-fps") or 0.0) * 60.0;
    var fuel = getFuelPct();
    var fuelStr = (fuel >= 0.0) ? sprintf("%.0f%%", fuel) : "--";

    var line = sprintf("IAS %3.0fkt | ALT %5.0fft | AGL %4.0fft | HDG %03.0f° | BNK %-8s | VS %+5.0f | FUEL %s",
                       ias, alt, agl, hdg, rollStr, vs, fuelStr);
    stripShadow.setText(line);
    stripTxt.setText(line);
};

var step = func {
    if (isStandby()) return;
    updateCruiseStrip();

    var onGnd = isOnGround();
    var agl   = getprop("/position/altitude-agl-ft") or 0.0;
    var vsFpm = (getprop("/velocities/vertical-speed-fps") or 0.0) * 60.0;

    if (!onGnd) {
        airborneSec += STEP_DT;
        if (agl > maxFlightAgl) maxFlightAgl = agl;
        if (airborneSec >= 6.0 and maxFlightAgl >= 60.0) {
            wasAirborne = 1;
        }
        lastAirVsFpm = vsFpm;
    } else {
        if (wasAirborne) {
            # Gercek inis aninda dokunma verilerini yakala!
            wasAirborne = 0;
            var cardOn = getprop(LANDING_CFG_PROP);
            if (cardOn == nil) cardOn = 1;
            if (cardOn) {
                tdVsFpm  = (lastAirVsFpm < 0.0) ? lastAirVsFpm : vsFpm;
                tdIasKt  = getprop("/velocities/airspeed-kt") or 0.0;
                peakGVal = math.max(1.0, getPilotG());
                samplingPeakG = 1;
                peakGTimer = 0.65;
                var rInfo = findTouchdownRunwayInfo();
                tdRwyLabel  = rInfo[0];
                tdOffsetTxt = rInfo[1];
                cardTimer = CARD_HOLD_SEC;
                renderLandingCard();
                if (!cardShown) { cardWin.show(); cardShown = 1; }
            }
        }
        airborneSec = 0.0;
        maxFlightAgl = 0.0;
    }

    if (samplingPeakG) {
        var g = getPilotG();
        if (g > peakGVal) {
            peakGVal = g;
            renderLandingCard();
        }
        peakGTimer -= STEP_DT;
        if (peakGTimer <= 0.0) samplingPeakG = 0;
    }

    if (cardTimer > 0.0) {
        cardTimer -= STEP_DT;
        if (cardTimer <= 0.0 and cardShown) {
            cardWin.hide();
            cardShown = 0;
        }
    }
};

var isPanelShown = func {
    return shouldShowCruiseStrip() ? 1 : 0;
};

var setPanelMaster = func(on) {
    stripManualPin = on ? 1 : 0;
    stripEnabled = on ? 1 : 0;
    if (on) setprop(CRUISE_CFG_PROP, 1);
    updateCruiseStrip();
};

var onMasterChanged = func {
    if (isStandby()) {
        wasAirborne   = 0;
        airborneSec   = 0.0;
        maxFlightAgl  = 0.0;
        samplingPeakG = 0;
        cardTimer     = 0.0;
        if (cardShown) { cardWin.hide(); cardShown = 0; }
    }
    updateCruiseStrip();
};

# Alt + P: Tum aviyonik panelleri (Yoke HUD + Yaklasma HUD + Taktik Radar + Ust Seyir Seridi)
# tek tusla AYNI ANDA ac veya kapat!
var toggleAllPanels = func {
    var anyOn = isPanelShown();
    if (contains(globals, "yoke_hud") and contains(yoke_hud, "isPanelShown")) {
        if (yoke_hud.isPanelShown()) anyOn = 1;
    }
    if (contains(globals, "approach_hud") and contains(approach_hud, "isPanelShown")) {
        if (approach_hud.isPanelShown()) anyOn = 1;
    }
    if (contains(globals, "tactical_radar") and contains(tactical_radar, "isPanelShown")) {
        if (tactical_radar.isPanelShown()) anyOn = 1;
    }
    if (contains(globals, "autoland") and contains(autoland, "isPanelShown")) {
        if (autoland.isPanelShown()) anyOn = 1;
    }

    var target = (isStandby() or !anyOn) ? 1 : 0;
    if (isStandby()) setprop("/sim/autoflight/enabled", 1);
    setPanelMaster(target);
    if (contains(globals, "yoke_hud") and contains(yoke_hud, "setPanelMaster")) {
        yoke_hud.setPanelMaster(target);
    }
    if (contains(globals, "approach_hud") and contains(approach_hud, "setPanelMaster")) {
        approach_hud.setPanelMaster(target);
    }
    if (contains(globals, "tactical_radar") and contains(tactical_radar, "setPanelMaster")) {
        tactical_radar.setPanelMaster(target);
    }
    if (contains(globals, "autoland") and contains(autoland, "setPanelMaster")) {
        autoland.setPanelMaster(target);
    }
    if (contains(globals, "addon_mouse") and contains(addon_mouse, "showSuiteToast")) {
        addon_mouse.showSuiteToast(target ? "Panels: ON (Alt+P)" : "Panels: OFF (Alt+P)",
                                   target ? [0.22, 0.74, 0.97, 0.95] : [0.65, 0.72, 0.82, 0.90], 2.0);
    } else {
        gui.popupTip(target ? "ALL AVIONICS PANELS: ON (Alt+P)" : "ALL AVIONICS PANELS: OFF (Alt+P)", 2.0);
    }
};

var toggleCruiseStrip = func {
    if (isStandby()) { gui.popupTip("AddOn: Standby", 1.6); return; }
    var visNow = shouldShowCruiseStrip();
    if (!visNow) {
        stripManualPin = (!isYokeContext() and !isAutolandActive()) ? 1 : 0;
        stripEnabled = 1;
        setprop(CRUISE_CFG_PROP, 1);
        updateCruiseStrip();
        gui.popupTip("Top Cruise Strip: ON (Alt+K)", 1.6);
    } else {
        stripManualPin = 0;
        setprop(CRUISE_CFG_PROP, 0);
        updateCruiseStrip();
        gui.popupTip("Top Cruise Strip: OFF (Alt+K)", 1.6);
    }
};

var init = func {
    if (initialized) return;
    initialized = 1;

    var lNode = props.globals.getNode(LANDING_CFG_PROP);
    if (lNode == nil or lNode.getValue() == nil) {
        lNode = props.globals.initNode(LANDING_CFG_PROP, 1, "BOOL");
    }
    lNode.setAttribute("userarchive", 1);

    var cNode = props.globals.getNode(CRUISE_CFG_PROP);
    if (cNode == nil or cNode.getValue() == nil) {
        cNode = props.globals.initNode(CRUISE_CFG_PROP, 1, "BOOL");
    }
    cNode.setAttribute("userarchive", 1);

    lastNonGlanceMode = getprop("/devices/status/mice/mouse[0]/mode") or 0;
    if (lastNonGlanceMode == 3) lastNonGlanceMode = 0;

    createLandingCard();
    createCruiseStrip();

    setlistener("/devices/status/mice/mouse[0]/mode", func { updateCruiseStrip(); }, 0, 0);
    setlistener("/sim/autoland/active", func { updateCruiseStrip(); }, 0, 0);
    setlistener("/sim/current-view/internal", func { updateCruiseStrip(); }, 0, 0);
    setlistener("/sim/current-view/view-number", func { updateCruiseStrip(); }, 0, 0);
    setlistener("/sim/autoflight/enabled", onMasterChanged, 0, 0);
    setlistener(CRUISE_CFG_PROP, func { updateCruiseStrip(); }, 0, 0);
    setlistener("/sim/startup/xsize", func { positionWindows(); }, 0, 0);
    setlistener("/sim/signals/reinit", func(n) {
        if (n.getValue()) {
            wasAirborne = 0;
            airborneSec = 0.0;
            maxFlightAgl = 0.0;
            samplingPeakG = 0;
            cardTimer = 0.0;
        }
    }, 0, 0);

    mainTimer = maketimer(STEP_DT, step);
    mainTimer.start();

    print("flight_assist: loaded (Landing Analysis Card + Top Cruise Strip [Alt+K])");
};

setlistener("/sim/signals/fdm-initialized", func(n) {
    if (n.getValue()) init();
}, 1, 0);
