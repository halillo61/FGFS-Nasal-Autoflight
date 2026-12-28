# --- Yardimci Fonksiyonlar ---

var normdeg180 = func(a) {
    while (a >= 180.0) a -= 360.0;
    while (a < -180.0) a += 360.0;
    return a;
};

var normdeg360 = func(a) {
    var m = math.mod(a, 360.0);
    return (m < 0.0) ? (m + 360.0) : m;
};

var containsAny = func(str, list) {
    if (str == nil) return 0;
    var low = string.lc(str);
    foreach (var k; list) {
        if (find(k, low) >= 0) return 1;
    }
    return 0;
};

var isOnGround = func {
    return (getprop("/gear/gear[0]/wow") or
            getprop("/gear/gear[1]/wow") or
            getprop("/gear/gear[2]/wow")) ? 1 : 0;
};

var getGroundTrack = func {
    var gs = getprop("/velocities/groundspeed-kt") or 0.0;
    if (gs > 15.0) {
        var trk = getprop("/orientation/track-deg");
        if (trk != nil) return trk;
    }
    return getprop("/orientation/heading-deg") or 0.0;
};

# c172p ailesi soguk motor primer penceresi (c172p.xml "Mixture" kanali):
# starter birakildiktan sonra 5 s boyunca (engine.nas primerTimer) use-primer=1 kalir;
# JSBSim yag sicakligi <= 75 F iken karisim = levye x primer tablosu olur ve tablo
# yalnizca throttle 0.1..0.5 araliginda 1 verir. Bu aralik disi throttle = yakit 0 = motor durur.
var primerThrottleWindow = func {
    if ((getprop("/controls/engines/engine/use-primer") or 0) != 1) return 0;
    if (props.globals.getNode("/fdm/jsbsim/fcs/mixture-primer-cmd") == nil) return 0;
    if (getprop("/controls/panel/glass")) return 0;
    var ae = getprop("/controls/engines/active-engine") or 0;
    var oilT = getprop("/engines/engine[" ~ ae ~ "]/oil-temperature-degf");
    return (oilT == nil or oilT <= 75.0) ? 1 : 0;
};

var setAllThrottle = func(val) {
    val = math.clamp(val, 0.0, 1.0);
    if (primerThrottleWindow()) val = math.clamp(val, 0.12, 0.45);
    if (val > 0.05 and props.globals.getNode("/fdm/jsbsim/systems/gascontrol/lock-command") != nil) {
        if ((getprop("/fdm/jsbsim/systems/gascontrol/lock-command") or 0) != 0)
            setprop("/fdm/jsbsim/systems/gascontrol/lock-command", 0);
    }
    var moved = 0;
    if (contains(globals, "controls") and contains(controls, "engines")) {
        foreach (var e; controls.engines) {
            var t = e.controls.getNode("throttle");
            if (t != nil) {
                t.setDoubleValue(val);
                moved = 1;
            }
        }
    }
    if (!moved) {
        setprop("/controls/engines/engine[0]/throttle", val);
        setprop("/controls/engines/engine[1]/throttle", val);
        if (props.globals.getNode("/controls/engines/engine[2]/throttle") != nil)
            setprop("/controls/engines/engine[2]/throttle", val);
        if (props.globals.getNode("/controls/engines/engine[3]/throttle") != nil)
            setprop("/controls/engines/engine[3]/throttle", val);
    }
};

# YASim / ayri art yakici anahtari olan ucaklarda AB anahtarini temiz yonet (JSBSim cikislarini ezmeden!)
var setAfterburnerSwitches = func(on) {
    var v = on ? 1 : 0;
    for (var i = 0; i < 4; i += 1) {
        var nSw = props.globals.getNode("/controls/switches/engines/afterburner[" ~ i ~ "]");
        if (nSw != nil) nSw.setBoolValue(v);
    }
    if (xmlInfo == nil or !xmlInfo.hasReheat) return;
    for (var i2 = 0; i2 < 4; i2 += 1) {
        var nAb = props.globals.getNode("/controls/engines/engine[" ~ i2 ~ "]/afterburner");
        if (nAb != nil) nAb.setBoolValue(v);
    }
};

