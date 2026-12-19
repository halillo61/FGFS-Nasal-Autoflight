# ==============================================================================
# AddOn-Tarzi Mouse Yoke Pro (Mode 1) + Ekran Sinir Tabanli Kamera (Mode 2 & 3)
# Ozellikler:
#  - Ucak tipine gore otomatik profil (GA / Jet / Helikopter)
#  - FPS'den bagimsiz gercek-dt hidrolik giris yumusatma filtresi (~60 Hz)
#  - Hiza duyarli yer taksisi / kalkis kosusu rudder'i
#  - Gaz modunda tekerlek ile ince gaz (%0.5 / %2 / %5), normalde trim
#  - Yoke kilit + gaz + savrulma onleyici yakalama (pickup) korumasi
#  - Kokpitte sag tik birakinca otomatik ortalama + TrackIR tarzi kafa egilmesi
#  - Kamera degisiminde dis kamera ofset sizintisi korumali G-Force kafa hissi
# ==============================================================================

var ROOT = "/sim/autoflight-mouse";

# --- Sabitler ---
var YOKE_PICKUP_RADIUS = 0.12;
var MID_DRAG_THRESHOLD = 6;
var VIEW_DEADZONE      = 0.02;
var VIEW_EDGE_MARGIN   = 0.05;
var VIEW_MAX_HEADING   = 150.0;
var VIEW_MAX_PITCH     = 70.0;
var VIEW_PITCH_LIMIT   = 75.0;
var COCKPIT_RESET_TIME = 0.18;
var SMOOTH_DT          = 0.016;   # ~60 Hz zamanlayici hedef periyodu
var MOTION_TAU         = 0.22;    # Pist yuksek frekansli titresimlerini suzen yumusak zaman sabiti

# --- Kalici Ayar Yardimcisi (autosave_2024_1.xml'e kaydedilir) ---
var initSetting = func(name, defVal, type) {
    var path = ROOT ~ "/" ~ name;
    var n = props.globals.getNode(path);
    if (n == nil or n.getValue() == nil) {
        n = props.globals.initNode(path, defVal, type);
    }
    n.setAttribute("userarchive", 1);
    return n;
};

var cfgProfileMode   = initSetting("profile-mode", "auto", "STRING");
var cfgDeadzone      = initSetting("deadzone", 0.03, "DOUBLE");
var cfgCurveCubic    = initSetting("curve-cubic", 0.60, "DOUBLE");
var cfgThrottleSens  = initSetting("throttle-sens", 1.6, "DOUBLE");
var cfgSmoothOn      = initSetting("smoothing-enabled", 1, "BOOL");
var cfgSmoothTau     = initSetting("smoothing-tau", 0.035, "DOUBLE");
var cfgGroundRudder  = initSetting("smart-ground-rudder", 1, "BOOL");
var cfgRudderCenter  = initSetting("rudder-autocenter", 1, "BOOL");
var cfgGlanceReset   = initSetting("cockpit-glance-reset", 1, "BOOL");
var cfgHeadLeanOn    = initSetting("head-lean-enabled", 0, "BOOL");
var cfgHeadLeanMaxM  = initSetting("head-lean-max-m", 0.14, "DOUBLE");
var cfgHeadMotionOn  = initSetting("head-motion-enabled", 0, "BOOL");

# --- Aktif Profil ve Dahili Durum ---
var detectedProfile  = "ga";
var activeProfile    = "ga";

var yokeLocked       = 0;
var yokePickup       = 0;
var pickupTargetX    = 0.0;
var pickupTargetY    = 0.0;
var lastYokeNormX    = 0.0;
var lastYokeNormY    = 0.0;

var midPressed       = 0;
var midDragged       = 0;
var midDownX         = 0;
var midDownY         = 0;
var midDownNormX     = 0.0;
var midDownNormY     = 0.0;
var lastThrottleY    = nil;
var lastMouseMode    = getprop("/devices/status/mice/mouse[0]/mode") or 0;
var wasRightLooking  = 0;

