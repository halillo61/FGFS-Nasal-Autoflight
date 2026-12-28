# --- Force Trim (Alt + T veya Mode 1 Shift + Orta Tik) ---

var onForceTrim = func {
    if (isFlightControlsFrozen()) return;
    var curE = getprop("/controls/flight/elevator") or 0.0;
    var curT = getprop("/controls/flight/elevator-trim") or 0.0;
    var newT = math.clamp(curT + (curE * 0.85), -1.0, 1.0);
    setprop("/controls/flight/elevator-trim", newT);

    elevDirty = 0;
    targetElev = 0.0;
    curElev = 0.0;
    interpolate("/controls/flight/elevator", 0.0, 0.14);
    lastYokeNormY = 0.0;

    if ((getprop("/devices/status/mice/mouse[0]/mode") or 0) == 1 and !yokeLocked) {
        armYokePickupIfNeeded(lastYokeNormX, 0.0, 0);
    }
    gui.popupTip(sprintf("Force Trim: %+.0f%%", newT * 100.0), 1.6);
};

var resetTrim = func {
    if (isFlightControlsFrozen()) return;
    interpolate("/controls/flight/elevator-trim", 0.0, 0.18);
    interpolate("/controls/flight/aileron-trim", 0.0, 0.18);
    gui.popupTip("TRIM RESET (0%)", 1.5);
};

var onAutopilotReleased = func {
    yokeLocked = 0;
    yokePickup = 0;
    lastThrottleY = nil;
    syncSmoothedFromProps();
};

# --- Hidrolik Giris Yumusatma Filtresi (~60 Hz, FPS'den Bagimsiz) ---

var smoothStep = func {
    var nowRt = systime();
    var realDt = (lastSmoothRt > 0.0) ? math.clamp(nowRt - lastSmoothRt, 0.004, 0.12) : SMOOTH_DT;
    lastSmoothRt = nowRt;

    updateHeadMotion();

    if (!cfgSmoothOn.getBoolValue()) return;
    if ((getprop("/devices/status/mice/mouse[0]/mode") or 0) != 1) return;
    if (yokeLocked or yokePickup or isFlightControlsFrozen()) return;

    var tau = math.clamp(cfgSmoothTau.getValue() or 0.035, 0.005, 0.15);
    var alpha = 1.0 - math.exp(-realDt / tau);

    if (ailDirty) {
        curAil += (targetAil - curAil) * alpha;
        if (math.abs(targetAil - curAil) < 0.0008) {
            curAil = targetAil;
            ailDirty = 0;
        }
        setprop("/controls/flight/aileron", curAil);
    }

    if (elevDirty) {
        curElev += (targetElev - curElev) * alpha;
        if (math.abs(targetElev - curElev) < 0.0008) {
            curElev = targetElev;
            elevDirty = 0;
        }
        setprop("/controls/flight/elevator", curElev);
    }

    if (rudDirty) {
        curRud += (targetRud - curRud) * alpha;
        if (math.abs(targetRud - curRud) < 0.0008) {
            curRud = targetRud;
            rudDirty = 0;
        }
        setprop("/controls/flight/rudder", curRud);
    }
};

# --- MODE 1: AddOn Tarzi Mouse Yoke + Gaz + Ince Tekerlek ---

var onYokeX = func {
    var m = getMouseState();
    if (getprop("/devices/status/mice/mouse[0]/button[1]")) {
        checkMidDrag(m[2], m[3]);
        return;
    }
    if (yokeLocked or isFlightControlsFrozen()) return;
    if (!checkYokePickup(m[0], m[1])) return;

    lastYokeNormX = m[0];
    var val = applyCurve(m[0], getEffectiveDeadzone(), getEffectiveCubic());
    if (getprop("/devices/status/mice/mouse[0]/button[0]")) {
        val = scaleRudderForGround(val);
        if (cfgSmoothOn.getBoolValue()) {
            targetRud = val;
            rudDirty = 1;
        } else {
            curRud = val;
            targetRud = val;
            setprop("/controls/flight/rudder", val);
        }
    } else {
        if (cfgSmoothOn.getBoolValue()) {
            targetAil = val;
            ailDirty = 1;
        } else {
            curAil = val;
            targetAil = val;
            setprop("/controls/flight/aileron", val);
        }
    }
};