# Evrensel JSBSim gaz kolu cikisi (0..1 kuru MIL, >1..2 art yakici / AB)
var getLiveThrottlePos = func {
    var p = getprop("/fdm/jsbsim/fcs/throttle-pos-norm");
    if (p == nil) p = getprop("/fdm/jsbsim/fcs/throttle-pos-norm[0]");
    if (p == nil) p = getprop("/controls/engines/engine[0]/throttle");
    return (p != nil) ? p : 0.0;
};

# Evrensel canli art yakici (afterburner) algilayicisi (JSBSim + YASim)
var getAfterburnerPropActive = func {
    if ((getprop("/engines/engine[0]/afterburner") or 0) > 0.05) return 1;
    if ((getprop("/engines/engine[0]/augmentation") or 0) > 0.05) return 1;
    if ((getprop("/fdm/jsbsim/propulsion/engine[0]/augmentation") or 0) > 0.05) return 1;
    if ((getprop("/fdm/jsbsim/propulsion/engine[0]/augmentation-alight") or 0) > 0.05) return 1;
    if ((getprop("/controls/engines/engine[0]/afterburner") or 0) > 0.05) return 1;
    return 0;
};

var isGearExtended = func {
    for (var i = 0; i < 3; i += 1) {
        var gp = getprop("/gear/gear[" ~ i ~ "]/position-norm");
        if (gp != nil and gp > 0.05) return 1;
    }
    return 0;
};

var getGearSafeSpeedKt = func {
    var lim = getprop("/limits/max-gear-extension-speed");
    if (lim == nil or lim <= 40.0) lim = getprop("/limits/vle");
    if (lim == nil or lim <= 40.0) lim = getprop("/limits/max-gear-speed");
    if (lim != nil and lim > 60.0 and lim < 400.0) return lim - 15.0;
    return math.min(prof.vInt + 20.0, 235.0);
};

var lastFlapRetractSec = 0.0;
var retractFlapsUniversal = func(nowSec) {
    var fCmd = getprop("/controls/flight/flaps") or 0.0;
    var fPos = getprop("/surface-positions/flap-pos-norm") or 0.0;
    if (fCmd > 0.001) {
        setprop("/controls/flight/flaps", 0.0);
    }
    if ((fCmd > 0.005 or fPos > 0.015) and (nowSec - lastFlapRetractSec) >= 0.45) {
        lastFlapRetractSec = nowSec;
        if (contains(globals, "controls") and contains(controls, "flapsDown")) {
            call(controls.flapsDown, [-1], nil, nil, []);
        }
        setprop("/controls/flight/flaps", 0.0);
    }
};

var setReverser = func(on) {
    var v = on ? 1 : 0;
    if (contains(globals, "controls") and contains(controls, "engines")) {
        foreach (var e; controls.engines) {
            var r = e.controls.getNode("reverser");
            if (r != nil) r.setBoolValue(v);
        }
    }
    setprop("/controls/engines/engine[0]/reverser", v);
    setprop("/controls/engines/engine[1]/reverser", v);
    if (props.globals.getNode("/controls/engines/engine[0]/reverser-cmd") != nil) {
        setprop("/controls/engines/engine[0]/reverser-cmd", v);
    }
};

var isReverserDeployed = func {
    if (getprop("/engines/engine/is-reversed") or getprop("/engines/engine[0]/is-reversed")) return 1;
    var p0 = getprop("/engines/engine[0]/reverser-pos-norm") or 0.0;
    var p1 = getprop("/fdm/jsbsim/propulsion/engine[0]/reverser-angle-rad") or 0.0;
    if (p0 >= 0.75 or p1 >= 1.5) return 1;
    return 0;
};

