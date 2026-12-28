# --- RADAR CIZIMI (Heading-Up) ---

var drawCompactRadar = func {
    if (!isOpen or radarWin == nil or dynGroup == nil) return;

    var ac = geo.aircraft_position();
    if (ac == nil) return;

    if (groundMode) {
        if (contains(globals, "tactical_radar_kroki")) {
            tactical_radar_kroki.drawGroundView(ac);
        } else {
            groundMode = 0;
        }
        return;
    }

    if (krokiMode) {
        if (contains(globals, "tactical_radar_kroki")) {
            tactical_radar_kroki.drawKroki(ac);
        } else {
            krokiMode = 0;
        }
        return;
    }

    kStaticCompact.hide();
    kDynCompact.hide();
    topBackGrp.hide();
    topGroundGrp.hide();
    radarStatic.show();
    dynGroup.show();
    topZoomGrp.show();
    parkBtnGrp.show();

    syncExpandedUi();

    refreshNavData(0);

    var rng   = RANGES_NM[rangeIdx];
    var acHdg = getHeading();
    txtRange.setColor(0.52, 0.92, 0.74, 0.96)
            .setText(sprintf("RDR %.0fNM", rng));

    var vnavOn = getprop(VNAV_PROP) ? 1 : 0;
    if (vnavOn) {
        btnVnavBox.setColorFill(0.09, 0.21, 0.17, 0.90)
                  .setColor(0.52, 0.90, 0.74, 0.82)
                  .setStrokeLineWidth(1.1);
        btnVnavTxt.setText("VNAV ON").setColor(0.90, 0.96, 0.94, 0.96);
    } else {
        btnVnavBox.setColorFill(0.10, 0.14, 0.15, 0.84)
                  .setColor(0.48, 0.62, 0.60, 0.55)
                  .setStrokeLineWidth(1.0);
        btnVnavTxt.setText("VNAV --").setColor(0.70, 0.80, 0.78, 0.86);
    }

    dynGroup.removeAllChildren();
    plottedApts = [];

    # 1) Donen pusula harfleri
    var dirs = [["N", 0.0], ["E", 90.0], ["S", 180.0], ["W", 270.0]];
    foreach (var d; dirs) {
        var rel = normdeg180(d[1] - acHdg) * D2R;
        var lx = CX + math.sin(rel) * (RADAR_R + 10.0);
        var ly = CY - math.cos(rel) * (RADAR_R + 10.0);
        dynGroup.createChild("text")
            .setText(d[0])
            .setAlignment("center-center")
            .setFont("LiberationFonts/LiberationSans-Bold.ttf")
            .setFontSize(9.5)
            .setColor(d[0] == "N" ? 0.52 : 0.52, d[0] == "N" ? 0.88 : 0.86, d[0] == "N" ? 0.96 : 0.72, 0.84)
            .setTranslation(lx, ly);
    }

    # 2) Route Manager ucus plani
    var routeNode = props.globals.getNode("/autopilot/route-manager/route");
    if (routeNode != nil) {
        var wps = routeNode.getChildren("wp");
        if (size(wps) >= 2) {
            var rPath = dynGroup.createChild("path")
                .setColor(0.78, 0.62, 0.96, 0.80)
                .setStrokeLineWidth(1.4)
                .setStrokeDashArray([4, 3]);
            var started = 0;
            foreach (var wp; wps) {
                var latN = wp.getNode("latitude-deg");
                var lonN = wp.getNode("longitude-deg");
                if (latN == nil or lonN == nil) continue;
                var lat = latN.getValue();
                var lon = lonN.getValue();
                if (lat == nil or lon == nil or (lat == 0 and lon == 0)) continue;
                var p = projectToRadar(ac, acHdg, geo.Coord.new().set_latlon(lat, lon), rng);
                if (!started) { rPath.moveTo(p[0], p[1]); started = 1; }
                else          { rPath.lineTo(p[0], p[1]); }
                if (p[2] <= rng * 0.98) {
                    dynGroup.createChild("path")
                        .circle(2.5, p[0], p[1])
                        .setColorFill(0.90, 0.50, 1.0, 0.90)
                        .setStrokeLineWidth(0.0);
                }
            }
        }
    }

    # 3) Yakin VOR istasyonlari
    foreach (var v; cachedVors) {
        var pv = projectToRadar(ac, acHdg, v.coord, rng);
        if (pv[2] > rng * 0.96) continue;
        dynGroup.createChild("path")
            .moveTo(pv[0], pv[1] - 3.5).lineTo(pv[0] + 3.5, pv[1] + 2.5).lineTo(pv[0] - 3.5, pv[1] + 2.5).close()
            .setColor(0.25, 0.78, 0.85, 0.55)
            .setStrokeLineWidth(1.0);
        dynGroup.createChild("text")
            .setText(v.id)
            .setAlignment("left-center")
            .setFont("LiberationFonts/LiberationSans-Regular.ttf")
            .setFontSize(8.0)
            .setColor(0.35, 0.82, 0.90, 0.60)
            .setTranslation(pv[0] + 5, pv[1]);
    }

    # 4) Yakin AI Ucak Gemileri
    var aiNode = props.globals.getNode("/ai/models");
    if (aiNode != nil) {
        foreach (var c; aiNode.getChildren("carrier")) {
            var latN = c.getNode("position/latitude-deg");
            var lonN = c.getNode("position/longitude-deg");
            if (latN == nil or lonN == nil) continue;
            var lat = latN.getValue();
            var lon = lonN.getValue();
            if (lat == nil or lon == nil) continue;
            var pc = projectToRadar(ac, acHdg, geo.Coord.new().set_latlon(lat, lon), rng);
            if (pc[2] > rng * 0.98) continue;
            dynGroup.createChild("path")
                .moveTo(pc[0], pc[1] - 5).lineTo(pc[0] + 5, pc[1]).lineTo(pc[0], pc[1] + 5).lineTo(pc[0] - 5, pc[1]).close()
                .setColorFill(0.25, 0.95, 1.0, 0.92)
                .setColor(1.0, 1.0, 1.0, 0.9)
                .setStrokeLineWidth(0.8);
            dynGroup.createChild("text")
                .setText("CVN")
                .setAlignment("left-center")
                .setFont("LiberationFonts/LiberationSans-Bold.ttf")
                .setFontSize(9.0)
                .setColor(0.30, 0.96, 1.0, 0.95)
                .setTranslation(pc[0] + 7, pc[1]);
        }
    }

    # 5) Yakin Havaalanlari
    var manualId = string.uc(getprop(TARGET_PROP) or "");
    var rmDestId = string.uc(getprop("/autopilot/route-manager/destination/airport") or "");

    foreach (var a; cachedApts) {
        var pa = projectToRadar(ac, acHdg, a.coord, rng);
        if (pa[2] > rng * 0.98) continue;

        var isManual = (size(manualId) >= 3 and a.id == manualId);
        var isRoute  = (!isManual and size(rmDestId) >= 3 and a.id == rmDestId);
        var rRel = normdeg180(a.hdg - acHdg) * D2R;
        var rdx = math.sin(rRel) * 6.5;
        var rdy = -math.cos(rRel) * 6.5;
        var isPaved = (contains(a, "hasPaved") and a.hasPaved);

        var cr = isManual ? 0.25 : (isRoute ? 1.0 : (isPaved ? 0.20 : 0.78));
        var cg = isManual ? 0.96 : (isRoute ? 0.82 : (isPaved ? 1.00 : 0.68));
        var cb = isManual ? 1.00 : (isRoute ? 0.25 : (isPaved ? 0.50 : 0.28));

        if (isManual) {
            dynGroup.createChild("path")
                .circle(9.5, pa[0], pa[1])
                .setColor(0.25, 0.96, 1.0, 0.95)
                .setStrokeLineWidth(1.5);
        }

        dynGroup.createChild("path")
            .moveTo(pa[0] - rdx, pa[1] - rdy).lineTo(pa[0] + rdx, pa[1] + rdy)
            .setColor(cr, cg, cb, 0.98)
            .setStrokeLineWidth(isManual ? 2.6 : 2.0)
            .setStrokeLineCap("round");

        dynGroup.createChild("text")
            .setText(a.id)
            .setAlignment("left-center")
            .setFont(isManual ? "LiberationFonts/LiberationSans-Bold.ttf" : "LiberationFonts/LiberationSans-Regular.ttf")
            .setFontSize(isManual ? 10.5 : 9.0)
            .setColor(cr, cg, cb, 0.95)
            .setTranslation(pa[0] + 8, pa[1]);

        append(plottedApts, [a.id, pa[0], pa[1], pa[2]]);
    }

    # 5b) TO/GA vektoru, 30 NM Dijkstra vadi rotasi veya Oto-Seyir vektoru
    var alOn   = isAutolandActive();
    var txOn   = isAutotaxiActive();
    var ph     = getprop(AL_PHASE_PROP) or "ACTIVE";
    var isToga = (ph == "TOGA_START" or ph == "TOGA_ROLL" or ph == "TOGA_CLIMB" or ph == "TOGA_HOLD");
    if (alOn and isToga and contains(globals, "autoland")) {
        var tRel = normdeg180((autoland.togaHdg or acHdg) - acHdg) * D2R;
        var tx   = CX + (math.sin(tRel) * (RADAR_R - 6.0));
        var ty   = CY - (math.cos(tRel) * (RADAR_R - 6.0));
        dynGroup.createChild("path")
            .moveTo(CX, CY).lineTo(tx, ty)
            .setColor(1.0, 0.78, 0.22, 0.85)
            .setStrokeLineWidth(2.0)
            .setStrokeDashArray([6, 3]);
        dynGroup.createChild("path")
            .circle(3.8, tx, ty)
            .setColorFill(1.0, 0.82, 0.25, 0.96)
            .setStrokeLineWidth(0.0);
        var tlx = math.clamp(tx, 54.0, WIN_W - 54.0);
        var tly = math.clamp(ty + ((ty > CY) ? -12.0 : 12.0), 46.0, 290.0);
        dynGroup.createChild("text")
            .setText(sprintf("TO/GA %03.0f° %.0fft", autoland.togaHdg or acHdg, autoland.togaSafeAltFt or 0))
            .setAlignment("center-center")
            .setFont("LiberationFonts/LiberationSans-Bold.ttf")
            .setFontSize(8.2)
            .setColor(1.0, 0.88, 0.35, 0.96)
            .setTranslation(tlx, tly);
    } elsif (alOn and contains(globals, "autoland") and size(autoland.approachRouteWps) > 0 and
        (ph == "CRUISE" or ph == "BASE" or ph == "TURNIN" or ph == "APPROACH")) {
        var rWps  = autoland.approachRouteWps;
        var rIdx  = math.clamp(autoland.approachRouteIdx or 0, 0, size(rWps) - 1);
        var vPath = dynGroup.createChild("path")
            .setColor(0.20, 1.0, 0.72, 0.88)
            .setStrokeLineWidth(2.0)
            .setStrokeDashArray([6, 3]);
        vPath.moveTo(CX, CY);
        for (var wi = rIdx; wi < size(rWps); wi += 1) {
            var wp = rWps[wi];
            var pw = projectToRadar(ac, acHdg, wp.coord, rng);
            var wx = pw[0];
            var wy = pw[1];
            if (pw[2] > rng * 0.96) {
                wx = CX + (math.sin(pw[3]) * (RADAR_R - 4.0));
                wy = CY - (math.cos(pw[3]) * (RADAR_R - 4.0));
            }
            vPath.lineTo(wx, wy);
            if (pw[2] <= rng * 0.96) {
                var isCurWp = (wi == rIdx and ph == "BASE");
                dynGroup.createChild("path")
                    .circle(isCurWp ? 4.2 : 2.8, wx, wy)
                    .setColorFill(isCurWp ? 1.0 : 0.22, 1.0, isCurWp ? 0.30 : 0.75, 0.96)
                    .setStrokeLineWidth(0.0);
                if (isCurWp or wi == size(rWps) - 1) {
                    dynGroup.createChild("text")
                        .setText(sprintf("%.0fft", wp.altFt))
                        .setAlignment("left-center")
                        .setFont("LiberationFonts/LiberationMono-Bold.ttf")
                        .setFontSize(7.5)
                        .setColor(0.85, 1.0, 0.88, 0.92)
                        .setTranslation(wx + 6, wy - 4);
                }
            }
        }
        if (autoland.targetTdCoord != nil) {
            var pTd = projectToRadar(ac, acHdg, autoland.targetTdCoord, rng);
            if (pTd[2] <= rng * 0.98) vPath.lineTo(pTd[0], pTd[1]);
        }
    } elsif (alOn and size(manualId) >= 3 and (ph == "CRUISE" or ph == "HOLD") and
        contains(globals, "autoland") and autoland.targetAptCoord != nil) {
        var pt = projectToRadar(ac, acHdg, autoland.targetAptCoord, rng);
        var ex = pt[0];
        var ey = pt[1];
        var outOfRng = (pt[2] > rng * 0.96);
        if (outOfRng) {
            ex = CX + (math.sin(pt[3]) * (RADAR_R - 4.0));
            ey = CY - (math.cos(pt[3]) * (RADAR_R - 4.0));
        }
        dynGroup.createChild("path")
            .moveTo(CX, CY).lineTo(ex, ey)
            .setColor(0.25, 0.96, 1.0, 0.58)
            .setStrokeLineWidth(1.3)
            .setStrokeDashArray([5, 4]);
        if (outOfRng) {
            dynGroup.createChild("path")
                .circle(4.0, ex, ey)
                .setColorFill(0.25, 0.96, 1.0, 0.96)
                .setStrokeLineWidth(0.0);
            var lx = math.clamp(ex, 42.0, WIN_W - 42.0);
            var ly = math.clamp(ey + ((ey > CY) ? -12.0 : 12.0), 46.0, 290.0);
            dynGroup.createChild("text")
                .setText(sprintf("%s %.0fNM", manualId, pt[2]))
                .setAlignment("center-center")
                .setFont("LiberationFonts/LiberationSans-Bold.ttf")
                .setFontSize(8.5)
                .setColor(0.32, 0.98, 1.0, 0.96)
                .setTranslation(lx, ly);
        }
    }

    # 6) Alt durum cubugu & butonlar
    if (txOn and !alOn) {
        btnTogaBox.hide(); btnTogaTxt.hide();
        btnCruiseBox.hide(); btnCruiseTxt.hide();
        btnAutoBox.hide(); btnAutoTxt.hide();
        var txTxt = contains(globals, "autotaxi") ? autotaxi.getStatusText() : "TAXI ACTIVE";
        txtTarget.setColor(0.96, 0.84, 0.48, 0.96).setText(txTxt);
        btnCancelBox.reset().rect(202, 310, 104, 25, {"border-radius": 5}).setColorFill(0.24, 0.10, 0.10, 0.90).setColor(0.95, 0.52, 0.48, 0.80).setStrokeLineWidth(1.1);
        btnCancelTxt.setText("CANCEL TAXI").setColor(0.98, 0.88, 0.86, 0.96).setTranslation(254, 323);
        btnCancelBox.show(); btnCancelTxt.show();
    } elsif (alOn) {
        var rw = getprop(RWY_TGT_PROP) or "";
        if (isToga) {
            btnTogaBox.hide(); btnTogaTxt.hide();
            var depId = (contains(globals, "autoland") and autoland.togaDepAptId != nil) ? autoland.togaDepAptId : "";
            if (size(manualId) >= 3 and manualId != depId) {
                txtTarget.setColor(0.50, 0.86, 0.94, 0.96).setText("TGT: " ~ manualId);
                btnCruiseBox.reset().rect(104, 310, 58, 25, {"border-radius": 5}).setColorFill(0.08, 0.18, 0.23, 0.90).setColor(0.50, 0.86, 0.94, 0.78).setStrokeLineWidth(1.1);
                btnCruiseTxt.setText("CRUISE").setColor(0.88, 0.96, 0.98, 0.96).setTranslation(133, 323);
                btnCruiseBox.show(); btnCruiseTxt.show();
                btnAutoBox.reset().rect(166, 310, 74, 25, {"border-radius": 5}).setColorFill(0.09, 0.21, 0.17, 0.90).setColor(0.52, 0.90, 0.74, 0.78).setStrokeLineWidth(1.1);
                btnAutoTxt.setText("SEL RWY").setColor(0.90, 0.96, 0.94, 0.96).setTranslation(203, 323);
                btnAutoBox.show(); btnAutoTxt.show();
                btnCancelBox.reset().rect(244, 310, 62, 25, {"border-radius": 5}).setColorFill(0.24, 0.10, 0.10, 0.90).setColor(0.95, 0.52, 0.48, 0.78).setStrokeLineWidth(1.1);
                btnCancelTxt.setText("CANCEL").setColor(0.98, 0.88, 0.86, 0.96).setTranslation(275, 323);
                btnCancelBox.show(); btnCancelTxt.show();
            } else {
                btnCruiseBox.hide(); btnCruiseTxt.hide();
                var stgLbl = (ph == "TOGA_START") ? "SPOOL" : ((ph == "TOGA_ROLL") ? "ROLL" : ((ph == "TOGA_CLIMB") ? "CLIMB" : "LEVEL"));
                txtTarget.setColor(0.96, 0.84, 0.48, 0.96).setText("TO/GA: " ~ stgLbl);
                btnAutoBox.reset().rect(146, 310, 82, 25, {"border-radius": 5}).setColorFill(0.09, 0.21, 0.17, 0.90).setColor(0.52, 0.90, 0.74, 0.78).setStrokeLineWidth(1.1);
                btnAutoTxt.setText("SEL RWY").setColor(0.90, 0.96, 0.94, 0.96).setTranslation(187, 323);
                btnAutoBox.show(); btnAutoTxt.show();
                btnCancelBox.reset().rect(232, 310, 74, 25, {"border-radius": 5}).setColorFill(0.24, 0.10, 0.10, 0.90).setColor(0.95, 0.52, 0.48, 0.78).setStrokeLineWidth(1.1);
                btnCancelTxt.setText("CANCEL").setColor(0.98, 0.88, 0.86, 0.96).setTranslation(269, 323);
                btnCancelBox.show(); btnCancelTxt.show();
            }
        } elsif (size(rw) == 0) {
            btnTogaBox.hide(); btnTogaTxt.hide();
            btnCruiseBox.hide(); btnCruiseTxt.hide();
            var lbl = (ph == "HOLD") ? ("HOLD: " ~ manualId) : ("CRUISE: " ~ manualId);
            txtTarget.setColor(0.50, 0.86, 0.94, 0.96).setText(lbl);
            btnAutoBox.reset().rect(146, 310, 82, 25, {"border-radius": 5}).setColorFill(0.09, 0.21, 0.17, 0.90).setColor(0.52, 0.90, 0.74, 0.78).setStrokeLineWidth(1.1);
            btnAutoTxt.setText("SEL RWY").setColor(0.90, 0.96, 0.94, 0.96).setTranslation(187, 323);
            btnAutoBox.show(); btnAutoTxt.show();
            btnCancelBox.reset().rect(232, 310, 74, 25, {"border-radius": 5}).setColorFill(0.24, 0.10, 0.10, 0.90).setColor(0.95, 0.52, 0.48, 0.78).setStrokeLineWidth(1.1);
            btnCancelTxt.setText("CANCEL").setColor(0.98, 0.88, 0.86, 0.96).setTranslation(269, 323);
            btnCancelBox.show(); btnCancelTxt.show();
        } else {
            btnCruiseBox.hide(); btnCruiseTxt.hide();
            btnAutoBox.hide(); btnAutoTxt.hide();
            txtTarget.setColor(0.50, 0.86, 0.94, 0.96).setText(sprintf("AL: %s %s [%s]", manualId, rw, ph));
            btnTogaBox.reset().rect(156, 310, 54, 25, {"border-radius": 5}).setColorFill(0.22, 0.18, 0.08, 0.90).setColor(0.96, 0.82, 0.46, 0.78).setStrokeLineWidth(1.1);
            btnTogaTxt.setText("TO/GA").setColor(0.98, 0.94, 0.82, 0.96).setTranslation(183, 323);
            btnTogaBox.show(); btnTogaTxt.show();
            btnCancelBox.reset().rect(214, 310, 92, 25, {"border-radius": 5}).setColorFill(0.24, 0.10, 0.10, 0.90).setColor(0.95, 0.52, 0.48, 0.78).setStrokeLineWidth(1.1);
            btnCancelTxt.setText("CANCEL AL").setColor(0.98, 0.88, 0.86, 0.96).setTranslation(260, 323);
            btnCancelBox.show(); btnCancelTxt.show();
        }
    } elsif (size(manualId) >= 3) {
        txtTarget.setColor(0.50, 0.86, 0.94, 0.96).setText("TGT: " ~ manualId);
        btnTogaBox.reset().rect(98, 310, 48, 25, {"border-radius": 5}).setColorFill(0.22, 0.18, 0.08, 0.90).setColor(0.96, 0.82, 0.46, 0.78).setStrokeLineWidth(1.1);
        btnTogaTxt.setText("TO/GA").setColor(0.98, 0.94, 0.82, 0.96).setTranslation(122, 323);
        btnTogaBox.show(); btnTogaTxt.show();
        btnCruiseBox.reset().rect(150, 310, 48, 25, {"border-radius": 5}).setColorFill(0.08, 0.18, 0.23, 0.90).setColor(0.50, 0.86, 0.94, 0.78).setStrokeLineWidth(1.1);
        btnCruiseTxt.setText("CRZ").setColor(0.88, 0.96, 0.98, 0.96).setTranslation(174, 323);
        btnCruiseBox.show(); btnCruiseTxt.show();
        btnAutoBox.reset().rect(202, 310, 52, 25, {"border-radius": 5}).setColorFill(0.09, 0.21, 0.17, 0.90).setColor(0.52, 0.90, 0.74, 0.78).setStrokeLineWidth(1.1);
        btnAutoTxt.setText("LAND").setColor(0.90, 0.96, 0.94, 0.96).setTranslation(228, 323);
        btnAutoBox.show(); btnAutoTxt.show();
        btnCancelBox.reset().rect(258, 310, 48, 25, {"border-radius": 5}).setColorFill(0.24, 0.10, 0.10, 0.90).setColor(0.95, 0.52, 0.48, 0.78).setStrokeLineWidth(1.1);
        btnCancelTxt.setText("CLR").setColor(0.98, 0.88, 0.86, 0.96).setTranslation(282, 323);
        btnCancelBox.show(); btnCancelTxt.show();
    } else {
        btnCruiseBox.hide(); btnCruiseTxt.hide();
        btnCancelBox.hide(); btnCancelTxt.hide();
        var mode = getprop("/devices/status/mice/mouse[0]/mode") or 0;
        var hint = (mode == 1) ? " (Tab: Click)" : " (Click Apt)";
        if (size(rmDestId) >= 3) {
            txtTarget.setColor(0.96, 0.84, 0.48, 0.92).setText("RTE: " ~ rmDestId);
        } else {
            txtTarget.setColor(0.74, 0.88, 0.84, 0.90).setText("AUTO" ~ hint);
        }
        btnTogaBox.reset().rect(148, 310, 64, 25, {"border-radius": 5}).setColorFill(0.22, 0.18, 0.08, 0.90).setColor(0.96, 0.82, 0.46, 0.78).setStrokeLineWidth(1.1);
        btnTogaTxt.setText("TO/GA").setColor(0.98, 0.94, 0.82, 0.96).setTranslation(180, 323);
        btnTogaBox.show(); btnTogaTxt.show();
        btnAutoBox.reset().rect(216, 310, 90, 25, {"border-radius": 5}).setColorFill(0.09, 0.21, 0.17, 0.90).setColor(0.52, 0.90, 0.74, 0.78).setStrokeLineWidth(1.1);
        btnAutoTxt.setText("AUTOLAND").setColor(0.90, 0.96, 0.94, 0.96).setTranslation(261, 323);
        btnAutoBox.show(); btnAutoTxt.show();
    }
};

