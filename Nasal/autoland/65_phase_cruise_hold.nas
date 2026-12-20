# ==============================================================================
# autoland/65_phase_cruise_hold.nas - CRUISE (VNAV), HOLD & GOAROUND Handlers
# ==============================================================================

var runPhaseCruiseHold = func(c) {
    var ac = c.ac;
    var now = c.now;
    var simDt = c.simDt;
    var dtScale = c.dtScale;
    var acTrk = c.acTrk;
    var acAltFt = c.acAltFt;
    var wheelAgl = c.wheelAgl;
    var iasKt = c.iasKt;
    var gsKt = c.gsKt;
    var distNM = c.distNM;
    var rwyElevFt = c.rwyElevFt;
    var relAltFt = c.relAltFt;
    var targetRoll = c.targetRoll;
    var targetVsFpm = c.targetVsFpm;
    var targetSpd = c.targetSpd;
    if (phase == "CRUISE") {
        if (!prof.autoFlaps and wheelAgl >= 350.0 and iasKt >= (prof.vApp + 10.0)) {
            if (flapStage > 0 or (getprop("/controls/flight/flaps") or 0.0) > 0.005 or (getprop("/surface-positions/flap-pos-norm") or 0.0) > 0.015) {
                retractFlapsUniversal(now);
                flapStage = 0;
            }
        }
        var vnavOn    = isVnavEnabled();
        var hasRwy    = (!cruiseOnly and size(targetRwyId) > 0 and targetBaseCoord != nil);
        var navCoord  = (hasRwy and (vnavStage == "DESCENT" or distNM <= 30.0)) ? targetBaseCoord : targetAptCoord;
        var directBrg = ac.course_to(navCoord);
        var scanDist  = ac.distance_to(navCoord) * M_TO_NM;

        var refAltForScan  = nil;
        var vnavDesiredAlt = nil;
        var vnavTodRemNM   = 0.0;
        var vnavGateDistNM = 0.0;
        var vnavGateAltFt  = rwyElevFt + (hasRwy ? 2650.0 : 2800.0);

        if (vnavOn) {
            if (vnavStage == "OFF") {
                planVnavCruise(ac, distNM, acAltFt);
            }
            vnavGateDistNM = hasRwy ? (ac.distance_to(targetBaseCoord) * M_TO_NM) : math.max(0.0, distNM - 12.0);
            var nmPerKft   = (prof.vCruise > 250.0) ? 3.45 : 3.15;
            var altToLose  = math.max(0.0, math.max(vnavCruiseAltFt, acAltFt) - vnavGateAltFt);
            var todDistNM  = (altToLose / 1000.0) * nmPerKft + ((prof.vCruise > 250.0) ? 3.5 : 1.5);
            vnavTodRemNM   = math.max(0.0, vnavGateDistNM - todDistNM);

            if (cruiseOnly and !vnavTodPrompted and altToLose >= 1200.0 and vnavGateDistNM <= (todDistNM + 6.0)) {
                vnavTodPrompted = 1;
                krokiPrompted   = 1;
                if (contains(globals, "tactical_radar")) {
                    tactical_radar.openKrokiForAutoland();
                }
                gui.popupTip(sprintf("DESCENT APPROACHING (%s %.0f NM) — Select runway! (Will descend to airport if unselected)",
                                     targetAptId, distNM), 4.5);
            }

            var pathAltNow = vnavGateAltFt + (math.max(0.0, vnavGateDistNM - 1.5) / nmPerKft) * 1000.0;
            if (vnavStage != "DESCENT" and acAltFt > (vnavGateAltFt + 600.0) and
                ((vnavGateDistNM <= todDistNM and acAltFt >= (pathAltNow - 350.0)) or
                 (distNM <= 18.0 and acAltFt >= (vnavGateAltFt + 900.0)))) {
                vnavStage = "DESCENT";
                if (!vnavTodLogged) {
                    vnavTodLogged = 1;
                    print(sprintf("autoland: [VNAV TOD] %s %s | dist=%.1fNM gateDist=%.1fNM alt=%.0fft -> gate=%.0fft",
                                  targetAptId, (hasRwy ? ("RWY " ~ targetRwyId) : "CRUISE"),
                                  distNM, vnavGateDistNM, acAltFt, vnavGateAltFt));
                }
            } elsif (vnavStage == "CLIMB" and acAltFt >= (vnavCruiseAltFt - 350.0)) {
                vnavStage = "LEVEL";
            }

            if (vnavStage == "DESCENT") {
                vnavDesiredAlt = math.clamp(pathAltNow, vnavGateAltFt, math.max(vnavCruiseAltFt, acAltFt + 400.0));
                refAltForScan  = vnavDesiredAlt;
            } else {
                vnavDesiredAlt = vnavCruiseAltFt;
                refAltForScan  = vnavCruiseAltFt;
            }
        }

        if ((now - lastTerrainScan) >= TERRAIN_SCAN_DT) {
            var scanDtC = math.clamp(now - lastTerrainScan, TERRAIN_SCAN_DT, 2.5);
            lastTerrainScan = now;
            scanTerrainAhead(ac, directBrg, acTrk, acAltFt, gsKt, scanDist, refAltForScan, 0, scanDtC);
            if (vnavOn and vnavStage != "DESCENT" and avoidMode == "CLIMB" and terrainReqAltFt > vnavCruiseAltFt) {
                vnavCruiseAltFt = math.ceil(terrainReqAltFt / 500.0) * 500.0;
                baseCruiseAltFt = vnavCruiseAltFt;
                vnavDesiredAlt  = vnavCruiseAltFt;
            }
        }

        var tgtAltNow = (vnavOn and vnavDesiredAlt != nil) ? math.max(vnavDesiredAlt, terrainReqAltFt) : terrainReqAltFt;
        cruiseTgtAltFt += (tgtAltNow - cruiseTgtAltFt) * (1.0 - math.exp(-simDt / 0.45));
        var desBrg = normdeg360(directBrg + avoidAngleDeg);
        var trkErr = normdeg180(desBrg - acTrk);
        var crzMaxB = ((getprop("/sim/speed-up") or 1.0) > 1.5) ? math.min(prof.maxBank, 22.0) : math.min(prof.maxBank, 28.0);
        var crzGain = ((getprop("/sim/speed-up") or 1.0) > 1.5) ? 0.85 : 1.05;
        targetRoll = math.clamp(trkErr * crzGain, -crzMaxB, crzMaxB);

        var altErr   = cruiseTgtAltFt - acAltFt;
        var maxSinkC = (vnavOn and vnavStage == "DESCENT")
            ? ((prof.vCruise > 250.0) ? -2200.0 : -1100.0)
            : -1800.0;
        var maxClmbC = (prof.vCruise > 250.0) ? 2400.0 : 1200.0;
        var rawVs    = math.clamp(altErr * 1.25, maxSinkC, maxClmbC);
        if (wheelAgl < 650.0) {
            rawVs = math.max(rawVs, 2200.0);
            targetRoll = math.clamp(targetRoll, -12.0, 12.0);
        }
        smoothTgtVs += math.clamp(rawVs - smoothTgtVs, -320.0 * simDt, 320.0 * simDt);
        targetVsFpm  = smoothTgtVs;

        var machNow = getprop("/velocities/mach") or 0.0;
        var crzCap  = prof.vCruise;
        if (machNow > 0.78 and iasKt > 140.0) {
            crzCap = math.min(crzCap, iasKt * (0.82 / machNow));
        }
        var vBaseBrisk = math.min(crzCap * 0.82, prof.vInt + 85.0);
        if (vnavOn and vnavStage == "DESCENT" and vnavGateDistNM < 14.0) {
            var decMix = math.clamp((vnavGateDistNM - 2.0) / 12.0, 0.0, 1.0);
            targetSpd  = (prof.vInt + 15.0) + (decMix * (vBaseBrisk - (prof.vInt + 15.0)));
        } else {
            targetSpd = (distNM < 16.5) ? vBaseBrisk : crzCap;
        }

        var avoidTag = sprintf("CAL %.0f%%", learnSamples);
        var isAmb = 0;
        if (avoidMode == "RIGHT") {
            avoidTag = sprintf("AVOID RIGHT +%d°", int(avoidAngleDeg));
            isAmb = 1;
        } elsif (avoidMode == "LEFT") {
            avoidTag = sprintf("AVOID LEFT %d°", int(avoidAngleDeg));
            isAmb = 1;
        } elsif (avoidMode == "CLIMB") {
            avoidTag = sprintf("TERRAIN -> %.0fft", terrainReqAltFt);
            isAmb = 1;
        } elsif (vnavOn) {
            if (vnavStage == "CLIMB") {
                avoidTag = sprintf("CLIMB FL%03d", int(vnavCruiseAltFt / 100.0));
            } elsif (vnavStage == "DESCENT") {
                avoidTag = hasRwy
                    ? sprintf("DESCENT -> %.0fft", vnavGateAltFt)
                    : sprintf("DESCENT -> %.0fft [SELECT RWY]", vnavGateAltFt);
                isAmb = hasRwy ? 0 : 1;
            } else {
                avoidTag = sprintf("FL%03d | TOD %.0fNM", int(vnavCruiseAltFt / 100.0), vnavTodRemNM);
            }
        }
        var crzPrefix = cruiseOnly ? "AUTO-CRUISE" : ("AUTOLAND [CRUISE " ~ targetRwyId ~ "]");
        updateBanner(sprintf("%s %s | %.1fNM | %.0fkt | %s",
                             crzPrefix, targetAptId, distNM, targetSpd, avoidTag), isAmb);

    } elsif (phase == "HOLD") {
        var brgApt      = ac.course_to(targetAptCoord);
        var orbOff      = math.clamp((distNM - 7.5) * 14.0, -45.0, 45.0);
        var desOrb      = normdeg360(brgApt + 90.0 - orbOff);
        var baseHoldAlt = rwyElevFt + 2800.0;
        if ((now - lastTerrainScan) >= TERRAIN_SCAN_DT) {
            var scanDtH = math.clamp(now - lastTerrainScan, TERRAIN_SCAN_DT, 2.5);
            lastTerrainScan = now;
            scanTerrainAhead(ac, desOrb, acTrk, acAltFt, gsKt, 6.0, baseHoldAlt, 1, scanDtH);
        }
        var trkErr = normdeg180(desOrb - acTrk);
        targetRoll = math.clamp(trkErr * 1.0, -22.0, 22.0);

        var holdAltFt = math.max(baseHoldAlt, terrainReqAltFt);
        var altErr    = holdAltFt - acAltFt;
        var rawVs     = math.clamp(altErr * 1.15, -1400.0, 1800.0);
        if (wheelAgl < 900.0) rawVs = math.max(rawVs, 1600.0);
        smoothTgtVs += math.clamp(rawVs - smoothTgtVs, -240.0 * simDt, 240.0 * simDt);
        targetVsFpm  = smoothTgtVs;
        targetSpd    = prof.vInt;

        updateBanner(sprintf("OVER TARGET [HOLDING] %s | %.1fNM | SELECT RWY [Alt+L]",
                             targetAptId, distNM), 1);

    } elsif (phase == "GOAROUND") {
        var gaRefAlt = rwyElevFt + 2700.0;
        if ((now - lastTerrainScan) >= TERRAIN_SCAN_DT) {
            var scanDtG = math.clamp(now - lastTerrainScan, TERRAIN_SCAN_DT, 2.5);
            lastTerrainScan = now;
            scanTerrainAhead(ac, targetRwyHdg, acTrk, acAltFt, gsKt, 6.0, gaRefAlt, 1, scanDtG);
        }
        var desGaBrg = normdeg360(targetRwyHdg + avoidAngleDeg);
        var trkErr   = normdeg180(desGaBrg - acTrk);
        targetRoll   = math.clamp(trkErr * 1.0, -18.0, 18.0);

        var gaTgtAlt = math.max(gaRefAlt, terrainReqAltFt);
        var rawVsGa  = math.clamp((gaTgtAlt - acAltFt) * 1.35, 1000.0, 2400.0);
        smoothTgtVs += math.clamp(rawVsGa - smoothTgtVs, -360.0 * simDt, 360.0 * simDt);
        targetVsFpm  = smoothTgtVs;
        var gaBaseSpd = math.min(prof.vCruise * 0.65, prof.vInt + 25.0);
        targetSpd     = isGearExtended() ? math.min(gaBaseSpd, getGearSafeSpeedKt()) : gaBaseSpd;

        updateBanner(sprintf("AUTOLAND [GO-AROUND: %s] %s %s | %.0fft",
                             goAroundReason, targetAptId, targetRwyId, relAltFt), 1);

    }
    c.targetRoll = targetRoll; c.targetVsFpm = targetVsFpm;
    c.targetSpd  = targetSpd;
};