var setSpeedbrake = func(val) {
    val = math.clamp(val, 0.0, 1.0);
    if (prof != nil and prof.fbw) {
        if (val >= 0.55) sbLatchOn = 1;
        elsif (val <= 0.20) sbLatchOn = 0;
        val = sbLatchOn ? 1.0 : 0.0;
    } elsif (val >= 0.90) {
        val = 1.0;
    } elsif (val <= 0.05) {
        val = 0.0;
    }
    setprop("/controls/flight/speedbrake", val);
    if (props.globals.getNode("/controls/flight/speedbrake-switch") != nil) {
        setprop("/controls/flight/speedbrake-switch", val > 0.35 ? 1 : 0);
    }
    if (props.globals.getNode("/controls/flight/spoilers") != nil) {
        setprop("/controls/flight/spoilers", val);
    }
    if (props.globals.getNode("/fdm/jsbsim/systems/speedbrakescontrol/control-input") != nil) {
        setprop("/fdm/jsbsim/systems/speedbrakescontrol/control-input", val > 0.35 ? 1 : 0);
    }
};

# Evrensel inis takimi acma (standart + controls.gearDown + ozel JSBSim/Shift+G klavye destegi)
var ensureGearPower = func {
    foreach (var sw; ["/fdm/jsbsim/systems/rightpanel/generator-input",
                      "/fdm/jsbsim/systems/leftpanel/pump-input",
                      "/fdm/jsbsim/systems/rightpanel/battery-input"]) {
        if (props.globals.getNode(sw) != nil and (getprop(sw) or 0) == 0) {
            setprop(sw, 1);
        }
    }
};

var commandGearDown = func(nowSec = 0.0) {
    ensureGearPower();
    setprop("/controls/gear/gear-down", 1);
    if (contains(globals, "controls") and contains(controls, "gearDown")) {
        var err = [];
        call(controls.gearDown, [1], nil, nil, err);
    }
    if (props.globals.getNode("/fdm/jsbsim/systems/gearcontrol/control-input") != nil) {
        setprop("/fdm/jsbsim/systems/gearcontrol/control-input", 1);
    }
    gearCmdSent = 1;
    gearCmdTime = nowSec;
};

var commandGearUp = func {
    ensureGearPower();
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
};

# Evrensel motor calisma kontrolu (JSBSim + YASim + Jet N1/N2 + Piston RPM + active-engine + 1..4 motor)
var isEngineRunning = func {
    var actRun = getprop("/engines/active-engine/running");
    var cut0   = getprop("/controls/engines/engine[0]/cutoff");
    if (cut0 == 1 and !actRun) return 0;
    if ((getprop("/engines/throttle-stop[0]") or 0) == 1) return 0;

    var runAny = actRun ? 1 : 0;
    var hasAnyEng = 0;
    for (var ei = 0; ei < 4; ei += 1) {
        if (props.globals.getNode("/engines/engine[" ~ ei ~ "]") == nil) continue;
        hasAnyEng = 1;
        if (getprop("/engines/engine[" ~ ei ~ "]/running")) {
            runAny = 1;
            break;
        }
    }
    if (!hasAnyEng and getprop("/engines/engine[0]/running")) runAny = 1;

    var n2   = getprop("/engines/engine[0]/n2");
    if (n2 == nil) n2 = getprop("/fdm/jsbsim/propulsion/engine[0]/n2");
    var n1   = getprop("/engines/engine[0]/n1");
    if (n1 == nil) n1 = getprop("/fdm/jsbsim/propulsion/engine[0]/n1");
    var rpm  = getprop("/engines/active-engine/rpm") or getprop("/engines/engine[0]/rpm");
    if (n1 != nil and n1 > 10.0 and rpm != nil and rpm > 0.1 and rpm < 22.0 and cut0 != nil) {
        return 0;
    }
    if (n2 != nil and n2 > 0.5) {
        return (runAny and n2 >= 24.0) ? 1 : 0;
    }
    if (n1 != nil and n1 > 0.5) {
        return (runAny and n1 >= 15.0) ? 1 : 0;
    }
    if (n2 == nil and n1 == nil and rpm != nil and rpm > 5.0) {
        return (runAny and rpm >= 350.0) ? 1 : 0;
    }
    return runAny ? 1 : 0;
};

