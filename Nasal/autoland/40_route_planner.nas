# --- Baslat / Durdur ---

var disableConflictingAP = func {
    setprop("/autopilot/locks/heading", "");
    setprop("/autopilot/locks/altitude", "");
    setprop("/autopilot/locks/speed", "");
    setprop("/autopilot/locks/passive-mode", 0);
    if (contains(globals, "addon_mouse")) {
        addon_mouse.yokeLocked = 0;
        addon_mouse.yokePickup = 0;
    }
};

var stop = func(msg = nil) {
    if (!active) return;
    active     = 0;
    cruiseOnly = 0;
    phase      = "IDLE";
    vnavStage  = "OFF";
    vnavTodPrompted       = 0;
    vnavTodLogged         = 0;
    approachRouteWps      = [];
    approachRouteIdx      = 0;
    approachRouteBuiltNm  = 999.0;
    approachRouteUnloaded = 0;
    isMountainApproach    = 0;
    routeJob              = nil;
    setprop(ACTIVE_PROP, 0);
    setprop(PHASE_PROP, "IDLE");
    setprop("/sim/autoflight/inner/active", 0);
    setprop("/sim/autoflight/inner/xml-roll-closed", 0);
    setprop("/sim/autoflight/inner/xml-pitch-closed", 0);

    setReverser(0);
    setDragChute(0);
    setBrakes(0.0);
    setSpeedbrake(0.0);

    if (!isOnGround()) {
        interpolate("/controls/flight/aileron", 0.0, 0.15);
        interpolate("/controls/flight/rudder", 0.0, 0.15);
    }
    if (contains(globals, "addon_mouse")) {
        if (contains(addon_mouse, "onAutopilotReleased")) {
            addon_mouse.onAutopilotReleased();
        } else {
            addon_mouse.syncSmoothedFromProps();
        }
    }

    updateBanner("", 0);
    if (msg != nil) {
        gui.popupTip(msg, 3.0);
    }
};

# ==============================================================================
# KARELERE BOLUNMUS 30 NM COGRAFI VADI & DIS-TUNEL DIJKSTRA COZUCUSU
# - Her 0.04 sn karede 1 halka (24 geodinfo) tarayarak frame takilmasini onler.
# - geodinfo() == nil donen yuklenmemis karolari pist duzlugu sanmaz; 14.5/9.5 NM
#   icinde karolar yuklenince rotayi otomatik yeniden hesaplar.
# ==============================================================================