var onYokeY = func {
    if (isFlightControlsFrozen()) return;

    var m = getMouseState();

    # 1) Orta tus basili surukleniyorsa: anlik throttle
    if (getprop("/devices/status/mice/mouse[0]/button[1]")) {
        checkMidDrag(m[2], m[3]);
        if (midDragged) {
            adjustThrottle(m[3], m[5]);
        } else {
            lastThrottleY = m[3];
        }
        return;
    }

    # 2) Orta tikla kilitlendiyse: fare yukari/asagi = throttle
    if (yokeLocked) {
        adjustThrottle(m[3], m[5]);
        return;
    }

    if (!checkYokePickup(m[0], m[1])) return;

    # 3) Normal ucus: Y ekseni = elevator
    lastYokeNormY = m[1];
    var btn0 = getprop("/devices/status/mice/mouse[0]/button[0]") or 0;
    if (!btn0 or getprop("/sim/mouse/mouse-rudder-elevator")) {
        var val = applyCurve(m[1], getEffectiveDeadzone(), getEffectiveCubic());
        if (cfgSmoothOn.getBoolValue()) {
            targetElev = val;
            elevDirty = 1;
        } else {
            curElev = val;
            targetElev = val;
            setprop("/controls/flight/elevator", val);
        }
    }
};

# Mode 1 Tekerlek: Gaz modunda ince gaz (%0.5 / %2 / %5), normalde Elevator Trim
var onYokeWheel = func(dir, mode) {
    if (isFlightControlsFrozen()) return;

    var inThrottle = yokeLocked or (getprop("/devices/status/mice/mouse[0]/button[1]") or 0);
    if (inThrottle) {
        var step = 0.02;            # Normal: %2
        if (mode == "fine") step = 0.005;   # Alt: %0.5
        if (mode == "fast") step = 0.05;    # Shift: %5
        stepThrottle(dir * step);
    } else {
        var trimStep = 0.001;
        if (mode == "fine") trimStep = 0.0001;
        if (mode == "fast") trimStep = 0.01;
        controls.adjElevatorTrimWithFactor(dir * trimStep);
    }
};

var onYokeLeftUp = func {
    if (getEffectiveRudderAutoCenter() and !isFlightControlsFrozen()) {
        rudDirty = 0;
        targetRud = 0.0;
        curRud = 0.0;
        interpolate("/controls/flight/rudder", 0, 0.2);
    }
};

var onYokeMiddleDown = func {
    if (isFlightControlsFrozen()) return;
    var m = getMouseState();
    midPressed = 1;
    midDragged = 0;
    midDownX = m[2];
    midDownY = m[3];
    midDownNormX = lastYokeNormX;
    midDownNormY = lastYokeNormY;
    lastThrottleY = m[3];
};

var onYokeMiddleUp = func {
    if (!midPressed or isFlightControlsFrozen()) {
        midPressed = 0;
        midDragged = 0;
        return;
    }
    var wasDragged = midDragged;
    midPressed = 0;
    midDragged = 0;

    if (wasDragged) {
        if (!yokeLocked) {
            lastThrottleY = nil;
            armYokePickupIfNeeded(midDownNormX, midDownNormY, 1);
        }
        return;
    }

    yokeLocked = !yokeLocked;
    if (yokeLocked) {
        yokePickup = 0;
        ailDirty = 0; elevDirty = 0; rudDirty = 0;
        targetAil = 0.0; targetElev = 0.0;
        curAil = 0.0; curElev = 0.0;
        interpolate("/controls/flight/aileron", 0, 0.15);
        interpolate("/controls/flight/elevator", 0, 0.15);
        if (!isHoverModeActive()) {
            targetRud = 0.0; curRud = 0.0;
            interpolate("/controls/flight/rudder", 0, 0.15);
        }
        lastYokeNormX = 0.0;
        lastYokeNormY = 0.0;
        lastThrottleY = getprop("/devices/status/mice/mouse[0]/y") or 0;
        gui.popupTip("YOKE LOCKED | Throttle: Mouse or Scroll", 2.0);
    } else {
        lastThrottleY = nil;
        armYokePickupIfNeeded(0.0, 0.0, 1);
    }
};

# --- MODE 2 & MODE 3: Ekran Sinir Tabanli Kamera + TrackIR Kafa Egilmesi ---

