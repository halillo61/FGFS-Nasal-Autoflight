# --- Dijkstra Rota Cozucu (Binary Heap, Zemin Maliyetli) ---

var findNearestConnectedNode = func(data, coord, avoidRunway = 0, maxDistM = 1e9, requireClear = 0, preferHdg = nil) {
    var bestIdx = nil;
    var bestScore = maxDistM + 1000.0;
    var cands   = [];
    foreach (var k; keys(data.adj)) {
        if (size(data.adj[k]) == 0) continue;
        var nd = data.nodes[k];
        if (nd == nil) continue;
        if (avoidRunway and nd.isOnRunway) continue;
        var d = coord.distance_to(nd.coord);
        if (d >= maxDistM) continue;
        var score = d;
        if (preferHdg != nil and d >= 8.0) {
            var brg = coord.course_to(nd.coord);
            var rel = math.abs(normdeg180(brg - preferHdg));
            if (rel > 95.0) score += 90.0;
            elsif (rel > 60.0) score += 25.0;
        }
        if (score < bestScore) {
            bestScore = score;
            bestIdx = k;
        }
        if (requireClear and d < math.min(maxDistM, 350.0)) {
            append(cands, [score, k, nd.coord]);
        }
    }
    if (requireClear and size(cands) > 0) {
        # En iyi puanli 18 aday arasindan arada cim/toprak olmadan ulasilabilen ilk dugumu sec
        var nc = size(cands);
        var lim = math.min(nc, 18);
        for (var i = 0; i < lim; i += 1) {
            var mi = i;
            for (var j = i + 1; j < nc; j += 1) {
                if (cands[j][0] < cands[mi][0]) mi = j;
            }
            if (mi != i) { var tmp = cands[i]; cands[i] = cands[mi]; cands[mi] = tmp; }
            if (segmentIsClearHard(coord, cands[i][2], nil, 4.0)) {
                return cands[i][1];
            }
        }
        return nil;
    }
    return bestIdx;
};

var solveDijkstra = func(data, startIdx, goalIdx) {
    if (startIdx == nil or goalIdx == nil) return nil;
    if (startIdx == goalIdx) {
        var nd0 = data.nodes[startIdx];
        return [{ lat: nd0.lat, lon: nd0.lon, coord: nd0.coord, idx: startIdx }];
    }

    var dist = {};
    var prev = {};
    var heap = [[0.0, startIdx]];
    dist[startIdx] = 0.0;

    var heapPush = func(item) {
        append(heap, item);
        var i = size(heap) - 1;
        while (i > 0) {
            var p = int((i - 1) / 2);
            if (heap[p][0] <= heap[i][0]) break;
            var t = heap[p]; heap[p] = heap[i]; heap[i] = t;
            i = p;
        }
    };

    var heapPop = func {
        var top = heap[0];
        var last = pop(heap);
        if (size(heap) > 0) {
            heap[0] = last;
            var i = 0;
            var n = size(heap);
            while (1) {
                var l = (2 * i) + 1;
                var r = l + 1;
                var s = i;
                if (l < n and heap[l][0] < heap[s][0]) s = l;
                if (r < n and heap[r][0] < heap[s][0]) s = r;
                if (s == i) break;
                var t = heap[i]; heap[i] = heap[s]; heap[s] = t;
                i = s;
            }
        }
        return top;
    };

    var found = 0;
    var guard = 0;
    while (size(heap) > 0 and guard < 35000) {
        guard += 1;
        var cur = heapPop();
        var dU  = cur[0];
        var u   = cur[1];
        if (dU > dist[u] + 0.01) continue;
        if (u == goalIdx) { found = 1; break; }
        if (!contains(data.adj, u)) continue;
        var pU = contains(prev, u) ? prev[u] : nil;
        var inBrg = (pU != nil and data.nodes[pU] != nil and data.nodes[u] != nil and
                     data.nodes[pU].coord.distance_to(data.nodes[u].coord) > 1.0)
                    ? data.nodes[pU].coord.course_to(data.nodes[u].coord) : nil;
        foreach (var ed; data.adj[u]) {
            var v = ed.to;
            var turnPen = 0.0;
            if (ed.distM >= 12.0 and inBrg != nil and data.nodes[v] != nil and data.nodes[u].coord.distance_to(data.nodes[v].coord) > 1.0) {
                var outBrg = data.nodes[u].coord.course_to(data.nodes[v].coord);
                var tAng = math.abs(normdeg180(outBrg - inBrg));
                if (tAng > 125.0) turnPen = 140.0;
                elsif (tAng > 95.0) turnPen = 25.0;
            }
            var grassPen = 0.0;
            if (data.nodes[u] != nil and data.nodes[v] != nil) {
                var mLat = 0.5 * (data.nodes[u].lat + data.nodes[v].lat);
                var mLon = 0.5 * (data.nodes[u].lon + data.nodes[v].lon);
                var sfM  = inspectSurfaceAt(mLat, mLon);
                if (sfM[2] and !sfM[0] and !sfM[1]) grassPen = 600.0;
            }
            var nd = dU + ed.costM + (ed.pushback ? 25.0 : 0.0) + turnPen + grassPen;
            if (!contains(dist, v) or nd < dist[v]) {
                dist[v] = nd;
                prev[v] = u;
                heapPush([nd, v]);
            }
        }
    }

    if (!found) return nil;

    var rev = [];
    var curN = goalIdx;
    var g2 = 0;
    while (curN != nil and g2 < 2000) {
        g2 += 1;
        append(rev, curN);
        if (curN == startIdx) break;
        curN = contains(prev, curN) ? prev[curN] : nil;
    }

    var wps = [];
    for (var i = size(rev) - 1; i >= 0; i -= 1) {
        var nid = rev[i];
        var nd  = data.nodes[nid];
        append(wps, { lat: nd.lat, lon: nd.lon, coord: nd.coord, idx: nid });
    }
    return smoothTaxiRoute(data, wps);
};