var finishRouteJob = func(job, ac) {
    var ringsNm    = job.ringsNm;
    var nRings     = job.nRings;
    var nBrg       = job.nBrg;
    var nNodes     = job.nNodes;
    var coords     = job.coords;
    var rawEl      = job.rawEl;
    var nodeLoaded = job.nodeLoaded;
    var rwyElFt    = job.rwyElFt;
    var effEl      = setsize([], nNodes);

    var acTrk    = getGroundTrack();
    var acAltFt  = getprop("/position/altitude-ft") or 3500.0;
    var distTdNm = ac.distance_to(targetTdCoord) * M_TO_NM;
    var anyLoaded = (job.loadedCnt > 0) ? 1 : 0;

    # Yuklenmemis (nil) karolari pist seviyesi (bedava vadi) sanma: yuklu veriler varsa
    # dogrulanmis vadileri tercih ettirmek icin temkinli +900 ft maliyet ata!
    for (var i0 = 0; i0 < nNodes; i0 += 1) {
        if (!nodeLoaded[i0]) {
            rawEl[i0] = anyLoaded ? (rwyElFt + 900.0) : rwyElFt;
        }
    }

    isMountainApproach = (job.loadedInnerCnt > 0 and job.maxInnerEl > (rwyElFt + 1250.0)) ? 1 : 0;

    for (var r2 = 0; r2 < nRings; r2 += 1) {
        for (var b2 = 0; b2 < nBrg; b2 += 1) {
            var idx2  = (r2 * nBrg) + b2;
            var bPrev = (r2 * nBrg) + math.mod(b2 + nBrg - 1, nBrg);
            var bNext = (r2 * nBrg) + math.mod(b2 + 1, nBrg);
            var maxN  = rwyElFt;
            if (nodeLoaded[bPrev]) maxN = math.max(maxN, rawEl[bPrev]);
            if (nodeLoaded[bNext]) maxN = math.max(maxN, rawEl[bNext]);
            effEl[idx2] = math.max(rawEl[idx2], rwyElFt + ((maxN - rwyElFt) * 0.85));
        }
    }

    var gs35     = rwyElFt + (3.5 * 318.0);
    var gs55     = rwyElFt + (5.5 * 318.0);
    var gs82     = rwyElFt + (8.2 * 318.0);
    var gs112    = rwyElFt + (11.2 * 318.0);
    var clear55  = (nodeLoaded[24] ? (effEl[24] + 350.0 <= gs55) : !anyLoaded) ? 1 : 0;
    var clear82  = (clear55 and (nodeLoaded[48] ? (effEl[48] + 350.0 <= gs82) : !anyLoaded)) ? 1 : 0;
    var clear112 = (clear82 and (nodeLoaded[72] ? (effEl[72] + 350.0 <= gs112) : !anyLoaded)) ? 1 : 0;

    # Geriye dogru Dijkstra: Hedef G_in (idx=0: 3.5 NM, b=0) -> 5.5 NM -> 8.2 NM -> 11.2..29.0 NM
    var cost     = setsize([], nNodes);
    var remNm    = setsize([], nNodes);
    var nextNode = setsize([], nNodes);
    var visited  = setsize([], nNodes);
    for (var i = 0; i < nNodes; i += 1) {
        cost[i]     = 1e9;
        remNm[i]    = 3.5;
        nextNode[i] = -1;
        visited[i]  = 0;
    }
    cost[0]  = 0.0;
    remNm[0] = 3.5;

    for (var iter = 0; iter < nNodes; iter += 1) {
        var u = -1;
        var bestC = 1e8;
        for (var k = 0; k < nNodes; k += 1) {
            if (!visited[k] and cost[k] < bestC) {
                bestC = cost[k];
                u = k;
            }
        }
        if (u < 0) break;
        visited[u] = 1;

        var ru     = int(u / nBrg);
        var bu     = u - (ru * nBrg);
        var nxtU   = nextNode[u];
        var brgOut = (nxtU >= 0) ? coords[u].course_to(coords[nxtU]) : targetRwyHdg;

        var candV = [];
        if (u == 0) {
            append(candV, 24);
            append(candV, 25);
            append(candV, 47);
        } elsif (ru == 1) {
            foreach (var db1; [-2, -1, 0, 1, 2]) {
                append(candV, (2 * nBrg) + math.mod(bu + db1 + nBrg, nBrg));
            }
            foreach (var dbS; [-1, 1]) {
                var vSame = (1 * nBrg) + math.mod(bu + dbS + nBrg, nBrg);
                if (vSame == 24 or vSame == 25 or vSame == 47) append(candV, vSame);
            }
        } else {
            for (var dr = -1; dr <= 1; dr += 1) {
                var rv = ru + dr;
                if (rv < 0 or rv >= nRings) continue;
                var maxDb = (dr == 1) ? 2 : 1;
                for (var db = -maxDb; db <= maxDb; db += 1) {
                    if (dr == 0 and db == 0) continue;
                    var bv   = math.mod(bu + db + nBrg, nBrg);
                    var vIdx = (rv * nBrg) + bv;
                    if (vIdx != 0) append(candV, vIdx);
                }
            }
        }

        foreach (var v; candV) {
            if (visited[v]) continue;
            var brgIn   = coords[v].course_to(coords[u]);
            var turnDeg = math.abs(normdeg180(brgOut - brgIn));
            if (turnDeg > 78.0) continue;

            var stepNm      = coords[v].distance_to(coords[u]) * M_TO_NM;
            var newRemNm    = remNm[u] + stepNm;
            var segPk       = math.max(effEl[v], effEl[u]);
            var relKft      = math.max(0.0, segPk - rwyElFt) / 1000.0;
            var altPen      = relKft * relKft * 2.40;
            var maxGlideAlt = (rwyElFt + 1250.0) + ((newRemNm - 3.5) * 320.0);
            var excessFt    = (segPk + 700.0) - maxGlideAlt;
            var glidePen    = (excessFt > 0.0) ? ((excessFt / 400.0) * (excessFt / 400.0) * 10.0) : 0.0;
            var turnPen     = (turnDeg > 22.0) ? ((turnDeg - 22.0) * 0.05) : 0.0;

            var isCtrStep   = (u == 0 and v == 24 and clear55);
            var effStepCost = isCtrStep ? (stepNm * 0.55) : stepNm;
            var offAxPen    = (u == 0 and v != 24) ? (clear55 ? 4.5 : 1.5) : 0.0;

            var newC = cost[u] + effStepCost + altPen + glidePen + turnPen + offAxPen;
            if (newC < cost[v]) {
                cost[v]     = newC;
                remNm[v]    = newRemNm;
                nextNode[v] = u;
            }
        }
    }

    var reqDescNm  = math.max(0.0, acAltFt - (rwyElFt + 1450.0)) / 450.0;
    var bestV      = -1;
    var bestTotal  = 1e9;
    var minSearchD = (distTdNm > 30.0) ? (distTdNm - 27.5) : 1.2;
    var maxSearchD = math.max(minSearchD + 5.5, math.min(18.0, math.max(9.5, reqDescNm * 0.75)));
    var minStartV  = 1;

    for (var pass = 0; pass < 2; pass += 1) {
        if (bestV >= 0) break;
        var maxTurnAtV = (pass == 0) ? 105.0 : 145.0;
        var effMaxD    = (pass == 0) ? maxSearchD : math.max(maxSearchD + 6.5, 22.0);
        var startV     = minStartV;
        for (var v = startV; v < nNodes; v += 1) {
            if (cost[v] >= 1e8) continue;
            var dAcNm = ac.distance_to(coords[v]) * M_TO_NM;
            if (dAcNm < minSearchD or dAcNm > effMaxD) continue;

            var brgAcToV = ac.course_to(coords[v]);
            var nxtV     = nextNode[v];
            var brgVOut  = (nxtV >= 0) ? coords[v].course_to(coords[nxtV]) : targetRwyHdg;
            var turnAtV  = math.abs(normdeg180(brgVOut - brgAcToV));
            if (turnAtV > maxTurnAtV) continue;

            var midAc = geo.Coord.new(ac);
            midAc.apply_course_distance(brgAcToV, dAcNm * 0.5 * NM_TO_M);
            var gMid    = geodinfo(midAc.lat(), midAc.lon());
            var midEl   = (gMid != nil and gMid[0] != nil) ? (gMid[0] * M_TO_FT) : (anyLoaded ? (rwyElFt + 900.0) : rwyElFt);
            var entryPk = math.max(effEl[v], midEl);
            var relK    = math.max(0.0, entryPk - rwyElFt) / 1000.0;
            var eAltP   = relK * relK * 2.40;
            var totRem  = remNm[v] + dAcNm;
            var maxG    = (rwyElFt + 1250.0) + ((totRem - 3.5) * 320.0);
            var excE    = (entryPk + 700.0) - maxG;
            var eGldP   = (excE > 0.0) ? ((excE / 400.0) * (excE / 400.0) * 10.0) : 0.0;
            var hiAltPen = (totRem < reqDescNm) ? ((reqDescNm - totRem) * 1.6) : 0.0;
            var initTurn = math.abs(normdeg180(brgAcToV - acTrk));
            var eTrnP    = (initTurn * 0.025) + ((turnAtV > 22.0) ? ((turnAtV - 22.0) * 0.05) : 0.0);

            var totC = dAcNm + eAltP + eGldP + hiAltPen + eTrnP + cost[v];
            if (totC < bestTotal) {
                bestTotal = totC;
                bestV     = v;
            }
        }
    }

    var wps = [];
    var routeHasUnloaded = (!nodeLoaded[0] or !nodeLoaded[24] or !nodeLoaded[48]) ? 1 : 0;
    if (bestV >= 0) {
        var cur = bestV;
        var guard = 0;
        while (cur >= 0 and guard < 24) {
            guard += 1;
            var cNode = coords[cur];
            var rCur  = int(cur / nBrg);
            var bCur  = cur - (rCur * nBrg);
            var isTunCtr = (bCur == 0 and ((cur == 0) or (cur == 24 and clear55) or (cur == 48 and clear82) or (cur == 72 and clear112))) ? 1 : 0;
            if (!nodeLoaded[cur]) routeHasUnloaded = 1;
            append(wps, {
                coord:    cNode,
                lat:      cNode.lat(),
                lon:      cNode.lon(),
                ringNm:   ringsNm[rCur],
                inTunnel: isTunCtr,
                loaded:   nodeLoaded[cur],
                altFt:    rwyElFt + (ringsNm[rCur] * 318.0),
                terrFt:   nodeLoaded[cur] ? effEl[cur] : rwyElFt
            });
            cur = nextNode[cur];
        }
    }

    if (size(wps) == 0) {
        append(wps, { coord: coords[48], lat: coords[48].lat(), lon: coords[48].lon(), ringNm: 8.2, inTunnel: clear82, loaded: nodeLoaded[48], altFt: gs82, terrFt: nodeLoaded[48] ? effEl[48] : rwyElFt });
        append(wps, { coord: coords[24], lat: coords[24].lat(), lon: coords[24].lon(), ringNm: 5.5, inTunnel: clear55, loaded: nodeLoaded[24], altFt: gs55, terrFt: nodeLoaded[24] ? effEl[24] : rwyElFt });
        append(wps, { coord: coords[0],  lat: coords[0].lat(),  lon: coords[0].lon(),  ringNm: 3.5, inTunnel: 1,       loaded: nodeLoaded[0],  altFt: gs35, terrFt: nodeLoaded[0]  ? effEl[0]  : rwyElFt });
    }

    var nw = size(wps);
    wps[nw - 1].altFt = math.max(rwyElFt + 1150.0, wps[nw - 1].terrFt + 550.0);
    var maxRouteTerr    = wps[nw - 1].loaded ? wps[nw - 1].terrFt : rwyElFt;
    var cumRemNm        = 3.5;
    var ridgeAheadFloor = wps[nw - 1].altFt;

    for (var j = nw - 2; j >= 0; j -= 1) {
        var segD = wps[j].coord.distance_to(wps[j + 1].coord) * M_TO_NM;
        cumRemNm += segD;
        var midC = geo.Coord.new(wps[j].coord);
        midC.apply_course_distance(wps[j].coord.course_to(wps[j + 1].coord), segD * 0.5 * NM_TO_M);
        var gm = geodinfo(midC.lat(), midC.lon());
        var midLoaded = (gm != nil and gm[0] != nil) ? 1 : 0;
        var midE = midLoaded ? (gm[0] * M_TO_FT) : rwyElFt;
        if (!midLoaded) routeHasUnloaded = 1;
        var segPk = math.max(wps[j].terrFt, math.max(midE, wps[j + 1].terrFt));
        if ((wps[j].loaded or midLoaded or wps[j + 1].loaded) and segPk > maxRouteTerr) {
            maxRouteTerr = segPk;
        }
        ridgeAheadFloor = math.max(ridgeAheadFloor, segPk + 650.0);
        if (wps[j].inTunnel) {
            var tunGsAlt = rwyElFt + (wps[j].ringNm * 318.0);
            wps[j].altFt = math.max(ridgeAheadFloor, tunGsAlt);
        } else {
            var valleySlopeFloor = rwyElFt + 1200.0 + ((cumRemNm - 3.5) * 165.0);
            wps[j].altFt = math.max(ridgeAheadFloor, valleySlopeFloor);
        }
    }
    if (maxRouteTerr > (rwyElFt + 1250.0)) isMountainApproach = 1;

    approachRouteWps      = wps;
    approachRouteIdx      = 0;
    approachRouteBuiltNm  = distTdNm;
    approachRouteUnloaded = routeHasUnloaded;
    targetBaseCoord       = wps[0].coord;
    targetFafCoord        = wps[nw - 1].coord;
    baseInterceptStg      = 0;

    print(sprintf("autoland: 30NM valley route ready (%s RWY %s | %d wpts | mtnMode=%d | loaded=%d/%d | missingTiles=%d | maxTerr=%.0fft | init=%.0fft -> tunnel=%.0fft)",
                  targetAptId, targetRwyId, nw, isMountainApproach, job.loadedCnt, nNodes, routeHasUnloaded,
                  maxRouteTerr, wps[0].altFt, wps[nw - 1].altFt));
};

