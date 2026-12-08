# ==============================================================================
# Taktik Radar - Onbellekli Pist Krokisi (Alt+L) & Yuksek Kaliteli Yer/Park
#                Krokisi (GROUND Modu + Autotaxi + Sinir Kutusu + Dolu Park)
# ==============================================================================

# --- Autoland Pist Krokisi Durumu ---
var krokiAptId       = "";
var krokiAptObj      = nil;
var krokiCache       = nil;
var krokiButtons     = [];     # [rwyId, px, py]
var krokiStaticDirty = 1;
var krokiLastBestId  = "";

# --- GROUND (Yer/Park) Krokisi Durumu ---
var gndAptId         = "";
var gndData          = nil;
var gndRef           = nil;
var gndMinX          = -500.0;
var gndMaxX          = 500.0;
var gndMinY          = -500.0;
var gndMaxY          = 500.0;
var gndZoom          = 1.0;
var gndPanX          = 0.0;    # view-px cinsinden pan
var gndPanY          = 0.0;
var gndStaticDirty   = 1;
var gndLastScanReady = -1;
var gndParkBtns      = [];     # [parkIdx, px, py, label]
var gndRwyBtns       = [];     # [rwyId, px, py]
var gndFbBtns        = [];     # [action, arg, x1, y1, x2, y2]
var gndDragging      = 0;
var gndDragStartX    = 0.0;
var gndDragStartY    = 0.0;
var gndDragPan0X     = 0.0;
var gndDragPan0Y     = 0.0;
var gndDragDist      = 0.0;

var markDirty = func {
    krokiStaticDirty = 1;
    gndStaticDirty   = 1;
};

# ==============================================================================
# BOLUM A: AUTOLAND PIST KROKISI (Alt+L)
# ==============================================================================

var resolveTargetAirportForKroki = func {
    if (!contains(globals, "tactical_radar")) return nil;
    var id = string.uc(getprop(tactical_radar.TARGET_PROP) or "");
    if (size(id) < 3 and contains(globals, "approach_hud") and
        approach_hud.lockedAptId != nil and !approach_hud.lockedIsCarrier) {
        id = approach_hud.lockedAptId;
    }
    if (size(id) < 3) {
        var nearest = airportinfo();
        if (nearest != nil) id = nearest.id;
    }
    if (size(id) < 3) return nil;
    var err = [];
    var apt = call(airportinfo, [id], nil, nil, err);
    if (size(err) > 0 or apt == nil) return nil;
    return apt;
};

