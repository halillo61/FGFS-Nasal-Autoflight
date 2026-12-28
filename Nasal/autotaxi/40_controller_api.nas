# --- Motor, Takoz & Fren Yardimcilari ---

var isEngineReady = func {
    if (contains(globals, "autoland") and contains(autoland, "isEngineRunning")) {
        return autoland.isEngineRunning();
    }
    var r0 = getprop("/engines/engine[0]/running") or getprop("/engines/active-engine/running") or getprop("/engines/engine[1]/running");
    return r0 ? 1 : 0;
};

var prepareGroundForMove = func {
    if (contains(globals, "autoland") and contains(autoland, "releaseGroundEquipment")) {
        autoland.releaseGroundEquipment();
    } else {
        if (props.globals.getNode("/fdm/jsbsim/gear/wheel-chocks") != nil) setprop("/fdm/jsbsim/gear/wheel-chocks", 0);
        if (props.globals.getNode("/controls/gear/chocks") != nil) setprop("/controls/gear/chocks", 0);
        if (props.globals.getNode("/sim/model/c172p/securing/chock") != nil) setprop("/sim/model/c172p/securing/chock", 0);
    }
    setprop("/controls/gear/brake-parking", 0);
    setprop("/controls/gear/brake-left", 0.0);
    setprop("/controls/gear/brake-right", 0.0);
};

var setAllThrottle = func(val) {
    val = math.clamp(val, 0.0, 1.0);
    if (contains(globals, "autoland") and contains(autoland, "primerThrottleWindow") and autoland.primerThrottleWindow())
        val = math.clamp(val, 0.12, 0.45);
    var moved = 0;
    if (contains(globals, "controls") and contains(controls, "engines")) {
        foreach (var e; controls.engines) {
            var t = e.controls.getNode("throttle");
            if (t != nil) { t.setDoubleValue(val); moved = 1; }
        }
    }
    if (!moved) {
        setprop("/controls/engines/engine[0]/throttle", val);
        setprop("/controls/engines/engine[1]/throttle", val);
    }
};

var applyNwsAndSteering = func(rudVal) {
    setprop("/controls/gear/nose-wheel-steering", 1);
    if (props.globals.getNode("/fdm/jsbsim/fcs/nws-switch") != nil)
        setprop("/fdm/jsbsim/fcs/nws-switch", 1);
    if (props.globals.getNode("/controls/flight/NWS") != nil)
        setprop("/controls/flight/NWS", 1);
    if (props.globals.getNode("/controls/gear/steering") != nil)
        setprop("/controls/gear/steering", rudVal);
    setprop("/controls/flight/rudder", rudVal);
};

# --- Taksi Baslatma Yardimcisi ---

var engageRoute = func(aptId, mType, lbl, wps, alignHdg = nil, rwyThr = nil) {
    if (!isOnGround()) {
        gui.popupTip("AUTOTAXI can only be engaged on the ground", 2.4);
        return 0;
    }
    if (getprop("/sim/autoland/active")) {
        gui.popupTip("Cannot engage AUTOTAXI while AUTOLAND is active", 2.4);
        return 0;
    }
    if (wps == nil or size(wps) == 0) {
        gui.popupTip("Unable to compute TAXI ROUTE", 2.4);
        return 0;
    }

    if (!isEngineReady()) {
        if (contains(globals, "autoland") and contains(autoland, "triggerUniversalAutostart")) {
            autoland.triggerUniversalAutostart(0);
            gui.popupTip("Engine off — Autostart triggered, click again when READY", 3.5);
        } else {
            gui.popupTip("Start engine before engaging AUTOTAXI!", 3.0);
        }
        return 0;
    }

    prepareGroundForMove();
    if (contains(globals, "addon_mouse")) {
        addon_mouse.yokeLocked = 0;
        addon_mouse.yokePickup = 0;
    }

    activeAptId     = aptId;
    modeType        = mType;
    activeTargetLbl = lbl;
    targetAlignHdg  = alignHdg;
    targetRwyThr    = rwyThr;
    lineupLatched   = 0;
    offPavementSec  = 0.0;
    activeRoute     = wps;
    routeIdx        = 0;
    stopping        = 0;
    lastStepSec     = 0.0;
    thrInt          = 0.08;
    smoothThr       = 0.06;
    smoothRud       = 0.0;
    prevAcHdg       = nil;
    smoothYawRate   = 0.0;
    smoothBrkL      = 0.0;
    smoothBrkR      = 0.0;
    xteInt          = 0.0;
    lastRouteIdx    = -1;
    wpMinDist       = 1e9;
    active          = 1;
    print(sprintf("autotaxi: ENGAGED %s %s | wp=%d | hdg=%.0f", aptId, lbl, size(wps), getprop("/orientation/heading-deg") or 0.0));
    taxiLog(sprintf("ENGAGED %s %s | wp=%d | hdg=%.0f | lat=%.6f lon=%.6f",
                    aptId, lbl, size(wps), getprop("/orientation/heading-deg") or 0.0,
                    getprop("/position/latitude-deg") or 0.0, getprop("/position/longitude-deg") or 0.0));
    lastProbeSec    = 0.0;
    if (taxiTimer != nil) taxiTimer.start();

    setprop(ACTIVE_PROP, 1);
    setStatus("TAXI -> " ~ lbl);
    gui.popupTip("AUTOTAXI: " ~ aptId ~ " -> " ~ lbl ~ " (" ~ size(wps) ~ " pts)", 2.8);
    return 1;
};

