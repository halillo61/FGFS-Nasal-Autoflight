var isVnavEnabled = func {
    return (getprop(VNAV_PROP) ? 1 : 0);
};

var planVnavCruise = func(ac, distNM, acAltFt) {
    var destElevFt = targetRwyElevM * M_TO_FT;
    var gateAltFt  = destElevFt + ((size(targetRwyId) > 0) ? 2650.0 : 2800.0);

    var maxFlFt   = 9500.0;
    var minCrzRel = 2800.0;
    var ftPerNm   = 75.0;
    if (prof.vCruise >= 420.0) {
        maxFlFt = 24000.0; minCrzRel = 5500.0; ftPerNm = 140.0;
    } elsif (prof.vCruise >= 280.0) {
        maxFlFt = 20000.0; minCrzRel = 4500.0; ftPerNm = 125.0;
    } elsif (prof.vCruise >= 150.0) {
        maxFlFt = 12500.0; minCrzRel = 3500.0; ftPerNm = 90.0;
    }

    var maxFeasibleAlt = gateAltFt + math.max(1500.0, ((distNM - 14.0) / 4.8) * 1000.0);
    var distBasedAlt   = destElevFt + minCrzRel + (math.max(0.0, distNM - 25.0) * ftPerNm);

    var loadedPeakFt = destElevFt;
    if (ac != nil and targetAptCoord != nil) {
        var brg0  = ac.course_to(targetAptCoord);
        var scanL = math.min(25.0, math.max(5.0, distNM - 3.0));
        loadedPeakFt = sampleCorridorMaxFt(ac, brg0, [0.0, scanL * 0.20, scanL * 0.40, scanL * 0.60, scanL * 0.80, scanL]);
    }
    var terrainFloorAlt = loadedPeakFt + 2200.0;

    var rawAlt = math.min(distBasedAlt, math.min(maxFlFt, maxFeasibleAlt));
    rawAlt     = math.max(rawAlt, math.max(acAltFt, math.max(gateAltFt + 1500.0, terrainFloorAlt)));
    rawAlt     = math.clamp(rawAlt, gateAltFt + 1000.0, maxFlFt + 4000.0);
    vnavCruiseAltFt = math.round(rawAlt / 500.0) * 500.0;
    vnavStage       = (acAltFt >= vnavCruiseAltFt - 400.0) ? "LEVEL" : "CLIMB";
    vnavTodPrompted = 0;
    vnavTodLogged   = 0;
    baseCruiseAltFt = vnavCruiseAltFt;
    terrainReqAltFt = vnavCruiseAltFt;

    print(sprintf("autoland: VNAV plan -> %s | cruise=%.0fft (FL%03d) | gate=%.0fft | dist=%.1fNM",
                  targetAptId, vnavCruiseAltFt, int(vnavCruiseAltFt / 100.0), gateAltFt, distNM));
};

var toggleVnav = func {
    var nv = isVnavEnabled() ? 0 : 1;
    setprop(VNAV_PROP, nv);
    if (active and phase == "CRUISE") {
        var ac = geo.aircraft_position();
        var acAltFt = getprop("/position/altitude-ft") or 3500.0;
        var distNM = (ac != nil and targetTdCoord != nil) ? (ac.distance_to(targetTdCoord) * M_TO_NM) : 0.0;
        if (nv) {
            planVnavCruise(ac, distNM, acAltFt);
            gui.popupTip(sprintf("VNAV CLIMB/CRUISE: ON (FL%03d -> Auto TOD)", int(vnavCruiseAltFt / 100.0)), 2.5);
        } else {
            vnavStage = "OFF";
            var minCrz = (targetRwyElevM * M_TO_FT) + ((prof.vCruise > 200.0) ? 3500.0 : 2500.0);
            baseCruiseAltFt = math.clamp(math.max(acAltFt, minCrz), minCrz, (prof.vCruise > 200.0) ? 24000.0 : 12000.0);
            terrainReqAltFt = baseCruiseAltFt;
            cruiseTgtAltFt  = acAltFt;
            gui.popupTip("VNAV CLIMB/CRUISE: OFF (Free cruise at current altitude)", 2.2);
        }
    } else {
        gui.popupTip(nv ? "VNAV CLIMB/CRUISE/TOD: ON" : "VNAV CLIMB/CRUISE/TOD: OFF", 2.0);
    }
    return nv;
};

