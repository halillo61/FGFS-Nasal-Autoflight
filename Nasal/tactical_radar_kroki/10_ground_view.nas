# ==============================================================================
# BOLUM B: YUKSEK KALITELI YER / PARK KROKISI (GROUND MODU + AUTOTAXI)
# ==============================================================================

var GND_BOX_X = 8.0;
var GND_BOX_Y = 37.0;
var GND_BOX_W = 300.0;
var GND_BOX_H = 261.0;

var gndLocalNodes     = {};
var gndLocalParks     = [];
var gndLocalRwys      = [];
var gndLocalPavements = [];
var gndLocalLines     = [];
var gndCacheKey       = "";
var gndOccCache   = [];
var gndOccSec     = -10.0;
var gndRedrawTmr  = nil;
var gndMapGrp     = nil;

var applyGroundTransform = func {
    if (gndMapGrp == nil) return;
    var cx = GND_BOX_X + (GND_BOX_W * 0.5) + gndPanX;
    var cy = GND_BOX_Y + (GND_BOX_H * 0.5) + gndPanY;
    gndMapGrp.setTranslation(cx, cy);
    gndMapGrp.setScale(gndZoom, gndZoom);
};

var gndBaseMetrics = func {
    var midX = (gndMinX + gndMaxX) * 0.5;
    var midY = (gndMinY + gndMaxY) * 0.5;
    var spanX = math.max(gndMaxX - gndMinX, 300.0);
    var spanY = math.max(gndMaxY - gndMinY, 300.0);
    var baseScale = math.min((GND_BOX_W - 8.0) / spanX, (GND_BOX_H - 8.0) / spanY);
    return [midX, midY, baseScale];
};

var localToMap = func(lx, ly, bm) {
    return [(lx - bm[0]) * bm[2], -(ly - bm[1]) * bm[2]];
};

var scheduleGroundRedraw = func {
    if (gndRedrawTmr == nil) {
        gndRedrawTmr = maketimer(0.04, func {
            var _afEn = getprop("/sim/autoflight/enabled");
            if (_afEn != nil and !_afEn) return;
            if (contains(globals, "tactical_radar") and tactical_radar.groundMode) {
                tactical_radar.drawCompactRadar();
            }
        });
        gndRedrawTmr.singleShot = 1;
    }
    gndRedrawTmr.restart(0.04);
};

var ensureGroundLocalCache = func {
    if (gndData == nil or gndRef == nil) return;
    var k = gndAptId ~ ":" ~ size(gndData.arcs) ~ ":" ~ size(gndData.parkings) ~ ":" ~ size(gndData.runways);
    if (k == gndCacheKey) return;
    gndCacheKey       = k;
    gndLocalNodes     = {};
    gndLocalParks     = [];
    gndLocalRwys      = [];
    gndLocalPavements = [];
    gndLocalLines     = [];

    if (contains(gndData, "pavements") and size(gndData.pavements) > 0) {
        foreach (var pav; gndData.pavements) {
            if (size(pav) == 0) continue;
            var outer = pav[0];
            if (size(outer) < 3) continue;
            var pts = [];
            foreach (var c; outer) {
                append(pts, coordToLocalM(gndRef, c));
            }
            append(gndLocalPavements, pts);
        }
    }
    if (contains(gndData, "taxiLines") and size(gndData.taxiLines) > 0) {
        foreach (var ln; gndData.taxiLines) {
            if (size(ln) < 2) continue;
            var lpts = [];
            foreach (var c; ln) {
                append(lpts, coordToLocalM(gndRef, c));
            }
            append(gndLocalLines, lpts);
        }
    }

    foreach (var nid; keys(gndData.nodes)) {
        var nd = gndData.nodes[nid];
        if (nd != nil and nd.coord != nil) {
            gndLocalNodes[nid] = coordToLocalM(gndRef, nd.coord);
        }
    }
    foreach (var rw; gndData.runways) {
        var rLen = math.max(200.0, rw.length or 1200.0);
        var rHdg = rw.heading or 0.0;
        var c1   = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        var c2   = geo.Coord.new(c1).apply_course_distance(rHdg, rLen);
        append(gndLocalRwys, [coordToLocalM(gndRef, c1), coordToLocalM(gndRef, c2)]);
    }
    foreach (var pk; gndData.parkings) {
        append(gndLocalParks, coordToLocalM(gndRef, pk.coord));
    }
    gndOccSec = -10.0;
};