var stepRouteJob = func(ac) {
    if (routeJob == nil) return;
    if (!active or ac == nil or targetTdCoord == nil or
        routeJob.aptId != targetAptId or routeJob.rwyId != targetRwyId or
        phase == "IDLE" or phase == "FLARE" or phase == "ROLLOUT") {
        routeJob = nil;
        return;
    }

    var job = routeJob;
    if (job.ringIdx < job.nRings) {
        var r  = job.ringIdx;
        var rM = job.ringsNm[r] * NM_TO_M;
        for (var b = 0; b < job.nBrg; b += 1) {
            var idx = (r * job.nBrg) + b;
            var brg = normdeg360(job.backCourse + (b * 15.0));
            var c   = geo.Coord.new(targetTdCoord);
            c.apply_course_distance(brg, rM);
            job.coords[idx] = c;
            var g = geodinfo(c.lat(), c.lon());
            if (g != nil and g[0] != nil) {
                var el = g[0] * M_TO_FT;
                job.rawEl[idx]      = el;
                job.nodeLoaded[idx] = 1;
                job.loadedCnt      += 1;
                if (r <= 2 and (b <= 5 or b >= 19)) {
                    job.loadedInnerCnt += 1;
                    if (el > job.maxInnerEl) job.maxInnerEl = el;
                }
            } else {
                job.rawEl[idx]      = job.rwyElFt;
                job.nodeLoaded[idx] = 0;
            }
        }
        job.ringIdx += 1;
        return;
    }

    routeJob = nil;
    finishRouteJob(job, ac);
};

