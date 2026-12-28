# ==============================================================================
# autoland/70_phase_approach.nas - BASE, TURNIN, APPROACH, FLARE & ROLLOUT
# ==============================================================================

var runPhaseRollout = func(c) {
    var ac = c.ac;
    var now = c.now;
    var acHdg = c.acHdg;
    var curPitch = c.curPitch;
    var gsKt = c.gsKt;
    var rightOffM = c.rightOffM;
    var gsMps = c.gsMps;
        setSpeedbrake(1.0);
        setAfterburnerSwitches(0);
        setprop("/controls/flight/aileron", 0.0);

        var passedM   = (targetThrCoord != nil) ? ac.distance_to(targetThrCoord) : 300.0;
        var remRwyM   = math.max(50.0, targetRwyLenM - passedM);
        var reqDecel  = (gsMps * gsMps) / (2.0 * math.max(remRwyM - 150.0, 80.0));
        var needFullB = (targetRwyLenM < 1200.0 or remRwyM < 1200.0 or reqDecel >= 1.75 or gsKt <= prof.aeroBrakeKt + 10.0);

        if (prof.hasRev and gsKt > (needFullB ? 22.0 : 45.0)) {
            setReverser(1);
            setAllThrottle(isReverserDeployed() ? (needFullB ? 0.95 : 0.65) : 0.0);
        } else {
            setReverser(0);
            setAllThrottle(0.0);
        }

        var dtRoll = now - touchdownTime;
        if (!sysid.tdWasOnGnd and c.onGnd) {
            sysidRecordTouchdown(c.vsFpm);
        }
        sysid.tdWasOnGnd = c.onGnd;
        if (contains(prof, "hasChute") and prof.hasChute) {
            var maxChKt = contains(prof, "chuteMaxKt") ? prof.chuteMaxKt : 170.0;
            if (dtRoll > 0.35 and gsKt <= maxChKt and gsKt > 25.0) {
                setDragChute(1);
            } elsif (gsKt <= 25.0) {
                setDragChute(0);
            }
        }

        # ROLLOUT: Asla burun-yukari elevator verme (ziplamayi engeller)
        if (!c.onGnd and c.wheelAgl > 2.5) {
            # Iniste hafif zipladiysa burnu piste cakma: kanatlari duzle, notr elevatorla yumusak otur
            var lvlAil = math.clamp(-c.curRoll * 0.035, -0.25, 0.25);
            setprop("/controls/flight/aileron", lvlAil);
            setprop("/controls/flight/elevator", 0.0);
            setBrakes(0.0);
        } else {
            var isLightGaRoll = (prof.vApp < 80.0);
            var holdElev = isLightGaRoll ? ((curPitch > 3.5) ? 0.0 : -0.06) : ((curPitch > 3.5) ? 0.05 : 0.14);
            setprop("/controls/flight/elevator", holdElev);
        }

        var isLightGaBrk = (prof.vApp < 80.0);
        var brkDelay = needFullB ? 0.05 : (isLightGaBrk ? 0.50 : 0.35);
        if (c.onGnd and dtRoll > brkDelay and gsKt > 3.0) {
            var brk = needFullB ? 1.00 : (isLightGaBrk
                ? math.clamp((dtRoll - 0.50) * 0.30 + 0.20, 0.20, 0.70)
                : math.clamp((dtRoll - 0.35) * 0.55 + 0.52, 0.52, 1.00));
            if (!needFullB and gsKt > prof.aeroBrakeKt + 15.0) {
                brk = math.min(brk, 0.65);
            }
            setBrakes(brk);
        } else {
            setBrakes(0.0);
        }

        var hdgErr     = normdeg180(targetRwyHdg - acHdg);
        var lowSpdRoll = (gsKt < 65.0);
        var centerCorr = math.clamp(-rightOffM * (lowSpdRoll ? 0.75 : 0.55), -14.0, 14.0);
        var steerErr   = hdgErr + centerCorr;
        if (math.abs(rightOffM) < 1.8 and math.abs(hdgErr) < 1.0) {
            steerErr = 0.0;
        }
        if (lowSpdRoll and c.onGnd and gsKt > 4.0) {
            rolloutRudInt = math.clamp(rolloutRudInt - (rightOffM * 0.008 * c.simDt), -0.18, 0.18);
        }
        var rudGain = lowSpdRoll ? 0.055 : 0.020;
        var rudCmd  = math.clamp((steerErr * rudGain) + (lowSpdRoll ? rolloutRudInt : 0.0), -0.60, 0.60);
        smoothRud += (rudCmd - smoothRud) * 0.22;
        setprop("/controls/flight/rudder", smoothRud);

        updateBanner(sprintf("AUTOLAND [ROLLOUT]  %s RWY %s  |  %.0fkt | XTRK %+.0fm",
                             targetAptId, targetRwyId, gsKt, rightOffM), 1);

        if (gsKt <= 3.0 and dtRoll > 1.5) {
            setprop("/controls/gear/brake-parking", 1);
            sysidFinishLanding();
            print(sprintf("autoland: COMPLETE %s RWY %s | final xtrk=%+.1fm", targetAptId, targetRwyId, rightOffM));
            stop(sprintf("AUTOLAND COMPLETE! (%s RWY %s - Stopped)", targetAptId, targetRwyId));
        }
        return;
};