var refreshGroundOccupancy = func(force = 0) {
    if (gndData == nil) return;
    var now = getprop("/sim/time/elapsed-sec") or 0.0;
    if (!force and size(gndOccCache) == size(gndData.parkings) and (now - gndOccSec) >= 0.0 and (now - gndOccSec) < 1.5) {
        return;
    }
    gndOccSec   = now;
    gndOccCache = [];
    var hasAt = contains(globals, "autotaxi") and contains(autotaxi, "isParkingOccupied");
    for (var i = 0; i < size(gndData.parkings); i += 1) {
        append(gndOccCache, hasAt ? autotaxi.isParkingOccupied(gndData.parkings[i].coord) : 0);
    }
};

var coordToLocalM = func(ref, c) {
    var d = ref.distance_to(c);
    var b = (d > 0.05) ? (ref.course_to(c) * tactical_radar.D2R) : 0.0;
    return [d * math.sin(b), d * math.cos(b)];
};

var gndMetrics = func {
    var bm = gndBaseMetrics();
    var baseScale = bm[2] * gndZoom;
    var cx = GND_BOX_X + (GND_BOX_W * 0.5) + gndPanX;
    var cy = GND_BOX_Y + (GND_BOX_H * 0.5) + gndPanY;
    return [bm[0], bm[1], baseScale, cx, cy];
};

var localToScreen = func(lx, ly, m) {
    return [m[3] + ((lx - m[0]) * m[2]), m[4] - ((ly - m[1]) * m[2])];
};

var openGroundMode = func(expandNow = 1) {
    if (!contains(globals, "tactical_radar") or !contains(globals, "autotaxi")) return;
    var nearest = airportinfo();
    var aptId   = (nearest != nil) ? nearest.id : string.uc(getprop(tactical_radar.TARGET_PROP) or "");
    if (size(aptId) < 3) {
        gui.popupTip("No nearby airport found for ground chart", 2.2);
        return;
    }

    var data = autotaxi.loadAirportGroundData(aptId);
    if (data == nil or data.aptObj == nil) {
        gui.popupTip("Failed to load airport data: " ~ aptId, 2.2);
        return;
    }

    if (!data.scannedReady and contains(autotaxi, "startAirportBoundaryScan")) {
        autotaxi.startAirportBoundaryScan(aptId, 0);
    }

    gndAptId         = data.aptId;
    gndData          = data;
    gndRef           = geo.Coord.new().set_latlon(data.aptObj.lat, data.aptObj.lon);
    gndLastScanReady = data.scannedReady;

    gndMinX = 1e9; gndMaxX = -1e9;
    gndMinY = 1e9; gndMaxY = -1e9;
    var addBnd = func(c) {
        var xy = coordToLocalM(gndRef, c);
        if (xy[0] < gndMinX) gndMinX = xy[0];
        if (xy[0] > gndMaxX) gndMaxX = xy[0];
        if (xy[1] < gndMinY) gndMinY = xy[1];
        if (xy[1] > gndMaxY) gndMaxY = xy[1];
    };

    foreach (var rw; data.runways) {
        var p1 = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        var p2 = geo.Coord.new(p1).apply_course_distance(rw.heading or 0.0, math.max(200.0, rw.length or 1000.0));
        addBnd(p1); addBnd(p2);
    }
    foreach (var pk; data.parkings) addBnd(pk.coord);
    if (contains(data, "pavements")) {
        foreach (var pav; data.pavements) {
            if (size(pav) > 0) {
                foreach (var pc; pav[0]) addBnd(pc);
            }
        }
    }
    if (gndMinX > gndMaxX) { gndMinX = -400.0; gndMaxX = 400.0; gndMinY = -400.0; gndMaxY = 400.0; }

    gndZoom        = 1.0;
    gndPanX        = 0.0;
    gndPanY        = 0.0;
    gndStaticDirty = 1;

    tactical_radar.enabled    = 1;
    tactical_radar.krokiMode  = 0;
    tactical_radar.groundMode = 1;
    if (expandNow) tactical_radar.expanded = 1;

    tactical_radar.positionWindows();
    tactical_radar.updateRadarVisibility();
    tactical_radar.redrawActive();
};