# Kamera kafa egilmesi & G-Force ofset takibi (gorunum numarasi izoleli)
var appliedHeadLean  = 0.0;
var leanViewNum      = -1;
var appliedMotionY   = 0.0;
var appliedMotionZ   = 0.0;
var motionViewNum    = -1;
var thumpOffsetY     = 0.0;
var prevOnGround     = 1;
var lastFwdSpdKt     = 0.0;
var motionPrimed     = 0;
var lastMotionSimSec = 0.0;
var lastSmoothRt     = 0.0;

# Hidrolik yumusatma hedef ve anlik degerleri
var targetAil        = 0.0;
var targetElev       = 0.0;
var targetRud        = 0.0;
var curAil           = 0.0;
var curElev          = 0.0;
var curRud           = 0.0;
var ailDirty         = 0;
var elevDirty        = 0;
var rudDirty         = 0;
var smoothTimer      = nil;

# --- Yardimci Fonksiyonlar ---

var normdeg180 = func(a) {
    while (a >= 180.0) a -= 360.0;
    while (a < -180.0) a += 360.0;
    return a;
};

var applyCurve = func(raw, deadzone, cCub) {
    raw = math.clamp(raw, -1.0, 1.0);
    deadzone = math.clamp(deadzone, 0.0, 0.20);
    cCub = math.clamp(cCub, 0.0, 0.90);
    var cLin = 1.0 - cCub;

    var a = math.abs(raw);
    if (a < deadzone) return 0.0;
    var scaled = (a - deadzone) / (1.0 - deadzone);
    var curved = cLin * scaled + cCub * (scaled * scaled * scaled);
    return raw < 0 ? -curved : curved;
};

var getMouseState = func {
    var x = getprop("/devices/status/mice/mouse[0]/x") or 0;
    var y = getprop("/devices/status/mice/mouse[0]/y") or 0;
    var w = getprop("/sim/startup/xsize") or 1920;
    var h = getprop("/sim/startup/ysize") or 1080;
    if (w <= 0) w = 1920;
    if (h <= 0) h = 1080;
    var nx = math.clamp(((x / w) - 0.5) * 2.0, -1.0, 1.0);
    var ny = math.clamp((0.5 - (y / h)) * 2.0, -1.0, 1.0);
    return [nx, ny, x, y, w, h];
};

var isFlightControlsFrozen = func {
    if (getprop("/sim/autoland/active")) return 1;
    if (getprop("/sim/autotaxi/active")) return 1;
    if (!getprop("/sim/freeze-mouse-flight-controls-on-pause")) return 0;
    return (getprop("/sim/replay/replay-state") or 0) or (getprop("/sim/freeze/master") or 0);
};

var isCockpitView = func {
    if (getprop("/sim/current-view/internal")) return 1;
    return (getprop("/sim/current-view/view-number") or -1) == 0;
};

var getCurrentViewNumber = func {
    var vn = getprop("/sim/current-view/view-number");
    return (vn != nil) ? vn : -1;
};

var isOnGround = func {
    if (getprop("/gear/gear[0]/wow")) return 1;
    if (getprop("/gear/gear[1]/wow")) return 1;
    if (getprop("/gear/gear[2]/wow")) return 1;
    return 0;
};

var syncSmoothedFromProps = func {
    curAil     = getprop("/controls/flight/aileron") or 0.0;
    curElev    = getprop("/controls/flight/elevator") or 0.0;
    curRud     = getprop("/controls/flight/rudder") or 0.0;
    targetAil  = curAil;
    targetElev = curElev;
    targetRud  = curRud;
    ailDirty   = 0;
    elevDirty  = 0;
    rudDirty   = 0;
};

# --- Ucak Tipi Otomatik Profil Algilama ---

var containsAny = func(str, list) {
    if (str == nil) return 0;
    var low = string.lc(str);
    foreach (var k; list) {
        if (find(k, low) >= 0) return 1;
    }
    return 0;
};