# Aktif ucagin kendi Nasal autostart sureci hala devam ediyor mu?
var isCustomAutostartBusy = func {
    if ((getprop("/engines/active-engine/auto-start") or 0) == 1) return 1;
    if ((getprop("/controls/switches/starter") or 0) == 1) return 1;
    if (primerThrottleWindow()) return 1;
    var procElapsed = getprop("/processes/autostart/elapsed-time");
    if (procElapsed != nil and procElapsed > 0.01) return 1;
    var procPos = getprop("/processes/autostart/pos");
    if (procPos != nil and procPos > 0 and procPos < 45) return 1;
    if ((getprop("/engines/air-gen-switch") or 0) == 1 and
        ((getprop("/engines/throttle-stop[0]") or 0) == 1 or (getprop("/engines/throttle-stop[1]") or 0) == 1)) {
        return 1;
    }
    if ((getprop("/sim/autostart/started") or 0) == 1 and
        props.globals.getNode("/engines/engine[1]") != nil and
        props.globals.getNode("/controls/engines/engine[1]/cutoff") != nil and
        (getprop("/controls/engines/engine[1]/cutoff") or 0) == 1) {
        return 1;
    }
    foreach (var k; keys(globals)) {
        var tbl = globals[k];
        if (typeof(tbl) == "hash" and contains(tbl, "inAutostart") and tbl["inAutostart"] == 1) {
            return 1;
        }
    }
    return 0;
};

# Kalkis kosusu oncesi tekerlek takozlarini (wheel chocks) ve baglama ekipmanlarini otomatik coz
var releaseGroundEquipment = func {
    if (props.globals.getNode("/fdm/jsbsim/gear/wheel-chocks") != nil)
        setprop("/fdm/jsbsim/gear/wheel-chocks", 0);
    if (props.globals.getNode("/controls/gear/chocks") != nil)
        setprop("/controls/gear/chocks", 0);
    if (props.globals.getNode("/sim/model/c172p/securing/chock") != nil)
        setprop("/sim/model/c172p/securing/chock", 0);
    if (props.globals.getNode("/sim/model/c172p/securing/tiedownL-visible") != nil) {
        setprop("/sim/model/c172p/securing/tiedownL-visible", 0);
        setprop("/sim/model/c172p/securing/tiedownR-visible", 0);
        setprop("/sim/model/c172p/securing/tiedownT-visible", 0);
    }
};