var segmentIsClearHard = func(c1, c2, runways = nil, stepM = 5.0) {
    var d = c1.distance_to(c2);
    if (d < 1.0) return 1;
    if (d > 250.0) return 0;
    var brg   = c1.course_to(c2);
    var stp   = math.max(3.0, stepM);
    var steps = int(d / stp);
    for (var s = 1; s < steps; s += 1) {
        var p  = geo.Coord.new(c1).apply_course_distance(brg, s * stp);
        if (runways != nil and isPointOnAnyRunway(runways, p, 18.0)) return 0;
        var sf = inspectSurfaceAt(p.lat(), p.lon());
        if (sf[2] and !sf[0] and !sf[1]) return 0;
    }
    return 1;
};

var smoothTaxiRoute = func(data, wps) {
    if (wps == nil or size(wps) <= 2) return wps;

    # 1) String-pulling SADECE 10m grid tarama dugumleri (idx >= 50000) icin!
    # Gercek groundnet / apt_cache / sari cizgi dugumlerini (idx < 50000) asla kesme!
    var pulled = [wps[0]];
    var i = 0;
    var n = size(wps);
    while (i < n - 1) {
        var bestJ = i + 1;
        var isGridNode = (wps[i].idx >= 50000 and wps[i + 1].idx >= 50000);
        var isShortStair = (!isGridNode and wps[i].idx >= 0 and wps[i].idx < 30000 and
                            wps[i].coord.distance_to(wps[i + 1].coord) < 12.0);
        if (isGridNode or isShortStair) {
            var maxJ = math.min(n - 1, i + (isShortStair ? 24 : 10));
            for (var j = maxJ; j > i + 1; j -= 1) {
                if (isGridNode and wps[j].idx < 50000) continue;
                if (isShortStair and wps[j].idx >= 30000) continue;
                if (segmentIsClearHard(wps[i].coord, wps[j].coord, data.runways, 4.0)) {
                    bestJ = j;
                    break;
                }
            }
        }
        append(pulled, wps[bestJ]);
        i = bestJ;
    }

    for (var k = 1; k < size(pulled) - 1; k += 1) {
        if (pulled[k].idx < 50000) continue;
        var cPrev = pulled[k - 1].coord;
        var cCur  = pulled[k].coord;
        var cNext = pulled[k + 1].coord;
        if (cPrev.distance_to(cNext) < 4.0) continue;

        var dirBrg    = cPrev.course_to(cNext);
        var perpRight = normdeg360(dirBrg + 90.0);
        var perpLeft  = normdeg360(dirBrg - 90.0);

        var leftEdgeM  = 0.0;
        var rightEdgeM = 0.0;
        for (var d = 3.0; d <= 24.0; d += 3.0) {
            var pL = geo.Coord.new(cCur).apply_course_distance(perpLeft, d);
            if (isHardSurfaceAt(pL.lat(), pL.lon())) leftEdgeM = d;
            else break;
        }
        for (var d2 = 3.0; d2 <= 24.0; d2 += 3.0) {
            var pR = geo.Coord.new(cCur).apply_course_distance(perpRight, d2);
            if (isHardSurfaceAt(pR.lat(), pR.lon())) rightEdgeM = d2;
            else break;
        }

        var totalW = leftEdgeM + rightEdgeM;
        if (totalW >= 8.0 and totalW <= 45.0) {
            var offM = (rightEdgeM - leftEdgeM) * 0.5;
            if (math.abs(offM) > 1.0 and math.abs(offM) < 15.0) {
                var cMid = geo.Coord.new(cCur).apply_course_distance(perpRight, offM);
                pulled[k].coord = cMid;
                pulled[k].lat   = cMid.lat();
                pulled[k].lon   = cMid.lon();
            }
        }
    }
    # 3) Viraj Yayi (Corner Fillet): 45..135 deg koseleri yumusak 3 noktali yaya bol
    if (size(pulled) >= 3) {
        var filleted = [pulled[0]];
        var pn = size(pulled);
        for (var m = 1; m < pn - 1; m += 1) {
            var cA = pulled[m - 1].coord;
            var cB = pulled[m].coord;
            var cC = pulled[m + 1].coord;
            var dIn  = cA.distance_to(cB);
            var dOut = cB.distance_to(cC);
            if (dIn >= 18.0 and dOut >= 18.0) {
                var bIn  = cA.course_to(cB);
                var bOut = cB.course_to(cC);
                var tAng = math.abs(normdeg180(bOut - bIn));
                if (tAng >= 45.0 and tAng <= 135.0) {
                    var rF = math.clamp(math.min(dIn, dOut) * 0.32, 7.0, 14.0);
                    var pIn  = geo.Coord.new(cB).apply_course_distance(normdeg360(bIn + 180.0), rF);
                    var pOut = geo.Coord.new(cB).apply_course_distance(bOut, rF);
                    var midLat = 0.25 * pIn.lat() + 0.50 * cB.lat() + 0.25 * pOut.lat();
                    var midLon = 0.25 * pIn.lon() + 0.50 * cB.lon() + 0.25 * pOut.lon();
                    var pMid = geo.Coord.new().set_latlon(midLat, midLon);
                    var sfM  = inspectSurfaceAt(midLat, midLon);
                    if (!sfM[2] or sfM[0] or sfM[1]) {
                        append(filleted, { lat: pIn.lat(),  lon: pIn.lon(),  coord: pIn,  idx: -2 });
                        append(filleted, { lat: pMid.lat(), lon: pMid.lon(), coord: pMid, idx: -2 });
                        append(filleted, { lat: pOut.lat(), lon: pOut.lon(), coord: pOut, idx: -2 });
                        continue;
                    }
                }
            }
            append(filleted, pulled[m]);
        }
        append(filleted, pulled[pn - 1]);
        return filleted;
    }

    return pulled;
};