var detectAircraftProfile = func {
    var ac = getprop("/sim/aircraft") or "";
    var desc = getprop("/sim/description") or "";
    var combined = ac ~ " " ~ desc;

    # 0) Genel Havacilik (GA) / Pistonlu Ucak kontrolu ("Cessna 172P Skyhawk" icindeki "hawk" kelimesini jet sanmamak icin once kontrol et!)
    if (containsAny(combined, ["c172", "cessna", "skyhawk", "yak", "sf260", "sf.260"])) {
        return "ga";
    }

    # 1) Savas Jeti kontrolu (F-16 gibi ucaklar MP icin /rotors dugumunu kullanabiliyor)
    if (containsAny(combined, ["f16", "f-16", "f15", "f-15", "f14", "f-14", "f18", "f-18",
                               "f22", "f-22", "f35", "f-35", "mig", "su-27", "su27", "su30",
                               "typhoon", "eurofighter", "rafale", "viggen", "jas39", "mirage",
                               "m2000", "a-10", "a10", "t-38", "t38", "hawk", "fighter"])) {
        return "jet";
    }

    # 2) Helikopter kontrolu (isim, tag veya gercek rotor RPM'i)
    var tagsNode = props.globals.getNode("/sim/tags");
    if (tagsNode != nil) {
        foreach (var t; tagsNode.getChildren("tag")) {
            var tv = string.lc(t.getValue() or "");
            if (tv == "helicopter" or tv == "rotorcraft") return "heli";
            if (tv == "fighter" or tv == "jet") return "jet";
        }
    }

    if (props.globals.getNode("/engines/engine[0]/afterburner") != nil) {
        return "jet";
    }

    if (containsAny(combined, ["uh60", "uh-60", "ch53", "ch-53", "bo105", "ec135",
                               "r44", "r22", "bell", "huey", "uh1", "uh-1", "ah1",
                               "as350", "alouette", "s76", "h145", "mi-8", "mi-24", "helicopter"]) or
        props.globals.getNode("/rotors/main/rpm") != nil or
        props.globals.getNode("/rotors/tail/rpm") != nil) {
        return "heli";
    }

    return "ga";
};

var applyProfilePreset = func(prof, updateSettings = 0) {
    activeProfile = prof;
    if (!updateSettings) return;

    if (prof == "heli") {
        cfgDeadzone.setDoubleValue(0.02);
        cfgCurveCubic.setDoubleValue(0.72);
        cfgRudderCenter.setBoolValue(0);
    } elsif (prof == "jet") {
        cfgDeadzone.setDoubleValue(0.025);
        cfgCurveCubic.setDoubleValue(0.50);
        cfgRudderCenter.setBoolValue(1);
    } else {
        cfgDeadzone.setDoubleValue(0.03);
        cfgCurveCubic.setDoubleValue(0.60);
        cfgRudderCenter.setBoolValue(1);
    }
};

var refreshProfile = func(applyPreset = 0) {
    detectedProfile = detectAircraftProfile();
    var mode = cfgProfileMode.getValue() or "auto";
    if (mode == "auto") {
        activeProfile = detectedProfile;
        if (applyPreset) applyProfilePreset(activeProfile, 1);
    } else {
        activeProfile = mode;
        if (applyPreset) applyProfilePreset(activeProfile, 1);
    }
};

var getEffectiveDeadzone = func {
    var mode = cfgProfileMode.getValue() or "auto";
    var dz = cfgDeadzone.getValue();
    if (dz == nil) dz = 0.03;
    if (mode == "auto") {
        if (activeProfile == "heli") return math.clamp(dz * 0.75, 0.0, 0.12);
        if (activeProfile == "jet")  return math.clamp(dz * 0.85, 0.0, 0.12);
    }
    return dz;
};

var getEffectiveCubic = func {
    var mode = cfgProfileMode.getValue() or "auto";
    var base = cfgCurveCubic.getValue();
    if (base == nil) base = 0.60;
    if (mode == "auto") {
        if (activeProfile == "heli") return math.clamp(base + 0.12, 0.0, 0.88);
        if (activeProfile == "jet")  return math.clamp(base - 0.10, 0.0, 0.88);
    }
    return base;
};

var isHoverModeActive = func {
    if ((getprop("/fdm/jsbsim/fcs/auto-hover-cmd") or 0) > 0.5) return 1;
    if ((getprop("/fdm/jsbsim/fcs/stovl-blend") or 0) > 0.5) return 1;
    return 0;
};

var getEffectiveRudderAutoCenter = func {
    if (isHoverModeActive()) return 0;
    var mode = cfgProfileMode.getValue() or "auto";
    if (mode == "auto" and activeProfile == "heli") return 0;
    return cfgRudderCenter.getBoolValue();
};