var getBaseViewConfig = func {
    var h = 0.0;
    var p = 0.0;
    var r = 0.0;
    var x = 0.0;
    if (contains(globals, "view") and view.current != nil) {
        var cfg = view.current.getNode("config");
        if (cfg != nil) {
            var hn = cfg.getNode("heading-offset-deg");
            var pn = cfg.getNode("pitch-offset-deg");
            var rn = cfg.getNode("roll-offset-deg");
            var xn = cfg.getNode("x-offset-m");
            if (hn != nil and hn.getValue() != nil) h = hn.getValue();
            if (pn != nil and pn.getValue() != nil) p = pn.getValue();
            if (rn != nil and rn.getValue() != nil) r = rn.getValue();
            if (xn != nil and xn.getValue() != nil) x = xn.getValue();
        }
    }
    return [h, p, r, x];
};

# Ucak kendi dahili pilot_view_limiter kafa kaydirmasina sahipse (or. F-16) cakisma yapma
var hasBuiltInHeadLean = func {
    if (contains(globals, "view") and view.current != nil) {
        var lim = view.current.getNode("config/limits");
        if (lim != nil) {
            var lx = lim.getNode("left/x-offset-max-m");
            var rx = lim.getNode("right/x-offset-max-m");
            if ((lx != nil and math.abs(lx.getValue() or 0) > 0.001) or
                (rx != nil and math.abs(rx.getValue() or 0) > 0.001)) {
                return 1;
            }
        }
    }
    return 0;
};

var leanBaseX = nil;
var viewResetToken  = 0;
var viewResetEndSec = 0.0;

var cancelViewReset = func(viewChanged = 0) {
    viewResetToken += 1;
    if (systime() > viewResetEndSec) return;
    viewResetEndSec = 0.0;
    interpolate("/sim/current-view/heading-offset-deg");
    interpolate("/sim/current-view/pitch-offset-deg");
    if (viewChanged) interpolate("/sim/current-view/roll-offset-deg");
    if (leanBaseX != nil) {
        interpolate("/sim/current-view/x-offset-m");
        if (!viewChanged and leanViewNum == getCurrentViewNumber()) {
            setprop("/sim/current-view/x-offset-m", leanBaseX);
        }
    }
};

var scheduleViewReset = func {
    viewResetToken += 1;
    var tok = viewResetToken;
    settimer(func { if (tok == viewResetToken) resetCockpitViewSmooth(); }, 0, 1);
};

var resetCockpitViewSmooth = func {
    if (!isCockpitView()) return;
    viewResetEndSec = systime() + COCKPIT_RESET_TIME + 0.25;
    var base = getBaseViewConfig();
    var curH = getprop("/sim/current-view/heading-offset-deg") or 0.0;
    var diff = normdeg180(curH - base[0]);
    setprop("/sim/current-view/heading-offset-deg", base[0] + diff);
    interpolate("/sim/current-view/heading-offset-deg", base[0], COCKPIT_RESET_TIME);
    interpolate("/sim/current-view/pitch-offset-deg", base[1], COCKPIT_RESET_TIME);
    interpolate("/sim/current-view/roll-offset-deg", base[2], COCKPIT_RESET_TIME);

    # Yalnizca ayni gorunumde bizim ekledigimiz kafa kaymasini geri al (drift-free)
    var curVn = getCurrentViewNumber();
    if (leanBaseX != nil and leanViewNum == curVn) {
        var targetX = leanBaseX;
        appliedHeadLean = 0.0;
        interpolate("/sim/current-view/x-offset-m", targetX, COCKPIT_RESET_TIME);
    } else {
        appliedHeadLean = 0.0;
        leanBaseX = nil;
        leanViewNum = -1;
    }
};

var rmbFromYoke  = 0;
var lastRelViewX = nil;
var lastRelViewY = nil;

var isRelativeLook = func {
    var mode = getprop("/devices/status/mice/mouse[0]/mode") or 0;
    if (mode == 3) return !rmbFromYoke;
    return mode == 0;
};

