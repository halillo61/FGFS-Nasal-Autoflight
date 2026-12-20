# ==============================================================================
# KATMAN 2: UCUS ICI CANLI ADAPTIF SISTEM TANIMLAMA (25 Hz)
# ==============================================================================

var updateAdaptiveLearning = func(rollErr, rollRate, pitchErr, pitchRate, curRoll, iasKt, stepDt) {
    if (phase == "FLARE" or phase == "ROLLOUT" or phase == "IDLE" or phase == "TOGA_START" or phase == "TOGA_ROLL") return;
    if ((getprop("/sim/speed-up") or 1.0) > 1.5 or stepDt > 0.12) return;

    var isVer = (contains(prof, "verified") and prof.verified);
    var pMin  = isVer ? 0.85 : 0.65;
    var pMax  = isVer ? 1.25 : 1.45;
    var rMin  = isVer ? 0.85 : 0.65;
    var rMax  = isVer ? 1.25 : 1.35;
    var dzMax = isVer ? 0.015 : 0.055;

    var fineStep    = (stepDt <= 0.12);
    var safeLearnUp = fineStep and (learnSamples < 98.0) and (iasKt > prof.vApp + 18.0) and !(phase == "APPROACH" and learnSamples >= 45.0);
    var turbMag     = math.max(getprop("/environment/turbulence/magnitude-norm") or 0.0,
                               getprop("/environment/turbulence/raw-magnitude-norm") or 0.0);
    var windSpdKt   = getprop("/environment/wind-speed-kt") or 0.0;
    var vertWindFps = math.abs(getprop("/environment/wind-from-down-fps") or 0.0);
    var inTurb      = (turbMag > 0.15 or windSpdKt > 12.0 or vertWindFps > 2.5);

    if (safeLearnUp and phase != "APPROACH" and
        math.abs(rollErr) > 2.2 and math.abs(rollRate) < 0.45 and
        math.abs(smoothAil) > 0.015 and math.abs(smoothAil) < 0.11) {
        stuckRollSec += stepDt;
        if (stuckRollSec > 0.55) {
            adaptAilDz = math.clamp(adaptAilDz + (0.010 * stepDt), 0.0, dzMax);
        }
    } else {
        stuckRollSec = math.max(0.0, stuckRollSec - (2.0 * stepDt));
    }

    var rSgn = (rollRate > 1.2) ? 1 : ((rollRate < -1.2) ? -1 : 0);
    if (rSgn != 0 and lastRollRateSgn != 0 and rSgn != lastRollRateSgn) {
        rollFlipCount += 1.0;
    }
    if (rSgn != 0) lastRollRateSgn = rSgn;
    rollFlipCount = math.max(0.0, rollFlipCount - (0.65 * stepDt));

    if (rollFlipCount > 3.0 and !inTurb) {
        adaptRollGain = math.clamp(adaptRollGain - (0.30 * stepDt), rMin, rMax);
    } elsif (safeLearnUp and math.abs(rollErr) > 3.5 and math.abs(rollErr) < 25.0) {
        var dirOk = (rollErr * rollRate) > 0.0;
        if (!dirOk or math.abs(rollRate) < math.abs(rollErr) * 0.30) {
            adaptRollGain = math.clamp(adaptRollGain + (0.08 * stepDt), rMin, rMax);
        }
    }

    var pSgn = (pitchRate > 0.9) ? 1 : ((pitchRate < -0.9) ? -1 : 0);
    if (pSgn != 0 and lastPitchRateSgn != 0 and pSgn != lastPitchRateSgn) {
        pitchFlipCount += 1.0;
    }
    if (pSgn != 0) lastPitchRateSgn = pSgn;
    pitchFlipCount = math.max(0.0, pitchFlipCount - (0.55 * stepDt));

    if (pitchFlipCount > 3.0 and !inTurb) {
        adaptPitchGain = math.clamp(adaptPitchGain - (0.35 * stepDt), pMin, pMax);
    } elsif (safeLearnUp and math.abs(pitchErr) > 1.4 and math.abs(pitchErr) < 12.0 and math.abs(curRoll) < 18.0) {
        var pDirOk = (pitchErr * pitchRate) > 0.0;
        if (!pDirOk or math.abs(pitchRate) < math.min(2.0, math.abs(pitchErr) * 0.22)) {
            adaptPitchGain = math.clamp(adaptPitchGain + (0.14 * stepDt), pMin, pMax);
        }
    }

    if (iasKt > 50.0) {
        learnSamples = math.min(100.0, learnSamples + (stepDt * 6.5));
    }
};

# ==============================================================================
# ENGELDEN KACINAN OTO-SEYIR ARAZI TARAYICISI (2 Hz geodinfo)
# ==============================================================================