# --- Sert Zemin Taksi Yolu Tarayici & Fallback Rota Ureticileri ---

var findNearestHardTaxiCoord = func(ac, runways, preferredSide = 0) {
    var bestCoord = nil;
    var bestScore = 1e9;

    var acHdg = getprop("/orientation/heading-deg") or 0.0;
    var relAngles = [-90.0, -60.0, -35.0, 0.0, 35.0, 60.0, 90.0];
    if (preferredSide > 0) relAngles = [90.0, 60.0, 35.0, 0.0, -35.0, -60.0, -90.0];
    elsif (preferredSide < 0) relAngles = [-90.0, -60.0, -35.0, 0.0, 35.0, 60.0, 90.0];

    for (var dM = 20.0; dM <= 140.0; dM += 10.0) {
        foreach (var ang; relAngles) {
            var brg = normdeg360(acHdg + ang);
            var pt  = geo.Coord.new(ac).apply_course_distance(brg, dM);
            if (isHardSurfaceAt(pt.lat(), pt.lon())) {
                var sc = dM + (math.abs(ang) * 0.25);
                if (sc < bestScore) {
                    bestScore = sc;
                    bestCoord = pt;
                }
            }
        }
        if (bestCoord != nil and dM >= 50.0) break;
    }
    if (bestCoord != nil) return bestCoord;

    if (size(runways) > 0) {
        var rw = runways[0];
        var rHdg = rw.heading or 0.0;
        var thr  = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        var dThr = thr.distance_to(ac);
        var brgT = (dThr > 0.5) ? thr.course_to(ac) : rHdg;
        var along = dThr * math.cos(normdeg180(brgT - rHdg) * D2R);
        var base  = geo.Coord.new(thr).apply_course_distance(rHdg, along);
        foreach (var sgn; [1.0, -1.0]) {
            for (var off = 35.0; off <= 150.0; off += 10.0) {
                var p = geo.Coord.new(base).apply_course_distance(normdeg360(rHdg + (sgn * 90.0)), off);
                if (isHardSurfaceAt(p.lat(), p.lon())) return p;
            }
        }
    }
    return nil;
};