# --- Dis API ---

var startTaxiToParking = func(icao, parkIdx) {
    var data = loadAirportGroundData(icao);
    if (data == nil or parkIdx < 0 or parkIdx >= size(data.parkings)) {
        gui.popupTip("No valid PARKING stand found", 2.2);
        return 0;
    }
    var pk = data.parkings[parkIdx];
    if (isParkingOccupied(pk.coord)) {
        gui.popupTip("PARKING stand occupied! (" ~ pk.label ~ ")", 2.8);
        return 0;
    }

    var ac = geo.aircraft_position();
    if (ac == nil) return 0;

    var wps = solveChartRasterRoute(data, ac, pk.coord, "PARK " ~ pk.label, 1);
    if (wps == nil and data.hasGroundnet) {
        var acHdg0    = getprop("/orientation/heading-deg") or 0.0;
        var startNode = findNearestConnectedNode(data, ac, 0, 1e9, 1, acHdg0);
        var goalNode  = contains(data.adj, pk.idx) and size(data.adj[pk.idx]) > 0
                        ? pk.idx
                        : findNearestConnectedNode(data, pk.coord, 1, 1e9, 1);
        wps = solveDijkstra(data, startNode, goalNode);
        if (wps == nil) {
            # Ilk dugum kopuk adadaysa en yakin herhangi bir bagli dugumden dene
            var sAny = findNearestConnectedNode(data, ac, 0);
            var gAny = contains(data.adj, pk.idx) and size(data.adj[pk.idx]) > 0
                       ? pk.idx
                       : findNearestConnectedNode(data, pk.coord, 0);
            wps = solveDijkstra(data, sAny, gAny);
        }
        if (wps != nil and wps[size(wps) - 1].coord.distance_to(pk.coord) > 4.0) {
            append(wps, { lat: pk.lat, lon: pk.lon, coord: pk.coord, idx: pk.idx });
        }
    }

    if (wps == nil) {
        if (!data.scannedReady) {
            startAirportBoundaryScan(icao, 0);
            gui.popupTip("Preparing taxi network (SURFACE SCAN in progress), click again when complete", 2.8);
            return 0;
        }
        # Kopuk bilesen fallback: en yakin sert taksi noktasindan parka baglan
        var fbWps = [];
        var hardTx = findNearestHardTaxiCoord(ac, data.runways, data.fallbackSide);
        if (hardTx != nil and ac.distance_to(hardTx) > 12.0) {
            append(fbWps, { lat: hardTx.lat(), lon: hardTx.lon(), coord: hardTx, idx: -1 });
        }
        append(fbWps, { lat: pk.lat, lon: pk.lon, coord: pk.coord, idx: pk.idx });
        wps = fbWps;
    }
    if (wps != nil and size(wps) >= 2 and pk.heading != nil) {
        var pkC = wps[size(wps) - 1].coord;
        var prvC = wps[size(wps) - 2].coord;
        var appBrg = (prvC.distance_to(pkC) > 1.0) ? prvC.course_to(pkC) : pk.heading;
        if (math.abs(normdeg180(appBrg - pk.heading)) > 20.0) {
            var pApp = geo.Coord.new(pkC).apply_course_distance(normdeg360(pk.heading + 180.0), 16.0);
            var sfAp = inspectSurfaceAt(pApp.lat(), pApp.lon());
            if (!sfAp[2] or sfAp[0] or sfAp[1]) {
                var lastItem = pop(wps);
                append(wps, { lat: pApp.lat(), lon: pApp.lon(), coord: pApp, idx: -1 });
                append(wps, lastItem);
            }
        }
    }
    return engageRoute(data.aptId, "PARKING", "PARK " ~ pk.label, wps, pk.heading, nil);
};