# --- ENGELDEN KACINAN OTO-SEYIR BASLATMA ---

var startCruise = func(aptId) {
    prof = buildUniversalProfile();
    if (isHeli) {
        gui.popupTip("Auto-Cruise / Autoland is for fixed-wing aircraft only", 2.5);
        return 0;
    }
    if (isOnGround()) {
        gui.popupTip("Auto-Cruise can only be engaged airborne", 2.2);
        return 0;
    }

    var err = [];
    var apt = call(airportinfo, [aptId], nil, nil, err);
    if (size(err) > 0 or apt == nil or apt.lat == nil or apt.lon == nil) {
        gui.popupTip("Auto-Cruise: Airport not found (" ~ aptId ~ ")", 2.5);
        return 0;
    }

    var wasLearning       = (learnSamples > 10.0 or milThrLearned);
    targetAptId           = apt.id;
    targetRwyId           = "";
    targetAptCoord        = geo.Coord.new().set_latlon(apt.lat, apt.lon);
    targetTdCoord         = targetAptCoord;
    targetBaseCoord       = nil;
    targetFafCoord        = nil;
    approachRouteWps      = [];
    approachRouteIdx      = 0;
    approachRouteBuiltNm  = 999.0;
    approachRouteUnloaded = 0;
    isMountainApproach    = 0;
    routeJob              = nil;
    targetRwyElevM        = apt.elevation or 0.0;
    elevRefreshed         = 0;
    cruiseOnly            = 1;
    krokiPrompted         = 0;
    gearCmdSent           = 0;
    gearCmdTime           = 0.0;
    gearFallbackDone      = 0;
    flapStage             = 0;

    var ac = geo.aircraft_position();
    var acAltFt = getprop("/position/altitude-ft") or 3500.0;
    var distNM  = (ac != nil) ? (ac.distance_to(targetAptCoord) * M_TO_NM) : 0.0;
    var minCrz  = (targetRwyElevM * M_TO_FT) + ((prof.vCruise > 200.0) ? 3500.0 : 2500.0);
    baseCruiseAltFt = math.clamp(math.max(acAltFt, minCrz), minCrz, (prof.vCruise > 200.0) ? 24000.0 : 12000.0);
    cruiseTgtAltFt  = acAltFt;
    terrainReqAltFt = baseCruiseAltFt;
    vnavStage       = "OFF";
    vnavTodPrompted = 0;
    vnavTodLogged   = 0;

    if (isVnavEnabled() and distNM > 18.0) {
        planVnavCruise(ac, distNM, acAltFt);
    }

    setprop("/sim/approach-assist/manual-target-apt", targetAptId);
    setprop("/sim/approach-assist/manual-target-rwy", "");

    initControlState(wasLearning);
    active = 1;
    phase  = "IDLE";
    setprop(ACTIVE_PROP, 1);

    logPhase("CRUISE", distNM, 0, getprop("/position/altitude-agl-ft") or 0, 0, lastIasKt, lastPitchDeg);

    var vnavMsg = (vnavStage != "OFF") ? sprintf(" | VNAV FL%03d", int(vnavCruiseAltFt / 100.0)) : "";
    gui.popupTip(sprintf("AUTO-CRUISE ACTIVE: %s (%.1f NM%s | %s) [Alt+L: Select RWY / Cancel]",
                         targetAptId, distNM, vnavMsg, prof.name), 3.0);
    return 1;
};

# --- AUTOLAND BASLATMA ---

