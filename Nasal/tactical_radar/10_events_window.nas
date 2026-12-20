# --- Otomatik Yer Krokisi Buyume / Kuculme Mantigi ---

var checkAutoGroundTransitions = func {
    var onGnd = isOnGround();
    var agl   = getprop("/position/altitude-agl-ft") or 0.0;
    var gs    = getprop("/velocities/groundspeed-kt") or 0.0;

    if (!onGnd and agl > 80.0 and gs > 55.0) {
        gndWasAirborne         = 1;
        userDismissedGroundMap = 0;
    }

    # Otomatik yer/park krokisi acilisi kaldirildi: iniste radar acik kalir,
    # Alt+P ile paneller kapaliysa da kendiliginden acilmaz (manuel [PARK/YER] butonu aktif).
    if (gndWasAirborne and onGnd and gs <= 3.0) {
        gndWasAirborne = 0;
    }

    # Otomatik Kuculme: Kalkis kosusunda gs >= 45 kt veya yerden kesilince
    if (groundMode and (gs >= 45.0 or (!onGnd and agl > 40.0))) {
        groundMode = 0;
        expanded   = 0;
        if (rangeIdx > 5) rangeIdx = 5;
        positionWindows();
        updateRadarVisibility();
    }
};

# --- Tiklama Yoneticisi ---