var getProfileLabel = func {
    if (activeProfile == "heli") return "Helicopter";
    if (activeProfile == "jet")  return "Fighter Jet";
    return "General Aviation";
};

# --- Yoke Yakalama (Pickup) Korumasi ---

var armYokePickupIfNeeded = func(targetX, targetY, notify) {
    var m = getMouseState();
    pickupTargetX = targetX;
    pickupTargetY = targetY;
    if (math.abs(m[0] - targetX) > YOKE_PICKUP_RADIUS or
        math.abs(m[1] - targetY) > YOKE_PICKUP_RADIUS) {
        yokePickup = 1;
        if (notify) {
            gui.popupTip("Center cursor to engage yoke", 2.0);
        }
    } else {
        yokePickup = 0;
        syncSmoothedFromProps();
        if (notify) {
            gui.popupTip("Yoke Active", 1.2);
        }
    }
};

var checkYokePickup = func(nx, ny) {
    if (!yokePickup) return 1;
    if (math.abs(nx - pickupTargetX) <= YOKE_PICKUP_RADIUS and
        math.abs(ny - pickupTargetY) <= YOKE_PICKUP_RADIUS) {
        yokePickup = 0;
        syncSmoothedFromProps();
        gui.popupTip("Yoke Active", 1.2);
        return 1;
    }
    return 0;
};

var checkMidDrag = func(x, y) {
    if (!midPressed) return;
    if (math.abs(x - midDownX) >= MID_DRAG_THRESHOLD or math.abs(y - midDownY) >= MID_DRAG_THRESHOLD) {
        midDragged = 1;
    }
};

# --- Gaz (Throttle) Kontrolu ---

var stepThrottle = func(delta) {
    if (delta == 0.0) return;
    var moved = 0;

    if (contains(globals, "controls") and contains(controls, "engines")) {
        foreach (var e; controls.engines) {
            if (e.selected != nil and !e.selected.getValue()) continue;
            var t = e.controls.getNode("throttle");
            if (t != nil) {
                var val = math.clamp((t.getValue() or 0.0) + delta, 0.0, 1.0);
                t.setDoubleValue(val);
                moved = 1;
            }
        }
    }

    if (!moved) {
        var cur = getprop("/controls/engines/engine[0]/throttle") or 0.0;
        setprop("/controls/engines/engine[0]/throttle", math.clamp(cur + delta, 0.0, 1.0));
    }
};

var adjustThrottle = func(y, h) {
    if (lastThrottleY == nil) {
        lastThrottleY = y;
        return;
    }
    var dy = y - lastThrottleY;
    lastThrottleY = y;
    if (dy == 0) return;

    var sens = cfgThrottleSens.getValue() or 1.6;
    stepThrottle(-(dy / h) * sens);
};

# --- Hiza Duyarli Yer Rudder'i (Taksi / Kalkis Kosusu) ---

var scaleRudderForGround = func(val) {
    if (!cfgGroundRudder.getBoolValue()) return val;
    if (!isOnGround()) return val;

    var gs = getprop("/velocities/groundspeed-kt") or 0.0;
    if (gs <= 20.0) return val;
    var t = math.clamp((gs - 20.0) / 70.0, 0.0, 1.0);
    var scale = 1.0 - (0.62 * t); # 20 kt: %100 -> 90+ kt: %38 (pistte savrulmayi onler)
    return val * scale;
};

# --- Dinamik Kokpit G-Force, Ivme & Inis Kafa Hissi ---

# restoreCurrent = 1 ise yalnizca ofsetin uygulandigi AYNI kokpit kamerasindan geri al;
# kamera degistiyse yeni (dis) kameranin ofsetine dokunmadan sadece dahili durumu sifirla!
var clearHeadMotion = func(restoreCurrent = 1) {
    var curVn = getCurrentViewNumber();
    if (restoreCurrent and isCockpitView() and motionViewNum >= 0 and curVn == motionViewNum) {
        if (math.abs(appliedMotionY) > 0.0001) {
            var cy = getprop("/sim/current-view/y-offset-m") or 0.0;
            setprop("/sim/current-view/y-offset-m", cy - appliedMotionY);
        }
        if (math.abs(appliedMotionZ) > 0.0001) {
            var cz = getprop("/sim/current-view/z-offset-m") or 0.0;
            setprop("/sim/current-view/z-offset-m", cz - appliedMotionZ);
        }
    }
    appliedMotionY   = 0.0;
    appliedMotionZ   = 0.0;
    thumpOffsetY     = 0.0;
    motionViewNum    = -1;
    motionPrimed     = 0;
    lastMotionSimSec = 0.0;
};