var startRouteJob = func(ac) {
    var backCourse = normdeg360(targetRwyHdg + 180.0);
    var rwyElFt    = targetRwyElevM * M_TO_FT;
    var ringsNm    = [3.5, 5.5, 8.2, 11.2, 14.5, 18.5, 23.5, 29.0];
    var nRings     = 8;
    var nBrg       = 24;
    var nNodes     = 192;

    routeJob = {
        aptId:          targetAptId,
        rwyId:          targetRwyId,
        backCourse:     backCourse,
        rwyElFt:        rwyElFt,
        ringsNm:        ringsNm,
        nRings:         nRings,
        nBrg:           nBrg,
        nNodes:         nNodes,
        ringIdx:        0,
        loadedCnt:      0,
        loadedInnerCnt: 0,
        maxInnerEl:     rwyElFt,
        coords:         setsize([], nNodes),
        rawEl:          setsize([], nNodes),
        nodeLoaded:     setsize([], nNodes)
    };
    lastRouteRebuildSec = getprop("/sim/time/elapsed-sec") or 0.0;

    # Ilk 0.28 sn boyunca hedef gecici olarak bos kalmasin (5.5 NM final ekseni)
    if (targetBaseCoord == nil) {
        targetBaseCoord = geo.Coord.new(targetTdCoord);
        targetBaseCoord.apply_course_distance(backCourse, 5.5 * NM_TO_M);
    }
};