var drawGroundView = func(ac) {
    if (!contains(globals, "tactical_radar") or gndData == nil or gndRef == nil) {
        tactical_radar.groundMode = 0;
        return;
    }

    if (gndData.scannedReady != gndLastScanReady) {
        gndLastScanReady = gndData.scannedReady;
        gndStaticDirty   = 1;
    }

    var sGrp    = tactical_radar.kStaticCompact;
    var dGrp    = tactical_radar.kDynCompact;
    var titleEl = tactical_radar.txtRange;
    var infoEl  = tactical_radar.txtTarget;

    tactical_radar.radarStatic.hide();
    tactical_radar.dynGroup.hide();
    tactical_radar.topZoomGrp.hide();
    tactical_radar.topBackGrp.hide();
    tactical_radar.parkBtnGrp.hide();
    tactical_radar.topGroundGrp.show();
    if (tactical_radar.btnGndSizeTxt != nil) {
        tactical_radar.btnGndSizeTxt.setText(tactical_radar.expanded ? "SHRINK" : "EXPAND");
    }
    tactical_radar.btnTogaBox.hide();   tactical_radar.btnTogaTxt.hide();
    tactical_radar.btnCruiseBox.hide(); tactical_radar.btnCruiseTxt.hide();
    tactical_radar.btnAutoBox.hide();   tactical_radar.btnAutoTxt.hide();
    if (contains(tactical_radar, "hideExpandedUi")) tactical_radar.hideExpandedUi();

    sGrp.show();
    dGrp.show();

    var isScanNow = (contains(globals, "autotaxi") and contains(autotaxi, "isScanning"))
                    ? autotaxi.isScanning(gndAptId) : 0;
    var isUrgent  = (contains(globals, "autotaxi") and contains(autotaxi, "isScanUrgent"))
                    ? autotaxi.isScanUrgent(gndAptId) : 0;
    var scanPct   = (contains(globals, "autotaxi") and contains(autotaxi, "getScanProgress"))
                    ? int(autotaxi.getScanProgress(gndAptId) * 100.0) : 0;

    titleEl.setColor(isUrgent ? 1.0 : 1.0, isUrgent ? 0.52 : 0.86, isUrgent ? 0.24 : 0.28, 0.98)
           .setText(isScanNow ? sprintf("GND: %s SCAN %d%%", gndAptId, scanPct)
                              : sprintf("GND: %s (%.1fx)", gndAptId, gndZoom));

    var m = gndMetrics();
    var scale = m[2];

    # === STATIK KATMAN (Yalnizca meydan/tarama degistiginde cizilir; zoom/pan transform ile 0-kasma) ===
    if (gndStaticDirty) {
        gndStaticDirty = 0;
        ensureGroundLocalCache();
        refreshGroundOccupancy(0);
        sGrp.removeAllChildren();
        gndMapGrp   = nil;
        gndParkBtns = [];
        gndRwyBtns  = [];
        gndFbBtns   = [];

        sGrp.createChild("path")
            .rect(GND_BOX_X, GND_BOX_Y, GND_BOX_W, GND_BOX_H)
            .setColorFill(0.03, 0.05, 0.05, 0.92)
            .setColor(0.46, 0.82, 0.68, 0.42)
            .setStrokeLineWidth(1.0);

        var clipGrp = sGrp.createChild("group");
        clipGrp.set("clip", sprintf("rect(%d, %d, %d, %d)",
                    int(GND_BOX_Y), int(GND_BOX_X + GND_BOX_W),
                    int(GND_BOX_Y + GND_BOX_H), int(GND_BOX_X)));

        gndMapGrp = clipGrp.createChild("group");
        var bm = gndBaseMetrics();
        var bScale = bm[2];

        # KATMAN 0: Havaalani Tarama Sinir Kutusu
        if (gndData.scanBounds != nil) {
            var sb = gndData.scanBounds;
            var sTL = localToMap(sb[0], sb[3], bm);
            var sBR = localToMap(sb[1], sb[2], bm);
            var rx1 = math.min(sTL[0], sBR[0]);
            var ry1 = math.min(sTL[1], sBR[1]);
            var rwW = math.abs(sBR[0] - sTL[0]);
            var rhH = math.abs(sBR[1] - sTL[1]);
            gndMapGrp.createChild("path")
                .rect(rx1, ry1, rwW, rhH)
                .setColorFill(0.06, 0.24, 0.14, 0.10)
                .setColor(0.22, 1.00, 0.56, 0.50)
                .setStrokeLineWidth(1.0)
                .setStrokeDashArray([5, 4]);
        }

        # KATMAN 0.5: Gercek apt_cache Asfalt Poligonlari (110) & Sari Cizgiler (120)
        var hasRealPav = (size(gndLocalPavements) > 0);
        if (hasRealPav) {
            var pp = gndMapGrp.createChild("path")
                .setColorFill(0.16, 0.20, 0.22, 0.92)
                .setColor(0.28, 0.36, 0.38, 0.72)
                .setStrokeLineWidth(0.7);
            foreach (var poly; gndLocalPavements) {
                if (size(poly) < 3) continue;
                var p0 = localToMap(poly[0][0], poly[0][1], bm);
                pp.moveTo(p0[0], p0[1]);
                for (var vi = 1; vi < size(poly); vi += 1) {
                    var pv = localToMap(poly[vi][0], poly[vi][1], bm);
                    pp.lineTo(pv[0], pv[1]);
                }
                pp.close();
            }
        }
        if (size(gndLocalLines) > 0) {
            var yLine = gndMapGrp.createChild("path")
                .setColor(0.95, 0.78, 0.20, 0.72)
                .setStrokeLineWidth(0.9)
                .setStrokeLineCap("round");
            foreach (var lpts; gndLocalLines) {
                if (size(lpts) < 2) continue;
                var lp0 = localToMap(lpts[0][0], lpts[0][1], bm);
                yLine.moveTo(lp0[0], lp0[1]);
                for (var li = 1; li < size(lpts); li += 1) {
                    var lpi = localToMap(lpts[li][0], lpts[li][1], bm);
                    yLine.lineTo(lpi[0], lpi[1]);
                }
            }
        }

        # KATMAN 1: Taksi Yolu Agi (Yalnızca gercek asfalt poligonu yoksa yedek olarak cizilir)
        if (!hasRealPav and gndData.hasGroundnet and size(gndData.arcs) > 0) {
            var txW    = math.clamp(16.0 * bScale, 3.5, 11.0);
            var txBase = gndMapGrp.createChild("path")
                .setColor(0.24, 0.28, 0.30, 0.92)
                .setStrokeLineWidth(txW)
                .setStrokeLineCap("round")
                .setStrokeLineJoin("round");
            var txDirt = gndMapGrp.createChild("path")
                .setColor(0.26, 0.22, 0.16, 0.38)
                .setStrokeLineWidth(math.max(1.0, txW * 0.5))
                .setStrokeDashArray([3, 3]);

            var hasPaved = 0;
            var hasDirt  = 0;
            for (var ai = 0; ai < size(gndData.arcs); ai += 1) {
                var arc = gndData.arcs[ai];
                var l1 = contains(gndLocalNodes, arc[0]) ? gndLocalNodes[arc[0]] : nil;
                var l2 = contains(gndLocalNodes, arc[1]) ? gndLocalNodes[arc[1]] : nil;
                if (l1 == nil or l2 == nil) continue;
                var p1 = localToMap(l1[0], l1[1], bm);
                var p2 = localToMap(l2[0], l2[1], bm);
                var isPavedArc = (size(arc) >= 3) ? arc[2] : 1;
                if (isPavedArc) {
                    txBase.moveTo(p1[0], p1[1]).lineTo(p2[0], p2[1]);
                    hasPaved = 1;
                } else {
                    txDirt.moveTo(p1[0], p1[1]).lineTo(p2[0], p2[1]);
                    hasDirt = 1;
                }
            }
            if (!hasPaved) txBase.hide();
            if (!hasDirt)  txDirt.hide();
        }

        # KATMAN 2: Pistler
        for (var ri = 0; ri < size(gndData.runways); ri += 1) {
            var rw   = gndData.runways[ri];
            var rWid = math.max(18.0, rw.width or 45.0);
            var lr   = gndLocalRwys[ri];
            var c2   = geo.Coord.new().set_latlon(rw.lat, rw.lon).apply_course_distance(rw.heading or 0.0, math.max(200.0, rw.length or 1200.0));
            var p1   = localToMap(lr[0][0], lr[0][1], bm);
            var p2   = localToMap(lr[1][0], lr[1][1], bm);
            var rwPx = math.clamp(rWid * bScale, 5.5, 22.0);

            gndMapGrp.createChild("path")
                .moveTo(p1[0], p1[1]).lineTo(p2[0], p2[1])
                .setColor(0.28, 0.34, 0.36, 0.96)
                .setStrokeLineWidth(rwPx)
                .setStrokeLineCap("butt");
            gndMapGrp.createChild("path")
                .moveTo(p1[0], p1[1]).lineTo(p2[0], p2[1])
                .setColor(0.86, 0.94, 0.90, 0.85)
                .setStrokeLineWidth(0.9)
                .setStrokeDashArray([4, 4]);

            var recId = nil;
            var bestRecD = 150.0;
            foreach (var kId; keys(gndData.rwyMap)) {
                if (kId == rw.id) continue;
                var krw = gndData.rwyMap[kId];
                var kc  = geo.Coord.new().set_latlon(krw.lat, krw.lon);
                var dd  = kc.distance_to(c2);
                if (dd < bestRecD) { bestRecD = dd; recId = kId; }
            }

            var vx = p2[0] - p1[0]; var vy = p2[1] - p1[1];
            var vl = math.max(1.0, math.sqrt(vx * vx + vy * vy));
            var ux = vx / vl; var uy = vy / vl;

            var drawRwyTag = func(rid, bx, by, ox, oy) {
                var tx = bx + ox * 14.0;
                var ty = by + oy * 14.0;
                gndMapGrp.createChild("path")
                    .rect(tx - 12, ty - 7, 24, 14, {"border-radius": 3})
                    .setColorFill(0.04, 0.20, 0.14, 0.94)
                    .setColor(0.24, 1.0, 0.56, 0.96)
                    .setStrokeLineWidth(1.0);
                gndMapGrp.createChild("text")
                    .setText(rid)
                    .setAlignment("center-center")
                    .setFont("LiberationFonts/LiberationSans-Bold.ttf")
                    .setFontSize(7.8)
                    .setColor(0.92, 1.0, 0.95, 0.98)
                    .setTranslation(tx, ty);
                append(gndRwyBtns, [rid, tx, ty]);
            };
            drawRwyTag(rw.id, p1[0], p1[1], -ux, -uy);
            if (recId != nil) drawRwyTag(recId, p2[0], p2[1], ux, uy);
        }

        # KATMAN 3: Akilli Park / Gate Filtresi (Dolu parklar KIRMIZI, bos parklar TURKUAZ)
        if (size(gndData.parkings) > 0) {
            var minGapSq = 14.0 * 14.0;
            for (var pi = 0; pi < size(gndData.parkings); pi += 1) {
                var pk = gndData.parkings[pi];
                var lp = gndLocalParks[pi];
                var sp = localToMap(lp[0], lp[1], bm);

                var tooClose = 0;
                foreach (var ex; gndParkBtns) {
                    var dx = sp[0] - ex[1];
                    var dy = sp[1] - ex[2];
                    if ((dx * dx + dy * dy) < minGapSq) { tooClose = 1; break; }
                }
                if (tooClose) continue;

                var occ = (pi < size(gndOccCache)) ? gndOccCache[pi] : 0;

                gndMapGrp.createChild("path")
                    .rect(sp[0] - 4.5, sp[1] - 4.5, 9.0, 9.0, {"border-radius": 2})
                    .setColorFill(occ ? 0.38 : 0.05, occ ? 0.05 : 0.22, occ ? 0.04 : 0.30, 0.95)
                    .setColor(occ ? 1.00 : 0.32, occ ? 0.26 : 0.94, occ ? 0.22 : 1.00, 0.98)
                    .setStrokeLineWidth(0.9);
                var shLbl = (size(pk.label) > 6) ? substr(pk.label, 0, 6) : pk.label;
                gndMapGrp.createChild("text")
                    .setText(shLbl)
                    .setAlignment("left-center")
                    .setFont("LiberationFonts/LiberationSans-Bold.ttf")
                    .setFontSize(6.8)
                    .setColor(occ ? 1.00 : 0.80, occ ? 0.72 : 0.98, occ ? 0.68 : 1.00, 0.96)
                    .setTranslation(sp[0] + 6.5, sp[1]);

                append(gndParkBtns, [pi, sp[0], sp[1], pk.label]);
            }
        }

        if (!gndData.hasGroundnet) {
            var by = GND_BOX_Y + GND_BOX_H - 24;
            sGrp.createChild("path")
                .rect(GND_BOX_X + 6, by, 88, 19, {"border-radius": 4})
                .setColorFill(0.24, 0.16, 0.03, 0.94)
                .setColor(1.0, 0.82, 0.26, 0.96)
                .setStrokeLineWidth(1.0);
            sGrp.createChild("text")
                .setText("VACATE RWY")
                .setAlignment("center-center")
                .setFont("LiberationFonts/LiberationSans-Bold.ttf")
                .setFontSize(7.6)
                .setColor(1.0, 0.95, 0.78, 0.98)
                .setTranslation(GND_BOX_X + 50, by + 9.5);
            append(gndFbBtns, ["VACATE", "", GND_BOX_X + 6, by, GND_BOX_X + 94, by + 19]);

            var bx = GND_BOX_X + 98;
            var cnt = 0;
            foreach (var rId; keys(gndData.rwyMap)) {
                if (cnt >= 2) break;
                sGrp.createChild("path")
                    .rect(bx, by, 92, 19, {"border-radius": 4})
                    .setColorFill(0.04, 0.22, 0.14, 0.94)
                    .setColor(0.24, 1.0, 0.56, 0.96)
                    .setStrokeLineWidth(1.0);
                sGrp.createChild("text")
                    .setText("RWY THR " ~ rId)
                    .setAlignment("center-center")
                    .setFont("LiberationFonts/LiberationSans-Bold.ttf")
                    .setFontSize(7.4)
                    .setColor(0.88, 1.0, 0.92, 0.98)
                    .setTranslation(bx + 46, by + 9.5);
                append(gndFbBtns, ["RUNWAY", rId, bx, by, bx + 92, by + 19]);
                bx += 96;
                cnt += 1;
            }
        }

        sGrp.createChild("text")
            .setText("N ▲ | Wheel: Zoom | Drag: Pan | Red: Occupied")
            .setAlignment("left-top")
            .setFont("LiberationFonts/LiberationSans-Regular.ttf")
            .setFontSize(7.0)
            .setColor(0.60, 0.88, 0.82, 0.78)
            .setTranslation(GND_BOX_X + 8, GND_BOX_Y + 6);
    }

    applyGroundTransform();

    # === KATMAN 4: DINAMIK KATMAN (Aktif Taksi Rotasi + Tarama Durumu + Sari Ucak Ikonu) ===
    dGrp.removeAllChildren();
    var dClip = dGrp.createChild("group");
    dClip.set("clip", sprintf("rect(%d, %d, %d, %d)",
              int(GND_BOX_Y + 1), int(GND_BOX_X + GND_BOX_W - 1),
              int(GND_BOX_Y + GND_BOX_H - 1), int(GND_BOX_X + 1)));

    if (isScanNow) {
        dClip.createChild("text")
            .setText(isUrgent ? sprintf("EARLY LDG: 10m SCAN %d%%", scanPct)
                            : sprintf("10m GROUND SCAN: %d%%", scanPct))
            .setAlignment("right-top")
            .setFont("LiberationFonts/LiberationMono-Bold.ttf")
            .setFontSize(7.2)
            .setColor(isUrgent ? 1.0 : 0.32, isUrgent ? 0.56 : 0.98, isUrgent ? 0.24 : 0.76, 0.95)
            .setTranslation(GND_BOX_X + GND_BOX_W - 8, GND_BOX_Y + 6);
    }

    var txOn = contains(globals, "autotaxi") and autotaxi.isActive();
    if (txOn) {
        var rWps = autotaxi.getActiveRoute();
        var rIdx = contains(autotaxi, "getRouteIdx") ? autotaxi.getRouteIdx() : 0;
        if (size(rWps) > 0 and rIdx < size(rWps)) {
            var rPath = dClip.createChild("path")
                .setColor(0.20, 1.0, 0.92, 0.96)
                .setStrokeLineWidth(2.4)
                .setStrokeLineCap("round");
            var lAc = coordToLocalM(gndRef, ac);
            var pAc = localToScreen(lAc[0], lAc[1], m);
            rPath.moveTo(pAc[0], pAc[1]);
            for (var wi = rIdx; wi < size(rWps); wi += 1) {
                var wp = rWps[wi];
                var lw = coordToLocalM(gndRef, wp.coord);
                var pw = localToScreen(lw[0], lw[1], m);
                rPath.lineTo(pw[0], pw[1]);
                dClip.createChild("path")
                    .circle(2.2, pw[0], pw[1])
                    .setColorFill(1.0, 0.92, 0.25, 0.96)
                    .setStrokeLineWidth(0.0);
            }
        }
    }

    var lA = coordToLocalM(gndRef, ac);
    var pA = localToScreen(lA[0], lA[1], m);
    var hRad = (getprop("/orientation/heading-deg") or 0.0) * tactical_radar.D2R;
    var sh = math.sin(hRad); var ch = math.cos(hRad);
    var nX = pA[0] + sh * 8.5;           var nY = pA[1] - ch * 8.5;
    var rX = pA[0] + ch * 5.5 - sh * 5.0; var rY = pA[1] + sh * 5.5 + ch * 5.0;
    var tX = pA[0] - sh * 2.0;           var tY = pA[1] + ch * 2.0;
    var lX = pA[0] - ch * 5.5 - sh * 5.0; var lY = pA[1] - sh * 5.5 + ch * 5.0;
    dClip.createChild("path")
        .moveTo(nX, nY).lineTo(rX, rY).lineTo(tX, tY).lineTo(lX, lY).close()
        .setColorFill(1.0, 0.92, 0.22, 0.98)
        .setColor(0.08, 0.08, 0.04, 0.95)
        .setStrokeLineWidth(0.9);

    if (txOn) {
        infoEl.setColor(1.0, 0.90, 0.28, 0.98).setText(autotaxi.getStatusText());
        tactical_radar.btnCancelBox.reset().rect(200, 310, 104, 25, {"border-radius": 5})
            .setColorFill(0.36, 0.05, 0.04, 0.96).setColor(1.0, 0.34, 0.24, 0.98).setStrokeLineWidth(1.3);
        tactical_radar.btnCancelTxt.setText("CANCEL TAXI").setColor(1.0, 0.92, 0.86, 0.98).setTranslation(252, 323);
        tactical_radar.btnCancelBox.show();
        tactical_radar.btnCancelTxt.show();
    } else {
        if (contains(globals, "autotaxi") and autotaxi.isOnGround()) {
            tactical_radar.btnCancelBox.reset().rect(198, 310, 108, 25, {"border-radius": 5})
                .setColorFill(0.24, 0.16, 0.03, 0.95).setColor(1.0, 0.82, 0.26, 0.96).setStrokeLineWidth(1.2);
            tactical_radar.btnCancelTxt.setText("VACATE RWY").setColor(1.0, 0.95, 0.78, 0.98).setTranslation(252, 323);
            tactical_radar.btnCancelBox.show();
            tactical_radar.btnCancelTxt.show();
        } else {
            tactical_radar.btnCancelBox.hide();
            tactical_radar.btnCancelTxt.hide();
        }
        var msg = isScanNow
            ? sprintf("%s: %d%% (%d stands)", isUrgent ? "Early landing scan" : "10m scan running", scanPct, size(gndData.parkings))
            : ((size(gndData.parkings) > 0)
                ? "Click stand / rwy -> Taxi"
                : "No groundnet: Select RWY THR or Vacate RWY");
        infoEl.setColor(isUrgent ? 1.0 : 0.76, isUrgent ? 0.62 : 0.96, isUrgent ? 0.32 : 0.90, 0.95).setText(msg);
    }
};

