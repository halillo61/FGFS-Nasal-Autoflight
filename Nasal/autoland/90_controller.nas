# --- 25 Hz Kapali Cevrim Evrensel Ucus Kontrolcusu ---

var controlStep = func {
    var _afEn = getprop("/sim/autoflight/enabled");
    if (_afEn != nil and !_afEn) {
        setprop("/sim/autoflight/inner/active", 0);
        setprop("/sim/autoflight/inner/xml-roll-closed", 0);
        setprop("/sim/autoflight/inner/xml-pitch-closed", 0);
        return;
    }
    if (!active) {
        setprop("/sim/autoflight/inner/active", 0);
        setprop("/sim/autoflight/inner/xml-roll-closed", 0);
        setprop("/sim/autoflight/inner/xml-pitch-closed", 0);
        var onGndIdle = isOnGround();
        if (onGndIdle and (getprop("/velocities/groundspeed-kt") or 0.0) < 4.0) {
            var gAgl = getprop("/position/altitude-agl-ft") or 0.0;
            if (gAgl >= 1.8 and gAgl <= 28.0) {
                measuredGearHgtFt = gAgl;
            }
        } elsif (!onGndIdle and !((getprop("/sim/freeze/master") or 0) or (getprop("/sim/replay/replay-state") or 0))) {
            # Manuel ucusta bile sessizce ucagin gercek fiziksel tepkilerini ogren
            var nowI = getprop("/sim/time/elapsed-sec") or 0.0;
            var dtI  = (lastStepSec > 0.0) ? (nowI - lastStepSec) : DT;
            if (dtI >= 0.10) {
                lastStepSec = nowI;
                var iasI  = getprop("/velocities/airspeed-kt") or 0.0;
                var vsI   = (getprop("/velocities/vertical-speed-fps") or 0.0) * 60.0;
                var rI    = getprop("/orientation/roll-deg") or 0.0;
                var pI    = getprop("/orientation/pitch-deg") or 0.0;
                var rrI   = getprop("/orientation/roll-rate-degps");
                if (rrI == nil) rrI = (rI - lastRollDeg) / dtI;
                var prI   = getprop("/orientation/pitch-rate-degps");
                if (prI == nil) prI = (pI - lastPitchDeg) / dtI;
                var idI   = (iasI - lastIasKt) / dtI;
                lastRollDeg = rI; lastPitchDeg = pI; lastIasKt = iasI;
                sysidObserve(nowI, dtI, iasI, vsI, idI, rrI, prI, rI, pI, 0);
            }
        }
        return;
    }

    if ((getprop("/sim/freeze/master") or 0) or (getprop("/sim/replay/replay-state") or 0)) return;

    var ac = geo.aircraft_position();
    if (ac == nil or targetTdCoord == nil) return;

    # Karelere bolunmus 192-dugumlu Dijkstra taramasi varsa her karede 1 halka ilerlet
    if (routeJob != nil) {
        stepRouteJob(ac);
    }

    var now       = getprop("/sim/time/elapsed-sec") or 0.0;
    var rawSimDt  = (lastStepSec > 0.0) ? (now - lastStepSec) : DT;
    lastStepSec   = now;
    if (rawSimDt <= 0.001) return;
    var simDt     = math.clamp(rawSimDt, 0.01, 0.35);
    var dtScale   = simDt / DT;

    var acHdg     = getprop("/orientation/heading-deg") or 0.0;
    var acTrk     = getGroundTrack();
    var curRoll   = getprop("/orientation/roll-deg") or 0.0;
    var curPitch  = getprop("/orientation/pitch-deg") or 0.0;
    var acAltFt   = getprop("/position/altitude-ft") or 0.0;
    var rawAglFt  = getprop("/position/altitude-agl-ft") or 0.0;
    var wheelAgl  = math.max(0.0, rawAglFt - prof.gearHgtFt);
    var iasKt     = getprop("/velocities/airspeed-kt") or 0.0;
    var gsKt      = getprop("/velocities/groundspeed-kt") or 0.0;
    var vsFpm     = (getprop("/velocities/vertical-speed-fps") or 0.0) * 60.0;
    var aoaDeg    = getprop("/orientation/alpha-deg") or 4.0;
    var onGnd     = isOnGround();

    var rollRate  = getprop("/orientation/roll-rate-degps");
    if (rollRate == nil) rollRate = (curRoll - lastRollDeg) / simDt;
    var pitchRate = getprop("/orientation/pitch-rate-degps");
    if (pitchRate == nil) pitchRate = (curPitch - lastPitchDeg) / simDt;
    lastRollDeg  = curRoll;
    lastPitchDeg = curPitch;

    var iasDot = (iasKt - lastIasKt) / simDt;
    lastIasKt  = iasKt;
    sysidObserve(now, simDt, iasKt, vsFpm, iasDot, rollRate, pitchRate, curRoll, curPitch, onGnd);

    var backCourse  = targetRwyHdg + 180.0;
    var distTdM     = ac.distance_to(targetTdCoord);
    var distNM      = distTdM * M_TO_NM;
    var radial      = (distTdM > 1.0) ? targetTdCoord.course_to(ac) : backCourse;
    var locSigned   = normdeg180(radial - backCourse);
    var alongM      = distTdM * math.cos(locSigned * D2R);
    var rightOffM   = -(distTdM * math.sin(locSigned * D2R));
    var gsMps       = math.max(gsKt, 40.0) * 0.514444;
    var trkOffRwy   = normdeg180(acTrk - targetRwyHdg);
    var rightVelMps = gsMps * math.sin(trkOffRwy * D2R);

    if (!elevRefreshed and distNM < 12.0 and size(targetRwyId) > 0) {
        var gRef = geodinfo(targetTdCoord.lat(), targetTdCoord.lon());
        if (gRef != nil and gRef[0] != nil) {
            targetRwyElevM = gRef[0];
            elevRefreshed  = 1;
        }
    }

    # Yuklenmemis arazi karolari (nil) nedeniyle eksik hesaplanan rotayi karolar bellege
    # yuklendiginde (14.5 NM ve gerekirse 9.5 NM) otomatik bir kez yenile!
    if (approachRouteUnloaded and routeJob == nil and !cruiseOnly and size(targetRwyId) > 0 and
        (phase == "CRUISE" or phase == "BASE") and (now - lastRouteRebuildSec) > 8.0 and
        ((distNM <= 14.5 and approachRouteBuiltNm > 15.5) or
         (distNM <= 9.5 and approachRouteBuiltNm > 10.5))) {
        print(sprintf("autoland: terrain tiles loaded (%.1f NM) -> rebuilding 30NM valley route", distNM));
        startRouteJob(ac);
    }

    var rwyElevFt = targetRwyElevM * M_TO_FT;
    var relAltFt  = acAltFt - rwyElevFt;

    if (phase == "APPROACH" and distNM < 4.5 and gearCmdSent and math.abs(curRoll) < 12.0) {
        var isVerSpd = (contains(prof, "verified") and prof.verified);
        var minVapp  = isVerSpd ? math.max(58.0, prof.vApp - 10.0) : math.max(58.0, prof.vApp - 3.0);
        var aoaErr   = aoaDeg - prof.targetAoA;
        if (aoaErr > 1.2) {
            liveVapp = math.clamp(liveVapp + (2.4 * simDt), minVapp, prof.vApp + 28.0);
        } elsif (aoaErr < -2.8 and aoaDeg < 3.5 and iasKt > minVapp + 6.0) {
            liveVapp = math.clamp(liveVapp - (0.8 * simDt), minVapp, prof.vApp + 28.0);
        }
    }
    var aoaBoost       = math.clamp((aoaDeg - prof.targetAoA) * 4.5, 0.0, 26.0);
    var effVapp        = liveVapp + aoaBoost;
    var turnGsAltFt    = math.max(1250.0, math.max(0.0, alongM) * TAN_GS * M_TO_FT);
    var turnAltCeiling = math.max(turnGsAltFt + 2800.0, (terrainReqAltFt - rwyElevFt) + 500.0);

    # === FAZ GECISLERI ===
    if (onGnd and (phase == "APPROACH" or phase == "FLARE" or phase == "ROLLOUT")) {
        if (phase != "ROLLOUT") {
            touchdownTime = now;
            rolloutRudInt = 0.0;
            sysid.tdCount = 0;
            sysid.tdMinVs = 0.0;
            sysid.tdWasOnGnd = 0;
            # FLARE'den kalan burun-yukari trimi sifirla (ziplamayi keser)
            if (!prof.fbw) setprop("/controls/flight/elevator-trim", 0.0);
            logPhase("ROLLOUT", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
        }
    } elsif (phase == "CRUISE") {
        if (!cruiseOnly and size(targetRwyId) > 0) {
            if (distNM <= 28.5 and routeJob == nil and (size(approachRouteWps) == 0 or approachRouteBuiltNm > 29.5)) {
                computeEntryWaypoints(ac);
            }
            var distGateChk = (targetBaseCoord != nil) ? (ac.distance_to(targetBaseCoord) * M_TO_NM) : distNM;
            if (distNM <= 22.0 or distGateChk <= 3.5) {
                if (contains(prof, "sweepFwd") and prof.sweepFwd) {
                    setprop("/controls/flight/wing-sweep", 1.0);
                }
                vnavStage = "OFF";
                var nextPh = ((size(approachRouteWps) > 0 and approachRouteBuiltNm <= 29.5) or routeJob != nil) ? "BASE" : computeEntryWaypoints(ac);
                logPhase(nextPh, distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
            }
        } else {
            if (distNM <= 30.0 and !krokiPrompted and contains(globals, "tactical_radar")) {
                krokiPrompted = 1;
                tactical_radar.openKrokiForAutoland();
                gui.popupTip(sprintf("30 NM APPROACH ZONE (%s %.0f NM) — Select runway for valley routing!", targetAptId, distNM), 4.2);
            }
            if (distNM <= 5.5) {
                vnavStage = "OFF";
                logPhase("HOLD", distNM, 0, wheelAgl, vsFpm, iasKt, curPitch);
                if (contains(globals, "tactical_radar")) {
                    tactical_radar.openKrokiForAutoland();
                }
                gui.popupTip("ARRIVED AT TARGET (" ~ targetAptId ~ ") — Select runway in holding pattern!", 3.5);
            }
        }
    } elsif (phase == "GOAROUND") {
        var dtGa = now - goAroundTime;
        if ((alongM < -1.5 * NM_TO_M and relAltFt >= 1700.0 and dtGa > 10.0) or
            (dtGa > 28.0 and relAltFt >= 1500.0)) {
            var wallL = sampleCorridorMaxFt(ac, normdeg360(targetRwyHdg - 75.0), [0.8, 1.8, 3.0]);
            var wallR = sampleCorridorMaxFt(ac, normdeg360(targetRwyHdg + 75.0), [0.8, 1.8, 3.0]);
            var minTurnWall = math.min(wallL, wallR);
            if (acAltFt >= (minTurnWall + 650.0) or dtGa > 55.0) {
                computeEntryWaypoints(ac);
                logPhase("BASE", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
            } else {
                terrainReqAltFt = math.max(terrainReqAltFt, minTurnWall + 950.0);
            }
        }
    } elsif (phase == "BASE") {
        var nRoute = size(approachRouteWps);
        if (nRoute == 0 and routeJob == nil) {
            computeEntryWaypoints(ac);
            nRoute = size(approachRouteWps);
        }
        var dCurNm = 99.0;
        if (nRoute > 0) {
            if (approachRouteIdx >= nRoute) approachRouteIdx = nRoute - 1;
            var curWp = approachRouteWps[approachRouteIdx];
            dCurNm    = ac.distance_to(curWp.coord) * M_TO_NM;
            if (approachRouteIdx < (nRoute - 1)) {
                var nxtWp    = approachRouteWps[approachRouteIdx + 1];
                var brgNxt   = curWp.coord.course_to(nxtWp.coord);
                var brgAc    = ac.course_to(curWp.coord);
                var passedWp = (dCurNm < 1.8 and math.abs(normdeg180(brgNxt - brgAc)) > 85.0);
                if (dCurNm <= 0.85 or passedWp) {
                    approachRouteIdx += 1;
                    curWp  = approachRouteWps[approachRouteIdx];
                    dCurNm = ac.distance_to(curWp.coord) * M_TO_NM;
                }
            }
            targetBaseCoord = curWp.coord;
        }

        var curInTunnel = (nRoute > 0 and contains(approachRouteWps[approachRouteIdx], "inTunnel") and
                           approachRouteWps[approachRouteIdx].inTunnel) ? 1 : 0;
        var nxtInTunnel = (nRoute > 0 and (approachRouteIdx + 1) < nRoute and
                           contains(approachRouteWps[approachRouteIdx + 1], "inTunnel") and
                           approachRouteWps[approachRouteIdx + 1].inTunnel and dCurNm < 2.8) ? 1 : 0;
        var onFinalRouteLeg = (routeJob == nil) and
                              (nRoute <= 1 or approachRouteIdx >= (nRoute - 1) or
                               (approachRouteIdx == (nRoute - 2) and dCurNm < 2.6) or
                               curInTunnel or nxtInTunnel);
        var remTurnDeg = math.abs(normdeg180(targetRwyHdg - acTrk));
        var remTurnRad = remTurnDeg * D2R;
        var closingCls = (rightOffM * rightVelMps) < 0.0;
        var effTurnBnk = (isMountainApproach or nRoute > 2) ? math.clamp(prof.maxBank * 1.48, 35.0, 45.0) : math.min(prof.maxBank, 28.0);
        var nomBankR   = effTurnBnk * D2R;
        var nomTurnR   = (gsMps * gsMps) / (9.81 * math.max(math.sin(nomBankR) / math.cos(nomBankR), 0.30));
        var leadDistM  = nomTurnR * (1.0 - math.cos(remTurnRad)) + (0.50 * gsMps * math.sin(remTurnRad));

        if (onFinalRouteLeg and alongM > -0.4 * NM_TO_M and alongM < 1.8 * NM_TO_M and dCurNm < 3.4 and
            (now - lastRouteRebuildSec) > 25.0 and (math.abs(rightOffM) > 650.0 or remTurnDeg > 35.0)) {
            computeEntryWaypoints(ac);
            onFinalRouteLeg = 0;
        }

        var gsHereFt     = rwyElevFt + (math.max(0.0, alongM) * TAN_GS * M_TO_FT) + 13.1;
        var closeTooHigh = (alongM < 4.5 * NM_TO_M and (acAltFt - gsHereFt) > 1500.0 and !isMountainApproach);
        if (routeJob == nil and !closeTooHigh and relAltFt <= turnAltCeiling and wheelAgl > 350.0 and
            (onFinalRouteLeg or (alongM >= 3.5 * NM_TO_M and alongM <= 15.0 * NM_TO_M and math.abs(rightOffM) <= math.max(leadDistM + 650.0, 1200.0) and remTurnDeg <= 95.0))) {
            var maxAppCapTurn = onFinalRouteLeg ? 35.0 : 28.0;
            var maxAppCapOff  = onFinalRouteLeg ? 950.0 : 800.0;
            if (remTurnDeg <= maxAppCapTurn and math.abs(rightOffM) < maxAppCapOff and
                alongM >= 2.1 * NM_TO_M and alongM <= 15.0 * NM_TO_M) {
                var rwyPathPk = sampleCorridorMaxFt(ac, targetRwyHdg, [0.5, 1.5, 2.8]);
                if (rwyPathPk + 450.0 <= acAltFt) {
                    avoidMode = "CLEAR";
                    avoidAngleDeg = 0.0;
                    xtrackInt = 0.0;
                    gaSinkSec = 0.0;
                    var vrA = prof.vApp / math.max(iasKt, prof.vApp);
                    pitchInt = math.clamp(curPitch - math.clamp(3.5 * vrA * vrA, 0.3, 3.5), -2.5, 6.5);
                    smoothTgtVs = vsFpm;
                    smoothTgtPitch = curPitch;
                    smoothTgtRoll = curRoll;
                    lastAppLogNm = 99.0;
                    logPhase("APPROACH", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
                }
            } elsif (alongM >= 2.8 * NM_TO_M and alongM <= 15.0 * NM_TO_M and
                     (closingCls or onFinalRouteLeg) and math.abs(rightOffM) <= math.max(leadDistM + 650.0, 1100.0) and
                     remTurnDeg > 10.0 and remTurnDeg < 115.0) {
                var rawTurnDelta = normdeg180(targetRwyHdg - acTrk);
                var candSign     = (rawTurnDelta >= 0.0) ? 1.0 : -1.0;
                var midTurnBrg   = normdeg360(acTrk + (candSign * math.min(math.abs(rawTurnDelta) * 0.5, 35.0)));
                var turnArcPeak  = math.max(
                    sampleCorridorMaxFt(ac, midTurnBrg, [0.5, 1.4, 2.5]),
                    sampleCorridorMaxFt(ac, targetRwyHdg, [0.8, 2.0, 3.2])
                );
                if (turnArcPeak + 500.0 <= acAltFt) {
                    turnInSign         = candSign;
                    turnInStartSide    = (rightOffM >= 0.0) ? 1.0 : -1.0;
                    turnInStartTime    = now;
                    turnTerrainFloorFt = turnArcPeak + 750.0;
                    avoidMode          = "CLEAR";
                    avoidAngleDeg      = 0.0;
                    xtrackInt          = 0.0;
                    gaSinkSec          = 0.0;
                    smoothTgtVs        = vsFpm;
                    smoothTgtPitch     = curPitch;
                    logPhase("TURNIN", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
                } else {
                    avoidMode       = "CLIMB";
                    avoidSide       = 0;
                    avoidAngleDeg   = 0.0;
                    terrainReqAltFt = math.max(terrainReqAltFt, turnArcPeak + 850.0);
                }
            }
        }
    } elsif (phase == "TURNIN") {
        var remSigned    = normdeg180(targetRwyHdg - acTrk);
        var remTurnDeg   = math.abs(remSigned);
        var crossedCtr   = (rightOffM * turnInStartSide) < -55.0;
        var passedHdg    = (remSigned * turnInSign) < -8.0;
        var turnTimedOut = (now - turnInStartTime) > 26.0;
        if (remTurnDeg <= 7.5 or math.abs(rightOffM) < 45.0 or crossedCtr or passedHdg or turnTimedOut or alongM < 3.0 * NM_TO_M) {
            xtrackInt = 0.0;
            gaSinkSec = 0.0;
            var vrT = prof.vApp / math.max(iasKt, prof.vApp);
            pitchInt = math.clamp(curPitch - math.clamp(3.5 * vrT * vrT, 0.3, 3.5), -2.5, 6.5);
            if (!prof.fbw) {
                var bt = getprop("/controls/flight/elevator-trim") or 0.0;
                if (bt > 0.05) setprop("/controls/flight/elevator-trim", 0.0);
            }
            smoothTgtVs = vsFpm;
            smoothTgtPitch = curPitch;
            smoothTgtRoll = curRoll;
            lastAppLogNm = 99.0;
            logPhase("APPROACH", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
        }
    } elsif (phase == "APPROACH") {
        var minFlareAlong = -math.max(400.0, targetRwyLenM * 0.72);
        var gsAltChk = rwyElevFt + (math.max(0.0, alongM) * TAN_GS * M_TO_FT) + 13.1;
        var gsHighFt = acAltFt - gsAltChk;
        var nomAppSink  = -(math.max(gsKt, 50.0) * 101.269 * TAN_GS);
        var maxSafeSink = math.min(-1150.0, nomAppSink - 520.0);
        var excessSink  = (distNM < 0.65 and wheelAgl < 230.0 and wheelAgl > 40.0 and vsFpm < maxSafeSink and
                           (vsFpm < smoothTgtVs - 260.0 or gsHighFt < -80.0 or vsFpm < maxSafeSink - 280.0));
        if (excessSink) {
            gaSinkSec += simDt;
        } else {
            gaSinkSec = math.max(0.0, gaSinkSec - (2.0 * simDt));
        }

        var gaReason    = nil;
        var gaHighGateM = isMountainApproach ? 1050.0 : 1800.0;
        var gaMaxHighFt = isMountainApproach ? 260.0  : 195.0;
        if (alongM < 1800.0 and alongM > -200.0 and wheelAgl > 40.0) {
            if (alongM < gaHighGateM and gsHighFt > gaMaxHighFt) {
                gaReason = "TOO HIGH";
            } elsif (gaSinkSec >= 0.75) {
                gaReason = "HIGH SINK RATE";
            } elsif (iasKt > effVapp + 36.0) {
                gaReason = "OVERSPEED";
            } elsif (math.abs(rightOffM) > 110.0 and distNM < 0.95) {
                gaReason = "OFF CENTERLINE";
            } elsif (math.abs(trkOffRwy) > 28.0 and distNM < 0.90) {
                gaReason = "UNALIGNED";
            }
        } elsif (alongM < -math.max(450.0, targetRwyLenM * 0.60) and wheelAgl > 75.0) {
            gaReason = "OVERSHOT RWY";
        }

        if (gaReason != nil) {
            gaSinkSec = 0.0;
            triggerGoAround(now, gaReason, distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
        } elsif (math.abs(rightOffM) < 95.0 and
            ((wheelAgl <= prof.flareAgl and alongM <= 750.0 and alongM > minFlareAlong) or
             (wheelAgl <= 28.0 and distNM < 1.3 and alongM > minFlareAlong))) {
            flareEntryPitch = math.clamp(curPitch, -3.5, 11.0);
            flareStartTime  = now;
            flareRetardOn   = 0;
            pitchInt        = 0.0;
            gaSinkSec       = 0.0;
            smoothTgtPitch  = curPitch;
            logPhase("FLARE", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
        }
    } elsif (phase == "FLARE") {
        if (alongM < -math.max(350.0, targetRwyLenM * 0.72) and wheelAgl > 10.0) {
            triggerGoAround(now, "END OF RWY", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
        }
    }


    var c = {
        ac: ac,
        now: now,
        simDt: simDt,
        dtScale: dtScale,
        acHdg: acHdg,
        acTrk: acTrk,
        curRoll: curRoll,
        curPitch: curPitch,
        acAltFt: acAltFt,
        rawAglFt: rawAglFt,
        wheelAgl: wheelAgl,
        iasKt: iasKt,
        gsKt: gsKt,
        vsFpm: vsFpm,
        aoaDeg: aoaDeg,
        onGnd: onGnd,
        rollRate: rollRate,
        pitchRate: pitchRate,
        iasDot: iasDot,
        backCourse: backCourse,
        distTdM: distTdM,
        distNM: distNM,
        radial: radial,
        locSigned: locSigned,
        alongM: alongM,
        rightOffM: rightOffM,
        gsMps: gsMps,
        trkOffRwy: trkOffRwy,
        rightVelMps: rightVelMps,
        rwyElevFt: rwyElevFt,
        relAltFt: relAltFt,
        effVapp: effVapp,
        turnGsAltFt: turnGsAltFt,
        turnAltCeiling: turnAltCeiling,
        targetRoll: 0.0, targetVsFpm: 0.0, targetSpd: prof.vInt, rudCmd: 0.0
    };

    if (phase == "ROLLOUT")    { setprop("/sim/autoflight/inner/active", 0); setprop("/sim/autoflight/inner/xml-roll-closed", 0); setprop("/sim/autoflight/inner/xml-pitch-closed", 0); runPhaseRollout(c);   return; }
    if (phase == "TOGA_START") { setprop("/sim/autoflight/inner/active", 0); setprop("/sim/autoflight/inner/xml-roll-closed", 0); setprop("/sim/autoflight/inner/xml-pitch-closed", 0); runPhaseTogaStart(c); return; }

    if (phase == "TOGA_ROLL" or phase == "TOGA_CLIMB" or phase == "TOGA_HOLD") {
        runPhaseTogaAir(c);
    } elsif (phase == "CRUISE" or phase == "HOLD" or phase == "GOAROUND") {
        runPhaseCruiseHold(c);
    } else {
        runPhaseApproach(c);
    }

    runInnerLoops(c);
};

# --- Baslatma ---

var init = func {
    if (initialized) return;
    initialized = 1;

    props.globals.initNode(ACTIVE_PROP, 0, "BOOL");
    props.globals.initNode(PHASE_PROP, "IDLE", "STRING");
    props.globals.initNode("/sim/autoflight/inner/active", 0, "BOOL");
    props.globals.initNode("/sim/autoflight/inner/xml-enabled", 1, "BOOL");
    props.globals.initNode("/sim/autoflight/inner/xml-roll-closed", 0, "BOOL");
    props.globals.initNode("/sim/autoflight/inner/xml-pitch-closed", 0, "BOOL");
    props.globals.initNode("/sim/autoflight/inner/target-roll-deg", 0.0, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/target-roll-smooth", 0.0, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/roll-slew-degps", 10.0, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/roll-kp", 0.02, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/roll-kd", 0.006, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/target-pitch-deg", 0.0, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/target-pitch-smooth", 0.0, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/pitch-slew-degps", 5.0, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/pitch-kp", 0.03, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/pitch-kd", 0.012, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/elev-bias", 0.0, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/elev-min", -0.85, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/elev-max", 0.85, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/aileron-cmd", 0.0, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/elevator-cmd", 0.0, "DOUBLE");
    props.globals.initNode("/sim/autoflight/inner/rudder-cmd", 0.0, "DOUBLE");
    var vnNode = props.globals.getNode(VNAV_PROP);
    if (vnNode == nil or vnNode.getValue() == nil) {
        vnNode = props.globals.initNode(VNAV_PROP, 0, "BOOL");
    }
    vnNode.setAttribute("userarchive", 1);
    prof = buildUniversalProfile();
    sysidLoad();

    createBanner();
    setlistener("/sim/startup/xsize", func { positionBanner(); }, 0, 0);
    setlistener("/sim/autoflight/enabled", func(n) {
        if (n.getValue()) return;
        stop();
        setprop("/sim/autoflight/inner/active", 0);
        setprop("/sim/autoflight/inner/xml-roll-closed", 0);
        setprop("/sim/autoflight/inner/xml-pitch-closed", 0);
    }, 0, 0);
    setlistener("/sim/signals/reinit", func(n) {
        if (n.getValue()) {
            sysidSave(0);
            stop();
            lastTerrainScan = 0.0;
            lastRouteRebuildSec = 0.0;
            prof = buildUniversalProfile();
            sysidLoad();
        }
    }, 0, 0);

    ctrlTimer = maketimer(DT, controlStep);
    ctrlTimer.simulatedTime = 1;
    ctrlTimer.start();

    print(sprintf("autoland: loaded v30 (3-Layer + Universal-TO/GA + Sliced 30NM-192N-Valley/Outer-Tunnel + Nil-Tile-Guard + VNAV) | profile=%s | xml=%d fdm=%s | vCrz=%.0f vInt=%.0f vApp=%.0f gear=%.1fft | vnav=%d",
                  prof.name, xmlInfo.parsed, xmlInfo.fdm, prof.vCruise, prof.vInt, prof.vApp, prof.gearHgtFt, isVnavEnabled()));
};

setlistener("/sim/signals/fdm-initialized", func(n) {
    if (n.getValue()) init();
}, 1, 0);