# Evrensel Cold & Dark Oto-Motor Baslatici
var triggerUniversalAutostart = func(forceJsb = 0) {
    if (!togaMenuTriggered or !active) {
        if (active) togaMenuTriggered = 1;
        togaCustomStartUsed = 0;

        if (isEngineRunning() or
            (getprop("/sim/autostart/started") or 0) == 1 or
            (getprop("/sim/model/autostart") or 0) == 1) {
            togaCustomStartUsed = 1;
            return;
        }

        # A) Tum yuklu Nasal tablolarinda JFS/hidrolik akumulator basincini doldur (orn. F-16 JFS accu_psi_max)
        foreach (var gk; keys(globals)) {
            var gVal = globals[gk];
            if (typeof(gVal) == "hash" and contains(gVal, "accu_psi_max")) {
                var maxPsi = gVal["accu_psi_max"];
                if (maxPsi != nil) {
                    gVal["accu_1_psi"] = maxPsi;
                    gVal["accu_2_psi"] = maxPsi;
                }
            }
        }

        # Evrensel yakit pompasi / elektrik / cutoff guvenlik taramasi (eksik quickstart scriptlerini tamamlar)
        var swRoot = props.globals.getNode("/controls/switches");
        if (swRoot != nil) {
            foreach (var sw; swRoot.getChildren()) {
                var nm = string.lc(sw.getName());
                if (containsAny(nm, ["pump", "battery", "alt", "transformator", "gen"]) and
                    !containsAny(nm, ["cutoff", "dump", "jettison", "off", "stop", "test", "emerg", "hide"])) {
                    sw.setIntValue(1);
                }
            }
        }
        if (props.globals.getNode("/fdm/jsbsim/propulsion/cutoff_cmd") != nil)
            setprop("/fdm/jsbsim/propulsion/cutoff_cmd", 0);

        # B) Once Nasal globals icinde HIZLI / ANINDA baslatma fonksiyonu (quickstart / fast_start) varsa tercih et
        var fastFnNames = ["quickstart", "quick_start", "fast_start", "faststart"];
        foreach (var nsFast; keys(globals)) {
            if (togaCustomStartUsed) break;
            if (nsFast == "autoland" or nsFast == "tactical_radar" or
                nsFast == "addon_mouse" or nsFast == "approach_hud" or nsFast == "airport_hud") continue;
            var tblFast = globals[nsFast];
            if (typeof(tblFast) != "hash") continue;
            foreach (var fKey; fastFnNames) {
                if (contains(tblFast, fKey) and typeof(tblFast[fKey]) == "func") {
                    var errF = [];
                    call(tblFast[fKey], [], nil, tblFast, errF);
                    if (size(errF) == 0) {
                        togaCustomStartUsed = 1;
                        print("autoland: [TO/GA] aircraft quick-autostart function detected and started (" ~ nsFast ~ "." ~ fKey ~ "())");
                        break;
                    }
                }
            }
        }

        # C) Ust menude (/sim/menubar/default) dogrudan Autostart / Quickstart komutu varsa tetikle
        var mb = props.globals.getNode("/sim/menubar/default");
        if (!togaCustomStartUsed and mb != nil) {
            foreach (var m; mb.getChildren("menu")) {
                if (togaCustomStartUsed) break;
                foreach (var it; m.getChildren("item")) {
                    if (togaCustomStartUsed) break;
                    var lbl = string.lc((it.getValue("label") or "") ~ " " ~ (it.getValue("name") or ""));
                    var matchMenu = (containsAny(lbl, ["autostart", "auto-start", "auto start", "quick start", "quickstart",
                                                       "fast start", "faststart", "engine start", "start engine", "start up"]) and
                                     !containsAny(lbl, ["stop", "shutdown", "shut down", "cutoff", "abort"]));
                    var itemTriggered = 0;
                    foreach (var b; it.getChildren("binding")) {
                        var cmd = b.getValue("command") or "";
                        var scr = b.getValue("script") or "";
                        var scrLow = string.lc(scr);
                        var matchScr = (containsAny(scrLow, ["autostart", "quickstart", "quick_start", "fast_start", "faststart", "eng_autostart"]) and
                                        !containsAny(scrLow, ["stop", "shutdown", "cold"]));
                        if (matchMenu or matchScr) {
                            var condNode = b.getNode("condition");
                            if (condNode != nil and condNode.getNode("not") != nil) continue;
                            if (cmd == "nasal" and size(scr) > 0) {
                                var err = [];
                                var fn = call(compile, [scr, "toga-menu-autostart"], nil, nil, err);
                                if (size(err) == 0 and fn != nil) {
                                    var runErr = [];
                                    call(fn, [], nil, globals, runErr);
                                    if (size(runErr) == 0) {
                                        itemTriggered = 1;
                                        print("autoland: [TO/GA] aircraft menu autostart command triggered (" ~ scr ~ ")");
                                    }
                                }
                            } elsif (matchMenu and cmd == "property-assign") {
                                var pr = b.getValue("property") or "";
                                var vl = b.getValue("value");
                                var vlLow = string.lc("" ~ (vl != nil ? vl : ""));
                                if (size(pr) > 0 and vl != nil and vlLow != "false") {
                                    setprop(pr, (vlLow == "true") ? 1 : vl);
                                    itemTriggered = 1;
                                }
                            } elsif (matchMenu and cmd == "property-toggle") {
                                var prT = b.getValue("property") or "";
                                if (size(prT) > 0) {
                                    setprop(prT, 1);
                                    itemTriggered = 1;
                                }
                            }
                        }
                    }
                    if (itemTriggered) {
                        togaCustomStartUsed = 1;
                        break;
                    }
                }
            }
        }

        # D) Config penceresi icinde olan ucaklar icin tum Nasal globals isim alanlarini tara
        if (!togaCustomStartUsed) {
            var fnNames = ["quickstart", "quick_start", "fast_start", "faststart",
                           "eng_autostart", "aircraft_autostart", "autostarttimer", "autostart"];
            foreach (var nsKey; keys(globals)) {
                if (togaCustomStartUsed) break;
                if (nsKey == "autoland" or nsKey == "tactical_radar" or
                    nsKey == "addon_mouse" or nsKey == "approach_hud" or nsKey == "airport_hud") continue;
                var nsTbl = globals[nsKey];
                if (typeof(nsTbl) != "hash") continue;
                foreach (var fnKey; fnNames) {
                    if (contains(nsTbl, fnKey) and typeof(nsTbl[fnKey]) == "func") {
                        var errN = [];
                        call(nsTbl[fnKey], [], nil, nsTbl, errN);
                        if (size(errN) == 0) {
                            togaCustomStartUsed = 1;
                            print("autoland: [TO/GA] aircraft Nasal autostart function detected and started (" ~ nsKey ~ "." ~ fnKey ~ "())");
                            break;
                        }
                    }
                }
                if (!togaCustomStartUsed) {
                    foreach (var subKey; keys(nsTbl)) {
                        var subTbl = nsTbl[subKey];
                        if (typeof(subTbl) != "hash") continue;
                        foreach (var fnKey2; fnNames) {
                            if (contains(subTbl, fnKey2) and typeof(subTbl[fnKey2]) == "func") {
                                var errS2 = [];
                                call(subTbl[fnKey2], [], subTbl, subTbl, errS2);
                                if (size(errS2) == 0) {
                                    togaCustomStartUsed = 1;
                                    print("autoland: [TO/GA] aircraft sub-Nasal autostart function started (" ~ nsKey ~ "." ~ subKey ~ "." ~ fnKey2 ~ "())");
                                    break;
                                }
                            }
                        }
                        if (togaCustomStartUsed) break;
                    }
                }
            }
        }
    }

    if (togaCustomStartUsed and !forceJsb) {
        return;
    }

    for (var ti0 = 0; ti0 < 6; ti0 += 1) {
        if (props.globals.getNode("/consumables/fuel/tank[" ~ ti0 ~ "]/selected") != nil)
            setprop("/consumables/fuel/tank[" ~ ti0 ~ "]/selected", 1);
    }

    setprop("/controls/electric/battery-switch", 1);
    setprop("/controls/electric/avionics-switch", 1);
    setprop("/controls/electric/external-power", 1);
    setprop("/controls/switches/master-bat", 1);
    setprop("/controls/switches/master-alt", 1);
    setprop("/controls/switches/master-avionics", 1);
    setprop("/controls/switches/magnetos", 3);

    for (var ti = 0; ti < 6; ti += 1) {
        if (props.globals.getNode("/consumables/fuel/tank[" ~ ti ~ "]/selected") != nil)
            setprop("/consumables/fuel/tank[" ~ ti ~ "]/selected", 1);
        if (props.globals.getNode("/controls/fuel/tank[" ~ ti ~ "]/boost-pump") != nil)
            setprop("/controls/fuel/tank[" ~ ti ~ "]/boost-pump", 1);
    }

    for (var ei = 0; ei < 4; ei += 1) {
        var eCtrl = "/controls/engines/engine[" ~ ei ~ "]";
        if (props.globals.getNode(eCtrl ~ "/throttle") != nil or ei == 0) {
            setprop("/controls/electric/engine[" ~ ei ~ "]/generator", 1);
            setprop(eCtrl ~ "/cutoff", 0);
            setprop(eCtrl ~ "/fuel-pump", 1);
            setprop(eCtrl ~ "/mixture", 1.0);
            setprop(eCtrl ~ "/condition", 1.0);
            setprop(eCtrl ~ "/propeller-pitch", 1.0);
            setprop(eCtrl ~ "/magnetos", 3);
            setprop(eCtrl ~ "/ignition", 1);
            setprop(eCtrl ~ "/starter", 1);
        }
    }
    if (contains(globals, "controls") and contains(controls, "startEngine")) {
        var errS = [];
        call(controls.startEngine, [1], nil, nil, errS);
    }

    if (forceJsb) {
        if (props.globals.getNode("/fdm/jsbsim/propulsion/set-running") != nil) {
            setprop("/fdm/jsbsim/propulsion/set-running", -1);
        }
        if (props.globals.getNode("/engines/throttle-stop[0]") != nil)
            setprop("/engines/throttle-stop[0]", 0);
        if (props.globals.getNode("/engines/throttle-stop[1]") != nil)
            setprop("/engines/throttle-stop[1]", 0);
        if (contains(globals, "engines") and typeof(globals["engines"]) == "hash") {
            foreach (var ek; ["engine1", "engine2", "engine3", "engine4"]) {
                if (contains(globals["engines"], ek) and typeof(globals["engines"][ek]) == "hash") {
                    var eObj = globals["engines"][ek];
                    if (contains(eObj, "started")) eObj["started"] = 1;
                }
            }
        }
        for (var ei2 = 0; ei2 < 4; ei2 += 1) {
            var hasEng2 = (ei2 == 0 or
                           props.globals.getNode("/fdm/jsbsim/propulsion/engine[" ~ ei2 ~ "]/set-running") != nil or
                           props.globals.getNode("/engines/engine[" ~ ei2 ~ "]/n1") != nil or
                           props.globals.getNode("/engines/engine[" ~ ei2 ~ "]/n2") != nil);
            if (!hasEng2) continue;
            if (props.globals.getNode("/fdm/jsbsim/propulsion/engine[" ~ ei2 ~ "]/set-running") != nil)
                setprop("/fdm/jsbsim/propulsion/engine[" ~ ei2 ~ "]/set-running", 1);
            if (props.globals.getNode("/controls/engines/engine[" ~ ei2 ~ "]/cutoff") != nil)
                setprop("/controls/engines/engine[" ~ ei2 ~ "]/cutoff", 0);
            if (props.globals.getNode("/engines/engine[" ~ ei2 ~ "]/running") != nil)
                setprop("/engines/engine[" ~ ei2 ~ "]/running", 1);
            if (props.globals.getNode("/controls/engines/engine[" ~ ei2 ~ "]/starter") != nil)
                setprop("/controls/engines/engine[" ~ ei2 ~ "]/starter", 0);
        }
        print("autoland: [TO/GA] direct FDM engine start (set-running) engaged");
    }
};