var buildKrokiCache = func(apt) {
    krokiCache = nil;
    if (apt == nil or !contains(globals, "tactical_radar")) return;

    var D2R = tactical_radar.D2R;
    var rwys = tactical_radar.getUniqueRunways(apt);
    var ref  = geo.Coord.new().set_latlon(apt.lat, apt.lon);
    var minX = 1e9; var maxX = -1e9;
    var minY = 1e9; var maxY = -1e9;
    var segs = [];
    var aptElM = apt.elevation or 0.0;
    var anyGeoValid = 0;

    var calcAppObstM = func(thrCoord, landHdg) {
        var bc = tactical_radar.normdeg360(landHdg + 180.0);
        var worst = 0.0;
        foreach (var dNm; [1.5, 3.0, 5.0, 7.0]) {
            var dM = dNm * 1852.0;
            var pt = geo.Coord.new(thrCoord).apply_course_distance(bc, dM);
            var gi = geodinfo(pt.lat(), pt.lon());
            if (gi != nil and gi[0] != nil) {
                anyGeoValid = 1;
                var gsM  = aptElM + (dM * 0.052408);
                var penM = gi[0] - (gsM - 60.0);
                if (penM > worst) worst = penM;
            }
        }
        return worst;
    };

    var bestPavedLen = 0.0;
    var bestPavedSrf = "";
    var maxAnyLen    = 0.0;
    var maxAnySrf    = "";

    foreach (var rw; rwys) {
        var rLen = math.max(200.0, rw.length or 1200.0);
        var rHdg = rw.heading or 0.0;
        var p1 = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        var p2 = geo.Coord.new(p1).apply_course_distance(rHdg, rLen);

        var d1 = ref.distance_to(p1);
        var b1 = (d1 > 0.1) ? ref.course_to(p1) * D2R : 0.0;
        var x1 = d1 * math.sin(b1);
        var y1 = d1 * math.cos(b1);

        var d2 = ref.distance_to(p2);
        var b2 = (d2 > 0.1) ? ref.course_to(p2) * D2R : 0.0;
        var x2 = d2 * math.sin(b2);
        var y2 = d2 * math.cos(b2);

        if (x1 < minX) minX = x1; if (x1 > maxX) maxX = x1;
        if (x2 < minX) minX = x2; if (x2 > maxX) maxX = x2;
        if (y1 < minY) minY = y1; if (y1 > maxY) maxY = y1;
        if (y2 < minY) minY = y2; if (y2 > maxY) maxY = y2;

        var recId  = nil;
        var recHdg = tactical_radar.normdeg360(rHdg + 180.0);
        if (apt.runways != nil) {
            var bestRecD = 150.0;
            foreach (var kId; keys(apt.runways)) {
                if (kId == rw.id or kId[0] == `H`) continue;
                var krw = apt.runways[kId];
                if (krw == nil or krw.lat == nil or krw.lon == nil) continue;
                var kc = geo.Coord.new().set_latlon(krw.lat, krw.lon);
                var dd = kc.distance_to(p2);
                if (dd < bestRecD) {
                    bestRecD = dd;
                    recId = kId;
                    recHdg = krw.heading or recHdg;
                }
            }
        }

        var rSrf  = (rw.surface != nil) ? rw.surface : 1;
        var paved = tactical_radar.isPavedSurface(rSrf);
        var sTag  = tactical_radar.surfTag(rSrf);
        if (rLen > maxAnyLen) { maxAnyLen = rLen; maxAnySrf = sTag; }
        if (paved and rLen > bestPavedLen) { bestPavedLen = rLen; bestPavedSrf = sTag; }

        var obs1M = calcAppObstM(p1, rHdg);
        var obs2M = (recId != nil) ? calcAppObstM(p2, recHdg) : 0.0;

        append(segs, {
            id1: rw.id, hdg1: rHdg, x1: x1, y1: y1, obs1: obs1M,
            id2: recId, hdg2: recHdg, x2: x2, y2: y2, obs2: obs2M,
            widM: rw.width or 45.0, lenM: rLen, surf: rSrf, sTag: sTag, paved: paved
        });
    }

    krokiCache = {
        segs: segs, ref: ref, minX: minX, maxX: maxX, minY: minY, maxY: maxY,
        terrainLoaded: anyGeoValid, bestPavedLen: bestPavedLen, bestPavedSrf: bestPavedSrf,
        maxAnyLen: maxAnyLen, maxAnySrf: maxAnySrf
    };
    krokiStaticDirty = 1;
    krokiLastBestId  = "";
};

var openKrokiForAutoland = func {
    if (!contains(globals, "tactical_radar")) return;
    var apt = resolveTargetAirportForKroki();
    if (apt == nil) {
        gui.popupTip("Kroki icin havaalani bulunamadi", 2.0);
        return;
    }
    krokiAptId  = apt.id;
    krokiAptObj = apt;
    buildKrokiCache(apt);
    tactical_radar.enabled    = 1;
    tactical_radar.groundMode = 0;
    tactical_radar.krokiMode  = 1;
    gndMapGrp   = nil;
    gndDragging = 0;
    tactical_radar.positionWindows();
    tactical_radar.updateRadarVisibility();
    tactical_radar.redrawActive();
    gui.popupTip("KROKI: " ~ apt.id ~ " — Inmek istedigin piste tikla (Tab: Imlec)", 2.8);
};

var onAutolandTrigger = func {
    if (!contains(globals, "tactical_radar")) return;
    if (tactical_radar.isAutolandActive()) {
        var curRwy = getprop(tactical_radar.RWY_TGT_PROP) or "";
        if (size(curRwy) == 0 and !tactical_radar.krokiMode) {
            openKrokiForAutoland();
            return;
        }
        tactical_radar.krokiMode = 0;
        if (contains(globals, "autoland")) {
            autoland.stop("Autoland / Oto-Seyir iptal edildi (Alt+L)");
        }
        tactical_radar.redrawActive();
        return;
    }
    openKrokiForAutoland();
};