var onViewX = func {
    if (getprop("/devices/status/mice/mouse[0]/button[0]")) return;
    if (getprop("/devices/status/mice/mouse[0]/button[1]")) return;
    if (getprop("/devices/status/mice/mouse[0]/button[2]")) wasRightLooking = 1;

    var m = getMouseState();
    if (isRelativeLook()) {
        if (lastRelViewX != nil) {
            var dx = m[2] - lastRelViewX;
            var curH = getprop("/sim/current-view/heading-offset-deg") or 0.0;
            setprop("/sim/current-view/heading-offset-deg", math.mod(curH - (dx * 0.25) + 360.0, 360.0));
        }
        lastRelViewX = m[2];
        return;
    }

    var span = 0.5 - VIEW_EDGE_MARGIN;
    var nx = math.clamp(((m[2] / m[4]) - 0.5) / span, -1.0, 1.0);
    var curved = applyCurve(nx, VIEW_DEADZONE, 0.0);
    var base = getBaseViewConfig();
    var relH = -(curved * VIEW_MAX_HEADING);
    var heading = math.mod(base[0] + relH + 360.0, 360.0);
    setprop("/sim/current-view/heading-offset-deg", heading);

    # TrackIR tarzi dinamik kafa egilmesi (sadece ucagin kendi pilot_view_limiter'i yoksa!)
    if (cfgHeadLeanOn.getBoolValue() and isCockpitView() and !hasBuiltInHeadLean()) {
        var curVn = getCurrentViewNumber();
        if (leanViewNum < 0 or curVn != leanViewNum) {
            appliedHeadLean = 0.0;
            leanBaseX = getprop("/sim/current-view/x-offset-m") or base[3];
            leanViewNum = curVn;
        } elsif (leanBaseX == nil) {
            leanBaseX = (getprop("/sim/current-view/x-offset-m") or base[3]) - appliedHeadLean;
        }

        var absH = math.abs(relH);
        var newLean = 0.0;
        if (absH > 65.0) {
            var frac = math.clamp((absH - 65.0) / 85.0, 0.0, 1.0);
            var maxM = math.clamp(cfgHeadLeanMaxM.getValue() or 0.14, 0.0, 0.25);
            # Sola bakis (relH > 0) -> kafa sola (-x); saga bakis (relH < 0) -> kafa saga (+x)
            newLean = (relH > 0) ? -(frac * maxM) : (frac * maxM);
        }
        if (math.abs(newLean - appliedHeadLean) > 0.0005) {
            setprop("/sim/current-view/x-offset-m", leanBaseX + newLean);
            appliedHeadLean = newLean;
        }
    }
};

var onViewY = func {
    if (getprop("/devices/status/mice/mouse[0]/button[0]")) return;
    if (getprop("/devices/status/mice/mouse[0]/button[1]")) return;
    if (getprop("/devices/status/mice/mouse[0]/button[2]")) wasRightLooking = 1;

    var m = getMouseState();
    if (isRelativeLook()) {
        if (lastRelViewY != nil) {
            var dy = m[3] - lastRelViewY;
            var curP = getprop("/sim/current-view/pitch-offset-deg") or 0.0;
            setprop("/sim/current-view/pitch-offset-deg", math.clamp(curP - (dy * 0.25), -VIEW_PITCH_LIMIT, VIEW_PITCH_LIMIT));
        }
        lastRelViewY = m[3];
        return;
    }

    var span = 0.5 - VIEW_EDGE_MARGIN;
    var ny = math.clamp((0.5 - (m[3] / m[5])) / span, -1.0, 1.0);
    var curved = applyCurve(ny, VIEW_DEADZONE, 0.0);
    var base = getBaseViewConfig();
    var pitch = math.clamp(base[1] + (curved * VIEW_MAX_PITCH), -VIEW_PITCH_LIMIT, VIEW_PITCH_LIMIT);
    setprop("/sim/current-view/pitch-offset-deg", pitch);
};

# --- Dinleyiciler ve Baslatma ---
# --- Master Standby & Non-Intrusive Stock Mouse Pass-Through ---

var stockMouseBackup = nil;
var customMouseApplied = 0;
var mouseMenuPinned = 0;

var isAddonEnabled = func {
    var v = getprop("/sim/autoflight/enabled");
    return (v == nil) ? 1 : (v ? 1 : 0);
};

var isMouseEnabled = func {
    if (!isAddonEnabled()) return 0;
    var v = getprop(ROOT ~ "/enabled");
    return (v == nil) ? 0 : (v ? 1 : 0);
};