# Havaalani / kalkis noktasi merkezli 30 NM yaricapli topografya taramasi
var computeToga30NmSafeAltFt = func(centerCoord, baseElevFt, hdgDeg) {
    var maxElFt = baseElevFt;
    var rings   = [2.0, 5.0, 9.0, 13.5, 18.0, 22.5, 26.5, 30.0];
    foreach (var rNm; rings) {
        var rM = rNm * NM_TO_M;
        for (var b = 0; b < 360; b += 15) {
            var pt = geo.Coord.new(centerCoord);
            pt.apply_course_distance(b, rM);
            var g = geodinfo(pt.lat(), pt.lon());
            if (g != nil and g[0] != nil) {
                var elFt = g[0] * M_TO_FT;
                if (elFt > maxElFt) maxElFt = elFt;
            }
        }
    }
    var hdgPk = sampleCorridorMaxFt(centerCoord, hdgDeg, [1.0, 3.0, 6.0, 10.0, 15.0, 20.0, 25.0, 30.0]);
    if (hdgPk > maxElFt) maxElFt = hdgPk;

    togaMaxTerrFt = maxElFt;
    var rawSafe   = math.max(baseElevFt + 1500.0, maxElFt + 500.0);
    return math.ceil(rawSafe / 100.0) * 100.0;
};