# --- Ortak Cizim & Dis Arayuz ---

var redrawActive = func {
    updateRadarVisibility();
    if (!isOpen) return;
    drawCompactRadar();
};

var stepDraw = func {
    if (isStandby()) return;
    checkAutoGroundTransitions();
    updateRadarVisibility();
    if (!isOpen) return;
    drawCompactRadar();
};

var isPanelShown = func {
    return shouldShowRadar() ? 1 : 0;
};

var setPanelMaster = func(on) {
    enabled    = on ? 1 : 0;
    manualPin  = on ? 1 : 0;
    krokiMode  = 0;
    groundMode = 0;
    if (!on) {
        expanded = 0;
        positionWindows();
    }
    updateRadarVisibility();
    if (isOpen) redrawActive();
};

var toggle = func {
    if (isStandby()) { gui.popupTip("AddOn: Standby", 1.6); return; }
    if (!shouldShowRadar()) {
        enabled    = 1;
        manualPin  = (!isYokeContext() and !isAutolandActive()) ? 1 : 0;
        krokiMode  = 0;
        groundMode = 0;
        expanded   = 0;
        positionWindows();
        updateRadarVisibility();
        drawCompactRadar();
        gui.popupTip("Tactical Radar: ON (Alt+M)", 1.5);
    } else {
        enabled    = 0;
        manualPin  = 0;
        krokiMode  = 0;
        groundMode = 0;
        expanded   = 0;
        positionWindows();
        updateRadarVisibility();
        gui.popupTip("Tactical Radar: OFF (Alt+M)", 1.5);
    }
};

    # toggleExpand ve submitIcaoSearch artik 15_expanded_search.nas icinde dogrudan tanimli