var startTaxiToRunway = func(icao, rwyId) {
    var data = loadAirportGroundData(icao);
    if (data == nil or !contains(data.rwyMap, rwyId)) {
        gui.popupTip("Runway not found: " ~ icao ~ " " ~ rwyId, 2.2);
        return 0;
    }
    var ac = geo.aircraft_position();
    if (ac == nil) return 0;

    var rwy  = data.rwyMap[rwyId];
    var rHdg = rwy.heading or 0.0;
    var thr  = geo.Coord.new().set_latlon(rwy.lat, rwy.lon);
    var p15  = geo.Coord.new(thr).apply_course_distance(rHdg, (rwy.threshold or 0.0) + 15.0);
    var p50  = geo.Coord.new(thr).apply_course_distance(rHdg, (rwy.threshold or 0.0) + 50.0);
    var p85  = geo.Coord.new(thr).apply_course_distance(rHdg, (rwy.threshold or 0.0) + 85.0);

    var wps = solveChartRasterRoute(data, ac, p15, "RWY " ~ rwyId, 0);
    if (wps != nil) {
        append(wps, { lat: p50.lat(), lon: p50.lon(), coord: p50, idx: -1 });
        append(wps, { lat: p85.lat(), lon: p85.lon(), coord: p85, idx: -1 });
    }
    if (wps == nil and data.hasGroundnet) {
        var acHdg0    = getprop("/orientation/heading-deg") or 0.0;
        var startNode = findNearestConnectedNode(data, ac, 0, 1e9, 1, acHdg0);
        var bridgePt  = nil;
        if (startNode == nil and size(data.runways) > 0) {
            var rLenB = math.max(300.0, rwy.length or 1200.0);
            var dAcB  = thr.distance_to(ac);
            var bAcB  = (dAcB > 0.5) ? thr.course_to(ac) : rHdg;
            var al0   = dAcB * math.cos(normdeg180(bAcB - rHdg) * D2R);
            var dirS  = (math.abs(normdeg180(acHdg0 - rHdg)) < 90.0) ? 1.0 : -1.0;
            for (var stB = 25.0; stB <= 500.0; stB += 25.0) {
                foreach (var sgB; [dirS, -dirS]) {
                    var alB = al0 + (sgB * stB);
                    if (alB < 20.0 or alB > rLenB - 20.0) continue;
                    var pRwB = geo.Coord.new(thr).apply_course_distance(rHdg, alB);
                    var snB  = findNearestConnectedNode(data, pRwB, 0, 180.0, 1);
                    if (snB != nil) {
                        startNode = snB;
                        bridgePt  = pRwB;
                        break;
                    }
                }
                if (startNode != nil) break;
            }
        }
        var goalNode  = findNearestConnectedNode(data, p15, 1, 260.0);
        if (goalNode == nil) goalNode = findNearestConnectedNode(data, p15, 1, 500.0);
        if (goalNode == nil) goalNode = findNearestConnectedNode(data, p15, 0, 260.0);
        if (goalNode == nil) goalNode = findNearestConnectedNode(data, p15, 0);
        wps = solveDijkstra(data, startNode, goalNode);
        if (wps != nil and bridgePt != nil) {
            wps = [{ lat: bridgePt.lat(), lon: bridgePt.lon(), coord: bridgePt, idx: -1 }] ~ wps;
        }
        if (wps != nil) {
            var lastWp = wps[size(wps) - 1].coord;
            var dThrL  = thr.distance_to(lastWp);
            var bThrL  = (dThrL > 0.5) ? thr.course_to(lastWp) : rHdg;
            var alongL = dThrL * math.cos(normdeg180(bThrL - rHdg) * D2R);
            if (alongL < 12.0 and lastWp.distance_to(p15) > 10.0) {
                append(wps, { lat: p15.lat(), lon: p15.lon(), coord: p15, idx: -1 });
            }
            if (alongL < 45.0) {
                append(wps, { lat: p50.lat(), lon: p50.lon(), coord: p50, idx: -1 });
            }
            append(wps, { lat: p85.lat(), lon: p85.lon(), coord: p85, idx: -1 });
        }
    }

    if (wps == nil) {
        wps = buildFallbackRunwayRoute(data, ac, rwy);
    }
    return engageRoute(data.aptId, "RUNWAY", "RWY " ~ rwyId, wps, rHdg, thr);
};

var startVacateRunway = func(icao) {
    var data = loadAirportGroundData(icao);
    if (data == nil) return 0;
    var ac = geo.aircraft_position();
    if (ac == nil) return 0;

    if (!data.scannedReady and !scanState.running) {
        startAirportBoundaryScan(icao, 0);
    }

    var wps = nil;
    if (data.hasGroundnet) {
        var acHdg0    = getprop("/orientation/heading-deg") or 0.0;
        var startNode = findNearestConnectedNode(data, ac, 0, 180.0, 1, acHdg0);
        var offNode   = findNearestConnectedNode(data, ac, 1, 220.0);
        if (offNode == nil) offNode = findNearestConnectedNode(data, ac, 1, 500.0);
        if (startNode != nil and offNode != nil) {
            wps = solveDijkstra(data, startNode, offNode);
        }
    }
    if (wps == nil) {
        wps = buildFallbackVacateRoute(data, ac);
    }
    return engageRoute(data.aptId, "VACATE", "VACATE RWY", wps, nil);
};

