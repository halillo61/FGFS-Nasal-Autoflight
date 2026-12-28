# --- 10 m Sinir Kutusu + ETA Uyarlamali maketimer Tarayici ---

var computeAirportScanBounds = func(data, refCoord) {
    var minX = -320.0; var maxX = 320.0;
    var minY = -320.0; var maxY = 320.0;
    var anyPts = 0;

    foreach (var rw; data.runways) {
        var rLen = math.max(200.0, rw.length or 1200.0);
        var rHdg = rw.heading or 0.0;
        var p1   = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        var p2   = geo.Coord.new(p1).apply_course_distance(rHdg, rLen);
        foreach (var p; [p1, p2]) {
            var xy = coordToLocalM(refCoord, p);
            if (xy[0] < minX) minX = xy[0];
            if (xy[0] > maxX) maxX = xy[0];
            if (xy[1] < minY) minY = xy[1];
            if (xy[1] > maxY) maxY = xy[1];
            anyPts = 1;
        }
    }

    foreach (var pk; data.parkings) {
        var xy = coordToLocalM(refCoord, pk.coord);
        if (xy[0] < minX) minX = xy[0];
        if (xy[0] > maxX) maxX = xy[0];
        if (xy[1] < minY) minY = xy[1];
        if (xy[1] > maxY) maxY = xy[1];
        anyPts = 1;
    }

    if (!anyPts) {
        return [-450.0, 450.0, -450.0, 450.0];
    }

    var pad = 210.0;
    return [
        math.clamp(minX - pad, -2600.0, 2600.0),
        math.clamp(maxX + pad, -2600.0, 2600.0),
        math.clamp(minY - pad, -2600.0, 2600.0),
        math.clamp(maxY + pad, -2600.0, 2600.0)
    ];
};

# Sag ust paneldeki ETA / sure bilgisini okur (saniye cinsinden)
var readPanelEtaSec = func(aptCoord) {
    var ac = geo.aircraft_position();
    var gsKt = math.max(40.0, getprop("/velocities/groundspeed-kt") or 0.0);
    var distNm = (ac != nil and aptCoord != nil) ? (ac.distance_to(aptCoord) * M_TO_NM) : 0.0;
    var estSec = (distNm / gsKt) * 3600.0;

    foreach (var pPath; [
        "/sim/approach-assist/eta-sec",
        "/sim/autoland/eta-sec",
        "/autopilot/route-manager/ete"
    ]) {
        var n = props.globals.getNode(pPath);
        if (n != nil) {
            var v = num(n.getValue());
            if (v != nil and v > 5.0 and v < 36000.0) {
                return v;
            }
        }
    }
    return estSec;
};

var updateScanBatchPace = func {
    var st = scanState;
    if (!st.running or st.ref == nil) return;

    var rem = st.totalCount - st.scannedCount;
    if (rem <= 0) {
        st.batchPerTick = 32;
        st.urgentMode = 0;
        return;
    }

    var ac = geo.aircraft_position();
    var distM = (ac != nil) ? ac.distance_to(st.ref) : 0.0;
    var etaSec = readPanelEtaSec(st.ref);

    # Hedefe ~60 sn kala taramanin bitmesi hedeflenir
    var targetBudgetSec = math.max(12.0, etaSec - 60.0);
    var ticksNeeded = math.max(1.0, targetBudgetSec / SCAN_DT);
    var pacedBatch = int(math.ceil(rem / ticksNeeded));

    # Acil / erken inis veya yakin mesafe kontrolu (FPS dostu sinirli batch)
    var minRequiredSec = (rem / 45.0) * SCAN_DT;
    if (distM < 3500.0 or etaSec < (minRequiredSec + 25.0)) {
        st.urgentMode = 1;
        st.batchPerTick = math.clamp(pacedBatch, 24, 45);
    } else {
        st.urgentMode = 0;
        st.batchPerTick = math.clamp(pacedBatch, 10, 28);
    }
};