var sampleCorridorMaxFt = func(ac, brgDeg, distsNM) {
    var maxFt = -500.0;
    foreach (var dNM; distsNM) {
        var pt = geo.Coord.new(ac);
        if (dNM > 0.01) pt.apply_course_distance(brgDeg, dNM * NM_TO_M);
        var g = geodinfo(pt.lat(), pt.lon());
        if (g != nil and g[0] != nil) {
            var ft = g[0] * M_TO_FT;
            if (ft > maxFt) maxFt = ft;
        }
    }
    return maxFt;
};

var scanTerrainAhead = func(ac, directBrg, acTrk, acAltFt, gsKt, distAptNM, refOverrideFt = nil, terminalMode = 0, scanDt = 0.50) {
    var maxLook = terminalMode
        ? math.clamp(distAptNM - 0.3, 1.5, 5.5)
        : math.min(20.0, math.max(3.5, distAptNM - 1.5));
    var dists = terminalMode
        ? [0.0, maxLook * 0.25, maxLook * 0.55, maxLook * 0.82, maxLook]
        : [0.0, maxLook * 0.08, maxLook * 0.18, maxLook * 0.34, maxLook * 0.54, maxLook * 0.76, maxLook];
    var nearCap   = terminalMode ? math.min(3.0, maxLook) : math.min(8.0, maxLook);
    var nearDists = terminalMode
        ? [0.0, nearCap * 0.45, nearCap]
        : [0.0, 1.2, 2.8, 5.0, nearCap];

    var nearTrackMaxFt = sampleCorridorMaxFt(ac, acTrk, nearDists);
    var centerMaxFt    = sampleCorridorMaxFt(ac, directBrg, dists);
    var refAltFt       = (refOverrideFt != nil) ? refOverrideFt : baseCruiseAltFt;
    var clearMargin    = terminalMode ? 550.0 : 1050.0;
    var ridgeClearance = terminalMode ? 850.0 : 1700.0;
    var clearHoldSec   = terminalMode ? 2.0 : 5.0;

    if (centerMaxFt + clearMargin <= refAltFt and nearTrackMaxFt + clearMargin <= refAltFt) {
        terrainClearSec += scanDt;
        avoidLockSec = math.max(0.0, avoidLockSec - scanDt);
        if (terrainClearSec >= clearHoldSec and avoidLockSec <= 0.0) {
            avoidMode       = "CLEAR";
            avoidSide       = 0;
            avoidAngleDeg   = 0.0;
            terrainReqAltFt = refAltFt;
        }
        return;
    }

    terrainClearSec = 0.0;
    avoidLockSec    = math.max(0.0, avoidLockSec - scanDt);

    if (terminalMode) {
        var peakT = math.max(centerMaxFt, nearTrackMaxFt);
        terrainReqAltFt = math.max(refAltFt, peakT + ridgeClearance);
        if (nearTrackMaxFt > acAltFt - 220.0 and avoidMode != "CLIMB") {
            var lT = sampleCorridorMaxFt(ac, normdeg360(directBrg - 28.0), nearDists);
            var rT = sampleCorridorMaxFt(ac, normdeg360(directBrg + 28.0), nearDists);
            var rOpen = (rT + 700.0 <= acAltFt);
            var lOpen = (lT + 700.0 <= acAltFt);
            if (avoidSide == 1) {
                if (rOpen) {
                    avoidMode     = "RIGHT";
                    avoidAngleDeg = 26.0;
                    return;
                }
            } elsif (avoidSide == -1) {
                if (lOpen) {
                    avoidMode     = "LEFT";
                    avoidAngleDeg = -26.0;
                    return;
                }
            } elsif (rOpen and (!lOpen or rT < lT - 250.0)) {
                avoidSide     = 1;
                avoidMode     = "RIGHT";
                avoidAngleDeg = 26.0;
                avoidLockSec  = 4.5;
                return;
            } elsif (lOpen) {
                avoidSide     = -1;
                avoidMode     = "LEFT";
                avoidAngleDeg = -26.0;
                avoidLockSec  = 4.5;
                return;
            }
        }
        avoidMode       = "CLIMB";
        avoidSide       = 0;
        avoidAngleDeg   = 0.0;
        return;
    }

    var peakFt = math.max(centerMaxFt, nearTrackMaxFt);
    if (avoidMode == "CLIMB") {
        avoidSide       = 0;
        avoidAngleDeg   = 0.0;
        terrainReqAltFt = math.max(refAltFt, peakFt + ridgeClearance);
        return;
    }

    var leftNearFt  = sampleCorridorMaxFt(ac, normdeg360(directBrg - 18.0), dists);
    var rightNearFt = sampleCorridorMaxFt(ac, normdeg360(directBrg + 18.0), dists);
    var leftWideFt  = sampleCorridorMaxFt(ac, normdeg360(directBrg - 34.0), dists);
    var rightWideFt = sampleCorridorMaxFt(ac, normdeg360(directBrg + 34.0), dists);
    var leftFarFt   = sampleCorridorMaxFt(ac, normdeg360(directBrg - 48.0), dists);
    var rightFarFt  = sampleCorridorMaxFt(ac, normdeg360(directBrg + 48.0), dists);

    var sideClear = 1000.0;
    var leftOk18  = (leftNearFt + sideClear <= refAltFt);
    var rightOk18 = (rightNearFt + sideClear <= refAltFt);
    var leftOk34  = (leftWideFt + sideClear <= refAltFt);
    var rightOk34 = (rightWideFt + sideClear <= refAltFt);
    var leftWall  = (leftWideFt + sideClear > refAltFt) and (leftFarFt + sideClear > refAltFt);
    var rightWall = (rightWideFt + sideClear > refAltFt) and (rightFarFt + sideClear > refAltFt);

    if (!(leftWall and rightWall)) {
        var chooseRight = nil;
        if (avoidSide == 1) {
            if (rightOk18 or rightOk34) chooseRight = 1;
        } elsif (avoidSide == -1) {
            if (leftOk18 or leftOk34) chooseRight = 0;
        } elsif (leftOk18 or rightOk18 or leftOk34 or rightOk34) {
            if (rightOk18 and !leftOk18) {
                chooseRight = 1;
            } elsif (leftOk18 and !rightOk18) {
                chooseRight = 0;
            } else {
                chooseRight = (math.min(rightNearFt, rightWideFt) < math.min(leftNearFt, leftWideFt)) ? 1 : 0;
            }
        }

        if (chooseRight != nil) {
            var candAngle = chooseRight ? (rightOk18 ? 22.0 : 36.0) : (leftOk18 ? -22.0 : -36.0);
            var candMaxFt = sampleCorridorMaxFt(ac, normdeg360(directBrg + candAngle), dists);
            if (candMaxFt + sideClear <= refAltFt) {
                if (avoidSide == 0) avoidLockSec = 5.0;
                avoidSide       = chooseRight ? 1 : -1;
                avoidMode       = chooseRight ? "RIGHT" : "LEFT";
                avoidAngleDeg   = candAngle;
                terrainReqAltFt = math.max(refAltFt, nearTrackMaxFt + 1500.0);
                return;
            }
        }
    }

    avoidMode       = "CLIMB";
    avoidSide       = 0;
    avoidAngleDeg   = 0.0;
    avoidLockSec    = 4.0;
    terrainReqAltFt = math.max(refAltFt, peakFt + ridgeClearance);
};

