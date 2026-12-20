# ==============================================================================
# autoland/80_inner_loops.nas - Roll/Pitch/Rudder PID, Autotrim & Autothrottle
# ==============================================================================

var runInnerLoops = func(c) {
    var ac = c.ac;
    var now = c.now;
    var simDt = c.simDt;
    var dtScale = c.dtScale;
    var curRoll = c.curRoll;
    var curPitch = c.curPitch;
    var wheelAgl = c.wheelAgl;
    var iasKt = c.iasKt;
    var gsKt = c.gsKt;
    var vsFpm = c.vsFpm;
    var aoaDeg = c.aoaDeg;
    var onGnd = c.onGnd;
    var rollRate = c.rollRate;
    var pitchRate = c.pitchRate;
    var iasDot = c.iasDot;
    var distNM = c.distNM;
    var rightOffM = c.rightOffM;
    var relAltFt = c.relAltFt;
    var effVapp = c.effVapp;
    var turnAltCeiling = c.turnAltCeiling;
    var targetRoll = c.targetRoll;
    var targetVsFpm = c.targetVsFpm;
    var targetSpd = c.targetSpd;
    var rudCmd = c.rudCmd;
    # === IC KONTROL DONGULERI (Katman 2 Canli Adaptif PID + Stick Egri Telafisi) ===
    var spdScale  = math.clamp(150.0 / math.max(iasKt, 65.0), 0.22, 1.45);
    var baseAilDz = contains(prof, "ailDz") ? prof.ailDz : 0.0;
    var effAilDz  = math.max(baseAilDz, adaptAilDz);
    var ailSqrt   = contains(prof, "ailSqrt") ? prof.ailSqrt : 0;
    var elDzUp    = contains(prof, "elevDzUp") ? prof.elevDzUp : 0.0;
    var elDzDn    = contains(prof, "elevDzDn") ? prof.elevDzDn : 0.0;
    var elevSqrt  = contains(prof, "elevSqrt") ? prof.elevSqrt : 0;

    # 1) Roll -> Aileron (Black-Box SysID roll otoritesi normalizasyonu ile)
    var speedUp       = getprop("/sim/speed-up") or 1.0;
    var fastSim       = (speedUp > 1.5 or simDt > 0.10);
    var useXmlInner   = (getprop("/sim/autoflight/inner/xml-enabled") or 0) and (getprop("/sim/autoflight/enabled") or 0);
    var xmlRollClosed = useXmlInner and (effAilDz < 0.001) and !ailSqrt and (getprop("/orientation/roll-rate-degps") != nil);
    var xmlPitchClosed = useXmlInner and (elDzUp < 0.001) and (elDzDn < 0.001) and !elevSqrt and (getprop("/orientation/pitch-rate-degps") != nil);

    var sysRollS  = sysidGetRollScale();
    var rollErr   = targetRoll - curRoll;
    var rollKpEff = prof.rollKp * adaptRollGain * sysRollS * spdScale;
    var rollKdEff = prof.rollKd * math.sqrt(adaptRollGain * sysRollS) * spdScale;
    var ailCmd    = (rollErr * rollKpEff) - (rollRate * rollKdEff);
    ailCmd        = math.clamp(ailCmd, -0.65, 0.65);

    setprop("/sim/autoflight/inner/target-roll-deg", targetRoll);
    setprop("/sim/autoflight/inner/roll-slew-degps", fastSim ? 7.0 : 11.0);
    setprop("/sim/autoflight/inner/roll-kp", rollKpEff);
    setprop("/sim/autoflight/inner/roll-kd", rollKdEff);
    setprop("/sim/autoflight/inner/xml-roll-closed", xmlRollClosed ? 1 : 0);

    if (xmlRollClosed) {
        smoothAil = getprop("/controls/flight/aileron") or ailCmd;
    } else {
        # Smooth BEFORE deadzone/stick curve to avoid 100-145ms FLCS deadzone-smearing lag
        smoothAil  += (ailCmd - smoothAil) * (1.0 - math.exp(-simDt / 0.06));
        var ailOut  = applyStickCurve(smoothAil, effAilDz, effAilDz, ailSqrt);
        setprop("/sim/autoflight/inner/aileron-cmd", ailOut);
        setprop("/controls/flight/aileron", ailOut);
    }

    # 2) VS -> Target Pitch -> Elevator
    var vsErr       = targetVsFpm - vsFpm;
    var targetPitch = 0.0;
    if (phase == "FLARE") {
        # Balloon / ziplama onleyici: pist ustunde yukselme egiliminde pitchInt'i sonumle
        if (vsFpm > -70.0 and wheelAgl < 20.0) {
            pitchInt *= math.max(0.50, 1.0 - (2.5 * simDt));
        } else {
            pitchInt = math.clamp(pitchInt + (vsErr * 0.00040 * simDt), -2.5, 3.0);
        }
        var flareNoseBoost = (vsFpm < -120.0) ? math.clamp((prof.flareAgl - wheelAgl) * 0.045, 0.0, 2.2) : 0.0;
        var rawFlarePitch  = flareEntryPitch + sysid.flareBias + flareNoseBoost + (vsErr * 0.0075) + pitchInt;
        if (vsFpm > -60.0 and wheelAgl < 15.0) {
            rawFlarePitch = math.min(rawFlarePitch, flareEntryPitch + 1.2);
        }
        var flareAoaLim    = math.min(prof.maxPitchUp + 1.0, math.max(8.5, prof.targetAoA + 2.0));
        if (aoaDeg > flareAoaLim) rawFlarePitch -= (aoaDeg - flareAoaLim) * 1.4;
        var minFlarePitch  = math.min(2.0, flareEntryPitch - 1.5);
        rawFlarePitch      = math.clamp(rawFlarePitch, minFlarePitch, prof.maxPitchUp);
        smoothTgtPitch    += math.clamp(rawFlarePitch - smoothTgtPitch, -5.0 * simDt, 5.0 * simDt);
        targetPitch        = smoothTgtPitch;
    } elsif (phase == "TOGA_ROLL") {
        var vRotP = math.max(48.0, prof.vApp * 0.88);
        if (iasKt < (vRotP - 6.0)) {
            pitchInt       = 0.0;
            smoothTgtPitch = curPitch;
            targetPitch    = curPitch;
        } else {
            var rotFracP    = math.clamp((iasKt - (vRotP - 6.0)) / 12.0, 0.0, 1.0);
            var rotGoalP    = math.clamp(prof.targetAoA + 1.5, 8.5, 14.5);
            var togaPitchCap = math.clamp(4.5 * sysidGetPitchScale(), 2.5, 7.5);
            pitchInt        = math.clamp(pitchInt + ((rotGoalP - curPitch) * 0.85 * simDt), -0.5, togaPitchCap);
            var rawRotP     = (rotGoalP * rotFracP) + pitchInt;
            rawRotP         = math.clamp(rawRotP, -1.0, math.max(prof.maxPitchUp + 2.0, 17.5));
            smoothTgtPitch += math.clamp(rawRotP - smoothTgtPitch, -3.5 * simDt, 3.5 * simDt);
            targetPitch     = smoothTgtPitch;
        }
    } else {
        var vRatio        = prof.vApp / math.max(iasKt, prof.vApp);
        var basePitch     = math.clamp(3.5 * vRatio * vRatio, 0.3, 3.5);
        var isTogaAir     = (phase == "TOGA_CLIMB" or phase == "TOGA_HOLD");
        var pitchBoost    = (isMountainApproach or (!isTogaAir and math.abs(vsErr) > 700.0)) ? 1.28 : 1.0;
        var isAppPhase    = (phase == "APPROACH");
        var vsToPitchGain = (isTogaAir ? 0.0044 : (isAppPhase ? 0.0070 : 0.0055)) * pitchBoost * math.clamp(150.0 / math.max(gsKt, 75.0), 0.25, 1.35);
        var vsIntGain     = (isTogaAir ? 0.00028 : (isAppPhase ? 0.00075 : 0.00035)) * pitchBoost * math.clamp(150.0 / math.max(gsKt, 75.0), 0.30, 1.25);
        pitchInt          = math.clamp(pitchInt + (vsErr * vsIntGain * simDt), isAppPhase ? -12.0 : -8.5, 14.5);
        var effMaxPitchDn = ((isMountainApproach or targetVsFpm < -1650.0) and wheelAgl > 320.0)
            ? math.min(prof.maxPitchDn - 5.5, -13.0)
            : ((phase == "APPROACH" and vsErr < -150.0 and wheelAgl > 220.0)
                ? math.min(prof.maxPitchDn, -8.5)
                : prof.maxPitchDn);
        var effMaxPitchUp = (isMountainApproach and targetVsFpm > 1800.0)
            ? math.min(prof.maxPitchUp + 3.0, 22.0)
            : prof.maxPitchUp;
        var pitchRateDamp = (xmlPitchClosed and fastSim) ? 0.0 : (isTogaAir ? (pitchRate * 0.42) : (pitchRate * 0.20));
        var bankPitchFf   = (!onGnd and !prof.fbw and phase != "FLARE" and phase != "TOGA_ROLL")
            ? math.clamp((1.0 / math.max(math.cos(curRoll * D2R), 0.70) - 1.0) * 6.0, 0.0, 2.5)
            : 0.0;
        var rawPitch      = math.clamp(basePitch + bankPitchFf + (vsErr * vsToPitchGain) + pitchInt - pitchRateDamp, effMaxPitchDn, effMaxPitchUp);
        if (phase == "TOGA_CLIMB") {
            # Evrensel enerji / hiz-kaybi korumasi (delta kanat + dusuk TWR ucaklarda stall/cokme onleyici)
            var vSafeClimb = math.max(prof.vApp * 1.06, 58.0);
            var spdDef     = math.max(0.0, vSafeClimb - iasKt);
            var decayPen   = (iasDot < -1.0 and iasKt < prof.vInt) ? math.clamp((-iasDot - 1.0) * 1.8, 0.0, 6.5) : 0.0;
            var energyPen  = (spdDef * 0.35) + decayPen;
            if (energyPen > 0.2) {
                var eFloor = (wheelAgl < 150.0) ? math.max(5.5, prof.targetAoA - 0.5) : 3.5;
                rawPitch = math.max(eFloor, rawPitch - energyPen);
                if (pitchInt > 2.5) pitchInt = math.max(2.5, pitchInt - (energyPen * 0.45 * simDt));
            }
            if (wheelAgl < 250.0 and energyPen < 1.5) {
                # Yumusak alt pitch rampasi (0 ft -> 7.5°, 250 ft -> 3.0°): 250 ft'te ani kopma/yunuslama yok
                var minClimbP = 7.5 - ((wheelAgl / 250.0) * 4.5);
                rawPitch = math.max(rawPitch, minClimbP);
            }
        }
        var maxPStep    = ((isMountainApproach or (!isTogaAir and math.abs(vsErr) > 650.0)) ? 5.8 : 3.2) * simDt;
        smoothTgtPitch += math.clamp(rawPitch - smoothTgtPitch, -maxPStep, maxPStep);
        targetPitch     = smoothTgtPitch;
    }

    var pitchErr = targetPitch - curPitch;
    updateAdaptiveLearning(rollErr, rollRate, pitchErr, pitchRate, curRoll, iasKt, simDt);

    var vRotInner     = math.max(48.0, prof.vApp * 0.88);
    var rotBoostBlend = 0.0;
    if (phase == "TOGA_ROLL" and iasKt >= (vRotInner - 5.0)) {
        rotBoostBlend = 1.0;
    } elsif (phase == "TOGA_CLIMB" and wheelAgl < 90.0) {
        # Liftoff sonrasi kazanc ani dusmesin: 0..90 ft arasi yumusak gecis (F-14 burun dususu onleyici)
        rotBoostBlend = math.clamp(1.0 - (wheelAgl / 90.0), 0.0, 1.0);
    }
    var rotMult     = contains(prof, "rotPitchKpBoost") ? prof.rotPitchKpBoost : 2.0;
    var rotElevKp   = math.max(prof.pitchKp * rotMult, 0.058);
    var baseElevKp  = (phase == "FLARE") ? (prof.pitchKp * 1.25)
                    : (prof.pitchKp + ((rotElevKp - prof.pitchKp) * rotBoostBlend));
    var sysPitchS   = sysidGetPitchScale();
    var dampScale   = contains(prof, "pitchDampScale") ? prof.pitchDampScale : 1.0;
    var elevGain    = baseElevKp * adaptPitchGain * sysPitchS;
    var elevDamp    = (prof.pitchKd * 1.25 * dampScale) * math.sqrt(adaptPitchGain * sysPitchS);
    var effSpdScale = (rotBoostBlend > 0.25) ? math.max(spdScale, 1.0) : spdScale;
    var elevCmd     = -(pitchErr * elevGain - pitchRate * elevDamp) * effSpdScale;
    var elevBias = 0.0;
    if (phase == "TOGA_ROLL" and pitchRate > 3.0) {
        # Evrensel rotate pitch-rate limitleyicisi (kuyruk surtmesi / ani burun kalkisi onleyici)
        elevBias = math.clamp((pitchRate - 3.0) * 0.14, 0.0, 0.55);
        elevCmd += elevBias;
    }
    var minElevUp       = (phase == "TOGA_ROLL" and iasKt >= vRotInner and curPitch < 5.0) ? -1.00 : -0.85;
    var maxElevDn       = (phase == "FLARE" or wheelAgl < 80.0 or onGnd) ? 0.55 : 0.85;
    var effMaxElevDn    = maxElevDn;
    if (phase == "TOGA_CLIMB" and wheelAgl < 180.0 and curPitch < 7.8) {
        var nhFloor = contains(prof, "noseHeavy") ? (prof.noseHeavy * 0.12) : 0.0;
        effMaxElevDn = math.min(effMaxElevDn, -(0.06 + nhFloor));
        elevCmd = math.min(elevCmd, effMaxElevDn);
    }
    elevCmd             = math.clamp(elevCmd, minElevUp, effMaxElevDn);

    setprop("/sim/autoflight/inner/target-pitch-deg", targetPitch);
    setprop("/sim/autoflight/inner/pitch-slew-degps", (phase == "FLARE") ? 6.0 : (fastSim ? 3.5 : 5.5));
    setprop("/sim/autoflight/inner/pitch-kp", elevGain * effSpdScale);
    setprop("/sim/autoflight/inner/pitch-kd", elevDamp * effSpdScale);
    setprop("/sim/autoflight/inner/elev-bias", elevBias);
    setprop("/sim/autoflight/inner/elev-min", minElevUp);
    setprop("/sim/autoflight/inner/elev-max", effMaxElevDn);
    setprop("/sim/autoflight/inner/xml-pitch-closed", xmlPitchClosed ? 1 : 0);

    if (xmlPitchClosed) {
        smoothElev = getprop("/controls/flight/elevator") or elevCmd;
    } else {
        # Smooth BEFORE deadzone/stick curve to avoid 100-145ms FLCS deadzone-smearing lag
        smoothElev         += (elevCmd - smoothElev) * (1.0 - math.exp(-simDt / 0.07));
        var elevOut         = applyStickCurve(smoothElev, elDzDn, elDzUp, elevSqrt);
        setprop("/sim/autoflight/inner/elevator-cmd", elevOut);
        setprop("/controls/flight/elevator", elevOut);
    }

    var trimDtScale = math.min(dtScale, 2.5);
    if (!prof.fbw and phase == "TOGA_ROLL" and iasKt >= vRotInner and smoothElev < -0.70 and curPitch < 5.0) {
        var curTrmR = getprop("/controls/flight/elevator-trim") or 0.0;
        setprop("/controls/flight/elevator-trim", math.clamp(curTrmR - (0.008 * trimDtScale), -0.35, 0.20));
    }
    if (!prof.fbw and phase != "FLARE" and phase != "TOGA_ROLL" and !onGnd) {
        var elevHeavy = (math.abs(smoothElev) > 0.32 and (smoothElev * pitchErr) < 0.0);
        if (elevHeavy or (math.abs(smoothElev) > 0.06 and math.abs(pitchRate) < 2.2)) {
            var curTrm  = getprop("/controls/flight/elevator-trim") or 0.0;
            var trmRate = elevHeavy ? 0.0065
                        : ((phase == "TOGA_CLIMB" and wheelAgl < 400.0) ? 0.0032 : 0.0018);
            setprop("/controls/flight/elevator-trim", math.clamp(curTrm + (smoothElev * trmRate * trimDtScale), -0.85, 0.85));
        }
    }

    # 3) Rudder
    if (useXmlInner) {
        smoothRud = rudCmd;
        setprop("/sim/autoflight/inner/rudder-cmd", rudCmd);
    } else {
        smoothRud += (rudCmd - smoothRud) * (1.0 - math.exp(-simDt / 0.10));
        setprop("/controls/flight/rudder", smoothRud);
    }
    setprop("/sim/autoflight/inner/active", useXmlInner ? 1 : 0);

    # 4) Evrensel Canli MIL/Afterburner Kalibrasyonlu Ototrottle & Hiz Freni
    var tPosLive = getLiveThrottlePos();
    var abPropOn = getAfterburnerPropActive();
    var tPosAbOn = (tPosLive != nil and tPosLive > 1.015) ? 1 : 0;
    var curThrIn = getprop("/controls/engines/engine[0]/throttle");
    if (curThrIn == nil) curThrIn = smoothThr;

    var gearOut            = isGearExtended();
    var allowAB            = 0;
    var isTogaGroundOrInit = (phase == "TOGA_START" or (phase == "TOGA_CLIMB" and wheelAgl < 220.0));
    if (phase == "TOGA_ROLL" or
        (phase == "TOGA_CLIMB" and wheelAgl < 220.0 and (iasKt < (prof.vApp + 20.0) or vsFpm < 800.0)) or
        (!isTogaGroundOrInit and wheelAgl < 650.0 and vsFpm < 450.0 and phase != "APPROACH" and phase != "FLARE") or
        (!isTogaGroundOrInit and phase != "FLARE" and (iasKt < effVapp - 10.0 or aoaDeg > prof.targetAoA + 3.5)) or
        (phase == "APPROACH" and ((distNM > 1.25 and wheelAgl < 115.0) or (math.abs(rightOffM) > 120.0 and wheelAgl < 220.0))) or
        (phase == "GOAROUND" and !gearOut and (iasKt < prof.vInt - 10.0 or vsFpm < 600.0))) {
        allowAB = 1;
    }

    if (tPosAbOn) tPosIsTwoScale = 1;
    if (!allowAB) {
        if (tPosAbOn) {
            abLagSec = 0.0;
            var abExcess = math.clamp(tPosLive - 1.0, 0.08, 1.0);
            if (!milThrLearned) {
                adaptMilThr   = math.clamp(math.max(smoothThr, curThrIn) - 0.04, 0.56, 0.92);
                milThrLearned = 1;
            }
            adaptMilThr = math.clamp(adaptMilThr - (0.28 * (0.45 + abExcess) * simDt), 0.53, 0.94);
        } elsif (abPropOn and !tPosIsTwoScale) {
            abLagSec = 0.0;
            if (!milThrLearned) {
                adaptMilThr   = math.clamp(math.max(smoothThr, curThrIn) - 0.03, 0.56, 0.93);
                milThrLearned = 1;
            }
            adaptMilThr = math.clamp(adaptMilThr - (0.24 * simDt), 0.53, 0.94);
        } elsif (abPropOn and tPosIsTwoScale) {
            abLagSec += simDt;
            if (abLagSec > 0.45) {
                adaptMilThr = math.clamp(adaptMilThr - (0.14 * simDt), 0.53, 0.94);
            }
        } else {
            abLagSec = 0.0;
            if (milThrLearned and !milThrLogged) {
                milThrLogged = 1;
                print(sprintf("autoland: live engine MIL threshold learned (dryMax=%.2f)", adaptMilThr));
            }
            var machChk = getprop("/velocities/mach") or 0.0;
            if (tPosIsTwoScale and tPosLive != nil and tPosLive < 0.95 and machChk < 0.95 and
                smoothThr >= adaptMilThr - 0.015 and adaptMilThr < 0.92) {
                adaptMilThr = math.clamp(adaptMilThr + (0.03 * simDt), 0.53, 0.92);
            }
        }
    }

    if (phase == "FLARE" and
        (targetRwyLenM < 1200.0 or
         wheelAgl <= prof.retardAgl or
         (wheelAgl <= 35.0 and vsFpm > -180.0) or
         vsFpm > -60.0 or
         (now - flareStartTime) > 3.5)) {
        flareRetardOn = 1;
    }
    if (phase == "FLARE" and flareRetardOn and iasKt >= effVapp - 18.0) {
        setAfterburnerSwitches(0);
        smoothThr    += (0.0 - smoothThr) * (1.0 - math.exp(-simDt / 0.18));
        setAllThrottle(smoothThr);
        smoothSpdBrk += (0.0 - smoothSpdBrk) * (1.0 - math.exp(-simDt / 0.16));
        setSpeedbrake(smoothSpdBrk);
    } else {
        var spdErr   = targetSpd - iasKt;
        var machNowT = getprop("/velocities/mach") or 0.0;
        var maxThr   = allowAB ? 0.96 : adaptMilThr;
        if (allowAB and ((phase == "TOGA_ROLL" and ((iasKt >= vRotInner and iasDot < 0.5) or (prof.targetAoA >= 12.0 and iasKt >= vRotInner * 0.70))) or
                         (phase == "TOGA_CLIMB" and ((iasDot < -0.8 and iasKt < prof.vInt) or (prof.targetAoA >= 12.0 and wheelAgl < 300.0))))) {
            maxThr = 1.0;
        }
        setAfterburnerSwitches(allowAB ? 1 : 0);

        var sysThrS     = sysidGetThrGainScale(smoothThr);
        var thrKp       = (contains(prof, "thrKp") ? prof.thrKp : 0.014) * sysThrS;
        thrInt          = math.clamp(thrInt + (spdErr * (0.0040 * sysThrS) * simDt), -0.35, math.max(0.15, maxThr - 0.35));
        var vsFf        = math.clamp(targetVsFpm / 7500.0, -0.14, 0.24);
        var lowAglBoost = ((phase == "BASE" or phase == "CRUISE" or phase == "TURNIN") and targetVsFpm > 200.0)
            ? (math.clamp((850.0 - wheelAgl) / 450.0, 0.0, 1.0) * 0.28)
            : 0.0;
        var thrCmd = 0.42 + vsFf + lowAglBoost + (spdErr * thrKp) - (iasDot * 0.025) + thrInt;

        if (phase != "FLARE" and phase != "TOGA_ROLL" and phase != "TOGA_START") {
            var stallUrg = math.max((effVapp - 8.0 - iasKt) * 0.045,
                                    (aoaDeg - (prof.targetAoA + 2.5)) * 0.14);
            if (stallUrg > 0.0) {
                thrCmd = math.max(thrCmd, math.clamp(0.45 + stallUrg, 0.45, maxThr));
            }
        }
        if (phase == "TOGA_ROLL") {
            thrCmd = math.max(thrCmd, maxThr);
        } elsif (phase == "GOAROUND") {
            if (!gearOut or spdErr > -15.0) {
                thrCmd = math.max(thrCmd, allowAB ? 0.94 : adaptMilThr);
            }
        } elsif ((phase == "CRUISE" and wheelAgl < 650.0 and vsFpm < 450.0) or
                 (phase == "APPROACH" and ((distNM > 1.25 and wheelAgl < 115.0) or (math.abs(rightOffM) > 120.0 and wheelAgl < 220.0)))) {
            thrCmd = math.max(thrCmd, maxThr);
        }

        var minThr   = (machNowT > 0.84) ? 0.0 : math.clamp(0.06 + (spdErr + 14.0) * 0.006, 0.0, 0.06);
        thrCmd       = math.clamp(thrCmd, minThr, maxThr);
        var thrAlpha = (!allowAB and tPosAbOn) ? 0.35 : (1.0 - math.exp(-simDt / 0.30));
        smoothThr   += (thrCmd - smoothThr) * thrAlpha;
        setAllThrottle(smoothThr);

        var sbTgt         = 0.0;
        var noAirSp       = contains(prof, "noAirSpoiler") ? prof.noAirSpoiler : 0;
        var thrDemandsPower = (smoothThr > 0.48 or thrCmd > 0.52 or spdErr > -2.0);
        var highBaseDesc  = (phase == "BASE" and relAltFt > turnAltCeiling + 350.0 and avoidMode == "CLEAR" and spdErr < -8.0);
        var steepDiveDesc = ((phase == "BASE" or phase == "APPROACH") and targetVsFpm < -1650.0 and wheelAgl > 300.0 and avoidMode == "CLEAR" and spdErr < -8.0);
        var crzOverspd    = (phase == "CRUISE" and (spdErr < -24.0 or machNowT > 0.85));
        var sbSpdThresh   = (phase == "APPROACH" and wheelAgl > 220.0) ? -8.0 : (sbLatchOn ? -9.0 : -18.0);
        if (thrDemandsPower and !crzOverspd) {
            sbLatchOn = 0;
            sbTgt = 0.0;
            smoothSpdBrk = 0.0;
        } elsif (!noAirSp and phase != "FLARE" and phase != "GOAROUND" and
            phase != "TOGA_START" and phase != "TOGA_ROLL" and phase != "TOGA_CLIMB" and
            !(phase == "BASE" and (wheelAgl < 900.0 or avoidMode == "CLIMB")) and
            (!(phase == "CRUISE" and avoidMode == "CLIMB") or crzOverspd) and
            (spdErr < sbSpdThresh or highBaseDesc or steepDiveDesc or crzOverspd)) {
            sbTgt = (highBaseDesc or steepDiveDesc) ? 1.0 : math.clamp((math.max(-spdErr, (machNowT - 0.82) * 450.0) - 10.0) / 24.0, 0.0, 1.0);
        }
        smoothSpdBrk += (sbTgt - smoothSpdBrk) * (1.0 - math.exp(-simDt / 0.16));
        setSpeedbrake(smoothSpdBrk);
    }
};