var start = func(aptId, rwyId) {
    prof = buildUniversalProfile();
    if (isHeli) {
        gui.popupTip("Autoland is currently for fixed-wing aircraft only", 2.5);
        return 0;
    }
    if (isOnGround()) {
        gui.popupTip("Autoland can only be engaged airborne", 2.2);
        return 0;
    }

    var err = [];
    var apt = call(airportinfo, [aptId], nil, nil, err);
    if (size(err) > 0 or apt == nil or apt.runways == nil or !contains(apt.runways, rwyId)) {
        gui.popupTip("Autoland: Runway data not found (" ~ aptId ~ " " ~ rwyId ~ ")", 2.5);
        return 0;
    }

    var rwy = apt.runways[rwyId];
    if (rwy == nil or rwy.lat == nil or rwy.lon == nil) return 0;

    var keepLearn     = (learnSamples > 10.0 or milThrLearned);
    var keepVnav      = (active and phase == "CRUISE" and targetAptId == apt.id and isVnavEnabled() and vnavStage != "OFF");
    var prevVnavAlt   = vnavCruiseAltFt;
    var prevVnavStage = vnavStage;
    var prevTodLog    = vnavTodLogged;

    targetAptId           = apt.id;
    targetRwyId           = rwyId;
    targetRwyHdg          = rwy.heading or 0.0;
    targetRwyLenM         = rwy.length or 2000.0;
    targetAptCoord        = geo.Coord.new().set_latlon(apt.lat, apt.lon);
    targetThrCoord        = geo.Coord.new().set_latlon(rwy.lat, rwy.lon);
    var tdOffM            = (targetRwyLenM < 1200.0)
                            ? math.clamp(targetRwyLenM * 0.10, 75.0, TOUCHDOWN_OFF_M)
                            : math.clamp(targetRwyLenM * 0.14, 110.0, TOUCHDOWN_OFF_M);
    targetTdCoord         = geo.Coord.new().set_latlon(rwy.lat, rwy.lon);
    targetTdCoord.apply_course_distance(targetRwyHdg, (rwy.threshold or 0.0) + tdOffM);
    targetBaseCoord       = nil;
    targetFafCoord        = nil;
    approachRouteWps      = [];
    approachRouteIdx      = 0;
    approachRouteBuiltNm  = 999.0;
    approachRouteUnloaded = 0;
    routeJob              = nil;

    var g = geodinfo(targetTdCoord.lat(), targetTdCoord.lon());
    targetRwyElevM   = (g != nil and g[0] != nil) ? g[0] : (apt.elevation or 0.0);
    elevRefreshed    = (g != nil and g[0] != nil) ? 1 : 0;
    cruiseOnly       = 0;
    krokiPrompted    = 0;
    gearCmdSent      = 0;
    gearCmdTime      = 0.0;
    gearFallbackDone = 0;
    flapStage        = 0;

    var ac = geo.aircraft_position();
    var distNM = (ac != nil) ? (ac.distance_to(targetTdCoord) * M_TO_NM) : 0.0;

    var initPhase = "BASE";
    if (ac != nil) {
        var entryPh = computeEntryWaypoints(ac);
        if (distNM > 16.5) {
            initPhase = "CRUISE";
            var acAltFt = getprop("/position/altitude-ft") or 3500.0;
            var minCrz  = (targetRwyElevM * M_TO_FT) + ((prof.vCruise > 200.0) ? 3500.0 : 2500.0);
            baseCruiseAltFt = math.clamp(math.max(acAltFt, minCrz), minCrz, (prof.vCruise > 200.0) ? 24000.0 : 12000.0);
            cruiseTgtAltFt  = acAltFt;
            terrainReqAltFt = baseCruiseAltFt;
            if (keepVnav) {
                vnavCruiseAltFt = prevVnavAlt;
                vnavStage       = prevVnavStage;
                vnavTodPrompted = 1;
                vnavTodLogged   = prevTodLog;
                baseCruiseAltFt = vnavCruiseAltFt;
                terrainReqAltFt = acAltFt;
            } elsif (isVnavEnabled()) {
                planVnavCruise(ac, distNM, acAltFt);
            } else {
                vnavStage       = "OFF";
                vnavTodPrompted = 0;
                vnavTodLogged   = 0;
            }
        } else {
            initPhase = entryPh;
            vnavStage = "OFF";
        }
    }

    setprop("/sim/approach-assist/manual-target-apt", targetAptId);
    setprop("/sim/approach-assist/manual-target-rwy", targetRwyId);

    initControlState(keepLearn);

    if (initPhase != "CRUISE" and contains(prof, "sweepFwd") and prof.sweepFwd) {
        setprop("/controls/flight/wing-sweep", 1.0);
    }

    active = 1;
    phase  = "IDLE";
    setprop(ACTIVE_PROP, 1);
    logPhase(initPhase, distNM, 0, getprop("/position/altitude-agl-ft") or 0, 0, lastIasKt, lastPitchDeg);

    gui.popupTip(sprintf("AUTOLAND ACTIVE: %s RWY %s (%s) [Alt+L: Cancel]",
                         targetAptId, targetRwyId, prof.name), 3.0);
    return 1;
};

