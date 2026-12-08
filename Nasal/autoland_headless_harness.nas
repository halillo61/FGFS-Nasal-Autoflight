# Headless TO/GA, Landing & Full Circuit+Taxi automated test harness
var _autoland_headless_run = func {
    if (!(getprop("/sim/autoland-test/enable") or 0)) return;
    var mode   = getprop("/sim/autoland-test/mode") or "toga";
    var aptId  = getprop("/sim/autoland-test/apt") or "BIKF";
    var rwyId  = getprop("/sim/autoland-test/rwy") or "20";
    var durSec = getprop("/sim/autoland-test/duration") or 90.0;
    var csvPath = getprop("/sim/autoland-test/csv") or (getprop("/sim/fg-home") ~ "/Export/headless_test.csv");
    print("autoland_headless: STARTED mode=" ~ mode ~ " dur=" ~ durSec ~ " csv=" ~ csvPath);
    var f = io.open(csvPath, "w");
    io.write(f, "t,phase,ias,agl,vs,pitch,pitch_rate,elev,trim,thr,flaps,wow,gs,roll,speedup\n");
    setprop("/sim/freeze/master", 0); setprop("/sim/freeze/clock", 0);
    var t0 = getprop("/sim/time/elapsed-sec") or 0.0;
    var started = 0;
    var circuitStage = 0; # 0=toga, 1=land, 2=taxi, 3=done
    var stoppedSec = 0.0;

    var tm = maketimer(0.5, func {
        var now = (getprop("/sim/time/elapsed-sec") or 0.0) - t0;
        var startDelay = (mode == "land") ? 1.5 : 4.0;
        if (!started and now >= startDelay and ((getprop("/sim/sceneryloaded") or 0) == 1 or now >= 10.0)) {
            started = 1;
            setprop("/sim/freeze/master", 0);
            setprop("/sim/freeze/clock", 0);
            if (mode == "land") {
                print("autoland_headless: calling autoland.start(" ~ aptId ~ ", " ~ rwyId ~ ")");
                autoland.start(aptId, rwyId);
            } else {
                print("autoland_headless: calling autoland.startToga()");
                autoland.startToga();
            }
        }
        var ph  = (contains(globals, "autoland") and contains(autoland, "phase")) ? (autoland.phase or "") : "";
        var ias = getprop("/velocities/airspeed-kt") or 0.0;
        var gs  = getprop("/velocities/groundspeed-kt") or 0.0;
        var agl = getprop("/position/altitude-agl-ft") or 0.0;
        var vs  = (getprop("/velocities/vertical-speed-fps") or 0.0) * 60.0;
        var pit = getprop("/orientation/pitch-deg") or 0.0;
        var pr  = getprop("/orientation/pitch-rate-degps") or 0.0;
        var rol = getprop("/orientation/roll-deg") or 0.0;
        var el  = getprop("/controls/flight/elevator") or 0.0;
        var trm = getprop("/controls/flight/elevator-trim") or 0.0;
        var thr = getprop("/controls/engines/engine[0]/throttle") or 0.0;
        var flp = getprop("/surface-positions/flap-pos-norm") or (getprop("/controls/flight/flaps") or 0.0);
        var wow = ((getprop("/gear/gear[0]/wow") or 0) or (getprop("/gear/gear[1]/wow") or 0) or (getprop("/gear/gear[2]/wow") or 0)) ? 1 : 0;

        # Circuit state machine: TO/GA -> Compact Pattern Landing -> Autotaxi
        if (mode == "circuit" and started) {
            if (circuitStage == 0 and !wow and agl >= 900.0 and (ph == "TOGA_CLIMB" or ph == "TOGA_HOLD")) {
                circuitStage = 1;
                print(sprintf("autoland_headless: CIRCUIT STAGE 1 -> autoland.start(%s, %s) at t=%.1fs agl=%.0fft", aptId, rwyId, now, agl));
                autoland.start(aptId, rwyId);
            } elsif (circuitStage == 1 and wow and gs < 6.0 and (ph == "ROLLOUT" or ph == "IDLE") and now > 90.0) {
                stoppedSec += 0.5;
                if (stoppedSec >= 2.0) {
                    circuitStage = 2;
                    stoppedSec = 0.0;
                    if (contains(globals, "autoland") and autoland.active) autoland.stop("Circuit landed -> taxi");
                    var skipTaxi = getprop("/sim/autoland-test/skip-taxi") or 0;
                    if (!skipTaxi and contains(globals, "autotaxi") and contains(autotaxi, "startVacateRunway")) {
                        print(sprintf("autoland_headless: CIRCUIT STAGE 2 -> autotaxi.startVacateRunway(%s) at t=%.1fs", aptId, now));
                        autotaxi.startVacateRunway(aptId);
                    } else {
                        if (skipTaxi) print(sprintf("autoland_headless: CIRCUIT LANDED (skip-taxi=1) at t=%.1fs", now));
                        circuitStage = 3;
                    }
                }
            } elsif (circuitStage == 2) {
                var txActive = (contains(globals, "autotaxi") and contains(autotaxi, "active")) ? (autotaxi.active or 0) : 0;
                if (!txActive and gs < 2.0) {
                    stoppedSec += 0.5;
                    if (stoppedSec >= 2.5) {
                        print(sprintf("autoland_headless: CIRCUIT STAGE 3 -> TAXI COMPLETE at t=%.1fs", now));
                        circuitStage = 3;
                    }
                } else {
                    stoppedSec = 0.0;
                }
            }
        }

        # Dynamic speed-up: 1x for critical phases, 2x for routine cruise/pattern/taxi
        var spdUp = 1;
        if (mode == "circuit" and started) {
            var isCrit = (ph == "TOGA_START" or ph == "TOGA_ROLL" or ph == "FLARE" or ph == "ROLLOUT" or
                          (circuitStage < 2 and agl < 500.0));
            spdUp = isCrit ? 1 : 2;
            setprop("/sim/speed-up", spdUp);
        }

        var logPh = (circuitStage == 2) ? "AUTOTAXI" : ph;
        io.write(f, sprintf("%.1f,%s,%.1f,%.1f,%.0f,%.2f,%.2f,%.3f,%.3f,%.3f,%.3f,%d,%.1f,%.1f,%d\n",
                            now, logPh, ias, agl, vs, pit, pr, el, trm, thr, flp, wow, gs, rol, spdUp));

        if (mode == "land" and started and now > 20.0 and wow == 1 and gs < 3.0) {
            stoppedSec += 0.5;
        } elsif (mode == "land") {
            stoppedSec = 0.0;
        }

        if (now >= durSec or circuitStage == 3 or (mode == "land" and stoppedSec >= 3.0)) {
            setprop("/sim/speed-up", 1);
            tm.stop();
            io.close(f);
            print("autoland_headless: DONE -> exit");
            fgcommand("exit");
        }
    });
    tm.start();
};

if (getprop("/sim/signals/fdm-initialized")) {
    _autoland_headless_run();
} else {
    _setlistener("/sim/signals/fdm-initialized", _autoland_headless_run);
}