# --- GROUND Modu Fare Olaylari (Pan, Zoom, Park/Pist/Iptal Tiklama) ---

var onGroundMouseDown = func(x, y) {
    if (y >= 306 and y <= 338) {
        if (contains(globals, "autotaxi") and x >= 198 and x <= 306) {
            if (autotaxi.isActive()) {
                autotaxi.cancel(0);
                tactical_radar.drawCompactRadar();
            } elsif (autotaxi.isOnGround()) {
                if (autotaxi.startVacateRunway(gndAptId)) shrinkAfterSelect();
                else tactical_radar.drawCompactRadar();
            }
        }
        return;
    }

    if (x >= GND_BOX_X and x <= (GND_BOX_X + GND_BOX_W) and
        y >= GND_BOX_Y and y <= (GND_BOX_Y + GND_BOX_H)) {
        gndDragging   = 1;
        gndDragStartX = x;
        gndDragStartY = y;
        gndDragPan0X  = gndPanX;
        gndDragPan0Y  = gndPanY;
        gndDragDist   = 0.0;
    }
};

var onGroundDrag = func(x, y) {
    if (!gndDragging) return;
    var dx = x - gndDragStartX;
    var dy = y - gndDragStartY;
    gndDragDist = math.sqrt((dx * dx) + (dy * dy));
    if (gndDragDist < 3.0) return;
    gndPanX = gndDragPan0X + dx;
    gndPanY = gndDragPan0Y + dy;
    applyGroundTransform();
    scheduleGroundRedraw();
};

