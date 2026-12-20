# ==============================================================================
# autoland/60_phase_toga.nas - TO/GA Start, Roll, Climb & Hold Phase Handlers
# ==============================================================================

var runPhaseTogaStart = func(c) {
    var now = c.now;
    var simDt = c.simDt;
    var curPitch = c.curPitch;
    var rawAglFt = c.rawAglFt;
    var wheelAgl = c.wheelAgl;
    var iasKt = c.iasKt;
    var vsFpm = c.vsFpm;
    var onGnd = c.onGnd;
    var distNM = c.distNM;
    var rightOffM = c.rightOffM;
        setprop("/controls/gear/brake-parking", 1);
        setBrakes(1.0);
        setSpeedbrake(0.0);
        setReverser(0);
        setprop("/controls/flight/aileron", 0.0);
        setprop("/controls/flight/elevator", 0.0);
        setprop("/controls/flight/rudder", 0.0);

        if (onGnd and rawAglFt >= 1.8 and rawAglFt <= 28.0) {
            measuredGearHgtFt = rawAglFt;
            prof.gearHgtFt    = rawAglFt;
        }

        var dtStart   = now - togaStartSec;
        var isLightGa = (prof.vApp < 80.0);
        var forceWait = togaCustomStartUsed ? (isLightGa ? 15.0 : 45.0) : 3.5;
        if (dtStart > forceWait and !togaJsbForced and !isEngineRunning()) {
            togaJsbForced = 1;
            triggerUniversalAutostart(1);
        }

                # F-35B 2-stage startup: battery ready (stage 1/2) -> trigger [s] engine ignition
        var f35Stage = getprop("/systems/f35/startup-stage");
        if (f35Stage != nil and (f35Stage == 1 or f35Stage == 2) and contains(globals, "f35") and contains(globals["f35"], "start_engine")) {
            globals["f35"]["start_engine"]();
        }
        var customBusy = primerThrottleWindow() or ((dtStart < 25.0) ? isCustomAutostartBusy() : 0);
        if (isEngineRunning() and !customBusy) {
            togaRunReadySec += simDt;
            setAllThrottle(isLightGa ? 0.16 : 0.08);
            if (togaRunReadySec >= 1.2) {
                if (!togaCustomStartUsed) {
                    for (var ei = 0; ei < 4; ei += 1) {
                        if (props.globals.getNode("/controls/engines/engine[" ~ ei ~ "]/starter") != nil)
                            setprop("/controls/engines/engine[" ~ ei ~ "]/starter", 0);
                    }
                }
                if (!prof.autoFlaps) {
                    setprop("/controls/flight/flaps", 0.33);
                    flapStage = 1;
                }
                releaseGroundEquipment();
                if (props.globals.getNode("/fdm/jsbsim/propulsion/cutoff_cmd") != nil)
                    setprop("/fdm/jsbsim/propulsion/cutoff_cmd", 0);
                if (props.globals.getNode("/processes/autostart/enabled") != nil)
                    setprop("/processes/autostart/enabled", 0);
                if (props.globals.getNode("/fdm/jsbsim/systems/gascontrol/lock-command") != nil)
                    setprop("/fdm/jsbsim/systems/gascontrol/lock-command", 0);
                setprop("/controls/gear/brake-parking", 0);
                setBrakes(0.0);
                smoothThr = 0.25;
                logPhase("TOGA_ROLL", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
                gui.popupTip(sprintf("ENGINES READY (%s) — Brakes released, starting takeoff roll!", prof.name), 3.0);
            }
        } else {
            togaRunReadySec = 0.0;
            if (!togaCustomStartUsed) setAllThrottle(0.05);
        }

        var n2Disp = getprop("/engines/engine[0]/n2") or getprop("/fdm/jsbsim/propulsion/engine[0]/n2") or
                     getprop("/engines/active-engine/rpm") or getprop("/engines/engine[0]/rpm") or 0.0;
        var startTag = (isEngineRunning() and primerThrottleWindow()) ? "PRIMER WAIT" : "ENGINE START";
        updateBanner(sprintf("TO/GA [%s %.0f] %s | HDG %03.0f° -> %.0fft",
                             startTag, n2Disp, togaDepAptId, togaHdg, togaSafeAltFt), 1);
        return;
};

var runPhaseTogaAir = func(c) {
    var ac = c.ac;
    var now = c.now;
    var simDt = c.simDt;
    var acHdg = c.acHdg;
    var acTrk = c.acTrk;
    var curPitch = c.curPitch;
    var acAltFt = c.acAltFt;
    var rawAglFt = c.rawAglFt;
    var wheelAgl = c.wheelAgl;
    var iasKt = c.iasKt;
    var gsKt = c.gsKt;
    var vsFpm = c.vsFpm;
    var aoaDeg = c.aoaDeg;
    var onGnd = c.onGnd;
    var distNM = c.distNM;
    var rightOffM = c.rightOffM;
    var targetRoll = c.targetRoll;
    var targetVsFpm = c.targetVsFpm;
    var targetSpd = c.targetSpd;
    var rudCmd = c.rudCmd;
    if (phase == "TOGA_ROLL") {
        releaseGroundEquipment();
        setprop("/controls/gear/brake-parking", 0);
        setBrakes(0.0);
        setSpeedbrake(0.0);
        setReverser(0);
        if (!prof.autoFlaps and flapStage < 1) {
            setprop("/controls/flight/flaps", 0.33);
            flapStage = 1;
        }
        if (contains(prof, "sweepFwd") and prof.sweepFwd) {
            setprop("/controls/flight/wing-sweep", 1.0);
        }

        if (onGnd and gsKt < 15.0 and rawAglFt >= 1.8 and rawAglFt <= 28.0) {
            measuredGearHgtFt = rawAglFt;
            prof.gearHgtFt    = rawAglFt;
        }

        var vRot   = math.max(48.0, prof.vApp * 0.88);
        targetRoll = 0.0;
        targetSpd  = math.max(prof.vInt, vRot + 45.0);

        var hdgErrR  = normdeg180(togaHdg - acHdg);
        var ctrCorrR = (togaUseRwyCtr and math.abs(rightOffM) < 90.0) ? math.clamp(-rightOffM * 0.45, -10.0, 10.0) : 0.0;
        var rudGainR = (gsKt > 65.0) ? 0.020 : 0.042;
        rudCmd       = math.clamp((hdgErrR + ctrCorrR) * rudGainR, -0.55, 0.55);

        if (!prof.fbw and contains(prof, "togaTrim") and prof.togaTrim != 0.0 and iasKt < (vRot - 4.0)) {
            var curTrmR = getprop("/controls/flight/elevator-trim") or 0.0;
            var trmStep = math.clamp(prof.togaTrim - curTrmR, -0.35 * simDt, 0.35 * simDt);
            setprop("/controls/flight/elevator-trim", math.clamp(curTrmR + trmStep, -0.45, 0.45));
        }

        if (iasKt < (vRot - 6.0)) {
            targetVsFpm    = 0.0;
            pitchInt       = 0.0;
            smoothTgtPitch = curPitch;
        } else {
            var rotBlend = math.clamp((iasKt - (vRot - 6.0)) / 14.0, 0.0, 1.0);
            targetVsFpm  = 400.0 + (rotBlend * 1250.0);
        }

        if (!onGnd and wheelAgl >= 14.0 and vsFpm >= 140.0) {
            if (!togaLiftoffRecorded) {
                togaLiftoffRecorded = 1;
                if (!(contains(prof, "verified") and prof.verified) and iasKt > 42.0) {
                    var measVapp = math.clamp(iasKt * 1.10, prof.vApp * 0.88, prof.vApp * 1.10);
                    prof.vApp = (prof.vApp * 0.50) + (measVapp * 0.50);
                    liveVapp  = prof.vApp;
                    prof.vInt = math.clamp(prof.vApp * 1.35, prof.vApp + 25.0, 210.0);
                    if (aoaDeg >= 4.0 and aoaDeg <= 15.0) {
                        prof.targetAoA = (prof.targetAoA * 0.45) + (aoaDeg * 0.55);
                    }
                    print(sprintf("autoland: [LAYER 1 LIVE LIFTOFF MEASURE] vLiftoff=%.0fkt AoA=%.1f° -> vApp=%.0fkt vInt=%.0fkt targetAoA=%.1f° gear=%.1fft",
                                  iasKt, aoaDeg, prof.vApp, prof.vInt, prof.targetAoA, prof.gearHgtFt));
                } else {
                    print(sprintf("autoland: [TO/GA LIFTOFF] vLiftoff=%.0fkt AoA=%.1f° gear=%.1fft dryMIL=%.2f",
                                  iasKt, aoaDeg, prof.gearHgtFt, adaptMilThr));
                }
            }
            # Bumpless transfer: kalkis pitch'ini ve VS'yi sicramasiz devral (yunuslama + burun dususu onleyici)
            var vRatT      = prof.vApp / math.max(iasKt, prof.vApp);
            var basePT     = math.clamp(3.5 * vRatT * vRatT, 0.3, 3.5);
            var initCapT   = math.min(prof.maxPitchUp, math.max(12.5, prof.targetAoA + 1.5));
            var initPitchT = math.clamp(math.max(curPitch, 7.0), 7.0, initCapT);
            pitchInt       = math.clamp(initPitchT - basePT, 2.5, 9.5);
            smoothTgtPitch = initPitchT;
            smoothTgtVs    = math.clamp(math.max(vsFpm, 1100.0), 900.0, 2200.0);
            thrInt         = math.clamp(smoothThr - 0.50, 0.0, 0.22);
            logPhase("TOGA_CLIMB", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
        }

        updateBanner(sprintf("TO/GA [TAKEOFF ROLL] %s | %.0f / %.0fkt | HDG %03.0f° -> %.0fft",
                             togaDepAptId, iasKt, vRot, togaHdg, togaSafeAltFt), 1);

    } elsif (phase == "TOGA_CLIMB") {
        if (wheelAgl >= 35.0 and vsFpm >= 250.0 and isGearExtended()) {
            commandGearUp();
        }
        if (!prof.autoFlaps and wheelAgl >= 350.0 and iasKt >= (prof.vApp + 15.0)) {
            if (flapStage > 0 or (getprop("/controls/flight/flaps") or 0.0) > 0.005 or (getprop("/surface-positions/flap-pos-norm") or 0.0) > 0.015) {
                retractFlapsUniversal(now);
                flapStage = 0;
            }
        }

        if ((now - lastTerrainScan) >= TERRAIN_SCAN_DT) {
            var scanDtT = math.clamp(now - lastTerrainScan, TERRAIN_SCAN_DT, 2.5);
            lastTerrainScan = now;
            var fwdPk = sampleCorridorMaxFt(ac, togaHdg, [1.0, 3.0, 6.0, 10.0, 15.0, 20.0, 25.0]);
            if (fwdPk > togaMaxTerrFt) {
                togaMaxTerrFt = fwdPk;
                togaSafeAltFt = math.max(togaSafeAltFt, math.ceil((fwdPk + 500.0) / 100.0) * 100.0);
            }
            scanTerrainAhead(ac, togaHdg, acTrk, acAltFt, gsKt, 25.0, togaSafeAltFt, 0, scanDtT);
        }

        var desTogaBrg = normdeg360(togaHdg + avoidAngleDeg);
        var trkErrT    = normdeg180(desTogaBrg - acTrk);
        var maxBnkT    = (wheelAgl < 400.0) ? 15.0 : math.min(prof.maxBank, 28.0);
        targetRoll     = math.clamp(trkErrT * 1.10, -maxBnkT, maxBnkT);

        if (avoidMode == "CLEAR" and wheelAgl > 580.0 and !isGearExtended() and learnSamples < 98.0 and (getprop("/sim/speed-up") or 1.0) <= 1.5) {
            if (togaCalibStartSec <= 0.0) togaCalibStartSec = now;
            var calDt = now - togaCalibStartSec;
            if (calDt <= 8.0 and math.abs(trkErrT) < 14.0) {
                targetRoll = math.clamp(targetRoll + (math.sin(calDt * 1.45) * 6.5), -16.0, 16.0);
            }
        }

        var altErrT     = math.max(togaSafeAltFt, terrainReqAltFt) - acAltFt;
        var maxClmbToga = (prof.vCruise > 260.0) ? 3200.0 : ((prof.vCruise > 160.0) ? 1850.0 : 1100.0);
        var rawVsToga   = math.clamp(altErrT * 1.35, 400.0, maxClmbToga);
        if (wheelAgl < 450.0) {
            rawVsToga = math.max(rawVsToga, math.min(maxClmbToga, 1500.0));
        }
        smoothTgtVs += math.clamp(rawVsToga - smoothTgtVs, -260.0 * simDt, 260.0 * simDt);
        targetVsFpm  = smoothTgtVs;

        var climbBrisk = math.min(prof.vCruise * 0.78, prof.vInt + 95.0);
        targetSpd      = isGearExtended() ? math.min(prof.vInt, getGearSafeSpeedKt()) : climbBrisk;

        if (learnSamples >= 98.0 and !togaCalibLogged) {
            togaCalibLogged = 1;
            print(sprintf("autoland: [FLIGHT COMPUTER CALIBRATION COMPLETE] ac=%s | P=%.2fx R=%.2fx dz=%.3f dryMIL=%.2f | vApp=%.0fkt vInt=%.0fkt vCrz=%.0fkt gear=%.1fft | 30NM-Ceil=%.0fft (terr=%.0fft)",
                          prof.name, adaptPitchGain, adaptRollGain, adaptAilDz, adaptMilThr,
                          prof.vApp, prof.vInt, prof.vCruise, prof.gearHgtFt, togaSafeAltFt, togaMaxTerrFt));
            gui.popupTip(sprintf("FLIGHT COMPUTER CALIBRATED: %s (P=%.2fx R=%.2fx MIL=%.2f vApp=%.0fkt)",
                                 prof.name, adaptPitchGain, adaptRollGain, adaptMilThr, prof.vApp), 3.8);
        }

        if (acAltFt >= (togaSafeAltFt - 70.0) and wheelAgl >= 450.0) {
            if (!togaCalibLogged) {
                togaCalibLogged = 1;
                print(sprintf("autoland: [FLIGHT COMPUTER CALIBRATION COMPLETE] ac=%s | P=%.2fx R=%.2fx dz=%.3f dryMIL=%.2f | vApp=%.0fkt vInt=%.0fkt vCrz=%.0fkt gear=%.1fft | 30NM-Ceil=%.0fft",
                              prof.name, adaptPitchGain, adaptRollGain, adaptAilDz, adaptMilThr,
                              prof.vApp, prof.vInt, prof.vCruise, prof.gearHgtFt, togaSafeAltFt));
            }
            avoidMode     = "CLEAR";
            avoidAngleDeg = 0.0;
            logPhase("TOGA_HOLD", distNM, rightOffM, wheelAgl, vsFpm, iasKt, curPitch);
            gui.popupTip(sprintf("TO/GA SAFE ALTITUDE (%.0f ft | HDG %03.0f°) — Leveling off on heading!",
                                 togaSafeAltFt, togaHdg), 3.6);
        }

        updateBanner(sprintf("TO/GA [CLIMB %03.0f°] %.0f -> %.0fft (30NM+500) | CAL %.0f%%",
                             togaHdg, acAltFt, togaSafeAltFt, learnSamples), 1);

    } elsif (phase == "TOGA_HOLD") {
        if (isGearExtended() and wheelAgl > 100.0) commandGearUp();
        if (!prof.autoFlaps) {
            if (flapStage > 0 or (getprop("/controls/flight/flaps") or 0.0) > 0.005 or (getprop("/surface-positions/flap-pos-norm") or 0.0) > 0.015) {
                retractFlapsUniversal(now);
                flapStage = 0;
            }
        }

        if ((now - lastTerrainScan) >= TERRAIN_SCAN_DT) {
            var scanDtTH = math.clamp(now - lastTerrainScan, TERRAIN_SCAN_DT, 2.5);
            lastTerrainScan = now;
            var fwdPkH = sampleCorridorMaxFt(ac, togaHdg, [1.0, 3.0, 6.0, 10.0, 15.0, 20.0, 25.0]);
            if (fwdPkH + 500.0 > togaSafeAltFt) {
                togaMaxTerrFt = math.max(togaMaxTerrFt, fwdPkH);
                togaSafeAltFt = math.ceil((fwdPkH + 500.0) / 100.0) * 100.0;
            }
            scanTerrainAhead(ac, togaHdg, acTrk, acAltFt, gsKt, 25.0, togaSafeAltFt, 0, scanDtTH);
        }

        var desHoldBrg = normdeg360(togaHdg + avoidAngleDeg);
        var trkErrH    = normdeg180(desHoldBrg - acTrk);
        targetRoll     = math.clamp(trkErrH * 1.05, -math.min(prof.maxBank, 26.0), math.min(prof.maxBank, 26.0));

        var tgtHoldAlt = math.max(togaSafeAltFt, terrainReqAltFt);
        var altErrH    = tgtHoldAlt - acAltFt;
        var maxClmbH   = (prof.vCruise > 250.0) ? 2400.0 : 1200.0;
        var rawVsH     = math.clamp(altErrH * 1.25, -1500.0, maxClmbH);
        if (wheelAgl < 550.0) rawVsH = math.max(rawVsH, 1800.0);
        smoothTgtVs   += math.clamp(rawVsH - smoothTgtVs, -280.0 * simDt, 280.0 * simDt);
        targetVsFpm    = smoothTgtVs;

        var machNowH = getprop("/velocities/mach") or 0.0;
        var crzCapH  = prof.vCruise;
        if (machNowH > 0.78 and iasKt > 140.0) {
            crzCapH = math.min(crzCapH, iasKt * (0.82 / machNowH));
        }
        targetSpd = crzCapH;

        updateBanner(sprintf("TO/GA [LEVEL CRUISE] HDG %03.0f° | %.0fft (30NM+500) | %.0fkt | CAL %.0f%%",
                             togaHdg, tgtHoldAlt, iasKt, learnSamples), 0);

    }
    c.targetRoll = targetRoll; c.targetVsFpm = targetVsFpm;
    c.targetSpd  = targetSpd;  c.rudCmd      = rudCmd;
};