var verifyAndFallbackGearDown = func(nowSec) {
    if (!gearCmdSent or gearFallbackDone) return;
    if ((nowSec - gearCmdTime) < 1.8) return;
    var pos0 = getprop("/gear/gear[0]/position-norm");
    var pos1 = getprop("/gear/gear[1]/position-norm");
    if ((pos0 != nil and pos0 > 0.08) or (pos1 != nil and pos1 > 0.08)) {
        gearFallbackDone = 1;
        return;
    }
    gearFallbackDone = 1;
    var kNode = props.globals.getNode("/input/keyboard/key[71]");
    if (kNode != nil) {
        var desc = string.lc(kNode.getValue("desc") or "");
        if (find("gear", desc) >= 0 and find("down", desc) >= 0) {
            foreach (var b; kNode.getChildren("binding")) {
                var cmd = b.getValue("command") or "";
                if (cmd == "nasal") {
                    var scr = b.getValue("script") or "";
                    if (size(scr) > 0) {
                        var err = [];
                        var fn = call(compile, [scr, "autoland-gear-fallback"], nil, nil, err);
                        if (size(err) == 0 and fn != nil) {
                            call(fn, [], nil, globals, err);
                            print("autoland: custom aircraft landing gear command triggered (Shift+G)");
                        }
                    }
                } elsif (cmd == "property-assign") {
                    var pr = b.getValue("property") or "";
                    var vl = b.getValue("value");
                    if (size(pr) > 0 and vl != nil) setprop(pr, vl);
                }
            }
        }
    }
};