var runPhaseApproach = func(c) {
    var ac = c.ac;
    var now = c.now;
    var simDt = c.simDt;
    var dtScale = c.dtScale;
    var acHdg = c.acHdg;
    var acTrk = c.acTrk;
    var curRoll = c.curRoll;
    var acAltFt = c.acAltFt;
    var wheelAgl = c.wheelAgl;
    var iasKt = c.iasKt;
    var gsKt = c.gsKt;
    var vsFpm = c.vsFpm;
    var distNM = c.distNM;
    var alongM = c.alongM;
    var rightOffM = c.rightOffM;
    var gsMps = c.gsMps;
    var trkOffRwy = c.trkOffRwy;
    var rightVelMps = c.rightVelMps;
    var rwyElevFt = c.rwyElevFt;
    var relAltFt = c.relAltFt;
    var effVapp = c.effVapp;
    var targetRoll = c.targetRoll;
    var targetVsFpm = c.targetVsFpm;
    var targetSpd = c.targetSpd;
    var rudCmd = c.rudCmd;
    if (phase == "BASE") {
        if (!prof.autoFlaps and wheelAgl >= 350.0 and iasKt >= (prof.vApp + 10.0)) {
            if (flapStage > 0 or (getprop("/controls/flight/flaps") or 0.0) > 0.005 or (getprop("/surface-positions/flap-pos-norm") or 0.0) > 0.015) {
                retractFlapsUniversal(now);
                flapStage = 0;
            }
        }
        var nRtB       = size(approachRouteWps);
        var curWpB     = (nRtB > 0) ? approachRouteWps[math.clamp(approachRouteIdx, 0, nRtB - 1)] : nil;
        var tgtCoordB  = (curWpB != nil) ? curWpB.coord : ((targetBaseCoord != nil) ? targetBaseCoord : targetTdCoord);
        if (tgtCoordB == nil) return;
        var distWpNM   = ac.distance_to(tgtCoordB) * M_TO_NM;
        var brgBase    = ac.course_to(tgtCoordB);
        var baseRefAlt = (curWpB != nil) ? curWpB.altFt : (rwyElevFt + 2450.0);
        if ((now - lastTerrainScan) >= TERRAIN_SCAN_DT) {
            var scanDtB = math.clamp(now - lastTerrainScan, TERRAIN_SCAN_DT, 2.5);
            lastTerrainScan = now;
            scanTerrainAhead(ac, brgBase, acTrk, acAltFt, gsKt, distWpNM, baseRefAlt, 1, scanDtB);
        }

        var desBaseBrg = normdeg360(brgBase + avoidAngleDeg);
        var trkErr     = normdeg180(desBaseBrg - acTrk);
        var dynMaxBank = (isMountainApproach or nRtB > 2 or math.abs(trkErr) > 25.0)
            ? math.clamp(prof.maxBank * 1.50, 35.0, 46.0)
            : prof.maxBank;
        if (prof.vApp < 80.0) dynMaxBank = math.min(dynMaxBank, math.min(prof.maxBank + 4.0, 28.0));
        if (wheelAgl < 420.0 and vsFpm < 0.0) dynMaxBank = 18.0;
        var rollGainB  = (dynMaxBank > prof.maxBank) ? 1.35 : 1.05;
        if ((getprop("/sim/speed-up") or 1.0) > 1.5) {
            dynMaxBank = math.min(dynMaxBank, math.min(prof.maxBank, 24.0));
            rollGainB  = math.min(rollGainB, 0.90);
        }
        targetRoll     = math.clamp(trkErr * rollGainB, -dynMaxBank, dynMaxBank);

        var tgtAltFt = math.max(baseRefAlt, terrainReqAltFt);
        var altErr   = tgtAltFt - acAltFt;
        var isFastB  = (prof.vCruise > 260.0);
        var vsGainB  = isMountainApproach ? 1.75 : 1.25;
        var maxSinkB = (avoidMode == "CLEAR")
            ? (isMountainApproach ? (isFastB ? -3800.0 : -2100.0) : -2400.0)
            : -1500.0;
        var maxClmbB = isMountainApproach ? (isFastB ? 3800.0 : 1900.0) : 2300.0;
        var rawVsB   = math.clamp(altErr * vsGainB, maxSinkB, maxClmbB);
        if (wheelAgl < 850.0) {
            rawVsB = math.max(rawVsB, math.clamp((950.0 - wheelAgl) * 2.5, 450.0, maxClmbB));
        }
        var vsSlewB  = (isMountainApproach or math.abs(altErr) > 600.0) ? (620.0 * simDt) : (280.0 * simDt);
        smoothTgtVs += math.clamp(rawVsB - smoothTgtVs, -vsSlewB, vsSlewB);
        targetVsFpm  = smoothTgtVs;

        var onFinalTwo = (nRtB > 0 and approachRouteIdx >= nRtB - 2 and distNM <= 9.5);
        if (math.abs(trkErr) > 22.0 or onFinalTwo or distNM <= 8.5) {
            targetSpd = (math.abs(trkErr) > 35.0) ? math.max(prof.vApp + 18.0, prof.vInt * 0.94) : prof.vInt;
        } else {
            var vBaseBrisk = math.min(prof.vCruise * 0.78, prof.vInt + 150.0);
            var distMix    = math.clamp((distNM - 8.5) / 8.0, 0.25, 1.0);
            var turnDamp   = math.clamp(1.0 - (math.abs(trkErr) / 26.0), 0.35, 1.0);
            targetSpd      = prof.vInt + (distMix * turnDamp * (vBaseBrisk - prof.vInt));
        }

        var wpStepStr = (routeJob != nil) ? "COMPUTING ROUTE" : ((nRtB > 0) ? sprintf("VALLEY %d/%d %.0fft", approachRouteIdx + 1, nRtB, tgtAltFt) : sprintf("%.0fkt", targetSpd));
        var bAmb = 0;
        if (avoidMode == "RIGHT") { wpStepStr = sprintf("RIGHT +%d°", int(avoidAngleDeg)); bAmb = 1; }
        elsif (avoidMode == "LEFT") { wpStepStr = sprintf("LEFT %d°", int(avoidAngleDeg)); bAmb = 1; }
        elsif (avoidMode == "CLIMB") { wpStepStr = sprintf("TERRAIN -> %.0fft", tgtAltFt); bAmb = 1; }
        updateBanner(sprintf("AUTOLAND [BASE] %s RWY %s | %.1fNM | %s",
                             targetAptId, targetRwyId, distNM, wpStepStr), bAmb);

    } elsif (phase == "TURNIN") {
        var remDeg      = math.abs(normdeg180(targetRwyHdg - acTrk));
        var remRad      = remDeg * D2R;
        var oneMinusCos = math.max(1.0 - math.cos(remRad), 0.015);
        var reqR        = math.max(math.abs(rightOffM) / oneMinusCos, 240.0);
        var reqBankDeg  = math.atan2(gsMps * gsMps, 9.81 * reqR) * R2D;
        var maxTurnBank = isMountainApproach ? math.clamp(prof.maxBank * 1.50, 36.0, 46.0) : math.min(prof.maxBank + 6.0, 36.0);
        if (prof.vApp < 80.0) maxTurnBank = math.min(maxTurnBank, 28.0);
        if ((getprop("/sim/speed-up") or 1.0) > 1.5) maxTurnBank = math.min(maxTurnBank, math.min(prof.maxBank, 24.0));
        var smoothCap   = math.clamp(remDeg * 1.50, 3.0, maxTurnBank);
        targetRoll      = turnInSign * math.clamp(reqBankDeg, 3.0, smoothCap);

        if ((now - lastTerrainScan) >= TERRAIN_SCAN_DT) {
            lastTerrainScan = now;
            var midBrgT = normdeg360(acTrk + (turnInSign * math.min(remDeg * 0.5, 35.0)));
            var pkTurn  = math.max(
                sampleCorridorMaxFt(ac, acTrk, [0.3, 1.0, 2.0, 3.0]),
                sampleCorridorMaxFt(ac, midBrgT, [0.4, 1.2, 2.4])
            );
            turnTerrainFloorFt = pkTurn + 800.0;
        }

        var gsTurnAlt = math.max(rwyElevFt + 1000.0, rwyElevFt + (math.max(0.0, alongM) * TAN_GS * M_TO_FT) + 13.1);
        gsTurnAlt       = math.max(gsTurnAlt, turnTerrainFloorFt);
        var altErrT     = gsTurnAlt - acAltFt;
        var maxSinkT    = isMountainApproach ? -2400.0 : -1400.0;
        var maxClmbT    = isMountainApproach ? 3200.0  : 2200.0;
        var rawVsT      = math.clamp(altErrT * (isMountainApproach ? 1.65 : 1.25), maxSinkT, maxClmbT);
        if (wheelAgl < 750.0 or (turnTerrainFloorFt - 450.0) > acAltFt) {
            rawVsT     = math.max(rawVsT, isMountainApproach ? 2800.0 : 2000.0);
            targetRoll = math.clamp(targetRoll, -12.0, 12.0);
        }
        var vsSlewT     = isMountainApproach ? (520.0 * simDt) : (280.0 * simDt);
        smoothTgtVs    += math.clamp(rawVsT - smoothTgtVs, -vsSlewT, vsSlewT);
        targetVsFpm     = smoothTgtVs;
        targetSpd       = prof.vInt;

        updateBanner(sprintf("AUTOLAND [FINAL TURN] %s RWY %s | %.1fNM | %.0f°",
                             targetAptId, targetRwyId, distNM, remDeg), (turnTerrainFloorFt - 450.0 > acAltFt) ? 1 : 0);

    } elsif (phase == "APPROACH") {
        # 1) L1 Kritik Sonumlu Yaklasma Gudumu (S-salinimini engeller, donus yaricapina uyumlu)
        var tanMaxB  = math.sin(prof.maxBank * D2R) / math.cos(prof.maxBank * D2R);
        var turnR    = (gsMps * gsMps) / (9.81 * math.max(tanMaxB, 0.30));
        var baseLook = math.clamp(gsMps * 7.5, 420.0, 950.0);
        var lookL    = math.max(baseLook, turnR * 0.90);
        if (distNM < 2.0) {
            var minFinalLook = math.max(gsMps * 7.0, 520.0);
            lookL = math.min(lookL, math.clamp(math.max(minFinalLook, distNM * 500.0), 520.0, 950.0));
        }

        var bankLim = (wheelAgl < 180.0) ? 9.0 : ((wheelAgl < 500.0) ? 16.0 : prof.maxBank);

        # Yumusak anti-windup (sifir gecisinde sicrama yapmadan sonumler; hizli jetlerde S-salinimini onler)
        var isFastJetXtrk = (prof.vApp >= 100.0);
        var xWinM   = isFastJetXtrk ? 40.0 : 55.0;
        var xWinDeg = isFastJetXtrk ? 6.0 : 8.0;
        var xGain   = isFastJetXtrk ? 0.0015 : 0.0035;
        var xLim    = isFastJetXtrk ? 1.8 : 3.5;
        if (prevRightOffM != nil and (rightOffM * prevRightOffM) < 0.0) {
            xtrackInt *= 0.45;
        } elsif (math.abs(rightOffM) < xWinM and math.abs(trkOffRwy) < xWinDeg and math.abs(lastTargetRoll) < (bankLim * 0.85)) {
            xtrackInt = math.clamp(xtrackInt - (rightOffM * xGain * simDt), -xLim, xLim);
        } else {
            xtrackInt *= math.max(0.75, 1.0 - (0.06 * dtScale));
        }
        prevRightOffM = rightOffM;

        # Tek temiz hiz sonumlemesi (hizli jetlerde ve kisa/dar pistlerde S-salinimini onler)
        var velLead  = isFastJetXtrk ? 3.4 : 2.6;
        var effOff   = rightOffM + (rightVelMps * velLead);
        var ppAngle  = (math.atan2(-effOff, lookL) * R2D) + xtrackInt;
        var maxInt   = (distNM < 2.0) ? 16.0 : ((math.abs(rightOffM) > 1200.0 and alongM > 4500.0) ? 55.0 : 30.0);
        var intAngle = math.clamp(ppAngle, -maxInt, maxInt);
        var desTrack = normdeg360(targetRwyHdg + intAngle);
        var trkErr   = normdeg180(desTrack - acTrk);

        if (math.abs(rightOffM) > 1200.0 and math.abs(trkOffRwy) > 95.0) {
            var wantSign = (rightOffM > 0.0) ? 1.0 : -1.0;
            if ((trkErr * wantSign) < 0.0) trkErr = wantSign * 90.0;
        }

        var rollGain   = (distNM < 2.0) ? 1.10 : 1.00;
        var rawTgtRoll = math.clamp(trkErr * rollGain, -bankLim, bankLim);
        var maxRStep   = ((distNM < 2.0) ? 9.0 : 12.0) * simDt;
        smoothTgtRoll += math.clamp(rawTgtRoll - smoothTgtRoll, -maxRStep, maxRStep);
        targetRoll     = smoothTgtRoll;
        lastTargetRoll = targetRoll;

        # 2) Kritik Sonumlu 3° Tunel Suzulus Kilidi + Daglik Bolgede Taktik Dalis
        var gsAltFt = rwyElevFt + (math.max(0.0, alongM) * TAN_GS * M_TO_FT) + 13.1;
        if (distNM > 1.8 and math.abs(rightOffM) < 1500.0 and (now - lastTerrainScan) >= TERRAIN_SCAN_DT) {
            lastTerrainScan = now;
            var aLook = math.min(3.0, distNM - 0.8);
            var aMax  = sampleCorridorMaxFt(ac, targetRwyHdg, [0.4, aLook * 0.5, aLook]);
            appRidgeFloorFt = (aMax + 250.0 > gsAltFt) ? (aMax + 350.0) : -999.0;
        } elsif (distNM <= 1.8 or math.abs(rightOffM) >= 1500.0) {
            appRidgeFloorFt = -999.0;
        }
        var effGsAlt = (appRidgeFloorFt > gsAltFt) ? appRidgeFloorFt : gsAltFt;
        var altErr   = effGsAlt - acAltFt;
        var nomSink  = -(math.max(gsKt, 50.0) * 101.269 * TAN_GS);
        var gsGain   = math.clamp(2.7 - (distNM * 0.14), 1.9, 2.7);
        if (altErr > 0.0) gsGain += 0.55;

        var maxAppSink = math.min(-1550.0, nomSink * 1.85);
        var maxAppClmb = isMountainApproach ? 1800.0 : 550.0;
        if ((isMountainApproach or altErr < -350.0) and altErr < -180.0 and wheelAgl > 240.0 and appRidgeFloorFt < gsAltFt) {
            gsGain = math.max(gsGain, 3.5);
            var isFastApp  = (prof.vCruise > 260.0);
            var deepDiveVs = isFastApp ? -3850.0 : -2200.0;
            var aglTaper   = math.clamp((wheelAgl - 240.0) / 410.0, 0.0, 1.0);
            maxAppSink     = -1450.0 + (aglTaper * (deepDiveVs - (-1450.0)));
        }
        var rawTgtVs = math.clamp(nomSink + (altErr * gsGain), maxAppSink, maxAppClmb);
        var appTerrainEmerg = ((distNM > 1.25 and wheelAgl < 115.0) or (math.abs(rightOffM) > 120.0 and wheelAgl < 220.0));
        if (appTerrainEmerg) {
            rawTgtVs   = math.max(rawTgtVs, isMountainApproach ? 2400.0 : 1400.0);
            targetRoll = math.clamp(targetRoll, -15.0, 15.0);
        }
        var maxVsStep = (isMountainApproach or math.abs(altErr) > 300.0) ? (650.0 * simDt) : (220.0 * simDt);
        smoothTgtVs  += math.clamp(rawTgtVs - smoothTgtVs, -maxVsStep, maxVsStep);
        targetVsFpm   = smoothTgtVs;

        if ((lastAppLogNm > 4.0 and distNM <= 4.0) or
            (lastAppLogNm > 2.0 and distNM <= 2.0) or
            (lastAppLogNm > 1.0 and distNM <= 1.0) or
            (lastAppLogNm > 0.5 and distNM <= 0.5)) {
            print(sprintf("autoland: [APPROACH %.1fNM] xtrk=%+.1fm roll=%+.1f/%+.1f° gsErr=%+.0fft wAGL=%.0fft VS=%+.0f/%+.0ffpm IAS=%.0fkt (vApp=%.0f P=%.2fx R=%.2fx)",
                          distNM, rightOffM, curRoll, targetRoll, -altErr, wheelAgl, vsFpm, targetVsFpm, iasKt, liveVapp, adaptPitchGain, adaptRollGain));
        }
        lastAppLogNm = distNM;

        # 3) Mesafeye gore yaklasma hizina dusus
        var spdFrac = math.clamp((distNM - 2.8) / 5.2, 0.0, 1.0);
        targetSpd   = effVapp + (spdFrac * (prof.vInt - effVapp));

        # 4) Otomatik Flap & Inis Takimi
        if (!prof.autoFlaps) {
            var vFlap1 = math.max(prof.vInt + 25.0, effVapp * 1.65);
            if (distNM <= 7.5 and iasKt <= vFlap1 and flapStage < 1) {
                setprop("/controls/flight/flaps", 0.5);
                flapStage = 1;
            }
            if ((distNM <= 4.5 or relAltFt <= 1500.0) and iasKt <= effVapp + 22.0 and flapStage < 2) {
                setprop("/controls/flight/flaps", 1.0);
                flapStage = 2;
            }
        }
        var vGearSafe = math.max(prof.vInt + 25.0, effVapp * 1.70);
        if ((distNM <= 5.5 or relAltFt <= 1700.0) and
            (iasKt <= vGearSafe or distNM <= 2.2 or relAltFt <= 800.0) and !gearCmdSent) {
            commandGearDown(now);
        }
        verifyAndFallbackGearDown(now);

        updateBanner(sprintf("AUTOLAND [APPROACH] %s %s | %.1fNM | %+.0fm | GS %+.0fft",
                             targetAptId, targetRwyId, distNM, rightOffM, -altErr), 0);

    } elsif (phase == "FLARE") {
        if (wheelAgl > 8.0) {
            var fEffOff  = rightOffM + (rightVelMps * 2.5);
            var fAng     = math.clamp((math.atan2(-fEffOff, 380.0) * R2D) + xtrackInt, -8.0, 8.0);
            var fTrkErr  = normdeg180(normdeg360(targetRwyHdg + fAng) - acTrk);
            var fBankLim = (wheelAgl > 18.0) ? 5.0 : 3.5;
            targetRoll   = math.clamp(fTrkErr * 1.05, -fBankLim, fBankLim);
        } else {
            targetRoll = 0.0;
        }

        var fBase = contains(prof, "flareVsBase") ? prof.flareVsBase : -75.0;
        var fMin  = contains(prof, "flareVsMin")  ? prof.flareVsMin  : -650.0;
        targetVsFpm = (targetRwyLenM < 1200.0)
                      ? math.clamp(-(wheelAgl * 10.5 + (math.abs(fBase) + 60.0)), fMin - 50.0, -140.0)
                      : math.clamp(-(wheelAgl * 8.5 + math.abs(fBase)), fMin, -85.0);
        targetSpd   = effVapp - 6.0;

        var crabErr      = normdeg180(targetRwyHdg - acHdg);
        var flCenterBias = (wheelAgl <= 22.0) ? math.clamp(-rightOffM * 0.28, -5.0, 5.0) : 0.0;
        rudCmd           = math.clamp((crabErr + flCenterBias) * 0.040, -0.55, 0.55);

        if (!gearCmdSent) {
            commandGearDown(now);
        }
        verifyAndFallbackGearDown(now);

        updateBanner(sprintf("AUTOLAND [FLARE] %s %s | %.0fft | VS %+.0f",
                             targetAptId, targetRwyId, wheelAgl, vsFpm), 1);
    }
    c.targetRoll = targetRoll; c.targetVsFpm = targetVsFpm;
    c.targetSpd  = targetSpd;  c.rudCmd      = rudCmd;
};