# --- Ust Canli Autoland & Oto-Seyir Durum Bandi ---

var positionBanner = func {
    if (bannerWin == nil) return;
    var w = getprop("/sim/startup/xsize") or 1920;
    bannerWin.setPosition(int((w - 496) / 2.0), 64);
};

var createBanner = func {
    if (bannerWin != nil) return;
    var bw = 496;
    var bh = 30;
    var winType = contains(canvas.Window, "_CLASS") ? "overlay" : nil;
    bannerWin = canvas.Window.new([bw, bh], winType, "autoland-status-banner", 0, 0);
    bannerWin.set("capture-events", 0);
    positionBanner();

    var c = bannerWin.createCanvas();
    c.setColorBackground(0.0, 0.0, 0.0, 0.0);
    var r = c.createGroup();

    bannerBg = r.createChild("path")
        .rect(1, 1, bw - 2, bh - 2, {"border-radius": 7})
        .setColorFill(0.02, 0.09, 0.11, 0.84)
        .setColor(0.28, 0.96, 1.0, 0.90)
        .setStrokeLineWidth(1.5);

    bannerTxt = r.createChild("text")
        .setText("AUTOLAND")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(11.0)
        .setColor(0.32, 0.98, 1.0, 0.98)
        .setTranslation(bw / 2.0, bh / 2.0);

    bannerWin.hide();
    bannerShown = 0;
};

var updateBanner = func(txt, isAmber = 0) {
    bannerLastTxt = txt;
    bannerLastAmber = isAmber;
    if (bannerWin == nil) return;
    if (!active or !bannerMasterOn) {
        if (bannerShown) { bannerWin.hide(); bannerShown = 0; }
        return;
    }
    if (isAmber) {
        bannerBg.setColor(1.0, 0.80, 0.22, 0.94);
        bannerTxt.setColor(1.0, 0.86, 0.30, 0.98);
    } else {
        bannerBg.setColor(0.28, 0.96, 1.0, 0.90);
        bannerTxt.setColor(0.32, 0.98, 1.0, 0.98);
    }
    bannerTxt.setText(txt);
    if (!bannerShown) { bannerWin.show(); bannerShown = 1; }
};

var isPanelShown = func {
    return (active and bannerShown) ? 1 : 0;
};

var setPanelMaster = func(on) {
    bannerMasterOn = on ? 1 : 0;
    if (bannerWin == nil) return;
    if (!bannerMasterOn or !active) {
        if (bannerShown) { bannerWin.hide(); bannerShown = 0; }
        return;
    }
    updateBanner(bannerLastTxt, bannerLastAmber);
};

