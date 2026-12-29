# --- Kokpit Ici Canvas Yaklasma & Yonlendirme HUD Paneli ---

var positionHud = func {
    if (hudWin == nil) return;
    var w = getprop("/sim/startup/xsize") or 1920;
    if (w < PANEL_W + 40) w = PANEL_W + 40;
    hudWin.setPosition(w - PANEL_W - 18, 42);
};

# Autoland ust bandi (y=64..94) ile cakismamasi icin dinamik y konumu
var positionWarnBanner = func {
    if (warnWin == nil) return;
    var w = getprop("/sim/startup/xsize") or 1920;
    var alActive = getprop("/sim/autoland/active") ? 1 : 0;
    var yPos = alActive ? 98 : 64;
    warnWin.setPosition(int((w - WARN_W) / 2.0), yPos);
};

var createHud = func {
    if (hudWin != nil) return;

    var winType = contains(canvas.Window, "_CLASS") ? "overlay" : nil;
    hudWin = canvas.Window.new([PANEL_W, PANEL_H], winType, "approach-hud", 0, 0);
    hudWin.set("capture-events", 0);
    positionHud();

    hudCanvas = hudWin.createCanvas();
    hudCanvas.setColorBackground(0.0, 0.0, 0.0, 0.0);
    hudRoot = hudCanvas.createGroup();

    # Ortak AeroSlate Pastel cam arkaplan + ince pastel nane cerceve
    hudRoot.createChild("path")
        .rect(1, 1, PANEL_W - 2, PANEL_H - 2, {"border-radius": 10})
        .setColorFill(0.04, 0.07, 0.08, 0.80)
        .setColor(0.46, 0.82, 0.68, 0.48)
        .setStrokeLineWidth(1.1);

    # Sol sutun: ICAO + Pist
    txtHeader = hudRoot.createChild("text")
        .setText("SEARCHING AIRPORT")
        .setAlignment("left-top")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(14.5)
        .setColor(0.52, 0.92, 0.74, 0.96)
        .setTranslation(14, 10);

    hudRoot.createChild("text")
        .setText("[Alt+G]")
        .setAlignment("right-top")
        .setFont("LiberationFonts/LiberationSans-Regular.ttf")
        .setFontSize(9.5)
        .setColor(0.56, 0.70, 0.66, 0.68)
        .setTranslation(PANEL_W - 12, 11);

    txtSub = hudRoot.createChild("text")
        .setText("")
        .setAlignment("left-top")
        .setFont("LiberationFonts/LiberationSans-Regular.ttf")
        .setFontSize(10.5)
        .setColor(0.68, 0.82, 0.78, 0.84)
        .setTranslation(14, 32);

    txtDist = hudRoot.createChild("text")
        .setText("DIST: --")
        .setAlignment("left-top")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(13.5)
        .setColor(0.91, 0.96, 0.94, 0.96)
        .setTranslation(14, 53);

    txtElev = hudRoot.createChild("text")
        .setText("RWY: -- ft | REL: -- ft")
        .setAlignment("left-top")
        .setFont("LiberationFonts/LiberationSans-Regular.ttf")
        .setFontSize(11)
        .setColor(0.76, 0.88, 0.84, 0.90)
        .setTranslation(14, 78);

    # === SAG SUTUN: CANLI HAVAALANI YONLENDIRME PUSULASI ===
    hudRoot.createChild("path")
        .circle(COMP_R, COMP_CX, COMP_CY)
        .setColorFill(0.02, 0.05, 0.06, 0.62)
        .setColor(0.48, 0.84, 0.70, 0.56)
        .setStrokeLineWidth(1.1);

    # Pusula 4 ana yon centigi + ucak burnu (ust ucgen)
    hudRoot.createChild("path")
        .moveTo(COMP_CX, COMP_CY - COMP_R - 4).lineTo(COMP_CX + 3.5, COMP_CY - COMP_R + 1).lineTo(COMP_CX - 3.5, COMP_CY - COMP_R + 1).close()
        .setColorFill(0.88, 0.96, 0.92, 0.90)
        .setStrokeLineWidth(0.0);

    hudRoot.createChild("path")
        .moveTo(COMP_CX + COMP_R - 3, COMP_CY).lineTo(COMP_CX + COMP_R, COMP_CY)
        .moveTo(COMP_CX - COMP_R, COMP_CY).lineTo(COMP_CX - COMP_R + 3, COMP_CY)
        .moveTo(COMP_CX, COMP_CY + COMP_R - 3).lineTo(COMP_CX, COMP_CY + COMP_R)
        .setColor(0.50, 0.84, 0.70, 0.45)
        .setStrokeLineWidth(0.9);

    # Canli donen yon oku (sin/cos ile tam merkez etrafinda cizilir)
    homingArrow = hudRoot.createChild("path")
        .setColor(0.52, 0.92, 0.74, 0.96)
        .setStrokeLineWidth(2.2)
        .setStrokeLineCap("round")
        .setStrokeLineJoin("round");

    txtBrg = hudRoot.createChild("text")
        .setText("BRG ---")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationMono-Bold.ttf")
        .setFontSize(10)
        .setColor(0.84, 0.94, 0.90, 0.92)
        .setTranslation(COMP_CX, 82);

    txtTurn = hudRoot.createChild("text")
        .setText("--")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(10)
        .setColor(0.52, 0.92, 0.74, 0.96)
        .setTranslation(COMP_CX, 95);

    # Ayirici cizgi
    hudRoot.createChild("path")
        .moveTo(12, 114).lineTo(PANEL_W - 12, 114)
        .setColor(0.48, 0.78, 0.68, 0.22)
        .setStrokeLineWidth(0.9);

    # === ALT BOLUM: SANAL PAPI / IFLOLS, MERKEZ HATTI & RUZGAR ===
    txtPapiLbl = hudRoot.createChild("text")
        .setText("PAPI")
        .setAlignment("left-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(10.5)
        .setColor(0.66, 0.82, 0.76, 0.85)
        .setTranslation(14, 136);

    papiLights = [];
    for (var i = 0; i < 4; i += 1) {
        var cx = 74 + (i * 22);
        var light = hudRoot.createChild("path")
            .circle(6.2, cx, 136)
            .setColorFill(0.24, 0.30, 0.30, 0.45)
            .setColor(0.76, 0.88, 0.84, 0.45)
            .setStrokeLineWidth(0.9);
        append(papiLights, light);
    }

    txtGsInfo = hudRoot.createChild("text")
        .setText("GS --")
        .setAlignment("right-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(11.5)
        .setColor(0.88, 0.96, 0.92, 0.95)
        .setTranslation(PANEL_W - 14, 136);

    hudRoot.createChild("text")
        .setText("CENTER")
        .setAlignment("left-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(10.5)
        .setColor(0.66, 0.82, 0.76, 0.85)
        .setTranslation(14, LOC_BAR_Y);

    var midX = LOC_BAR_X + (LOC_BAR_W / 2.0);
    hudRoot.createChild("path")
        .moveTo(LOC_BAR_X, LOC_BAR_Y).lineTo(LOC_BAR_X + LOC_BAR_W, LOC_BAR_Y)
        .moveTo(midX, LOC_BAR_Y - 8).lineTo(midX, LOC_BAR_Y + 8)
        .moveTo(LOC_BAR_X + LOC_BAR_W * 0.25, LOC_BAR_Y - 4).lineTo(LOC_BAR_X + LOC_BAR_W * 0.25, LOC_BAR_Y + 4)
        .moveTo(LOC_BAR_X + LOC_BAR_W * 0.75, LOC_BAR_Y - 4).lineTo(LOC_BAR_X + LOC_BAR_W * 0.75, LOC_BAR_Y + 4)
        .setColor(0.48, 0.82, 0.70, 0.52)
        .setStrokeLineWidth(1.1);

    locDiamond = hudRoot.createChild("path")
        .moveTo(0, -5.8).lineTo(5.8, 0).lineTo(0, 5.8).lineTo(-5.8, 0).close()
        .setColorFill(0.52, 0.92, 0.74, 0.96)
        .setColor(0.94, 0.98, 0.96, 0.88)
        .setStrokeLineWidth(0.9)
        .setTranslation(midX, LOC_BAR_Y);

    txtLocHint = hudRoot.createChild("text")
        .setText("CTR")
        .setAlignment("right-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(11)
        .setColor(0.52, 0.92, 0.74, 0.96)
        .setTranslation(PANEL_W - 14, LOC_BAR_Y);

    # Ayirici cizgi + Canli Ruzgar & Yan Ruzgar (Crosswind) Satiri
    hudRoot.createChild("path")
        .moveTo(12, 188).lineTo(PANEL_W - 12, 188)
        .setColor(0.48, 0.78, 0.68, 0.20)
        .setStrokeLineWidth(0.9);

    windArrow = hudRoot.createChild("path")
        .setColor(0.50, 0.86, 0.94, 0.94)
        .setStrokeLineWidth(1.7)
        .setStrokeLineCap("round");

    txtWindInfo = hudRoot.createChild("text")
        .setText("WIND: -- kt | XW: --")
        .setAlignment("left-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(10.5)
        .setColor(0.76, 0.90, 0.88, 0.92)
        .setTranslation(38, WIND_Y);
};

var createWarnBanner = func {
    if (warnWin != nil) return;
    var winType = contains(canvas.Window, "_CLASS") ? "overlay" : nil;
    warnWin = canvas.Window.new([WARN_W, WARN_H], winType, "approach-warn", 0, 0);
    warnWin.set("capture-events", 0);
    positionWarnBanner();

    var c = warnWin.createCanvas();
    c.setColorBackground(0.0, 0.0, 0.0, 0.0);
    var r = c.createGroup();

    warnBg = r.createChild("path")
        .rect(1, 1, WARN_W - 2, WARN_H - 2, {"border-radius": 8})
        .setColorFill(0.04, 0.08, 0.09, 0.84)
        .setColor(0.48, 0.84, 0.70, 0.75)
        .setStrokeLineWidth(1.2);

    warnTxt = r.createChild("text")
        .setText("")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(13.5)
        .setColor(0.54, 0.94, 0.76, 0.98)
        .setTranslation(WARN_W / 2.0, WARN_H / 2.0);

    warnWin.hide();
    warnShown = 0;
};

var updateWindDisplay = func {
    if (txtWindInfo == nil or windArrow == nil) return;
    var wSpd = getprop("/environment/wind-speed-kt") or 0.0;
    var wDir = getprop("/environment/wind-from-heading-deg") or 0.0;

    if (wSpd < 1.0) {
        windArrow.reset();
        txtWindInfo.setColor(0.65, 0.90, 0.78, 0.85);
        txtWindInfo.setText("WIND: CALM (0 kt)");
        return;
    }

    # Ruzgar oku: ucus yonune/pist yonune gore ruzgarin estigi yon
    var refHdg = (lockedAptId != nil) ? lockedRwyHdg : getAircraftHeading();
    var relWind = normdeg180(wDir - refHdg);
    var rad = relWind * D2R;
    # Ruzgar 'wDir' yonunden eser -> ok estigi yone (tersine) bakar
    var s = -math.sin(rad);
    var c = -math.cos(rad);
    var cx = 22.0;
    var cy = WIND_Y;
    var tipX  = cx + s * 7.5;
    var tipY  = cy - c * 7.5;
    var tailX = cx - s * 7.5;
    var tailY = cy + c * 7.5;
    var lwX   = cx + s * 2.5 - c * 3.5;
    var lwY   = cy - c * 2.5 - s * 3.5;
    var rwX   = cx + s * 2.5 + c * 3.5;
    var rwY   = cy - c * 2.5 + s * 3.5;

    var xwind = wSpd * math.sin(rad);
    var hwind = wSpd * math.cos(rad);
    var absXw = math.abs(xwind);

    var cr = 0.25; var cg = 1.0; var cb = 0.55;
    if (absXw >= 14.0) {
        cr = 1.0; cg = 0.28; cb = 0.24;
    } elsif (absXw >= 7.0) {
        cr = 1.0; cg = 0.80; cb = 0.22;
    }

    windArrow.reset()
        .moveTo(tailX, tailY).lineTo(tipX, tipY)
        .moveTo(lwX, lwY).lineTo(tipX, tipY).lineTo(rwX, rwY)
        .setColor(cr, cg, cb, 0.96);

    var xSide = (absXw < 1.5) ? "NONE" : ((xwind > 0) ? sprintf("%.0fkt R", absXw) : sprintf("%.0fkt L", absXw));
    var hwTag = (hwind >= 0) ? sprintf("HW %.0f", hwind) : sprintf("TW %.0f", -hwind);
    txtWindInfo.setColor(cr, cg, cb, 0.95);
    txtWindInfo.setText(sprintf("WIND %.0fkt | XW %s | %s", wSpd, xSide, hwTag));
};

var updateGearAndCallouts = func {
    if (warnWin == nil) return;
    var on = getprop(CALLOUT_CFG_PROP);
    if (on == nil) on = 1;
    if (!on or !isCockpitView()) {
        if (warnShown) { warnWin.hide(); warnShown = 0; }
        return;
    }

    var agl   = getprop("/position/altitude-agl-ft") or 0.0;
    var vsFpm = getVerticalSpeedFpm();
    var iasKt = getAirspeedKt();
    var onGnd = isOnGroundRaw();

    if (onGnd) {
        prevCalloutAgl = 0.0;
        calloutTimer = 0.0;
        if (warnShown) { warnWin.hide(); warnShown = 0; }
        return;
    }

    # 1) Toplanabilir inis takimi uyarisi (550 ft alti + alcalis + yaklasma hizi)
    var gearWarn = 0;
    if (!isFixedGearAc and !departureActive and agl < 550.0 and agl > 25.0 and vsFpm < -120.0 and iasKt <= dropMaxIasKt) {
        var gPos = getprop("/gear/gear[0]/position-norm");
        var gCmd = getprop("/controls/gear/gear-down");
        if ((gPos != nil and gPos < 0.85) or (gPos == nil and gCmd != nil and !gCmd)) {
            gearWarn = 1;
        }
    }

    if (gearWarn) {
        warnFlashPhase += HUD_INTERVAL_SEC * 10.0;
        var bright = (math.sin(warnFlashPhase) >= 0) ? 1.0 : 0.45;
        warnBg.setColorFill(0.32, 0.04, 0.03, 0.84 * bright)
              .setColor(1.0, 0.25, 0.20, 0.98);
        warnTxt.setColor(1.0, 0.85, 0.25, 0.98)
               .setText("! LANDING GEAR UP !");
        positionWarnBanner();
        if (!warnShown) { warnWin.show(); warnShown = 1; }
        prevCalloutAgl = agl;
        return;
    }

    # 2) Radar Altimetre yaklasma yukseklik cagrilari (500..10 ft)
    if (vsFpm < -80.0 and !departureActive and agl < 530.0 and prevCalloutAgl > agl) {
        foreach (var gate; CALLOUT_GATES_FT) {
            if (prevCalloutAgl >= gate and agl < gate) {
                calloutText  = sprintf("RADAR ALT:  %d FT", gate);
                calloutTimer = 0.95;
                break;
            }
        }
    }
    prevCalloutAgl = agl;

    if (calloutTimer > 0.0) {
        calloutTimer -= HUD_INTERVAL_SEC;
        warnBg.setColorFill(0.02, 0.08, 0.05, 0.72)
              .setColor(0.20, 1.0, 0.50, 0.75);
        warnTxt.setColor(0.25, 1.0, 0.55, 0.98)
               .setText(calloutText);
        positionWarnBanner();
        if (!warnShown) { warnWin.show(); warnShown = 1; }
    } elsif (warnShown) {
        warnWin.hide();
        warnShown = 0;
    }
};

var isStandby = func {
    var v = getprop("/sim/autoflight/enabled");
    return (v != nil and !v) ? 1 : 0;
};

var isPanelShown = func {
    if (isStandby()) return 0;
    var alActive = getprop("/sim/autoland/active") ? 1 : 0;
    return enabled and (isYokeContext() or alActive or manualPin);
};

var lastHudShown = -1;

var updateHudVisibility = func {
    var alActive   = getprop("/sim/autoland/active") ? 1 : 0;
    var inCockpit  = isCockpitView();
    # 2D Yaklasma HUD paneli dis kamerada da acik kalir (kullanici kapatana kadar!)
    var showPanel  = isPanelShown();
    var showTunnel = (!isStandby() and alActive and inCockpit and !isOnGroundRaw() and tunnelEngaged) or
                     (showPanel and inCockpit and isAirborne() and tunnelEngaged);
    setprop("/sim/approach-assist/tunnel-visible", showTunnel ? 1 : 0);
    if (hudWin == nil) return;
    var wantShow = showPanel ? 1 : 0;
    lastHudShown = wantShow;
    if (wantShow) hudWin.show();
    else          hudWin.hide();
};

var setPapiColor = func(idx, isWhite) {
    if (isWhite) {
        papiLights[idx].setColorFill(0.96, 0.96, 0.90, 0.95);
    } else {
        papiLights[idx].setColorFill(0.94, 0.44, 0.42, 0.95);
    }
};

var updateHomingCompass = func(bearingDeg, relBrgDeg) {
    var rad = relBrgDeg * math.pi / 180.0;
    var s = math.sin(rad);
    var c = math.cos(rad);

    var tipX  = COMP_CX + s * 16.5;
    var tipY  = COMP_CY - c * 16.5;
    var tailX = COMP_CX - s * 13.0;
    var tailY = COMP_CY + c * 13.0;
    var lwX   = COMP_CX + s * 6.5 - c * 6.0;
    var lwY   = COMP_CY - c * 6.5 - s * 6.0;
    var rwX   = COMP_CX + s * 6.5 + c * 6.0;
    var rwY   = COMP_CY - c * 6.5 + s * 6.0;

    var absRel = math.abs(relBrgDeg);
    var r = 0.52; var g = 0.92; var b = 0.74;
    if (absRel > 60.0) {
        r = 0.50; g = 0.86; b = 0.94;
    } elsif (absRel > 12.0) {
        r = 0.96; g = 0.82; b = 0.46;
    }

    homingArrow.reset()
        .moveTo(tailX, tailY).lineTo(tipX, tipY)
        .moveTo(lwX, lwY).lineTo(tipX, tipY).lineTo(rwX, rwY)
        .setColor(r, g, b, 0.98);

    txtBrg.setText(sprintf("BRG %03.0f°", normdeg360(bearingDeg)));
    txtTurn.setColor(r, g, b, 0.98);
    if (absRel <= 5.0) {
        txtTurn.setText("AHEAD");
    } elsif (relBrgDeg > 0) {
        txtTurn.setText(sprintf("R %.0f°", absRel));
    } else {
        txtTurn.setText(sprintf("L %.0f°", absRel));
    }
};

var updateTunnelVisuals = func {
    var isEng = (tunnelEngaged and lockedAptId != nil and size(lockedAptId) >= 3) ? 1 : 0;
    setprop("/sim/approach-assist/engaged", isEng);
    setprop("/sim/approach-assist/engaged-apt", isEng ? lockedAptId : "");
    setprop("/sim/approach-assist/engaged-rwy", isEng ? (lockedRwyId or "") : "");

    if (!isEng or lockedThrCoord == nil or lockedTdCoord == nil) return;
    var ac = geo.aircraft_position();
    if (ac == nil) return;

    var distThrM  = ac.distance_to(lockedThrCoord);
    var distNM    = distThrM * M_TO_NM;
    var distTdM   = ac.distance_to(lockedTdCoord);
    var rwyElevFt = lockedRwyElevM * M_TO_FT;
    var acAltFt   = getprop("/position/altitude-ft") or 0.0;
    var relAltM   = (acAltFt - rwyElevFt) / M_TO_FT;
    var gsCenter  = lockedIsCarrier ? CARRIER_GLIDE_DEG : GLIDE_ANGLE_DEG;

    var radial   = lockedTdCoord.course_to(ac);
    var absLoc   = math.abs(normdeg180(radial - (lockedRwyHdg + 180.0)));
    var gsErrAbs = (distTdM > 40.0 and relAltM > -20.0)
        ? math.abs((math.atan2(relAltM, distTdM) * 180.0 / math.pi) - gsCenter)
        : 0.0;

    var alPhase = getprop("/sim/autoland/phase") or "";
    var inFlare = (alPhase == "FLARE" or alPhase == "ROLLOUT" or (distNM < 0.25 and absLoc < 3.0));
    var tr = 0.16; var tg = 0.96; var tb = 0.48;
    if (!inFlare) {
        if (absLoc >= 5.0 or gsErrAbs >= 0.65) {
            tr = 1.00; tg = 0.26; tb = 0.22;
        } elsif (absLoc >= 2.0 or gsErrAbs >= 0.25) {
            tr = 1.00; tg = 0.64; tb = 0.14;
        }
    }

    var distFade = math.clamp((distNM - 0.08) / (0.60 - 0.08), 0.0, 1.0);
    var aglFt    = getprop("/position/altitude-agl-ft") or 0.0;
    var aglFade  = math.clamp((aglFt - 35.0) / (250.0 - 35.0), 0.0, 1.0);
    var ta       = math.min(distFade, aglFade);
    var twa      = ta * 0.06;
    var tla      = ta * 0.28;

    var tk   = 0.22;
    var curR = getprop("/sim/approach-assist/tunnel-r"); if (curR == nil) curR = tr;
    var curG = getprop("/sim/approach-assist/tunnel-g"); if (curG == nil) curG = tg;
    var curB = getprop("/sim/approach-assist/tunnel-b"); if (curB == nil) curB = tb;
    var curW = getprop("/sim/approach-assist/tunnel-wall-alpha"); if (curW == nil) curW = twa;
    var curL = getprop("/sim/approach-assist/tunnel-line-alpha"); if (curL == nil) curL = tla;
    setprop("/sim/approach-assist/tunnel-r", curR + ((tr - curR) * tk));
    setprop("/sim/approach-assist/tunnel-g", curG + ((tg - curG) * tk));
    setprop("/sim/approach-assist/tunnel-b", curB + ((tb - curB) * tk));
    setprop("/sim/approach-assist/tunnel-wall-alpha", curW + ((twa - curW) * tk));
    setprop("/sim/approach-assist/tunnel-line-alpha", curL + ((tla - curL) * tk));
};

var hudStep = func {
    if (isStandby()) return;
    updateHudVisibility();
    updateGearAndCallouts();
    updateTunnelVisuals();
    if (!isPanelShown() or hudWin == nil) return;

    updateWindDisplay();

    if (lockedAptId == nil or lockedThrCoord == nil or lockedTdCoord == nil) {
        txtHeader.setText("SEARCHING AIRPORT");
        txtSub.setText("Scanning nearest runway...");
        txtDist.setText("DIST: --");
        txtElev.setText("RWY: -- ft | REL: -- ft");
        txtBrg.setText("BRG ---");
        txtTurn.setText("--");
        homingArrow.reset();
        txtGsInfo.setText("GS --");
        txtLocHint.setText("--");
        for (var i = 0; i < 4; i += 1) {
            papiLights[i].setColorFill(0.3, 0.3, 0.3, 0.4);
        }
        return;
    }

    var ac = geo.aircraft_position();
    if (ac == nil) return;

    var distThrM = ac.distance_to(lockedThrCoord);
    var distNM   = distThrM * M_TO_NM;
    var distTdM  = ac.distance_to(lockedTdCoord);

    var rwyElevFt = lockedRwyElevM * M_TO_FT;
    var acAltFt   = getprop("/position/altitude-ft") or 0.0;
    var relAltFt  = acAltFt - rwyElevFt;
    var relAltM   = relAltFt / M_TO_FT;
    var rwyLenFt  = lockedRwyLenM * M_TO_FT;

    # Ust bilgiler (Hedef / Rota / Ucak Gemisi / Tunel etiketiyle)
    var badge = (size(lockedTargetTag) > 0) ? (" [" ~ lockedTargetTag ~ "]") : "";
    if (lockedIsCarrier) {
        txtHeader.setColor(0.28, 0.96, 1.0, 0.98);
        txtHeader.setText(sprintf("CVN %s", truncText(lockedAptName, 14)));
        txtSub.setText(tunnelEngaged ? "CARRIER | 3.5° TUNNEL" : "CARRIER | DECK");
    } elsif (tunnelEngaged and isAirborne()) {
        txtHeader.setColor(0.20, 1.0, 0.48, 0.98);
        txtHeader.setText(sprintf("%s RWY %s%s", lockedAptId, lockedRwyId, badge));
        txtSub.setText(sprintf("%s | %.0f ft | TUNNEL", truncText(lockedAptName, 12), rwyLenFt));
    } else {
        if (lockedTargetTag == "TGT") {
            txtHeader.setColor(0.28, 0.96, 1.0, 0.98);
        } else {
            txtHeader.setColor(0.68, 0.94, 0.84, 0.92);
        }
        txtHeader.setText(sprintf("%s RWY %s%s", lockedAptId, lockedRwyId, badge));
        txtSub.setText(sprintf("%s | %.0f ft", truncText(lockedAptName, 16), rwyLenFt));
    }

    var gsKt   = getprop("/velocities/groundspeed-kt") or 0.0;
    var etaStr = "-- min";
    if (gsKt >= 25.0) {
        var etaSec = (distNM / gsKt) * 3600.0;
        setprop("/sim/approach-assist/eta-sec", etaSec);
        if (etaSec < 60.0) {
            etaStr = sprintf("~%d sec", int(math.round(etaSec)));
        } elsif (etaSec < 3600.0) {
            etaStr = sprintf("~%.1f min", etaSec / 60.0);
        } else {
            var etaH = int(etaSec / 3600.0);
            var etaM = int(math.mod(etaSec, 3600.0) / 60.0);
            etaStr = sprintf("~%dh %02dm", etaH, etaM);
        }
    } else {
        setprop("/sim/approach-assist/eta-sec", -1.0);
    }

    if (distNM < 1.0) {
        txtDist.setText(sprintf("DIST: %.2f NM | %s", distNM, etaStr));
    } elsif (distNM >= 100.0) {
        txtDist.setText(sprintf("DIST: %.0f NM | %s", distNM, etaStr));
    } else {
        txtDist.setText(sprintf("DIST: %.1f NM | %s", distNM, etaStr));
    }

    var signStr = (relAltFt >= 0) ? "+" : "";
    txtElev.setText(sprintf("RWY: %.0f ft | REL: %s%.0f ft", rwyElevFt, signStr, relAltFt));

    # Canli Havaalani Yonlendirme Pusulasi
    var brgToApt = ac.course_to(lockedThrCoord);
    var acHdg    = getAircraftHeading();
    var relBrg   = normdeg180(brgToApt - acHdg);
    updateHomingCompass(brgToApt, relBrg);

    # Suzulus acisi & Sanal PAPI (3.0°) veya Ucak Gemisi IFLOLS Meatball (3.5°)
    if (txtPapiLbl != nil) {
        txtPapiLbl.setText(lockedIsCarrier ? "BALL" : "PAPI");
    }
    var gsCenter = lockedIsCarrier ? CARRIER_GLIDE_DEG : GLIDE_ANGLE_DEG;
    if (distNM > 18.0) {
        for (var i = 0; i < 4; i += 1) {
            papiLights[i].setColorFill(0.3, 0.3, 0.3, 0.4);
        }
        txtGsInfo.setText("FAR");
        txtGsInfo.setColor(0.55, 0.85, 0.95, 0.85);
    } elsif (distTdM > 40.0 and relAltM > -20.0) {
        var gsDeg = math.atan2(relAltM, distTdM) * 180.0 / math.pi;
        setPapiColor(0, gsDeg > (gsCenter - 0.50));
        setPapiColor(1, gsDeg > (gsCenter - 0.17));
        setPapiColor(2, gsDeg > (gsCenter + 0.17));
        setPapiColor(3, gsDeg > (gsCenter + 0.50));

        var gsTag = lockedIsCarrier ? "BALL" : "ON GS";
        if (gsDeg > (gsCenter + 0.50)) {
            gsTag = "TOO HI";
            txtGsInfo.setColor(0.96, 0.82, 0.46, 0.96);
        } elsif (gsDeg > (gsCenter + 0.17)) {
            gsTag = "HIGH";
            txtGsInfo.setColor(0.94, 0.90, 0.56, 0.95);
        } elsif (gsDeg >= (gsCenter - 0.17)) {
            gsTag = lockedIsCarrier ? "BALL" : "ON GS";
            txtGsInfo.setColor(0.52, 0.92, 0.74, 0.96);
        } elsif (gsDeg >= (gsCenter - 0.50)) {
            gsTag = "LOW";
            txtGsInfo.setColor(0.96, 0.68, 0.44, 0.96);
        } else {
            gsTag = "TOO LO";
            txtGsInfo.setColor(0.95, 0.50, 0.46, 0.96);
        }
        txtGsInfo.setText(sprintf("%.1f° %s", gsDeg, gsTag));
    } else {
        for (var i = 0; i < 4; i += 1) {
            papiLights[i].setColorFill(0.24, 0.30, 0.30, 0.42);
        }
        txtGsInfo.setText("ON RWY");
        txtGsInfo.setColor(0.52, 0.92, 0.74, 0.95);
    }

    # Merkez hatti sapmasi (Localizer)
    var radial = lockedTdCoord.course_to(ac);
    var locDev = normdeg180(radial - (lockedRwyHdg + 180.0));
    var frac   = math.clamp(locDev / 10.0, -1.0, 1.0);
    var midX   = LOC_BAR_X + (LOC_BAR_W / 2.0);
    var dx     = frac * ((LOC_BAR_W / 2.0) - 6.0);
    locDiamond.setTranslation(midX + dx, LOC_BAR_Y);

    var absLoc = math.abs(locDev);
    if (absLoc < 1.5) {
        locDiamond.setColorFill(0.52, 0.92, 0.74, 0.96);
        txtLocHint.setColor(0.52, 0.92, 0.74, 0.96);
        txtLocHint.setText("CTR");
    } elsif (absLoc < 4.5) {
        locDiamond.setColorFill(0.96, 0.82, 0.46, 0.96);
        txtLocHint.setColor(0.96, 0.82, 0.46, 0.96);
        txtLocHint.setText(locDev > 0 ? "R >" : "< L");
    } else {
        locDiamond.setColorFill(0.95, 0.50, 0.46, 0.96);
        txtLocHint.setColor(0.95, 0.50, 0.46, 0.96);
        txtLocHint.setText(locDev > 0 ? "R >>" : "<< L");
    }
};

# --- Ac / Kapa (Alt + G) ---

var clearEngagement = func {
    tunnelEngaged = 0;
    engagedKey = "";
    setprop("/sim/approach-assist/engaged", 0);
    setprop("/sim/approach-assist/engaged-apt", "");
    setprop("/sim/approach-assist/engaged-rwy", "");
    clearTunnel();
};

var onMasterChanged = func {
    if (isStandby()) {
        lockedAptId = nil;
        lockedRwyId = nil;
        clearEngagement();
        calloutTimer = 0.0;
        prevCalloutAgl = 0.0;
        if (warnShown) { warnWin.hide(); warnShown = 0; }
    } else {
        scanStep();
    }
    updateHudVisibility();
};

var setEnabled = func(val) {
    enabled = val ? 1 : 0;
    setprop("/sim/approach-assist/enabled", enabled);
    if (enabled) {
        lockedAptId = nil;
        lockedRwyId = nil;
        tunnelEngaged = 0;
        engagedKey = "";
        scanStep();
        updateHudVisibility();
    } else {
        manualPin = 0;
        clearEngagement();
        updateHudVisibility();
    }
};

var setPanelMaster = func(on) {
    manualPin = on ? 1 : 0;
    setEnabled(on ? 1 : 0);
};

var toggle = func {
    if (isStandby()) { gui.popupTip("AddOn: Standby", 1.6); return; }
    if (!isPanelShown()) {
        manualPin = (!isYokeContext() and !(getprop("/sim/autoland/active") ? 1 : 0)) ? 1 : 0;
        setEnabled(1);
        gui.popupTip("Approach Tunnel & HUD: ON (Alt+G)", 2.0);
    } else {
        manualPin = 0;
        setEnabled(0);
        gui.popupTip("Approach Tunnel & HUD: OFF (Alt+G)", 2.0);
    }
};

# --- Baslatma ---

var init = func {
    if (initialized) return;
    initialized = 1;

    var addonRoot = contains(globals, "nasal_autoflight_base_path") ? (globals["nasal_autoflight_base_path"] or "") : "";
    if (size(addonRoot) > 0 and io.stat(addonRoot ~ "/Models/hud_tunnel.xml") != nil) {
        modelPath = addonRoot ~ "/Models/hud_tunnel.xml";
    } else {
        var fgHome = getprop("/sim/fg-home") or "";
        modelPath = (size(fgHome) > 0) ? (fgHome ~ "/Models/hud_tunnel.xml") : "";
    }

    var appEnNode = props.globals.initNode("/sim/approach-assist/enabled", 1, "BOOL");
    appEnNode.setAttribute("userarchive", 0);
    appEnNode.setBoolValue(1);
    props.globals.initNode("/sim/approach-assist/tunnel-visible", 0, "BOOL");
    props.globals.initNode("/sim/approach-assist/tunnel-r", 0.16, "DOUBLE");
    props.globals.initNode("/sim/approach-assist/tunnel-g", 0.96, "DOUBLE");
    props.globals.initNode("/sim/approach-assist/tunnel-b", 0.48, "DOUBLE");
    props.globals.initNode("/sim/approach-assist/tunnel-wall-alpha", 0.06, "DOUBLE");
    props.globals.initNode("/sim/approach-assist/tunnel-line-alpha", 0.28, "DOUBLE");
    props.globals.initNode(MANUAL_TARGET_PROP, "", "STRING");
    props.globals.initNode(MANUAL_RWY_PROP, "", "STRING");

    var callNode = props.globals.getNode(CALLOUT_CFG_PROP);
    if (callNode == nil or callNode.getValue() == nil) {
        callNode = props.globals.initNode(CALLOUT_CFG_PROP, 1, "BOOL");
    }
    callNode.setAttribute("userarchive", 1);

    enabled = getprop("/sim/approach-assist/enabled") ? 1 : 0;
    lastNonGlanceMode = getprop("/devices/status/mice/mouse[0]/mode") or 0;
    if (lastNonGlanceMode == 3) lastNonGlanceMode = 0;

    detectApproachSpeedLimits();
    isFixedGearAc = detectFixedGear();
    var initAgl = getprop("/position/altitude-agl-ft") or 0.0;
    wasOnGround = (isOnGroundRaw() or initAgl < 200.0) ? 1 : 0;
    departureActive = 0;

    createHud();
    createWarnBanner();
    updateHudVisibility();

    setlistener("/devices/status/mice/mouse[0]/mode", func {
        updateHudVisibility();
        if (isPanelShown()) hudStep();
    }, 0, 0);
    setlistener("/sim/current-view/internal", func { updateHudVisibility(); }, 0, 0);
    setlistener("/sim/current-view/view-number", func { updateHudVisibility(); }, 0, 0);
    setlistener("/sim/autoflight/enabled", onMasterChanged, 0, 0);
    setlistener(MANUAL_TARGET_PROP, func { scanStep(); }, 0, 0);
    setlistener(MANUAL_RWY_PROP, func { scanStep(); }, 0, 0);
    setlistener("/sim/autoland/active", func {
        scanStep();
        updateHudVisibility();
        positionWarnBanner();
    }, 0, 0);
    setlistener("/gear/gear[0]/wow", func { updateFlightPhase(); updateHudVisibility(); }, 0, 0);
    setlistener("/gear/gear[1]/wow", func { updateFlightPhase(); updateHudVisibility(); }, 0, 0);
    setlistener("/gear/gear[2]/wow", func { updateFlightPhase(); updateHudVisibility(); }, 0, 0);
    setlistener("/sim/startup/xsize", func {
        positionHud();
        positionWarnBanner();
    }, 0, 0);
    setlistener("/sim/signals/reinit", func(n) {
        if (n.getValue()) {
            clearTunnel();
            lockedAptId = nil;
            lockedRwyId = nil;
            tunnelEngaged = 0;
            engagedKey = "";
            departureActive = 0;
            lastHudShown = -1;
            setprop("/sim/approach-assist/engaged", 0);
            setprop("/sim/approach-assist/engaged-apt", "");
            setprop("/sim/approach-assist/engaged-rwy", "");
        }
    }, 0, 0);

    scanStep();
    scanTimer = maketimer(SCAN_INTERVAL_SEC, scanStep);
    scanTimer.start();

    hudTimer = maketimer(HUD_INTERVAL_SEC, hudStep);
    hudTimer.start();

    print("approach_hud: loaded | class=", approachSpeedCat,
          " maxIAS=", engageMaxIasKt, "kt | takeoff+climb+speed protected");
};

setlistener("/sim/signals/fdm-initialized", func(n) {
    if (n.getValue()) init();
}, 1, 0);