var updateHeadMotion = func {
    var paused = (getprop("/sim/replay/replay-state") or 0) or (getprop("/sim/freeze/master") or 0);
    var inCockpit = isCockpitView();
    var curVn = getCurrentViewNumber();

    if (!inCockpit) {
        # Dis kameraya gecildiyse yeni kameranin ofsetine dokunma
        clearHeadMotion(0);
        prevOnGround = isOnGround();
        return;
    }

    if (!cfgHeadMotionOn.getBoolValue() or paused) {
        clearHeadMotion(1);
        prevOnGround = isOnGround();
        return;
    }

    # Farkli bir ic gorunume gecildiyse eski ofseti yeni gorunume tasima
    if (motionViewNum >= 0 and curVn != motionViewNum) {
        clearHeadMotion(0);
    }
    motionViewNum = curVn;

    var nowSim = getprop("/sim/time/elapsed-sec") or 0.0;
    var curSpd = getprop("/velocities/groundspeed-kt") or 0.0;
    var onGnd  = isOnGround();

    if (!motionPrimed) {
        motionPrimed     = 1;
        lastMotionSimSec = nowSim;
        lastFwdSpdKt     = curSpd;
        prevOnGround     = onGnd;
        return;
    }

    var rawSimDt = nowSim - lastMotionSimSec;
    if (rawSimDt <= 0.0005) return;
    lastMotionSimSec = nowSim;
    var simDt = math.clamp(rawSimDt, 0.004, 0.12);

    if (onGnd and !prevOnGround) {
        var vsFpm = math.abs((getprop("/velocities/vertical-speed-fps") or 0.0) * 60.0);
        thumpOffsetY = -math.clamp(vsFpm / 14000.0, 0.004, 0.018);
    }
    prevOnGround = onGnd;

    # Tekerlek dokunma darbesini FPS'den bagimsiz yumusakca sonumle
    if (math.abs(thumpOffsetY) > 0.0004) {
        thumpOffsetY *= math.exp(-simDt / MOTION_TAU);
    } else {
        thumpOffsetY = 0.0;
    }

    # Dikey G-kuvveti cokus hissi (yerde pist titresimi kisilmis, havada dogal G hissi)
    var gLoad = getprop("/accelerations/pilot-g");
    if (gLoad == nil) {
        var az = getprop("/accelerations/pilot/z-accel-fps_sec");
        gLoad = (az != nil) ? (-az / 32.174) : 1.0;
    }
    var gScale  = onGnd ? 0.0025 : 0.008;
    var targetY = math.clamp(-(gLoad - 1.0) * gScale, -0.025, 0.015) + thumpOffsetY;

    # Ileri ivmelenme / frenleme hissi (+z = geri koltuga yaslanma)
    var dv = (curSpd - lastFwdSpdKt) / simDt;  # kt/sn
    lastFwdSpdKt = curSpd;
    var targetZ = math.clamp(dv * 0.0009, -0.014, 0.018);

    var alpha = 1.0 - math.exp(-simDt / MOTION_TAU);
    var newY = appliedMotionY + ((targetY - appliedMotionY) * alpha);
    var newZ = appliedMotionZ + ((targetZ - appliedMotionZ) * alpha);

    if (math.abs(newY - appliedMotionY) > 0.0001) {
        var cy = getprop("/sim/current-view/y-offset-m") or 0.0;
        setprop("/sim/current-view/y-offset-m", cy - appliedMotionY + newY);
        appliedMotionY = newY;
    }
    if (math.abs(newZ - appliedMotionZ) > 0.0001) {
        var cz = getprop("/sim/current-view/z-offset-m") or 0.0;
        setprop("/sim/current-view/z-offset-m", cz - appliedMotionZ + newZ);
        appliedMotionZ = newZ;
    }
};