var getScanCachePath = func(icao) {
    var home = getprop("/sim/fg-home") or "";
    if (size(home) == 0) return nil;
    return home ~ "/Export/taxi_scan_" ~ string.uc(icao) ~ ".txt";
};

var saveScanCache = func(st) {
    if (st == nil or st.data == nil or size(st.hits) == 0) return;
    var path = getScanCachePath(st.data.aptId);
    if (path == nil) return;
    var f = call(func { io.open(path, "w"); }, [], nil, nil, var err = []);
    if (size(err) > 0 or f == nil) return;
    io.write(f, sprintf("V1 %.2f %.2f %.1f %.1f %.1f %.1f\n",
                        st.stepX, st.stepY, st.minX, st.maxX, st.minY, st.maxY));
    foreach (var h; st.hits) {
        io.write(f, sprintf("%.1f %.1f %.7f %.7f %d %d %d %d\n",
                            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7]));
    }
    io.close(f);
};

var tryLoadScanCache = func(id, data, ref) {
    var path = getScanCachePath(id);
    if (path == nil or io.stat(path) == nil) return 0;
    var txt = call(func { io.readfile(path); }, [], nil, nil, var err = []);
    if (size(err) > 0 or txt == nil or size(txt) < 16) return 0;
    var lines = split("\n", txt);
    if (size(lines) < 2) return 0;
    var hdr = split(" ", string.trim(lines[0]));
    if (size(hdr) < 7 or hdr[0] != "V1") return 0;
    var hits = [];
    for (var i = 1; i < size(lines); i += 1) {
        var ln = string.trim(lines[i]);
        if (size(ln) == 0) continue;
        var p = split(" ", ln);
        if (size(p) < 8) continue;
        append(hits, [num(p[0]), num(p[1]), num(p[2]), num(p[3]), int(num(p[4])), int(num(p[5])), int(num(p[6])), int(num(p[7]))]);
    }
    if (size(hits) == 0) return 0;
    scanState.running      = 1;
    scanState.aptId        = id;
    scanState.data         = data;
    scanState.ref          = ref;
    scanState.stepX        = num(hdr[1]);
    scanState.stepY        = num(hdr[2]);
    scanState.minX         = num(hdr[3]);
    scanState.maxX         = num(hdr[4]);
    scanState.minY         = num(hdr[5]);
    scanState.maxY         = num(hdr[6]);
    scanState.hits         = hits;
    scanState.gridKeyMap   = {};
    scanState.scannedCount = size(hits);
    scanState.totalCount   = size(hits);
    finalizeAirportScan(1);
    print(sprintf("autotaxi: %s surface scan loaded from cache (%d paved points, 0s)", id, size(hits)));
    return 1;
};