var shrinkAfterSelect = func {
    if (!contains(globals, "tactical_radar")) return;
    if (tactical_radar.expanded) {
        tactical_radar.expanded = 0;
        tactical_radar.positionWindows();
    }
    tactical_radar.drawCompactRadar();
};

var onGroundMouseUp = func(x, y) {
    if (!gndDragging) return;
    gndDragging = 0;
    if (gndDragDist >= 5.0) return;

    if (!contains(globals, "autotaxi") or gndData == nil) return;

    foreach (var fb; gndFbBtns) {
        if (x >= fb[2] and x <= fb[4] and y >= fb[3] and y <= fb[5]) {
            var ok = 0;
            if (fb[0] == "VACATE") ok = autotaxi.startVacateRunway(gndAptId);
            elsif (fb[0] == "RUNWAY") ok = autotaxi.startTaxiToRunway(gndAptId, fb[1]);
            if (ok) shrinkAfterSelect();
            else tactical_radar.drawCompactRadar();
            return;
        }
    }

    var mx = (x - (GND_BOX_X + (GND_BOX_W * 0.5) + gndPanX)) / gndZoom;
    var my = (y - (GND_BOX_Y + (GND_BOX_H * 0.5) + gndPanY)) / gndZoom;
    var hitRad = 18.0 / gndZoom;

    var bestRwy = nil; var bestRD = hitRad;
    foreach (var rb; gndRwyBtns) {
        var d = math.sqrt(((mx - rb[1]) * (mx - rb[1])) + ((my - rb[2]) * (my - rb[2])));
        if (d < bestRD) { bestRD = d; bestRwy = rb[0]; }
    }
    if (bestRwy != nil) {
        if (autotaxi.startTaxiToRunway(gndAptId, bestRwy)) shrinkAfterSelect();
        else tactical_radar.drawCompactRadar();
        return;
    }

    var bestPk = nil; var bestPD = hitRad;
    foreach (var pb; gndParkBtns) {
        var d = math.sqrt(((mx - pb[1]) * (mx - pb[1])) + ((my - pb[2]) * (my - pb[2])));
        if (d < bestPD) { bestPD = d; bestPk = pb[0]; }
    }
    if (bestPk != nil) {
        if (autotaxi.startTaxiToParking(gndAptId, bestPk)) shrinkAfterSelect();
        else tactical_radar.drawCompactRadar();
    }
};

var onGroundWheel = func(deltaY) {
    if (deltaY == nil or deltaY == 0) return;
    var factor = (deltaY > 0) ? 1.25 : 0.80;
    gndZoom = math.clamp(gndZoom * factor, 0.35, 12.0);
    applyGroundTransform();
    if (contains(globals, "tactical_radar") and tactical_radar.txtRange != nil) {
        tactical_radar.txtRange.setText(sprintf("GND: %s (%.1fx)", gndAptId, gndZoom));
    }
    scheduleGroundRedraw();
};