var setBrakes = func(val) {
    val = math.clamp(val, 0.0, 1.0);
    setprop("/controls/gear/brake-left", val);
    setprop("/controls/gear/brake-right", val);
};

var setDragChute = func(deploy) {
    var v = deploy ? 1 : 0;
    if (props.globals.getNode("/fdm/jsbsim/systems/chute/deploy") != nil) {
        setprop("/fdm/jsbsim/systems/chute/deploy", v);
    }
    if (props.globals.getNode("/sim/model/lightning/controls/flight/chute_deployed") != nil) {
        setprop("/sim/model/lightning/controls/flight/chute_deployed", v);
    }
};

# Olu bolge + kareli stick egrisi telafisi (titremesiz yumusak rampa)
var applyStickCurve = func(u, dzPos, dzNeg, useSqrt = 0) {
    if (dzPos <= 0.0 and dzNeg <= 0.0 and !useSqrt) return math.clamp(u, -1.0, 1.0);
    var a = math.abs(u);
    if (a < 0.0006) return 0.0;
    var dz   = (u > 0.0) ? dzPos : dzNeg;
    var ramp = math.min(a / 0.008, 1.0);
    var effA = useSqrt ? (math.sqrt(a) * 0.52) : a;
    var mag  = (dz * ramp) + (effA * (1.0 - dz));
    return (u > 0.0) ? math.clamp(mag, 0.0, 1.0) : -math.clamp(mag, 0.0, 1.0);
};

var logPhase = func(newPhase, distNM, rightOffM, wheelAgl, vsFpm, iasKt, pitchDeg) {
    var rwyStr = (size(targetRwyId) > 0) ? ("RWY " ~ targetRwyId) : "CRUISE";
    print(sprintf("autoland: [%s -> %s] %s %s | dist=%.2fNM xtrk=%+.1fm wAGL=%.0fft VS=%+.0ffpm IAS=%.0fkt pitch=%.1f° | adapt P=%.2fx R=%.2fx dz=%.3f mil=%.2f",
                  phase, newPhase, targetAptId, rwyStr, distNM, rightOffM, wheelAgl, vsFpm, iasKt, pitchDeg,
                  adaptPitchGain, adaptRollGain, adaptAilDz, adaptMilThr));
    phase = newPhase;
    setprop(PHASE_PROP, phase);
};