var finalizeAirportScan = func(fromCache = 0) {
    var st   = scanState;
    var data = st.data;
    if (data == nil or st.ref == nil) {
        st.running = 0;
        return;
    }

    data.scanBounds = [st.minX, st.maxX, st.minY, st.maxY];
    var addedEdges = 0;
    var addedParks = 0;

    var ensureGridNode = func(cIdx, rIdx, pt) {
        var key = cIdx ~ ":" ~ rIdx;
        if (contains(st.gridKeyMap, key)) return st.gridKeyMap[key];
        var nid = 50000 + (cIdx * 2500) + rIdx;
        data.nodes[nid] = {
            idx: nid, lat: pt[2], lon: pt[3],
            coord: geo.Coord.new().set_latlon(pt[2], pt[3]),
            isOnRunway: pt[4], isParking: 0
        };
        if (!contains(data.adj, nid)) data.adj[nid] = [];
        st.gridKeyMap[key] = nid;
        return nid;
    };

    var seenArcs = {};
    foreach (var ar; data.arcs) {
        var ak = (ar[0] < ar[1]) ? (ar[0] ~ ":" ~ ar[1]) : (ar[1] ~ ":" ~ ar[0]);
        seenArcs[ak] = 1;
    }

    var linkGridNodes = func(n1, n2, dM, isRwyEdge) {
        # Iki asfalt dugum arasindaki dar cim seridinden (pist-taksiyolu arasi) atlamayi engelle
        var nd1 = data.nodes[n1];
        var nd2 = data.nodes[n2];
        if (nd1 != nil and nd2 != nil) {
            var mLat = 0.5 * (nd1.lat + nd2.lat);
            var mLon = 0.5 * (nd1.lon + nd2.lon);
            var sfMid = inspectSurfaceAt(mLat, mLon);
            if (sfMid[2] and !sfMid[0] and !sfMid[1]) return;
        }
        var paved  = 1;
        var costM  = isRwyEdge ? (dM * 10.0) : dM;

        var has12 = 0;
        foreach (var ex; data.adj[n1]) { if (ex.to == n2) { has12 = 1; break; } }
        if (!has12) append(data.adj[n1], { to: n2, costM: costM, distM: dM, pushback: 0, name: "SCAN" });

        var has21 = 0;
        foreach (var ex2; data.adj[n2]) { if (ex2.to == n1) { has21 = 1; break; } }
        if (!has21) append(data.adj[n2], { to: n1, costM: costM, distM: dM, pushback: 0, name: "SCAN" });

        var k = (n1 < n2) ? (n1 ~ ":" ~ n2) : (n2 ~ ":" ~ n1);
        if (!contains(seenArcs, k)) {
            seenArcs[k] = 1;
            append(data.arcs, [n1, n2, paved]);
            addedEdges += 1;
        }
    };

    var hitMap = {};
    foreach (var h; st.hits) {
        hitMap[h[6] ~ ":" ~ h[7]] = h;
    }

    var diagStep = math.sqrt((st.stepX * st.stepX) + (st.stepY * st.stepY));
    var dirs = [[0, 1], [1, -1], [1, 0], [1, 1]];
    foreach (var h; st.hits) {
        var c0 = h[6]; var r0 = h[7];
        var n0 = ensureGridNode(c0, r0, h);
        foreach (var d; dirs) {
            var dc = d[0]; var dr = d[1];
            var nk = (c0 + dc) ~ ":" ~ (r0 + dr);
            if (!contains(hitMap, nk)) continue;
            var h2 = hitMap[nk];
            var n2 = ensureGridNode(c0 + dc, r0 + dr, h2);
            var dM = (dc != 0 and dr != 0) ? diagStep : ((dc != 0) ? st.stepX : st.stepY);
            var rwyEdge = (h[4] or h2[4]) ? 1 : 0;
            linkGridNodes(n0, n2, dM, rwyEdge);
        }
    }

    var refLat   = st.ref.lat();
    var refLon   = st.ref.lon();
    var cosRef   = math.max(0.15, math.cos(refLat * D2R));
    var winC     = int(90.0 / math.max(1.0, st.stepX)) + 1;
    var winR     = int(90.0 / math.max(1.0, st.stepY)) + 1;
    foreach (var kId; keys(data.nodes)) {
        if (num(kId) != nil and num(kId) >= 50000) continue;
        var nd = data.nodes[kId];
        if (nd == nil) continue;
        var nxM = (nd.lon - refLon) * 111320.0 * cosRef;
        var nyM = (nd.lat - refLat) * 111320.0;
        var nc0 = int((nxM - st.minX) / st.stepX);
        var nr0 = int((nyM - st.minY) / st.stepY);
        var bestNid = nil;
        var bestD   = 90.0;
        for (var cc = nc0 - winC; cc <= nc0 + winC; cc += 1) {
            for (var rr = nr0 - winR; rr <= nr0 + winR; rr += 1) {
                var gk = cc ~ ":" ~ rr;
                if (!contains(st.gridKeyMap, gk)) continue;
                var gnid = st.gridKeyMap[gk];
                var gnd  = data.nodes[gnid];
                if (gnd == nil) continue;
                var d = nd.coord.distance_to(gnd.coord);
                if (d < bestD) { bestD = d; bestNid = gnid; }
            }
        }
        if (bestNid != nil) {
            if (!contains(data.adj, kId)) data.adj[kId] = [];
            linkGridNodes(kId, bestNid, bestD, nd.isOnRunway);
        }
    }

    if (size(data.parkings) < 4 and size(st.hits) > 0) {
        var mainHdg = (size(data.runways) > 0) ? (data.runways[0].heading or 0.0) : 0.0;
        var pNum    = 1;
        foreach (var h; st.hits) {
            if (h[4]) continue;
            var cObj = geo.Coord.new().set_latlon(h[2], h[3]);
            var tooClose = 0;
            foreach (var exPk; data.parkings) {
                if (exPk.coord.distance_to(cObj) < 42.0) { tooClose = 1; break; }
            }
            if (tooClose) continue;

            var pIdx = 20000 + pNum;
            var lbl  = "S" ~ pNum;
            var nearNid = ensureGridNode(h[6], h[7], h);
            append(data.parkings, {
                idx: pIdx, name: "S", number: "" ~ pNum, label: lbl,
                lat: h[2], lon: h[3], coord: cObj, heading: mainHdg,
                radius: 16.0, type: "ga", synthetic: 1
            });
            data.nodes[pIdx] = { idx: pIdx, lat: h[2], lon: h[3], coord: cObj, isOnRunway: 0, isParking: 1 };
            if (!contains(data.adj, pIdx)) data.adj[pIdx] = [];
            linkGridNodes(pIdx, nearNid, 4.0, 0);
            addedParks += 1;
            pNum += 1;
            if (addedParks >= 24) break;
        }
    }

    if (addedEdges > 0 or addedParks > 0) {
        data.hasGroundnet = 1;
    }
    if (size(st.hits) > 0) {
        data.scannedReady = 1;
        if (!fromCache) saveScanCache(st);
    }
    st.running = 0;
    st.urgentMode = 0;

    if (contains(globals, "tactical_radar_kroki") and contains(tactical_radar_kroki, "markDirty")) {
        tactical_radar_kroki.markDirty();
    }

    print(sprintf("autotaxi: %s 10m surface scan complete | points=%d/%d | paved=%d | new_arcs=%d | new_parks=%d",
                  data.aptId, st.scannedCount, st.totalCount, size(st.hits), addedEdges, addedParks));
};