var handleKrokiClick = func(x, y) {
    if (!contains(globals, "tactical_radar")) return;
    var bestRwy = nil;
    var bestD   = 26.0;
    foreach (var btn; krokiButtons) {
        var dx = x - btn[1];
        var dy = y - btn[2];
        var d  = math.sqrt(dx * dx + dy * dy);
        if (d < bestD) { bestD = d; bestRwy = btn[0]; }
    }
    if (bestRwy != nil and krokiAptObj != nil) {
        tactical_radar.krokiMode = 0;
        if (contains(globals, "autoland")) {
            autoland.start(krokiAptObj.id, bestRwy);
        }
        tactical_radar.redrawActive();
    }
};

var drawKroki = func(ac) {
    if (!contains(globals, "tactical_radar")) return;
    if (krokiAptObj == nil or krokiCache == nil) {
        tactical_radar.krokiMode = 0;
        return;
    }

    var D2R     = tactical_radar.D2R;
    var boxX    = 12.0;
    var boxY    = 36.0;
    var boxW    = tactical_radar.WIN_W - 24.0;
    var boxH    = 258.0;
    var kcx     = boxX + (boxW * 0.5);
    var kcy     = boxY + (boxH * 0.5);
    var fitPx   = 172.0;
    var sGrp    = tactical_radar.kStaticCompact;
    var dGrp    = tactical_radar.kDynCompact;
    var titleEl = tactical_radar.txtRange;
    var infoEl  = tactical_radar.txtTarget;

    tactical_radar.radarStatic.hide();
    tactical_radar.dynGroup.hide();
    tactical_radar.topZoomGrp.hide();
    tactical_radar.topGroundGrp.hide();
    tactical_radar.parkBtnGrp.hide();
    tactical_radar.topBackGrp.show();
    tactical_radar.btnTogaBox.hide();   tactical_radar.btnTogaTxt.hide();
    tactical_radar.btnCruiseBox.hide(); tactical_radar.btnCruiseTxt.hide();
    tactical_radar.btnAutoBox.hide();   tactical_radar.btnAutoTxt.hide();
    tactical_radar.btnCancelBox.hide(); tactical_radar.btnCancelTxt.hide();

    if (contains(tactical_radar, "hideExpandedUi")) {
        tactical_radar.hideExpandedUi();
    }

    sGrp.show();
    dGrp.show();

    titleEl.setColor(0.30, 0.96, 1.0, 0.98)
           .setText("KROKI: " ~ krokiAptObj.id ~ " (PIST)");

    var wSpd = getprop("/environment/wind-speed-kt") or 0.0;
    var wDir = getprop("/environment/wind-from-heading-deg") or 0.0;
    var segs = krokiCache.segs;

    var bestScore = -99999.0;
    var bestEndId = "";
    var bestSeg   = nil;
    foreach (var sg; segs) {
        var surfBonus = (sg.paved ? 500.0 : 0.0) + (sg.lenM * 0.05);
        var pen1 = (sg.obs1 > 120.0) ? -(sg.obs1 * 1.6) : 0.0;
        var hw1  = surfBonus + pen1 + (wSpd * math.cos(tactical_radar.normdeg180(wDir - sg.hdg1) * D2R));
        if (hw1 > bestScore) { bestScore = hw1; bestEndId = sg.id1; bestSeg = sg; }
        if (sg.id2 != nil) {
            var pen2 = (sg.obs2 > 120.0) ? -(sg.obs2 * 1.6) : 0.0;
            var hw2  = surfBonus + pen2 + (wSpd * math.cos(tactical_radar.normdeg180(wDir - sg.hdg2) * D2R));
            if (hw2 > bestScore) { bestScore = hw2; bestEndId = sg.id2; bestSeg = sg; }
        }
    }

    var midX  = (krokiCache.minX + krokiCache.maxX) * 0.5;
    var midY  = (krokiCache.minY + krokiCache.maxY) * 0.5;
    var span  = math.max(math.max(krokiCache.maxX - krokiCache.minX, krokiCache.maxY - krokiCache.minY), 600.0);
    var scale = fitPx / span;

    if (krokiStaticDirty or bestEndId != krokiLastBestId) {
        krokiStaticDirty = 0;
        krokiLastBestId  = bestEndId;

        sGrp.removeAllChildren();
        krokiButtons = [];

        sGrp.createChild("path")
            .rect(boxX, boxY, boxW, boxH, {"border-radius": 7})
            .setColorFill(0.0, 0.04, 0.04, 0.72)
            .setColor(0.25, 0.95, 1.0, 0.44)
            .setStrokeLineWidth(1.1);

        sGrp.createChild("text")
            .setText("N ▲")
            .setAlignment("left-top")
            .setFont("LiberationFonts/LiberationSans-Bold.ttf")
            .setFontSize(10)
            .setColor(0.35, 0.96, 1.0, 0.85)
            .setTranslation(boxX + 10, boxY + 8);

        if (!krokiCache.terrainLoaded) {
            sGrp.createChild("text")
                .setText("! ARAZI YUKLU DEGIL (ENGEL ANALIZI BEKLEMEDE) !")
                .setAlignment("center-top")
                .setFont("LiberationFonts/LiberationSans-Bold.ttf")
                .setFontSize(8.0)
                .setColor(1.0, 0.78, 0.26, 0.92)
                .setTranslation(kcx, boxY + 8);
        }

        if (size(segs) == 0) {
            sGrp.createChild("text")
                .setText("Uygun pist bulunamadi")
                .setAlignment("center-center")
                .setFont("LiberationFonts/LiberationSans-Bold.ttf")
                .setFontSize(13)
                .setColor(1.0, 0.55, 0.35, 0.95)
                .setTranslation(kcx, kcy);
        } else {
            foreach (var sg; segs) {
                var sx1 = kcx + (sg.x1 - midX) * scale;
                var sy1 = kcy - (sg.y1 - midY) * scale;
                var sx2 = kcx + (sg.x2 - midX) * scale;
                var sy2 = kcy - (sg.y2 - midY) * scale;
                var strokeW = math.clamp(sg.widM * scale, 5.5, 13.0);

                if (sg.paved) {
                    sGrp.createChild("path")
                        .moveTo(sx1, sy1).lineTo(sx2, sy2)
                        .setColor(0.08, 0.48, 0.28, 0.90)
                        .setStrokeLineWidth(strokeW + 2.0)
                        .setStrokeLineCap("butt");
                    sGrp.createChild("path")
                        .moveTo(sx1, sy1).lineTo(sx2, sy2)
                        .setColor(0.24, 1.0, 0.54, 0.92)
                        .setStrokeLineWidth(1.2)
                        .setStrokeDashArray([4, 3]);
                } else {
                    sGrp.createChild("path")
                        .moveTo(sx1, sy1).lineTo(sx2, sy2)
                        .setColor(0.32, 0.28, 0.10, 0.72)
                        .setStrokeLineWidth(strokeW + 1.0)
                        .setStrokeLineCap("butt");
                    sGrp.createChild("path")
                        .moveTo(sx1, sy1).lineTo(sx2, sy2)
                        .setColor(0.82, 0.70, 0.26, 0.75)
                        .setStrokeLineWidth(1.0)
                        .setStrokeDashArray([2, 4]);
                }

                sGrp.createChild("text")
                    .setText(sprintf("%.0fm %s", sg.lenM, sg.sTag))
                    .setAlignment("center-center")
                    .setFont("LiberationFonts/LiberationMono-Bold.ttf")
                    .setFontSize(7.5)
                    .setColor(sg.paved ? 0.80 : 0.95, sg.paved ? 1.0 : 0.82, sg.paved ? 0.90 : 0.40, 0.88)
                    .setTranslation((sx1 + sx2) * 0.5, (sy1 + sy2) * 0.5);
            }

            var padOff = 20.0;
            var bw     = 34.0;
            var bh     = 18.0;
            var drawEndBadge = func(rId, bx, by, ux, uy, isBest, isPaved, isBlocked) {
                var px = math.clamp(bx + ux * padOff, boxX + 26.0, boxX + boxW - 26.0);
                var py = math.clamp(by + uy * padOff, boxY + 28.0, boxY + boxH - 22.0);
                foreach (var prev; krokiButtons) {
                    var ddx = px - prev[1];
                    var ddy = py - prev[2];
                    if ((ddx * ddx + ddy * ddy) < ((bh + 8.0) * (bh + 8.0))) {
                        px = math.clamp(px - uy * padOff, boxX + 26.0, boxX + boxW - 26.0);
                        py = math.clamp(py + ux * padOff, boxY + 28.0, boxY + boxH - 22.0);
                    }
                }

                var br = isBest ? 0.28 : (isBlocked ? 1.00 : (isPaved ? 0.20 : 0.88));
                var bg = isBest ? 0.96 : (isBlocked ? 0.42 : (isPaved ? 1.00 : 0.72));
                var bb = isBest ? 1.00 : (isBlocked ? 0.28 : (isPaved ? 0.50 : 0.26));

                sGrp.createChild("path")
                    .rect(px - bw * 0.5, py - bh * 0.5, bw, bh, {"border-radius": 4})
                    .setColorFill(isBest ? 0.04 : (isBlocked ? 0.22 : (isPaved ? 0.02 : 0.14)),
                                  isBest ? 0.18 : (isBlocked ? 0.06 : (isPaved ? 0.12 : 0.11)),
                                  isBest ? 0.22 : (isBlocked ? 0.04 : (isPaved ? 0.08 : 0.03)), 0.94)
                    .setColor(br, bg, bb, 0.98)
                    .setStrokeLineWidth(isBest ? 1.8 : 1.2);

                sGrp.createChild("text")
                    .setText(rId)
                    .setAlignment("center-center")
                    .setFont("LiberationFonts/LiberationSans-Bold.ttf")
                    .setFontSize(10.0)
                    .setColor(isBest ? 0.92 : (isBlocked ? 1.0 : (isPaved ? 0.85 : 1.0)),
                              isBlocked ? 0.80 : (isPaved ? 1.0 : 0.90),
                              isBest ? 1.0 : (isBlocked ? 0.72 : (isPaved ? 0.90 : 0.55)), 0.98)
                    .setTranslation(px, py);

                append(krokiButtons, [rId, px, py]);
            };

            foreach (var sg; segs) {
                var sx1 = kcx + (sg.x1 - midX) * scale;
                var sy1 = kcy - (sg.y1 - midY) * scale;
                var sx2 = kcx + (sg.x2 - midX) * scale;
                var sy2 = kcy - (sg.y2 - midY) * scale;
                var vx = sx2 - sx1;
                var vy = sy2 - sy1;
                var vl = math.max(1.0, math.sqrt(vx * vx + vy * vy));
                var ux = vx / vl;
                var uy = vy / vl;

                drawEndBadge(sg.id1, sx1, sy1, -ux, -uy, (sg.id1 == bestEndId), sg.paved, (sg.obs1 > 180.0));
                if (sg.id2 != nil) {
                    drawEndBadge(sg.id2, sx2, sy2, ux, uy, (sg.id2 == bestEndId), sg.paved, (sg.obs2 > 180.0));
                }
            }
        }

        if (krokiCache.bestPavedLen < 750.0) {
            infoEl.setColor(1.0, 0.72, 0.24, 0.98)
                  .setText(sprintf("! KISA/CIM MEYDAN (MAX %.0fm %s) !", krokiCache.maxAnyLen, krokiCache.maxAnySrf));
        } else {
            var recLen = (bestSeg != nil) ? bestSeg.lenM : krokiCache.bestPavedLen;
            var recSrf = (bestSeg != nil) ? bestSeg.sTag : krokiCache.bestPavedSrf;
            infoEl.setColor(0.32, 0.96, 1.0, 0.96)
                  .setText(sprintf("MAVI ONERI: RWY %s (%.0fm %s)%s",
                                   bestEndId, recLen, recSrf,
                                   krokiCache.terrainLoaded ? "" : " | ARAZI YUKLENMEDI"));
        }
    }

    dGrp.removeAllChildren();
    dGrp.createChild("text")
        .setText(sprintf("RZGR %03.0f° %.0fkt", tactical_radar.normdeg360(wDir), wSpd))
        .setAlignment("right-top")
        .setFont("LiberationFonts/LiberationMono-Bold.ttf")
        .setFontSize(9.5)
        .setColor(0.75, 0.96, 0.88, 0.88)
        .setTranslation(boxX + boxW - 10, boxY + 8);

    if (ac != nil) {
        var brgFromApt = krokiCache.ref.course_to(ac) * D2R;
        var rxLim = (boxW * 0.5) - 18.0;
        var ryLim = (boxH * 0.5) - 22.0;
        var ax = math.clamp(kcx + math.sin(brgFromApt) * rxLim, boxX + 14.0, boxX + boxW - 14.0);
        var ay = math.clamp(kcy - math.cos(brgFromApt) * ryLim, boxY + 24.0, boxY + boxH - 14.0);
        dGrp.createChild("path")
            .circle(4.0, ax, ay)
            .setColorFill(1.0, 0.82, 0.24, 0.95)
            .setStrokeLineWidth(0.0);
    }
};