var isMouseActive = func {
    return isMouseEnabled() and customMouseApplied;
};

var backupStockMouseModes = func {
    if (stockMouseBackup != nil) return;
    stockMouseBackup = props.Node.new();
    for (var m = 1; m <= 3; m += 1) {
        var srcNode = props.globals.getNode("/input/mice/mouse[0]/mode[" ~ m ~ "]", 0);
        if (srcNode != nil) {
            var dst = stockMouseBackup.getNode("mode[" ~ m ~ "]", 1);
            props.copy(srcNode, dst);
        }
    }
};

var inputReinitPending = 0;
var scheduleInputReinit = func {
    if (inputReinitPending) return;
    inputReinitPending = 1;
    settimer(func {
        inputReinitPending = 0;
        fgcommand("reinit", props.Node.new({"subsystem": "input"}));
    }, 0, 1);
};

var resetMouseInputState = func {
    yokeLocked = 0; yokePickup = 0;
    midPressed = 0; midDragged = 0;
    lastThrottleY = nil;
    lastYokeNormX = 0.0; lastYokeNormY = 0.0;
    wasRightLooking = 0; rmbFromYoke = 0;
    lastRelViewX = nil; lastRelViewY = nil;
    ailDirty = 0; elevDirty = 0; rudDirty = 0;
    lastMouseMode = getprop("/devices/status/mice/mouse[0]/mode") or 0;
};

var applyCustomMouseModes = func {
    if (customMouseApplied) return;
    backupStockMouseModes();
    var base = globals["nasal_autoflight_base_path"];
    if (base == nil) return;
    var xmlPath = base ~ "/Systems/addon-mouse-modes.xml";
    var tmp = io.read_properties(xmlPath);
    if (tmp == nil or tmp.getNode("input/mice/mouse[0]/mode[1]", 0) == nil) {
        print("addon_mouse: ERROR could not read ", xmlPath, " (stock mouse kept)");
        return;
    }
    for (var m = 1; m <= 3; m += 1) {
        var newMode = tmp.getNode("input/mice/mouse[0]/mode[" ~ m ~ "]", 0);
        if (newMode != nil) {
            var dst = props.globals.getNode("/input/mice/mouse[0]/mode[" ~ m ~ "]", 1);
            dst.removeChildren();
            props.copy(newMode, dst);
            var saved = (stockMouseBackup != nil) ? stockMouseBackup.getNode("mode[" ~ m ~ "]", 0) : nil;
            if (saved != nil) {
                foreach (var bi; [0, 2, 3, 4]) {
                    if (newMode.getNode("button[" ~ bi ~ "]", 0) == nil) {
                        var sb = saved.getNode("button[" ~ bi ~ "]", 0);
                        if (sb != nil) props.copy(sb, dst.getNode("button[" ~ bi ~ "]", 1));
                    }
                }
            }
        }
    }
    customMouseApplied = 1;
    resetMouseInputState();
    scheduleInputReinit();
};

var restoreStockMouseModes = func {
    if (!customMouseApplied or stockMouseBackup == nil) return;
    for (var m = 1; m <= 3; m += 1) {
        var saved = stockMouseBackup.getNode("mode[" ~ m ~ "]", 0);
        if (saved != nil) {
            var dst = props.globals.getNode("/input/mice/mouse[0]/mode[" ~ m ~ "]", 1);
            dst.removeChildren();
            props.copy(saved, dst);
        }
    }
    customMouseApplied = 0;
    resetMouseInputState();
    scheduleInputReinit();
};

var syncMouseActiveState = func {
    if (isMouseEnabled()) {
        applyCustomMouseModes();
        if (isMouseActive()) {
            syncSmoothedFromProps();
            lastSmoothRt = systime();
            if (smoothTimer == nil) {
                smoothTimer = maketimer(SMOOTH_DT, smoothStep);
            }
            smoothTimer.start();
        }
    } else {
        if (smoothTimer != nil) smoothTimer.stop();
        clearHeadMotion(1);
        if (appliedHeadLean != 0.0 and leanBaseX != nil and leanViewNum == getCurrentViewNumber()) {
            setprop("/sim/current-view/x-offset-m", leanBaseX);
        }
        appliedHeadLean = 0.0;
        leanViewNum = -1;
        restoreStockMouseModes();
    }
};