var scanStep = func {
    var curTgt = string.uc(getprop(TARGET_PROP) or "");
    if (size(curTgt) >= 3 and curTgt != lastWatchedTgt) {
        var nowS = getprop("/sim/time/elapsed-sec") or 0.0;
        if (nowS < lastWatchRetry or (nowS - lastWatchRetry) >= 5.0) {
            lastWatchRetry = nowS;
            if (startAirportBoundaryScan(curTgt, 0)) {
                lastWatchedTgt = curTgt;
            }
        }
    }

    var st = scanState;
    if (!st.running or st.data == nil or st.ref == nil) return;
    if ((getprop("/sim/freeze/master") or 0) or (getprop("/sim/replay/replay-state") or 0)) return;

    updateScanBatchPace();

    var stepsDone = 0;
    while (stepsDone < st.batchPerTick) {
        if (st.curCol >= st.cols) {
            finalizeAirportScan();
            return;
        }
        var xM = st.minX + (st.curCol * st.stepX);
        var yM = st.minY + (st.curRow * st.stepY);
        var pt = offsetLatLonM(st.ref, xM, yM);
        var sf = inspectSurfaceAt(pt.lat(), pt.lon());

        st.scannedCount += 1;
        if (sf[2] and sf[0]) {
            var onRwy = isPointOnAnyRunway(st.data.runways, pt, 24.0) ? 1 : 0;
            if (!onRwy or sf[1]) {
                append(st.hits, [xM, yM, pt.lat(), pt.lon(), onRwy, sf[1], st.curCol, st.curRow]);
            }
        }

        st.curRow += 1;
        if (st.curRow >= st.rows) {
            st.curRow = 0;
            st.curCol += 1;
        }
        stepsDone += 1;
    }
};