var computeEntryWaypoints = func(ac) {
    var backCourse = normdeg360(targetRwyHdg + 180.0);
    var distTdM    = ac.distance_to(targetTdCoord);
    var distTdNm   = distTdM * M_TO_NM;
    var radial     = (distTdM > 1.0) ? targetTdCoord.course_to(ac) : backCourse;
    var locSigned  = normdeg180(radial - backCourse);
    var rightOffM  = -(distTdM * math.sin(locSigned * D2R));
    var alongM     = distTdM * math.cos(locSigned * D2R);
    var acTrk      = getGroundTrack();
    var acAltFt    = getprop("/position/altitude-ft") or 3500.0;
    var rwyElFt    = targetRwyElevM * M_TO_FT;

    if (math.abs(rightOffM) >= 400.0) {
        baseSideSign = (rightOffM > 0.0) ? 1.0 : -1.0;
    } else {
        baseSideSign = (normdeg180(backCourse - acTrk) >= 0.0) ? 1.0 : -1.0;
    }

    targetFafCoord = geo.Coord.new(targetTdCoord);
    targetFafCoord.apply_course_distance(backCourse, 6.2 * NM_TO_M);

    # Zaten vadi/pist ekseninde hizali ve onu aciksa 192 dugum taramadan direkt APPROACH!
    var hdgErr = math.abs(normdeg180(acTrk - targetRwyHdg));
    if (alongM > 2000.0 and distTdNm <= 13.5 and math.abs(locSigned) <= 25.0 and hdgErr <= 36.0) {
        var dirPk = sampleCorridorMaxFt(ac, targetRwyHdg, [0.8, 2.0, 3.8]);
        if (dirPk + 450.0 <= acAltFt) {
            var c0 = geo.Coord.new(targetTdCoord);
            c0.apply_course_distance(backCourse, 3.5 * NM_TO_M);
            var g0 = geodinfo(c0.lat(), c0.lon());
            var e0 = (g0 != nil and g0[0] != nil) ? (g0[0] * M_TO_FT) : rwyElFt;
            routeJob              = nil;
            approachRouteUnloaded = (g0 == nil or g0[0] == nil) ? 1 : 0;
            approachRouteWps      = [{
                coord: c0, lat: c0.lat(), lon: c0.lon(),
                ringNm: 3.5, inTunnel: 1, loaded: (g0 != nil and g0[0] != nil) ? 1 : 0,
                altFt: math.max(rwyElFt + 1250.0, e0 + 600.0), terrFt: e0
            }];
            approachRouteIdx     = 0;
            approachRouteBuiltNm = distTdNm;
            targetBaseCoord      = c0;
            baseInterceptStg     = 0;
            lastRouteRebuildSec  = getprop("/sim/time/elapsed-sec") or 0.0;
            return "APPROACH";
        }
    }

    startRouteJob(ac);
    return "BASE";
};