var cancel = func(silent = 0) {
    if (!active) return;
    active      = 0;
    stopping    = 0;
    activeRoute = [];
    routeIdx    = 0;
    if (taxiTimer != nil) taxiTimer.stop();
    setprop(ACTIVE_PROP, 0);
    setStatus("CANCELLED");

    setAllThrottle(0.0);
    setprop("/controls/gear/brake-left", 0.0);
    setprop("/controls/gear/brake-right", 0.0);
    setprop("/controls/flight/rudder", 0.0);

    if (contains(globals, "addon_mouse")) {
        addon_mouse.syncSmoothedFromProps();
    }
    if (!silent) {
        gui.popupTip("AUTOTAXI cancelled", 2.0);
    }
};

var isActive = func { return active ? 1 : 0; };
var getActiveRoute = func { return activeRoute; };
var getRouteIdx = func { return routeIdx; };
var getStatusText = func { return statusText; };

# --- 20 Hz Evrensel Yer Surus Kontrolcusu ---

var taxiStep = func {
    var _afEn = getprop("/sim/autoflight/enabled");
    if (_afEn != nil and !_afEn) return;
    if (!active) return;
    if ((getprop("/sim/freeze/master") or 0) or (getprop("/sim/replay/replay-state") or 0)) return;

    if (!isOnGround() or (getprop("/sim/autoland/active") ? 1 : 0)) {
        cancel(0);
        return;
    }

    var now = getprop("/sim/time/elapsed-sec") or 0.0;
    var rawDt = (lastStepSec > 0.0) ? (now - lastStepSec) : DT;
    lastStepSec = now;
    if (rawDt <= 0.001) return;
    var simDt = math.clamp(rawDt, 0.01, 0.25);

    var ac = geo.aircraft_position();
    if (ac == nil or size(activeRoute) == 0) { cancel(1); return; }

    var acHdg = getprop("/orientation/heading-deg") or 0.0;
    var gsKt  = getprop("/velocities/groundspeed-kt") or 0.0;

    var nWps = size(activeRoute);
    var advRadius = math.clamp(3.5 + (gsKt * 0.20), 3.5, 6.5);
    while (routeIdx < (nWps - 1)) {
        var wp = activeRoute[routeIdx];
        var dW = ac.distance_to(wp.coord);
        if (dW < wpMinDist) wpMinDist = dW;
        if (dW <= advRadius or (wpMinDist < 22.0 and dW > (wpMinDist + 2.5))) {
            routeIdx += 1;
            wpMinDist = 1e9;
            continue;
        }
        var nxt = activeRoute[routeIdx + 1];
        if (dW < 24.0) {
            var brgToWp  = (dW > 0.3) ? ac.course_to(wp.coord) : acHdg;
            var brgWpNxt = (wp.coord.distance_to(nxt.coord) > 0.5) ? wp.coord.course_to(nxt.coord) : brgToWp;
            if (math.abs(normdeg180(brgWpNxt - brgToWp)) > 92.0) {
                routeIdx += 1;
                wpMinDist = 1e9;
                continue;
            }
            if (routeIdx <= 2 and math.abs(normdeg180(brgToWp - acHdg)) > 100.0 and
                segmentIsClearHard(ac, nxt.coord, nil, 4.0)) {
                routeIdx += 1;
                wpMinDist = 1e9;
                continue;
            }
        }
        break;
    }

    var curWp   = activeRoute[routeIdx];
    var finalWp = activeRoute[nWps - 1];
    var distWp  = ac.distance_to(curWp.coord);
    var distEnd = ac.distance_to(finalWp.coord);

    var alignErr = (modeType == "RUNWAY" and targetAlignHdg != nil) ? math.abs(normdeg180(targetAlignHdg - acHdg)) : 0.0;
    if (modeType == "VACATE") {
        var toEndBrg = (distEnd > 0.5) ? ac.course_to(finalWp.coord) : acHdg;
        if (distEnd <= 7.0 or (distEnd < 22.0 and math.abs(normdeg180(toEndBrg - acHdg)) > 85.0)) {
            stopping = 1;
        }
    } elsif (modeType == "PARKING") {
        var toEndBrg = (distEnd > 0.5) ? ac.course_to(finalWp.coord) : acHdg;
        if (distEnd <= 3.2 or (distEnd < 10.0 and math.abs(normdeg180(toEndBrg - acHdg)) > 95.0)) {
            stopping = 1;
        }
    } elsif (routeIdx >= (nWps - 1) and distEnd <= 5.0) {
        if (modeType == "RUNWAY" and targetAlignHdg != nil and alignErr > 4.5) {
            var extP = geo.Coord.new(finalWp.coord).apply_course_distance(targetAlignHdg, 25.0);
            curWp  = { lat: extP.lat(), lon: extP.lon(), coord: extP, idx: -1 };
            distWp = ac.distance_to(extP);
        } else {
            stopping = 1;
        }
    }

    # --- Cim / Toprak Acil Fren Korumasi (> 2.8 sn sert zemin disi) ---
    if (!stopping and gsKt > 1.5) {
        var sfNow = inspectSurfaceAt(ac.lat(), ac.lon());
        if (sfNow[2] and !sfNow[0] and !sfNow[1]) {
            offPavementSec += simDt;
            if (offPavementSec > 4.5) {
                thrInt    = 0.0;
                smoothThr = 0.0;
                setAllThrottle(0.0);
                stopping  = 1;
                setStatus("STOPPING: OFF PAVEMENT");
                taxiLog(sprintf("OFF_PAVE STOP %s %s | hdg=%.1f lat=%.6f lon=%.6f",
                                activeAptId, activeTargetLbl, acHdg, ac.lat(), ac.lon()));
            }
        } else {
            offPavementSec = 0.0;
        }
    }

    if (stopping) {
        smoothThr = math.max(0.0, smoothThr - (0.60 * simDt));
        setAllThrottle(smoothThr);
        applyNwsAndSteering(0.0);
        smoothBrkL = math.min(0.65, smoothBrkL + (0.80 * simDt));
        smoothBrkR = math.min(0.65, smoothBrkR + (0.80 * simDt));
        setprop("/controls/gear/brake-left", smoothBrkL);
        setprop("/controls/gear/brake-right", smoothBrkR);
        setStatus(sprintf("STOPPING (%.1f kt)", gsKt));

        if (gsKt <= 1.2) {
            var doneType = modeType;
            var doneLbl  = activeTargetLbl;
            var doneApt  = activeAptId;
            var offPaveStop = (offPavementSec > 4.5);
            active      = 0;
            stopping    = 0;
            activeRoute = [];
            routeIdx    = 0;
            if (taxiTimer != nil) taxiTimer.stop();
            setprop(ACTIVE_PROP, 0);
            setAllThrottle(0.0);
            setprop("/controls/gear/brake-left", 0.0);
            setprop("/controls/gear/brake-right", 0.0);
            setprop("/controls/flight/rudder", 0.0);
            setprop("/controls/gear/brake-parking", 1);
            setStatus(offPaveStop ? "STOPPED: OFF PAVEMENT" : ("ARRIVED: " ~ doneLbl));
            print(sprintf("autotaxi: COMPLETE %s %s | offPave=%.1fs | hdg=%.1f", doneApt, doneLbl, offPavementSec, acHdg));
            taxiLog(sprintf("COMPLETE %s %s | offPave=%.1fs | hdg=%.1f", doneApt, doneLbl, offPavementSec, acHdg));

            if (offPaveStop) {
                gui.popupTip("TAXI STOPPED: OFF PAVEMENT (" ~ doneApt ~ ")", 4.0);
            } elsif (doneType == "RUNWAY") {
                gui.popupTip("TAXI COMPLETE: " ~ doneApt ~ " " ~ doneLbl ~ " — [TO/GA] READY!", 4.0);
            } else {
                gui.popupTip("TAXI COMPLETE: " ~ doneApt ~ " " ~ doneLbl ~ " (Parking brake set)", 3.5);
            }
        }
        return;
    }

    # --- Burun Onu Serit Ortalama (Sikı Taksi Yolu Takibi) ---
    var desBrg = (distWp > 0.5) ? ac.course_to(curWp.coord) : acHdg;
    if (routeIdx > 0 and distWp > 10.0) {
        var prevWp = activeRoute[routeIdx - 1];
        var segLen = prevWp.coord.distance_to(curWp.coord);
        if (segLen > 8.0) {
            var segBrg   = prevWp.coord.course_to(curWp.coord);
            var dFromPrv = prevWp.coord.distance_to(ac);
            var brgPrvAc = (dFromPrv > 0.5) ? prevWp.coord.course_to(ac) : segBrg;
            var xtrackM  = dFromPrv * math.sin(normdeg180(brgPrvAc - segBrg) * D2R);
            var axisDeg  = (math.abs(xtrackM) < 0.7) ? 0.0 : math.clamp(-xtrackM * 1.80, -22.0, 22.0);
            desBrg = normdeg360(segBrg + axisDeg);
        }
    } else {
        var lookM = math.clamp(8.0 + (gsKt * 0.45), 8.0, 14.0);
        if (distEnd > lookM) {
            var remLook = lookM;
            var pFrom   = ac;
            for (var wi = routeIdx; wi < nWps; wi += 1) {
                var pTo = activeRoute[wi].coord;
                var segD = pFrom.distance_to(pTo);
                if (segD >= remLook and segD > 0.5) {
                    var segC  = pFrom.course_to(pTo);
                    var aimPt = geo.Coord.new(pFrom).apply_course_distance(segC, remLook);
                    if (ac.distance_to(aimPt) > 1.0) desBrg = ac.course_to(aimPt);
                    break;
                }
                remLook -= segD;
                pFrom = pTo;
            }
        }
    }

    var hdgErr = normdeg180(desBrg - acHdg);
    var absErr = math.abs(hdgErr);

    var tgtSpd = 14.0;

    # --- Ileri Donus Ongorusu: Keskin virajlarda erken yavasla ---
    var cumDist = distWp;
    var prevLegBrg = desBrg;
    for (var li = routeIdx; li < (nWps - 1); li += 1) {
        var wA = activeRoute[li];
        var wB = activeRoute[li + 1];
        var legBrg  = wA.coord.course_to(wB.coord);
        var turnAng = math.abs(normdeg180(legBrg - prevLegBrg));
        if (turnAng > 18.0 and cumDist < 95.0) {
            var frac = math.clamp((cumDist - 10.0) / 85.0, 0.0, 1.0);
            var maxTurn = (turnAng > 45.0) ? 10.0 : 12.5;
            var minTurn = (turnAng > 45.0) ? 4.5  : 7.0;
            var turnSpd = minTurn + (frac * (maxTurn - minTurn));
            if (turnSpd < tgtSpd) tgtSpd = turnSpd;
        }
        cumDist += wA.coord.distance_to(wB.coord);
        if (cumDist > 105.0) break;
        prevLegBrg = legBrg;
    }

    if (absErr > 25.0) {
        tgtSpd = math.min(tgtSpd, 4.5);
    } elsif (absErr > 10.0) {
        var eFrac = (absErr - 10.0) / 15.0;
        tgtSpd = math.min(tgtSpd, 15.0 - (eFrac * 8.0));
    }

    if (distEnd < 35.0) {
        var endSpd = math.clamp(distEnd * 0.35, 3.5, 16.0);
        tgtSpd = math.min(tgtSpd, endSpd);
    }
    if (modeType == "RUNWAY" and routeIdx >= (nWps - 1) and distEnd <= 8.0 and alignErr > 4.5) {
        tgtSpd = 3.5;
    }

    # --- Ileri Trafik / Park Etmis Ucak & Scenery Engel Carpisma Onleme ---
    var trafficHold = 0;
    var holdReason  = "TRAFFIC";
    var minObsDist  = 999.0;
    var acLat = ac.lat();
    var acLon = ac.lon();
    foreach (var tr; getTrafficList(0.25)) {
        if (math.abs(acLat - tr.lat) > 0.0016 or math.abs(acLon - tr.lon) > 0.0032) continue;
        var dObs = ac.distance_to(tr.coord);
        if (dObs < 1.5 or dObs > 95.0) continue;
        var bObs = ac.course_to(tr.coord);
        var relObs = math.abs(normdeg180(bObs - acHdg));
        if ((relObs < 45.0 and dObs < 85.0) or (relObs < 80.0 and dObs < 26.0)) {
            if (dObs < minObsDist) minObsDist = dObs;
            if (dObs < 45.0 or (relObs < 80.0 and dObs < 26.0)) {
                trafficHold = 1;
                holdReason  = "TRAFFIC";
                tgtSpd = 0.0;
            } elsif (dObs < 85.0) {
                var obsSpd = math.clamp((dObs - 45.0) * 0.25, 2.5, 11.0);
                if (obsSpd < tgtSpd) tgtSpd = obsSpd;
            }
        }
    }

    # Scenery bina / statik nesne + kenar asfalt taramasi (gercek 5 Hz rate limit)
    var doProbe = (now < lastProbeSec or (now - lastProbeSec) >= 0.20);
    if (doProbe) {
        lastProbeSec = now;
        cachedObsHold = 0;
        cachedObsDist = 999.0;
        if (!trafficHold and gsKt > 1.0) {
            var acElevM = getprop("/position/ground-elev-m") or ((getprop("/position/altitude-ft") or 0.0) * 0.3048);
            foreach (var probeD; [20.0, 38.0]) {
                var pCoord = geo.Coord.new(ac).apply_course_distance(acHdg, probeD);
                var gInfo  = geodinfo(pCoord.lat(), pCoord.lon());
                if (gInfo != nil and gInfo[0] != nil and gInfo[0] > (acElevM + 2.5)) {
                    cachedObsHold = 1;
                    cachedObsDist = probeD;
                    break;
                }
            }
        }
        if (gsKt > 1.5 and !trafficHold) {
            var pLeftC  = geo.Coord.new(ac).apply_course_distance(normdeg360(acHdg - 28.0), 11.0);
            var pRightC = geo.Coord.new(ac).apply_course_distance(normdeg360(acHdg + 28.0), 11.0);
            var sfLC = inspectSurfaceAt(pLeftC.lat(), pLeftC.lon());
            var sfRC = inspectSurfaceAt(pRightC.lat(), pRightC.lon());
            cachedLeftOff  = (sfLC[2] and !sfLC[0] and !sfLC[1]) ? 1 : 0;
            cachedRightOff = (sfRC[2] and !sfRC[0] and !sfRC[1]) ? 1 : 0;
        } else {
            cachedLeftOff  = 0;
            cachedRightOff = 0;
        }
    }
    if (!trafficHold and cachedObsHold) {
        trafficHold = 1;
        holdReason  = "OBSTACLE";
        minObsDist  = cachedObsDist;
        tgtSpd      = 0.0;
    }

    # --- Hiza Duyarli NWS + Olculen Donus Hizi (Yaw-Rate) Sonumlemesi ---
    var instYaw = (prevAcHdg != nil) ? (normdeg180(acHdg - prevAcHdg) / simDt) : 0.0;
    prevAcHdg = acHdg;
    smoothYawRate += (instYaw - smoothYawRate) * math.clamp(8.0 * simDt, 0.20, 0.60);

    # --- TO/GA Tabanli Pist Basi Ortalama (Lineup) Kontrolcusu ---
    if (!lineupLatched and modeType == "RUNWAY" and targetRwyThr != nil and targetAlignHdg != nil and
        routeIdx >= (nWps - 2) and distEnd <= 110.0) {
        var dChk   = targetRwyThr.distance_to(ac);
        var bChk   = (dChk > 0.5) ? targetRwyThr.course_to(ac) : targetAlignHdg;
        var rOffC  = dChk * math.sin(normdeg180(bChk - targetAlignHdg) * D2R);
        var alngC  = dChk * math.cos(normdeg180(bChk - targetAlignHdg) * D2R);
        if ((alngC >= -25.0 and math.abs(rOffC) <= 32.0) or distEnd <= 45.0) {
            lineupLatched = 1;
        }
    }
    var inLineup = (lineupLatched and modeType == "RUNWAY" and targetRwyThr != nil and targetAlignHdg != nil);
    var rudCmd = 0.0;
    if (inLineup) {
        var dThr      = targetRwyThr.distance_to(ac);
        var bThr      = (dThr > 0.5) ? targetRwyThr.course_to(ac) : targetAlignHdg;
        var rOffM     = dThr * math.sin(normdeg180(bThr - targetAlignHdg) * D2R);
        var alongRwyM = dThr * math.cos(normdeg180(bThr - targetAlignHdg) * D2R);
        var hErrL     = normdeg180(targetAlignHdg - acHdg);
        var ctrCorr   = math.clamp(-rOffM * 1.6, -38.0, 38.0);
        rudCmd        = math.clamp(((hErrL + ctrCorr) * 0.040) - (smoothYawRate * 0.035), -0.65, 0.65);
        tgtSpd        = (math.abs(hErrL) > 90.0) ? math.min(tgtSpd, 3.0)
                                                 : math.min(tgtSpd, math.clamp(4.5 + (math.abs(rOffM) * 0.15), 4.0, 7.5));
        hdgErr        = hErrL;
        absErr        = math.abs(hErrL);

        if ((absErr <= 2.2 and math.abs(rOffM) <= 1.2 and alongRwyM >= 20.0) or
            (alongRwyM >= 220.0 and absErr <= 8.0)) {
            stopping = 1;
        }
        if (math.abs(rOffM) > 15.0 and gsKt > 1.5 and !trafficHold) {
            if (cachedLeftOff and rudCmd < 0.0) rudCmd = math.max(rudCmd, 0.08);
            elsif (cachedRightOff and rudCmd > 0.0) rudCmd = math.min(rudCmd, -0.08);
        }
        smoothRud += (rudCmd - smoothRud) * 0.35;
    } else {
        var taxiYawS  = 1.0;
        if (contains(globals, "autoland") and contains(autoland, "sysid")) {
            taxiYawS = math.clamp(18.0 / math.max(autoland.sysid.taxiYawAuth, 6.0), 0.55, 1.85);
            if (contains(autoland, "sysidObserveTaxi")) {
                autoland.sysidObserveTaxi(smoothThr, smoothRud, gsKt, smoothYawRate);
            }
        }
        var spdFactor = math.clamp(9.0 / math.max(gsKt, 4.5), 0.30, 1.05);
        var errEff    = (absErr < 1.0) ? 0.0 : hdgErr;
        var maxRudLim = (absErr < 18.0) ? 0.45 : 0.85;
        rudCmd        = math.clamp(((errEff * 0.026 * taxiYawS) - (smoothYawRate * 0.045)) * spdFactor, -maxRudLim, maxRudLim);

        # --- Canli Zemin / Asfalt Kenar Korumasi (5 Hz onbellekli) ---
        if (gsKt > 1.5 and !trafficHold) {
            if (cachedLeftOff and !cachedRightOff and rudCmd < 0.0) {
                rudCmd = math.max(rudCmd, 0.14);
            } elsif (cachedRightOff and !cachedLeftOff and rudCmd > 0.0) {
                rudCmd = math.min(rudCmd, -0.14);
            }
        }
        var rudAlpha = (absErr < 18.0) ? math.clamp(5.0 * simDt, 0.18, 0.30) : math.clamp(9.0 * simDt, 0.30, 0.50);
        smoothRud += (rudCmd - smoothRud) * rudAlpha;
    }
    applyNwsAndSteering(smoothRud);

    var diffL = 0.0;
    var diffR = 0.0;
    if (absErr > (inLineup ? 35.0 : 22.0) and gsKt > (inLineup ? 1.0 : 2.2) and gsKt < 10.0) {
        var dBrk = inLineup
                   ? math.clamp((absErr - 35.0) / 45.0, 0.0, 0.55)
                   : math.clamp((absErr - 22.0) / 55.0, 0.0, 0.40);
        if (hdgErr < 0.0) diffL = dBrk;
        else              diffR = dBrk;
    }

    var spdErr  = tgtSpd - gsKt;
    var baseBrk = 0.0;
    var thrCmd  = smoothThr;

    if (trafficHold) {
        thrInt  = 0.0;
        thrCmd  = 0.0;
        baseBrk = 0.92;
    } elsif (spdErr < -1.2) {
        thrInt  = math.max(0.0, thrInt - (0.10 * simDt));
        thrCmd  = 0.0;
        baseBrk = math.clamp((-spdErr - 1.0) * 0.055, 0.0, 0.45);
    } elsif (spdErr < 0.5) {
        thrInt  = math.max(0.0, thrInt - (0.04 * simDt));
        thrCmd  = math.max(0.0, thrInt);
        baseBrk = 0.0;
    } else {
        var intGain = (gsKt < 1.2) ? 0.065 : 0.016;
        thrInt  = math.clamp(thrInt + (spdErr * intGain * simDt), 0.0, 0.38);
        var startAssist = (gsKt < 0.8 and tgtSpd > 3.0) ? 0.06 : 0.0;
        thrCmd  = math.clamp(thrInt + (spdErr * 0.012) + startAssist, 0.0, 0.42);
        baseBrk = 0.0;
    }

    var brkUpRate = trafficHold ? 2.80 : 0.55;
    smoothThr += math.clamp(thrCmd - smoothThr, -0.45 * simDt, 0.18 * simDt);
    var tgtBrkL = math.max(baseBrk, diffL);
    var tgtBrkR = math.max(baseBrk, diffR);
    smoothBrkL += math.clamp(tgtBrkL - smoothBrkL, -0.90 * simDt, brkUpRate * simDt);
    smoothBrkR += math.clamp(tgtBrkR - smoothBrkR, -0.90 * simDt, brkUpRate * simDt);

    setAllThrottle(smoothThr);
    setprop("/controls/gear/brake-left", smoothBrkL);
    setprop("/controls/gear/brake-right", smoothBrkR);

    if (trafficHold) {
        setStatus(sprintf("HOLD SHORT: %s (%.0fm)", holdReason, minObsDist));
    } else {
        setStatus(sprintf("TAXI %s | %.0f/%.0fkt | %.0fm", activeTargetLbl, gsKt, tgtSpd, distEnd));
    }
};

# --- Baslatma ---

var init = func {
    if (initialized) return;
    initialized = 1;

    props.globals.initNode(ACTIVE_PROP, 0, "BOOL");
    props.globals.initNode(STATUS_PROP, "READY", "STRING");

    taxiTimer = maketimer(DT, taxiStep);
    setlistener("/sim/autoflight/enabled", func(n) {
        if (!n.getValue()) cancel(1);
    }, 0, 0);
    setlistener("/sim/signals/reinit", func(n) {
        if (n.getValue()) {
            cancel(1);
            lastProbeSec = 0.0;
            lastWatchRetry = 0.0;
        }
    }, 0, 0);

    scanTimer = maketimer(SCAN_DT, scanStep);
    scanTimer.start();

    print("autotaxi: loaded (10m ETA-Adaptive Scanner + Scenery Dijkstra + 3-Layer Parking + Helicopter Occupancy)");
};

setlistener("/sim/signals/fdm-initialized", func(n) {
    if (n.getValue()) init();
}, 1, 0);