# --- EVRENSEL [TO/GA] BASLATMA ---

var startToga = func {
    prof = buildUniversalProfile();
    if (isHeli) {
        gui.popupTip("TO/GA is currently for fixed-wing aircraft only", 2.5);
        return 0;
    }

    var now = getprop("/sim/time/elapsed-sec") or 0.0;
    var ac  = geo.aircraft_position();
    if (ac == nil) return 0;

    var onGnd    = isOnGround();
    var acHdg    = getprop("/orientation/heading-deg") or 0.0;
    var acAltFt  = getprop("/position/altitude-ft") or 0.0;
    var rawAgl   = getprop("/position/altitude-agl-ft") or 0.0;
    var wheelAgl = math.max(0.0, rawAgl - prof.gearHgtFt);
    var iasKt    = getprop("/velocities/airspeed-kt") or 0.0;
    var vsFpm    = (getprop("/velocities/vertical-speed-fps") or 0.0) * 60.0;
    var curPitch = getprop("/orientation/pitch-deg") or 0.0;

    if (active and !onGnd and (phase == "APPROACH" or phase == "FLARE") and targetTdCoord != nil) {
        var dNm = ac.distance_to(targetTdCoord) * M_TO_NM;
        triggerGoAround(now, "TO/GA BUTTON", dNm, 0.0, wheelAgl, vsFpm, iasKt, curPitch);
        return 1;
    }

    if (onGnd and rawAgl >= 1.8 and rawAgl <= 28.0) {
        measuredGearHgtFt = rawAgl;
        prof.gearHgtFt    = rawAgl;
    }

    var nearApt     = airportinfo();
    var centerCoord = ac;
    var baseElevFt  = acAltFt;
    togaDepAptId    = "TAKEOFF";
    togaHdg         = normdeg360(acHdg);
    togaUseRwyCtr   = 0;
    targetRwyId     = "";
    targetRwyLenM   = 2500.0;

    if (nearApt != nil and nearApt.lat != nil and nearApt.lon != nil) {
        var aptC = geo.Coord.new().set_latlon(nearApt.lat, nearApt.lon);
        var dAptNm = ac.distance_to(aptC) * M_TO_NM;
        if (dAptNm <= 12.0) {
            centerCoord    = aptC;
            togaDepAptId   = nearApt.id;
            targetAptId    = nearApt.id;
            targetAptCoord = aptC;
            targetRwyElevM = nearApt.elevation or (acAltFt * FT_TO_M);
            baseElevFt     = targetRwyElevM * M_TO_FT;

            if (onGnd and dAptNm <= 3.0 and nearApt.runways != nil) {
                var bestScore = 1e9;
                var bestRwy   = nil;
                var bestRId   = "";
                foreach (var rId; keys(nearApt.runways)) {
                    if (rId == nil or size(rId) == 0 or rId[0] == `H`) continue;
                    var rw = nearApt.runways[rId];
                    if (rw == nil or rw.lat == nil or rw.lon == nil) continue;
                    var rHdg  = rw.heading or 0.0;
                    var hDiff = math.abs(normdeg180(acHdg - rHdg));
                    if (hDiff <= 22.0) {
                        var thrC = geo.Coord.new().set_latlon(rw.lat, rw.lon);
                        var dThr = ac.distance_to(thrC);
                        var brgT = (dThr > 1.0) ? thrC.course_to(ac) : rHdg;
                        var xtrk = math.abs(dThr * math.sin(normdeg180(brgT - rHdg) * D2R));
                        var sc   = (hDiff * 8.0) + xtrk;
                        if (sc < bestScore and xtrk < 120.0) {
                            bestScore = sc;
                            bestRwy   = rw;
                            bestRId   = rId;
                        }
                    }
                }
                if (bestRwy != nil) {
                    togaHdg        = normdeg360(bestRwy.heading or acHdg);
                    targetRwyId    = bestRId;
                    targetRwyHdg   = togaHdg;
                    targetRwyLenM  = bestRwy.length or 2200.0;
                    targetThrCoord = geo.Coord.new().set_latlon(bestRwy.lat, bestRwy.lon);
                    targetTdCoord  = geo.Coord.new(targetThrCoord);
                    togaUseRwyCtr  = 1;
                }
            }
        }
    }

    if (!togaUseRwyCtr) {
        targetAptId    = togaDepAptId;
        targetRwyHdg   = togaHdg;
        targetAptCoord = centerCoord;
        targetThrCoord = geo.Coord.new(ac);
        targetTdCoord  = geo.Coord.new(ac);
        targetRwyElevM = baseElevFt * FT_TO_M;
    }

    togaSafeAltFt = computeToga30NmSafeAltFt(centerCoord, baseElevFt, togaHdg);
    if (!onGnd and acAltFt > togaSafeAltFt - 200.0) {
        togaSafeAltFt = math.ceil((acAltFt + 500.0) / 100.0) * 100.0;
    }

    cruiseOnly            = 0;
    krokiPrompted         = 0;
    vnavStage             = "OFF";
    approachRouteWps      = [];
    approachRouteIdx      = 0;
    approachRouteBuiltNm  = 999.0;
    approachRouteUnloaded = 0;
    isMountainApproach    = 0;
    routeJob              = nil;
    baseCruiseAltFt       = togaSafeAltFt;
    cruiseTgtAltFt        = math.max(acAltFt, baseElevFt);
    terrainReqAltFt       = togaSafeAltFt;

    var keepLearn = (learnSamples > 10.0 or milThrLearned);
    initControlState(keepLearn);
    if (onGnd) {
        learnSamples = 0.0;
    }

    togaStartSec        = now;
    togaRunReadySec     = 0.0;
    togaMenuTriggered   = 0;
    togaJsbForced       = 0;
    togaLiftoffRecorded = 0;
    togaCalibLogged     = 0;
    togaCalibStartSec   = 0.0;

    setSpeedbrake(0.0);
    setReverser(0);
    setDragChute(0);
    if (contains(prof, "sweepFwd") and prof.sweepFwd) {
        setprop("/controls/flight/wing-sweep", 1.0);
    }

    active = 1;
    phase  = "IDLE";
    setprop(ACTIVE_PROP, 1);

    var engReady = isEngineRunning();
    var initPh   = "TOGA_CLIMB";
    if (onGnd) {
        if (!engReady or isCustomAutostartBusy()) {
            initPh = "TOGA_START";
            setprop("/controls/gear/brake-parking", 1);
            setBrakes(1.0);
            if (!engReady) {
                setAllThrottle(0.05);
                triggerUniversalAutostart(0);
            } else {
                togaCustomStartUsed = 1;
                setAllThrottle(primerThrottleWindow() ? 0.20 : 0.05);
            }
        } else {
            initPh = "TOGA_ROLL";
            if (!prof.autoFlaps) {
                setprop("/controls/flight/flaps", 0.33);
                flapStage = 1;
            }
            setprop("/controls/gear/brake-parking", 0);
            setBrakes(0.0);
        }
    } else {
        if (!engReady) triggerUniversalAutostart(1);
        initPh = "TOGA_CLIMB";
    }

    logPhase(initPh, 0.0, 0.0, wheelAgl, vsFpm, iasKt, curPitch);

    print(sprintf("autoland: [TO/GA ENGAGED] %s %s | hdg=%03.0f° | 30NM-MaxTerr=%.0fft -> Tgt=%.0fft | engReady=%d | ac=%s (vApp=%.0f vInt=%.0f vCrz=%.0f gear=%.1fft)",
                  togaDepAptId, (size(targetRwyId) > 0 ? ("RWY " ~ targetRwyId) : ""),
                  togaHdg, togaMaxTerrFt, togaSafeAltFt, engReady, prof.name,
                  prof.vApp, prof.vInt, prof.vCruise, prof.gearHgtFt));

    var startMsg = (initPh == "TOGA_START")
        ? sprintf("TO/GA: Cold & Dark Engine Start -> Takeoff -> %.0f ft (30NM+500)", togaSafeAltFt)
        : sprintf("TO/GA ACTIVE: HDG %03.0f° -> %.0f ft (30NM Terrain + 500ft | %s)", togaHdg, togaSafeAltFt, prof.name);
    gui.popupTip(startMsg, 3.8);
    return 1;
};