var buildFallbackRunwayRoute = func(data, ac, rwy) {
    var rHdg   = rwy.heading or 0.0;
    var rLen   = math.max(300.0, rwy.length or 1200.0);
    var thr    = geo.Coord.new().set_latlon(rwy.lat, rwy.lon);
    var p15    = geo.Coord.new(thr).apply_course_distance(rHdg, (rwy.threshold or 0.0) + 15.0);
    var p50    = geo.Coord.new(thr).apply_course_distance(rHdg, (rwy.threshold or 0.0) + 50.0);
    var p85    = geo.Coord.new(thr).apply_course_distance(rHdg, (rwy.threshold or 0.0) + 85.0);

    var dThr  = thr.distance_to(ac);
    var brgT  = (dThr > 0.5) ? thr.course_to(ac) : rHdg;
    var ang   = normdeg180(brgT - rHdg) * D2R;
    var along = math.clamp(dThr * math.cos(ang), 25.0, rLen - 35.0);

    var wps = [];
    var hardTx = findNearestHardTaxiCoord(ac, data.runways, data.fallbackSide);
    if (hardTx != nil and ac.distance_to(hardTx) > 12.0 and segmentIsClearHard(ac, hardTx, nil, 4.0)) {
        var sideBrg = normdeg360(rHdg + ((data.fallbackSide != 0 ? data.fallbackSide : 1) * 90.0));
        var offM    = math.clamp(hardTx.distance_to(geo.Coord.new(thr).apply_course_distance(rHdg, along)), 35.0, 95.0);
        var pThrTx  = geo.Coord.new(p15).apply_course_distance(sideBrg, offM);
        append(wps, { lat: hardTx.lat(), lon: hardTx.lon(), coord: hardTx, idx: -1 });
        if (isHardSurfaceAt(pThrTx.lat(), pThrTx.lon())) {
            append(wps, { lat: pThrTx.lat(), lon: pThrTx.lon(), coord: pThrTx, idx: -1 });
        }
    } else {
        var pOnRwy = geo.Coord.new(thr).apply_course_distance(rHdg, along);
        if (ac.distance_to(pOnRwy) > 12.0) append(wps, { lat: pOnRwy.lat(), lon: pOnRwy.lon(), coord: pOnRwy, idx: -1 });
        if (along > 120.0) {
            var pMid = geo.Coord.new(thr).apply_course_distance(rHdg, along * 0.5);
            append(wps, { lat: pMid.lat(), lon: pMid.lon(), coord: pMid, idx: -1 });
        }
    }
    append(wps, { lat: p15.lat(), lon: p15.lon(), coord: p15, idx: -1 });
    append(wps, { lat: p50.lat(), lon: p50.lon(), coord: p50, idx: -1 });
    append(wps, { lat: p85.lat(), lon: p85.lon(), coord: p85, idx: -1 });
    return wps;
};