# --- Suite-Style Canvas Toast & Mouse Mode Badge ---

var toastWin   = nil;
var toastBg    = nil;
var toastTxt   = nil;
var toastTimer = nil;

var getMouseModeBadge = func {
    if (!isAddonEnabled()) return "AddOn: Standby";
    if (!isMouseActive()) return "Mouse (Default)";
    return "Mouse (AddOn)";
};

var showSuiteToast = func(msg, accent = nil, duration = 2.5) {
    if (accent == nil) accent = [0.22, 0.74, 0.97, 0.95];
    var sw = getprop("/sim/startup/xsize") or 1280;
    var w = 310;
    var h = 34;
    if (toastWin == nil) {
        var winType = contains(canvas.Window, "_CLASS") ? "overlay" : nil;
        toastWin = canvas.Window.new([w, h], winType, "autoflight-toast", 0, 0);
        toastWin.set("capture-events", 0);
        toastWin.set("z-index", 12000);
        var c = toastWin.createCanvas().set("background", canvas.style.getColor("bg_color"));
        c.setColorBackground(0, 0, 0, 0);
        var root = c.createGroup();
        toastBg = root.createChild("path")
            .rect(0, 0, w, h, {"border-radius": 6})
            .setColorFill(0.05, 0.08, 0.13, 0.88)
            .setColor(accent[0], accent[1], accent[2], accent[3])
            .setStrokeLineWidth(1.5);
        toastTxt = root.createChild("text")
            .setTranslation(w * 0.5, h * 0.5 + 1)
            .setAlignment("center-center")
            .setFont("LiberationFonts/LiberationSans-Bold.ttf")
            .setFontSize(12)
            .setColor(0.92, 0.96, 1.0, 1.0)
            .setText(msg);
    } else {
        toastBg.setColor(accent[0], accent[1], accent[2], accent[3]);
        toastTxt.setText(msg);
    }
    toastWin.setPosition(int((sw - w) * 0.5), 68);
    toastWin.show();
    if (toastTimer == nil) {
        toastTimer = maketimer(duration, func {
            if (toastWin != nil) toastWin.hide();
        });
        toastTimer.singleShot = 1;
    } else {
        toastTimer.stop();
        toastTimer.restart(duration);
    }
    if (!toastTimer.isRunning) toastTimer.start();
};

var toggleMouseEnabled = func {
    var next = isMouseEnabled() ? 0 : 1;
    mouseMenuPinned = next;
    setprop(ROOT ~ "/enabled", next);
    if (next and !isAddonEnabled()) setprop("/sim/autoflight/enabled", 1);
    syncMouseActiveState();
    showSuiteToast(next ? "Mouse (AddOn)" : "Mouse (Default)",
                   next ? [0.16, 0.82, 0.52, 0.95] : [0.65, 0.72, 0.82, 0.90], 2.5);
};

var toggleAddonMaster = func {
    var next = isAddonEnabled() ? 0 : 1;
    setprop("/sim/autoflight/enabled", next);
    syncMouseActiveState();
    showSuiteToast(next ? ("AddOn: Active  ·  " ~ getMouseModeBadge()) : "AddOn: Standby",
                   next ? [0.22, 0.74, 0.97, 0.95] : [0.95, 0.55, 0.22, 0.95], 2.8);
};


setlistener("/devices/status/mice/mouse[0]/button[0]", func(n) {
    if (!isMouseActive()) return;
    if (!n.getValue() and (getprop("/devices/status/mice/mouse[0]/mode") or 0) == 1) {
        onYokeLeftUp();
    }
}, 0, 0);

setlistener("/devices/status/mice/mouse[0]/button[2]", func(n) {
    if (!isMouseActive()) return;
    var pressed = n.getValue() or 0;
    if (pressed) {
        var m = getprop("/devices/status/mice/mouse[0]/mode") or 0;
        if (!getprop("/sim/mouse/right-button-mode-cycle-enabled") and m != 2) {
            cancelViewReset();
            wasRightLooking = 1;
            rmbFromYoke = (m == 1) ? 1 : 0;
            var ms = getMouseState();
            lastRelViewX = ms[2];
            lastRelViewY = ms[3];
        }
    } elsif (wasRightLooking) {
        var fromYoke = rmbFromYoke;
        wasRightLooking = 0;
        rmbFromYoke = 0;
        lastRelViewX = nil;
        lastRelViewY = nil;
        if (fromYoke and cfgGlanceReset.getBoolValue() and isCockpitView()) {
            scheduleViewReset();
        }
        if ((getprop("/devices/status/mice/mouse[0]/mode") or 0) == 1 and !yokeLocked) {
            armYokePickupIfNeeded(lastYokeNormX, lastYokeNormY, 0);
        }
    }
}, 0, 0);