var startAirportBoundaryScan = func(icao, force = 0) {
    var id = string.uc(string.trim(icao or ""));
    if (size(id) < 3) return 0;
    var data = loadAirportGroundData(id);
    if (data == nil or data.aptObj == nil) return 0;
    if (data.scannedReady and !force) return 1;
    if (data.hasGroundnet and size(data.parkings) >= 4 and size(data.arcs) >= 120 and !force) {
        data.scannedReady = 1;
        return 1;
    }
    if (scanState.running and scanState.aptId == id and !force) return 1;

    var ref = geo.Coord.new().set_latlon(data.aptObj.lat, data.aptObj.lon);
    if (!force and tryLoadScanCache(id, data, ref)) return 1;
    # Scenery yuklu degilse (uzak mesafe veya geodinfo nil) bos tarama baslatma
    var acPos = geo.aircraft_position();
    if (acPos != nil and (acPos.distance_to(ref) * M_TO_NM) > 22.0) return 0;
    if (!inspectSurfaceAt(ref.lat(), ref.lon())[2]) return 0;
    var bnd = computeAirportScanBounds(data, ref);
    var spanX = math.max(120.0, bnd[1] - bnd[0]);
    var spanY = math.max(120.0, bnd[3] - bnd[2]);
    var stepX = math.max(GRID_STEP_M, spanX / 150.0);
    var stepY = math.max(GRID_STEP_M, spanY / 150.0);
    var cols  = math.max(8, int(spanX / stepX) + 1);
    var rows  = math.max(8, int(spanY / stepY) + 1);

    scanState.running      = 1;
    scanState.aptId        = id;
    scanState.data         = data;
    scanState.ref          = ref;
    scanState.minX         = bnd[0];
    scanState.maxX         = bnd[1];
    scanState.minY         = bnd[2];
    scanState.maxY         = bnd[3];
    scanState.stepX        = stepX;
    scanState.stepY        = stepY;
    scanState.cols         = cols;
    scanState.rows         = rows;
    scanState.curCol       = 0;
    scanState.curRow       = 0;
    scanState.hits         = [];
    scanState.gridKeyMap   = {};
    scanState.scannedCount = 0;
    scanState.totalCount   = cols * rows;
    scanState.batchPerTick = 32;
    scanState.urgentMode   = 0;

    updateScanBatchPace();
    print(sprintf("autotaxi: %s 10m boundary scan started (%dx%d = %d points, rate=%d/tick)",
                  id, cols, rows, cols * rows, scanState.batchPerTick));
    return 1;
};

var isScanning = func(icao = nil) {
    if (!scanState.running) return 0;
    if (icao == nil) return 1;
    return (string.uc(string.trim(icao)) == scanState.aptId) ? 1 : 0;
};

var isScanUrgent = func(icao = nil) {
    if (!scanState.running) return 0;
    if (icao != nil and string.uc(string.trim(icao)) != scanState.aptId) return 0;
    return scanState.urgentMode ? 1 : 0;
};

var getScanProgress = func(icao = nil) {
    if (icao != nil) {
        var id = string.uc(string.trim(icao));
        if (contains(airportCache, id) and airportCache[id].scannedReady) return 1.0;
        if (!scanState.running or scanState.aptId != id) return 0.0;
    }
    if (scanState.totalCount <= 0) return 0.0;
    return math.clamp(scanState.scannedCount / scanState.totalCount, 0.0, 1.0);
};