var openKrokiForAutoland = func {
    if (contains(globals, "tactical_radar_kroki")) {
        tactical_radar_kroki.openKrokiForAutoland();
    }
};

var onAutolandTrigger = func {
    if (isStandby()) { gui.popupTip("AddOn: Standby", 1.6); return; }
    if (contains(globals, "tactical_radar_kroki")) {
        tactical_radar_kroki.onAutolandTrigger();
    }
};



var init = func {
    if (initialized) return;
    initialized = 1;

    props.globals.initNode(TARGET_PROP, "", "STRING");
    props.globals.initNode(RWY_TGT_PROP, "", "STRING");
    props.globals.initNode(SEARCH_PROP, "", "STRING");
    lastNonGlanceMode = getprop("/devices/status/mice/mouse[0]/mode") or 0;
    if (lastNonGlanceMode == 3) lastNonGlanceMode = 0;

    createCompactRadar();
    positionWindows();
    updateRadarVisibility();

    setlistener("/devices/status/mice/mouse[0]/mode", func {
        updateRadarVisibility();
        if (isOpen) redrawActive();
    }, 0, 0);
    setlistener("/sim/autoflight/enabled", func {
        updateRadarVisibility();
        if (isOpen) redrawActive();
    }, 0, 0);
    setlistener(AL_ACT_PROP, func {
        updateRadarVisibility();
        if (isOpen) redrawActive();
    }, 0, 0);
    setlistener("/sim/autotaxi/active", func {
        updateRadarVisibility();
        if (isOpen) redrawActive();
    }, 0, 0);
    setlistener("/sim/current-view/internal", func { updateRadarVisibility(); }, 0, 0);
    setlistener("/sim/current-view/view-number", func { updateRadarVisibility(); }, 0, 0);
    setlistener(VNAV_PROP, func {
        if (isOpen) drawCompactRadar();
    }, 0, 0);
    setlistener("/sim/startup/xsize", func { positionWindows(); }, 0, 0);
    setlistener("/sim/startup/ysize", func { positionWindows(); }, 0, 0);

    radarTimer = maketimer(DRAW_DT, stepDraw);
    radarTimer.start();

    print("tactical_radar: loaded (Modular Radar [Alt+M] + Expand [MAP] + Runway Chart [Alt+L] + Ground Chart)");
};

setlistener("/sim/signals/fdm-initialized", func(n) {
    if (n.getValue()) init();
}, 1, 0);