setlistener("/devices/status/mice/mouse[0]/mode", func(n) {
    var prevMode = lastMouseMode;
    var mode = n.getValue() or 0;
    lastMouseMode = mode;
    if (mode == 1 and isAddonEnabled() and !isMouseEnabled()) {
        setprop(ROOT ~ "/enabled", 1);
        syncMouseActiveState();
        return;
    }
    if (mode == 0 and isMouseEnabled() and !mouseMenuPinned) {
        setprop(ROOT ~ "/enabled", 0);
        syncMouseActiveState();
        return;
    }
    if (!isMouseActive()) return;
    if (mode >= 2) cancelViewReset();

    midPressed = 0;
    midDragged = 0;

    if (mode == 3) {
        if (prevMode == 1) rmbFromYoke = 1;
        elsif (prevMode == 0) rmbFromYoke = 0;
        var ms = getMouseState();
        lastRelViewX = ms[2];
        lastRelViewY = ms[3];
    }

    if (prevMode == 3 and mode != 3 and wasRightLooking) {
        var fromYoke = rmbFromYoke;
        wasRightLooking = 0;
        rmbFromYoke = 0;
        lastRelViewX = nil;
        lastRelViewY = nil;
        if (fromYoke and cfgGlanceReset.getBoolValue() and isCockpitView()) {
            scheduleViewReset();
        }
    }

    if (mode == 1) {
        if (yokeLocked) {
            lastThrottleY = getprop("/devices/status/mice/mouse[0]/y") or 0;
            gui.popupTip("YOKE LOCKED | Throttle Active (Middle-click to unlock)", 2.0);
        } else {
            lastThrottleY = nil;
            syncSmoothedFromProps();
            if (prevMode == 3) {
                armYokePickupIfNeeded(lastYokeNormX, lastYokeNormY, 0);
            } else {
                yokePickup = 0;
                lastYokeNormX = 0.0;
                lastYokeNormY = 0.0;
            }
        }
    } else {
        lastThrottleY = nil;
        ailDirty = 0; elevDirty = 0; rudDirty = 0;
    }
}, 0, 0);

setlistener(ROOT ~ "/profile-mode", func {
    refreshProfile(0);
}, 0, 0);

setlistener("/sim/current-view/view-number", func {
    cancelViewReset(1);
    # Gorunum degistiginde yeni kameranin ofsetine dokunmadan dahili ofset takibini sifirla
    clearHeadMotion(0);
    appliedHeadLean = 0.0;
    leanViewNum = -1;
}, 0, 0);

setlistener("/sim/current-view/internal", func(n) {
    if (!n.getValue()) {
        clearHeadMotion(0);
        appliedHeadLean = 0.0;
        leanViewNum = -1;
    }
}, 0, 0);

setlistener(ROOT ~ "/head-motion-enabled", func(n) {
    if (!n.getValue()) clearHeadMotion(1);
}, 0, 0);

setlistener("/sim/signals/fdm-initialized", func(n) {
    if (!n.getValue()) return;
    refreshProfile(0);
    syncSmoothedFromProps();
    lastSmoothRt = systime();
    backupStockMouseModes();
    syncMouseActiveState();
    print("addon_mouse: ready | profile=", activeProfile,
          " (detected=", detectedProfile, ")",
          " constrained=[",
          getprop("/input/mice/mouse[0]/mode[1]/constrained"), ",",
          getprop("/input/mice/mouse[0]/mode[2]/constrained"), ",",
          getprop("/input/mice/mouse[0]/mode[3]/constrained"), "]");
}, 1, 0);

setlistener(ROOT ~ "/enabled", func {
    syncMouseActiveState();
}, 0, 0);

setlistener("/sim/autoflight/enabled", func {
    syncMouseActiveState();
}, 0, 0);