var onCompactClick = func(e) {
    if (!isOpen) return;
    var pt = mapEventXY(e);
    var x = pt[0];
    var y = pt[1];

    # 1) Ust butonlar (y: 6..30)
    if (y >= 6 and y <= 30) {
        if (x >= 274 and x <= 306) {
            if (expanded) {
                # Buyuk MAP / KROKI / PARK-TAXI modundayken X kapatmak yerine kucultur
                if (groundMode) userDismissedGroundMap = 1;
                expanded = 0;
                if (rangeIdx > 5) rangeIdx = 5;
                if (contains(globals, "tactical_radar_kroki") and contains(tactical_radar_kroki, "markDirty")) {
                    tactical_radar_kroki.markDirty();
                }
                positionWindows();
                updateRadarVisibility();
                if (!krokiMode and !groundMode) refreshNavData(1);
                drawCompactRadar();
                return;
            }
            if (groundMode) userDismissedGroundMap = 1;
            toggle();
            return;
        }
        if (groundMode) {
            if (x >= 142 and x <= 204) {
                # [KUCULT / BUYUT]: Yer krokisinde kalarak sag alta al veya ortada buyut
                userDismissedGroundMap = 1;
                expanded = !expanded;
                if (contains(globals, "tactical_radar_kroki")) tactical_radar_kroki.markDirty();
                positionWindows();
                updateRadarVisibility();
                drawCompactRadar();
                return;
            }
            if (x >= 210 and x <= 268) {
                # [RADAR]: Radara don
                userDismissedGroundMap = 1;
                groundMode = 0;
                expanded   = 0;
                if (rangeIdx > 5) rangeIdx = 5;
                positionWindows();
                updateRadarVisibility();
                drawCompactRadar();
                return;
            }
            return;
        }
        if (krokiMode) {
            if (x >= 150 and x <= 204) {
                toggleExpand();
                return;
            }
            if (x >= 210 and x <= 268) {
                krokiMode = 0;
                drawCompactRadar();
                return;
            }
        } else {
            if (x >= 94 and x <= 146) {
                if (contains(globals, "autoland") and contains(autoland, "toggleVnav")) autoland.toggleVnav();
                else setprop(VNAV_PROP, (getprop(VNAV_PROP) ? 0 : 1));
                drawCompactRadar();
                return;
            }
            if (x >= 150 and x <= 192) {
                toggleExpand();
                return;
            }
            if (x >= 198 and x <= 228) {
                if (rangeIdx > 0) {
                    rangeIdx -= 1;
                    refreshNavData(1);
                    drawCompactRadar();
                }
                return;
            }
            if (x >= 234 and x <= 264) {
                var maxIdx = getMaxRangeIdx();
                if (rangeIdx < maxIdx) {
                    rangeIdx += 1;
                    refreshNavData(1);
                    drawCompactRadar();
                }
                return;
            }
        }
    }

    # 1a) GROUND MODU: Taksi/Park/Pist etkilesimleri (pan/click)
    if (groundMode) {
        if (contains(globals, "tactical_radar_kroki")) {
            tactical_radar_kroki.onGroundMouseDown(x, y);
        }
        return;
    }

    # 1b) Sol ust [PARK / YER] butonu (x: 10..78, y: 38..58)
    if (!krokiMode and x >= 10 and x <= 78 and y >= 38 and y <= 58) {
        userDismissedGroundMap = 0;
        if (contains(globals, "tactical_radar_kroki")) {
            tactical_radar_kroki.openGroundMode(1);
        }
        return;
    }

    # 1c) Buyutulmus modda ICAO Arama butonu
    if (handleExpandedClick(x, y)) {
        return;
    }

    # 2) KROKI MODU: Pist ucuna tiklama
    if (krokiMode) {
        if (contains(globals, "tactical_radar_kroki")) {
            tactical_radar_kroki.handleKrokiClick(x, y);
        }
        return;
    }

    # 3) RADAR MODU ALT BUTONLAR (y: 306..338)
    var alOn   = isAutolandActive();
    var txOn   = isAutotaxiActive();
    var alPh   = getprop(AL_PHASE_PROP) or "IDLE";
    var isToga = (alPh == "TOGA_START" or alPh == "TOGA_ROLL" or alPh == "TOGA_CLIMB" or alPh == "TOGA_HOLD");
    var curTgt = string.uc(getprop(TARGET_PROP) or "");
    var curRwy = getprop(RWY_TGT_PROP) or "";
    if (y >= 306 and y <= 338) {
        if (txOn and !alOn) {
            if (x >= 200 and x <= 306) {
                if (contains(globals, "autotaxi")) autotaxi.cancel(0);
                drawCompactRadar();
                return;
            }
        } elsif (alOn) {
            if (isToga) {
                var depId = (contains(globals, "autoland") and autoland.togaDepAptId != nil) ? autoland.togaDepAptId : "";
                if (size(curTgt) >= 3 and curTgt != depId) {
                    if (x >= 102 and x <= 160) {
                        if (contains(globals, "autoland")) autoland.startCruise(curTgt);
                        drawCompactRadar();
                        return;
                    }
                    if (x >= 164 and x <= 238) { openKrokiForAutoland(); return; }
                    if (x >= 242 and x <= 306) {
                        if (contains(globals, "autoland")) autoland.stop("TO/GA cancelled — level flight engaged");
                        drawCompactRadar();
                        return;
                    }
                } else {
                    if (x >= 144 and x <= 226) { openKrokiForAutoland(); return; }
                    if (x >= 230 and x <= 306) {
                        if (contains(globals, "autoland")) autoland.stop("TO/GA cancelled — level flight engaged");
                        drawCompactRadar();
                        return;
                    }
                }
            } elsif (size(curRwy) == 0) {
                if (x >= 144 and x <= 226) { openKrokiForAutoland(); return; }
                if (x >= 230 and x <= 306) {
                    if (contains(globals, "autoland")) autoland.stop("Auto-Cruise cancelled");
                    setManualTarget("");
                    return;
                }
            } else {
                if (x >= 154 and x <= 208) {
                    if (contains(globals, "autoland") and contains(autoland, "startToga")) autoland.startToga();
                    drawCompactRadar();
                    return;
                }
                if (x >= 212 and x <= 306) {
                    if (contains(globals, "autoland")) autoland.stop("Autoland cancelled");
                    setManualTarget("");
                    return;
                }
            }
        } elsif (size(curTgt) >= 3) {
            if (x >= 94 and x <= 142) {
                if (contains(globals, "autoland") and contains(autoland, "startToga")) autoland.startToga();
                drawCompactRadar();
                return;
            }
            if (x >= 146 and x <= 196) {
                if (contains(globals, "autoland")) autoland.startCruise(curTgt);
                drawCompactRadar();
                return;
            }
            if (x >= 200 and x <= 252) { openKrokiForAutoland(); return; }
            if (x >= 256 and x <= 306) { setManualTarget(""); return; }
        } else {
            if (x >= 144 and x <= 208) {
                if (contains(globals, "autoland") and contains(autoland, "startToga")) autoland.startToga();
                drawCompactRadar();
                return;
            }
            if (x >= 214 and x <= 306) { openKrokiForAutoland(); return; }
        }
    }

    # 4) Radar uzerindeki havaalanina tiklama (24 px yaricap)
    var bestId   = nil;
    var bestDist = 24.0;
    foreach (var ap; plottedApts) {
        var dx = x - ap[1];
        var dy = y - ap[2];
        var d  = math.sqrt(dx * dx + dy * dy);
        if (d < bestDist) { bestDist = d; bestId = ap[0]; }
    }
    if (bestId != nil) setManualTarget(bestId);
};