var buildFallbackVacateRoute = func(data, ac) {
    if (size(data.runways) == 0) return nil;
    var bestRw = data.runways[0];
    var bestD  = 1e9;
    foreach (var rw; data.runways) {
        var thr = geo.Coord.new().set_latlon(rw.lat, rw.lon);
        var mid = geo.Coord.new(thr).apply_course_distance(rw.heading or 0.0, (rw.length or 1000.0) * 0.5);
        var d = ac.distance_to(mid);
        if (d < bestD) { bestD = d; bestRw = rw; }
    }
    var rHdg   = bestRw.heading or 0.0;
    var rWid   = math.max(20.0, bestRw.width or 45.0);
    var acHdg  = getprop("/orientation/heading-deg") or rHdg;
    var fwdHdg = (math.abs(normdeg180(acHdg - rHdg)) > 90.0) ? normdeg360(rHdg + 180.0) : rHdg;

    var hardPt = findNearestHardTaxiCoord(ac, data.runways, data.fallbackSide);
    if (hardPt != nil and ac.distance_to(hardPt) >= 12.0 and
        isHardSurfaceAt(hardPt.lat(), hardPt.lon()) and
        !isPointOnAnyRunway(data.runways, hardPt, 30.0) and
        segmentIsClearHard(ac, hardPt, nil, 4.0)) {
        var dH   = ac.distance_to(hardPt);
        var brgH = ac.course_to(hardPt);
        var pMid = geo.Coord.new(ac).apply_course_distance(brgH, dH * 0.5);
        return [
            { lat: pMid.lat(), lon: pMid.lon(), coord: pMid, idx: -1 },
            { lat: hardPt.lat(), lon: hardPt.lon(), coord: hardPt, idx: -1 }
        ];
    }

    # Pist boyunca 25m adimlarla ileri/geri yuruyup gercek asfalt cikis ara (cime asla dalma)
    var rLen = math.max(300.0, bestRw.length or 1200.0);
    var thr  = geo.Coord.new().set_latlon(bestRw.lat, bestRw.lon);
    var dAc  = thr.distance_to(ac);
    var bAc  = (dAc > 0.5) ? thr.course_to(ac) : rHdg;
    var along0 = dAc * math.cos(normdeg180(bAc - rHdg) * D2R);
    var dirSign = (math.abs(normdeg180(fwdHdg - rHdg)) < 90.0) ? 1.0 : -1.0;
    for (var step = 25.0; step <= 450.0; step += 25.0) {
        foreach (var sg; [dirSign, -dirSign]) {
            var al = along0 + (sg * step);
            if (al < 20.0 or al > rLen - 20.0) continue;
            var pRw = geo.Coord.new(thr).apply_course_distance(rHdg, al);
            var hExit = findNearestHardTaxiCoord(pRw, data.runways, data.fallbackSide);
            if (hExit != nil and !isPointOnAnyRunway(data.runways, hExit, 26.0) and
                segmentIsClearHard(pRw, hExit, nil, 4.0)) {
                return [
                    { lat: pRw.lat(),   lon: pRw.lon(),   coord: pRw,   idx: -1 },
                    { lat: hExit.lat(), lon: hExit.lon(), coord: hExit, idx: -1 }
                ];
            }
        }
    }
    return nil;
};