var triggerGoAround = func(nowSec, reason, distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch) {
    setSpeedbrake(0.0);
    if (!prof.autoFlaps) {
        setprop("/controls/flight/flaps", 0.0);
        flapStage = 0;
    }
    if (gearCmdSent) {
        setprop("/controls/gear/gear-down", 0);
        if (contains(globals, "controls") and contains(controls, "gearDown")) {
            var err = [];
            call(controls.gearDown, [-1], nil, nil, err);
        }
        if (props.globals.getNode("/fdm/jsbsim/systems/gearcontrol/control-input") != nil) {
            setprop("/fdm/jsbsim/systems/gearcontrol/control-input", 0);
        }
        gearCmdSent      = 0;
        gearFallbackDone = 0;
    }
    goAroundTime   = nowSec;
    goAroundReason = reason;
    xtrackInt      = 0.0;
    flareRetardOn  = 0;
    pitchInt       = 0.0;
    smoothTgtPitch = math.max(curPitch, 5.0);
    smoothTgtVs    = math.max(vsFpm, 500.0);
    logPhase("GOAROUND", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
    gui.popupTip("GO-AROUND (" ~ reason ~ ") — Re-entering approach pattern!", 3.5);
};

var initControlState = func(keepLearning = 0) {
    disableConflictingAP();
    if (prof.fbw) {
        setprop("/controls/flight/elevator-trim", 0.0);
        setprop("/controls/flight/aileron-trim", 0.0);
        smoothAil  = 0.0;
        smoothElev = 0.0;
    } else {
        smoothAil  = getprop("/controls/flight/aileron") or 0.0;
        smoothElev = getprop("/controls/flight/elevator") or 0.0;
    }
    if (contains(prof, "ctolNozzle") and prof.ctolNozzle) {
        setprop("/controls/engines/engine[0]/mixture", 1.0);
        setprop("/controls/flight/fan", 0.0);
    }

    smoothRud       = getprop("/controls/flight/rudder") or 0.0;
    smoothThr       = getprop("/controls/engines/engine[0]/throttle") or 0.5;
    smoothSpdBrk    = getprop("/controls/flight/speedbrake") or 0.0;
    lastIasKt       = getprop("/velocities/airspeed-kt") or prof.vInt;
    lastRollDeg     = getprop("/orientation/roll-deg") or 0.0;
    lastPitchDeg    = getprop("/orientation/pitch-deg") or 0.0;
    smoothTgtVs     = (getprop("/velocities/vertical-speed-fps") or 0.0) * 60.0;
    smoothTgtPitch  = lastPitchDeg;
    setprop("/sim/autoflight/inner/target-roll-deg", lastRollDeg);
    setprop("/sim/autoflight/inner/target-roll-smooth", lastRollDeg);
    setprop("/sim/autoflight/inner/target-pitch-deg", lastPitchDeg);
    setprop("/sim/autoflight/inner/target-pitch-smooth", lastPitchDeg);
    setprop("/sim/autoflight/inner/aileron-cmd", smoothAil);
    setprop("/sim/autoflight/inner/elevator-cmd", smoothElev);
    setprop("/sim/autoflight/inner/rudder-cmd", smoothRud);
    setprop("/sim/autoflight/inner/elev-bias", 0.0);
    setprop("/sim/autoflight/inner/elev-min", -0.85);
    setprop("/sim/autoflight/inner/elev-max", 0.85);
    flareEntryPitch = math.clamp(lastPitchDeg, 4.0, 11.0);
    flareRetardOn   = 0;
    lastAppLogNm    = 99.0;
    var initVR      = prof.vApp / math.max(lastIasKt, prof.vApp);
    var initBaseP   = math.clamp(3.5 * initVR * initVR, 0.3, 3.5);
    pitchInt        = isOnGround() ? 0.0 : math.clamp(lastPitchDeg - initBaseP, -4.0, 4.5);
    xtrackInt       = 0.0;
    prevRightOffM   = nil;
    lastTargetRoll  = 0.0;
    thrInt          = 0.0;
    liveVapp        = prof.vApp;
    touchdownTime   = 0.0;
    avoidMode          = "CLEAR";
    avoidSide          = 0;
    avoidAngleDeg      = 0.0;
    avoidLockSec       = 0.0;
    terrainClearSec    = 0.0;
    lastTerrainScan    = 0.0;
    lastStepSec        = 0.0;
    gaSinkSec          = 0.0;
    abLagSec           = 0.0;
    appRidgeFloorFt    = -999.0;
    turnTerrainFloorFt = -999.0;
    sbLatchOn          = 0;
    setprop("/controls/gear/brake-parking", 0);

    if (!keepLearning) {
        adaptPitchGain   = 1.0;
        adaptRollGain    = 1.0;
        adaptAilDz       = 0.0;
        adaptMilThr      = 0.96;
        milThrLearned    = 0;
        milThrLogged     = 0;
        tPosIsTwoScale   = 0;
        stuckRollSec     = 0.0;
        pitchFlipCount   = 0.0;
        rollFlipCount    = 0.0;
        lastPitchRateSgn = 0;
        lastRollRateSgn  = 0;
        learnSamples     = (contains(prof, "verified") and prof.verified) ? 60.0 : 0.0;
    }
};