# --- Canvas Pencere Olusturma ---

var createCompactRadar = func {
    if (radarWin != nil) return;

    var winType = contains(canvas.Window, "_CLASS") ? "overlay" : nil;
    radarWin = canvas.Window.new([WIN_W, WIN_H], winType, "tactical-radar", 0, 0);
    radarWin.set("capture-events", 1);

    radarCanvas = radarWin.createCanvas();
    radarCanvas.set("view[0]", WIN_W);
    radarCanvas.set("view[1]", WIN_H);
    radarCanvas.setColorBackground(0.0, 0.0, 0.0, 0.0);
    radarRoot = radarCanvas.createGroup();

    radarRoot.createChild("path")
        .rect(1, 1, WIN_W - 2, WIN_H - 2, {"border-radius": 10})
        .setColorFill(0.04, 0.07, 0.08, 0.82)
        .setColor(0.46, 0.82, 0.68, 0.48)
        .setStrokeLineWidth(1.1);

    radarRoot.createChild("path")
        .moveTo(10, 33).lineTo(WIN_W - 10, 33)
        .setColor(0.48, 0.78, 0.68, 0.18)
        .setStrokeLineWidth(0.9);

    txtRange = radarRoot.createChild("text")
        .setText("RDR 20NM")
        .setAlignment("left-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(11)
        .setColor(0.52, 0.92, 0.74, 0.96)
        .setTranslation(10, 18);

    # Ust butonlar: Radar modu ([VNAV], [MAP], [-], [+])
    topZoomGrp = radarRoot.createChild("group");
    btnVnavBox = topZoomGrp.createChild("path")
        .rect(94, 7, 52, 22, {"border-radius": 5})
        .setColorFill(0.10, 0.14, 0.15, 0.84)
        .setColor(0.48, 0.62, 0.60, 0.55)
        .setStrokeLineWidth(1.0);
    btnVnavTxt = topZoomGrp.createChild("text")
        .setText("VNAV --")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(8.5)
        .setColor(0.70, 0.80, 0.78, 0.88)
        .setTranslation(120, 18);

    topZoomGrp.createChild("path")
        .rect(150, 7, 42, 22, {"border-radius": 5})
        .setColorFill(0.08, 0.18, 0.23, 0.88)
        .setColor(0.50, 0.86, 0.94, 0.72)
        .setStrokeLineWidth(1.0);
    btnMapTxt = topZoomGrp.createChild("text")
        .setText("MAP")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(9.5)
        .setColor(0.88, 0.96, 0.98, 0.96)
        .setTranslation(171, 18);

    topZoomGrp.createChild("path")
        .rect(198, 7, 28, 22, {"border-radius": 5})
        .setColorFill(0.09, 0.21, 0.17, 0.88)
        .setColor(0.48, 0.84, 0.70, 0.68)
        .setStrokeLineWidth(1.0);
    topZoomGrp.createChild("text")
        .setText("-")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(14)
        .setColor(0.90, 0.96, 0.94, 0.96)
        .setTranslation(212, 18);

    topZoomGrp.createChild("path")
        .rect(234, 7, 28, 22, {"border-radius": 5})
        .setColorFill(0.09, 0.21, 0.17, 0.88)
        .setColor(0.48, 0.84, 0.70, 0.68)
        .setStrokeLineWidth(1.0);
    topZoomGrp.createChild("text")
        .setText("+")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(13)
        .setColor(0.90, 0.96, 0.94, 0.96)
        .setTranslation(248, 18);

    # Ust butonlar: Kroki modu ([BUYUT], [< GERI])
    topBackGrp = radarRoot.createChild("group");
    topBackGrp.createChild("path")
        .rect(150, 7, 54, 22, {"border-radius": 5})
        .setColorFill(0.08, 0.18, 0.23, 0.88)
        .setColor(0.50, 0.86, 0.94, 0.72)
        .setStrokeLineWidth(1.0);
    topBackGrp.createChild("text")
        .setText("EXPAND")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(9.0)
        .setColor(0.88, 0.96, 0.98, 0.96)
        .setTranslation(177, 18);

    topBackGrp.createChild("path")
        .rect(210, 7, 56, 22, {"border-radius": 5})
        .setColorFill(0.08, 0.18, 0.23, 0.88)
        .setColor(0.50, 0.86, 0.94, 0.72)
        .setStrokeLineWidth(1.0);
    topBackGrp.createChild("text")
        .setText("< BACK")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(10)
        .setColor(0.88, 0.96, 0.98, 0.96)
        .setTranslation(238, 18);
    topBackGrp.hide();

    # Ust butonlar: GROUND modu ([KUCULT / BUYUT], [RADAR])
    topGroundGrp = radarRoot.createChild("group");
    topGroundGrp.createChild("path")
        .rect(142, 7, 62, 22, {"border-radius": 5})
        .setColorFill(0.08, 0.18, 0.23, 0.88)
        .setColor(0.50, 0.86, 0.94, 0.72)
        .setStrokeLineWidth(1.0);
    btnGndSizeTxt = topGroundGrp.createChild("text")
        .setText("SHRINK")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(8.8)
        .setColor(0.88, 0.96, 0.98, 0.96)
        .setTranslation(173, 18);

    topGroundGrp.createChild("path")
        .rect(210, 7, 56, 22, {"border-radius": 5})
        .setColorFill(0.09, 0.21, 0.17, 0.88)
        .setColor(0.48, 0.84, 0.70, 0.72)
        .setStrokeLineWidth(1.0);
    topGroundGrp.createChild("text")
        .setText("RADAR")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(9.0)
        .setColor(0.90, 0.96, 0.94, 0.96)
        .setTranslation(238, 18);
    topGroundGrp.hide();

    # [X] kapat
    radarRoot.createChild("path")
        .rect(274, 7, 30, 22, {"border-radius": 5})
        .setColorFill(0.24, 0.10, 0.10, 0.88)
        .setColor(0.95, 0.52, 0.48, 0.72)
        .setStrokeLineWidth(1.0);
    radarRoot.createChild("text")
        .setText("X")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(11)
        .setColor(0.98, 0.84, 0.82, 0.96)
        .setTranslation(289, 18);

    # Sol ust [PARK / YER] butonu (Radar modunda gorunur)
    parkBtnGrp = radarRoot.createChild("group");
    parkBtnGrp.createChild("path")
        .rect(10, 38, 68, 20, {"border-radius": 5})
        .setColorFill(0.22, 0.18, 0.08, 0.88)
        .setColor(0.96, 0.82, 0.46, 0.75)
        .setStrokeLineWidth(1.0);
    parkBtnGrp.createChild("text")
        .setText("PARK / GND")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(8.2)
        .setColor(0.98, 0.94, 0.82, 0.96)
        .setTranslation(44, 48);

    # Statik radar halkalari + merkez ucak
    radarStatic = radarRoot.createChild("group");
    radarStatic.createChild("path")
        .circle(RADAR_R, CX, CY)
        .setColorFill(0.02, 0.05, 0.06, 0.62)
        .setColor(0.48, 0.84, 0.70, 0.52)
        .setStrokeLineWidth(1.1);
    radarStatic.createChild("path")
        .circle(RADAR_R * 0.666, CX, CY)
        .circle(RADAR_R * 0.333, CX, CY)
        .setColor(0.48, 0.82, 0.70, 0.24)
        .setStrokeLineWidth(0.9)
        .setStrokeDashArray([3, 4]);
    radarStatic.createChild("path")
        .moveTo(CX - RADAR_R, CY).lineTo(CX + RADAR_R, CY)
        .moveTo(CX, CY - RADAR_R).lineTo(CX, CY + RADAR_R)
        .setColor(0.48, 0.82, 0.70, 0.18)
        .setStrokeLineWidth(0.9);

    dynGroup       = radarRoot.createChild("group");
    kStaticCompact = radarRoot.createChild("group");
    kDynCompact    = radarRoot.createChild("group");
    kStaticCompact.hide();
    kDynCompact.hide();

    radarStatic.createChild("path")
        .moveTo(CX, CY - 9).lineTo(CX + 6, CY + 6).lineTo(CX, CY + 2).lineTo(CX - 6, CY + 6).close()
        .setColorFill(0.92, 0.97, 0.95, 0.96)
        .setColor(0.52, 0.92, 0.74, 0.92)
        .setStrokeLineWidth(1.0);

    radarRoot.createChild("path")
        .moveTo(10, 302).lineTo(WIN_W - 10, 302)
        .setColor(0.48, 0.78, 0.68, 0.22)
        .setStrokeLineWidth(0.9);

    txtTarget = radarRoot.createChild("text")
        .setText("AUTO MODE")
        .setAlignment("left-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(10.5)
        .setColor(0.76, 0.90, 0.84, 0.92)
        .setTranslation(12, 323);

    btnTogaBox   = radarRoot.createChild("path");
    btnTogaTxt   = radarRoot.createChild("text").setAlignment("center-center").setFont("LiberationFonts/LiberationSans-Bold.ttf").setFontSize(9.5);
    btnCruiseBox = radarRoot.createChild("path");
    btnCruiseTxt = radarRoot.createChild("text").setAlignment("center-center").setFont("LiberationFonts/LiberationSans-Bold.ttf").setFontSize(9.5);
    btnAutoBox   = radarRoot.createChild("path");
    btnAutoTxt   = radarRoot.createChild("text").setAlignment("center-center").setFont("LiberationFonts/LiberationSans-Bold.ttf").setFontSize(9.5);
    btnCancelBox = radarRoot.createChild("path");
    btnCancelTxt = radarRoot.createChild("text").setAlignment("center-center").setFont("LiberationFonts/LiberationSans-Bold.ttf").setFontSize(9.5);

    ensureUi();

    radarCanvas.addEventListener("mousedown", func(e) { onCompactClick(e); });
    radarCanvas.addEventListener("drag", func(e) {
        if (!isOpen or !groundMode) return;
        var pt = mapEventXY(e);
        if (contains(globals, "tactical_radar_kroki")) tactical_radar_kroki.onGroundDrag(pt[0], pt[1]);
    });
    radarCanvas.addEventListener("mouseup", func(e) {
        if (!isOpen or !groundMode) return;
        var pt = mapEventXY(e);
        if (contains(globals, "tactical_radar_kroki")) tactical_radar_kroki.onGroundMouseUp(pt[0], pt[1]);
    });
    radarCanvas.addEventListener("wheel", func(e) {
        if (!isOpen or !groundMode) return;
        if (contains(globals, "tactical_radar_kroki")) tactical_radar_kroki.onGroundWheel(e.deltaY);
    });

    radarWin.hide();
};

