# ==============================================================================
# KATMAN 1: OTOMATIK UCAK XML & PROPERTY AGACI OKUMA (SELF-INTROSPECTION)
# ==============================================================================

var parseAircraftXml = func {
    var info = {
        fdm: string.lc(getprop("/sim/flight-model") or ""),
        parsed: 0,
        appSpd: nil,
        appAoA: nil,
        minStallAoA: nil,
        wingAreaFt2: nil,
        chordFt: nil,
        aerorpXIn: nil,
        emptyWtLbs: nil,
        iyySlugFt2: nil,
        cgXIn: nil,
        gearHgtFt: nil,
        highDragSpoiler: 0,
        hasWingSweep: 0,
        elevSquare: 0,
        ailSquare: 0,
        ctolNozzle: 0,
        hasReheat: 0
    };

    var acDir = getprop("/sim/aircraft-dir") or "";
    var aero  = getprop("/sim/aero") or "";
    if (size(acDir) == 0 or size(aero) == 0) return info;

    var xmlPath = acDir ~ "/" ~ aero ~ ".xml";
    var inWing       = 0;
    var inMetrics    = 0;
    var inAerorpLoc  = 0;
    var inMass       = 0;
    var inCgLoc      = 0;
    var inGround     = 0;
    var inBogey      = 0;
    var inBogeyLoc   = 0;
    var wingAreaUnit = "FT2";
    var chordUnit    = "FT";
    var aerorpUnit   = "IN";
    var emptyWtUnit  = "LBS";
    var iyyUnit      = "SLUG*FT2";
    var cgUnit       = "IN";
    var bogeyUnit    = "IN";
    var cgZFt        = nil;
    var minBogeyZFt  = nil;
    var maxYasimGz   = 0.0;
    var curText      = "";

    var startFn = func(name, attr) {
        curText = "";
        if (name == "airplane") {
            info.fdm = "yasim";
        } elsif (name == "fdm_config") {
            info.fdm = "jsb";
        } elsif (name == "approach") {
            if (contains(attr, "speed") and num(attr["speed"]) != nil) info.appSpd = num(attr["speed"]);
            if (contains(attr, "aoa") and num(attr["aoa"]) != nil) info.appAoA = num(attr["aoa"]);
        } elsif (name == "wing" or name == "mstab") {
            inWing += 1;
        } elsif (name == "stall" and inWing > 0) {
            if (contains(attr, "aoa") and num(attr["aoa"]) != nil) {
                var sav = num(attr["aoa"]);
                if (sav > 5.0 and (info.minStallAoA == nil or sav < info.minStallAoA)) {
                    info.minStallAoA = sav;
                }
            }
        } elsif (name == "spoiler" and inWing > 0) {
            if (contains(attr, "drag") and num(attr["drag"]) != nil and num(attr["drag"]) >= 8.0) {
                info.highDragSpoiler = 1;
            }
        } elsif (name == "flap1" and inWing > 0) {
            if (contains(attr, "drag") and num(attr["drag"]) != nil and num(attr["drag"]) >= 12.0) {
                info.highDragSpoiler = 1;
            }
        } elsif (name == "control-input") {
            var ax = contains(attr, "axis") ? string.lc(attr["axis"]) : "";
            var ct = contains(attr, "control") ? string.uc(attr["control"]) : "";
            var sq = contains(attr, "square") ? string.lc(attr["square"]) : "";
            if (find("wing-sweep", ax) >= 0) info.hasWingSweep = 1;
            if (ct == "VECTOR" and find("mixture", ax) >= 0) info.ctolNozzle = 1;
            if (ct == "REHEAT") info.hasReheat = 1;
            if (sq == "true" and find("elevator", ax) >= 0) info.elevSquare = 1;
            if (sq == "true" and find("aileron", ax) >= 0) info.ailSquare = 1;
        } elsif (name == "gear" and contains(attr, "z")) {
            var zn = num(attr["z"]);
            if (zn != nil) {
                var az = math.abs(zn);
                if (az > maxYasimGz and az < 10.0) maxYasimGz = az;
            }
        } elsif (name == "metrics") {
            inMetrics = 1;
        } elsif (name == "wingarea" and inMetrics) {
            wingAreaUnit = contains(attr, "unit") ? string.uc(attr["unit"]) : "FT2";
        } elsif (name == "chord" and inMetrics) {
            chordUnit = contains(attr, "unit") ? string.uc(attr["unit"]) : "FT";
        } elsif (name == "location" and inMetrics and !inMass and !inGround) {
            var mnm = contains(attr, "name") ? string.uc(attr["name"]) : "";
            if (mnm == "AERORP") {
                inAerorpLoc = 1;
                aerorpUnit = contains(attr, "unit") ? string.uc(attr["unit"]) : "IN";
            }
        } elsif (name == "mass_balance") {
            inMass = 1;
        } elsif (name == "emptywt" and inMass) {
            emptyWtUnit = contains(attr, "unit") ? string.uc(attr["unit"]) : "LBS";
        } elsif (name == "iyy" and inMass) {
            iyyUnit = contains(attr, "unit") ? string.uc(attr["unit"]) : "SLUG*FT2";
        } elsif (name == "location" and inMass and !inGround) {
            var nm = contains(attr, "name") ? string.uc(attr["name"]) : "";
            if (nm == "CG") {
                inCgLoc = 1;
                cgUnit = contains(attr, "unit") ? string.uc(attr["unit"]) : "IN";
            }
        } elsif (name == "ground_reactions") {
            inGround = 1;
        } elsif (name == "contact" and inGround) {
            var tp = contains(attr, "type") ? string.uc(attr["type"]) : "";
            if (tp == "BOGEY") inBogey = 1;
        } elsif (name == "location" and inBogey) {
            inBogeyLoc = 1;
            bogeyUnit = contains(attr, "unit") ? string.uc(attr["unit"]) : "IN";
        }
    };

    var dataFn = func(d) {
        if (inMetrics or inMass or inBogeyLoc) curText ~= d;
    };

    var endFn = func(name) {
        if (name == "wing" or name == "mstab") {
            if (inWing > 0) inWing -= 1;
        } elsif (name == "wingarea" and inMetrics) {
            var v = num(string.trim(curText));
            if (v != nil and v > 5.0) {
                info.wingAreaFt2 = (wingAreaUnit == "M2") ? (v * 10.7639) : v;
            }
        } elsif (name == "chord" and inMetrics) {
            var v = num(string.trim(curText));
            if (v != nil and v > 0.5) {
                info.chordFt = (chordUnit == "M") ? (v * M_TO_FT) : ((chordUnit == "IN") ? (v / 12.0) : v);
            }
        } elsif (name == "x" and inAerorpLoc) {
            var v = num(string.trim(curText));
            if (v != nil) {
                info.aerorpXIn = (aerorpUnit == "M") ? (v * 39.3701) : ((aerorpUnit == "FT") ? (v * 12.0) : v);
            }
        } elsif (name == "metrics") {
            inMetrics = 0;
        } elsif (name == "emptywt" and inMass) {
            var v = num(string.trim(curText));
            if (v != nil and v > 100.0) {
                info.emptyWtLbs = (emptyWtUnit == "KG") ? (v * 2.20462) : v;
            }
        } elsif (name == "iyy" and inMass) {
            var v = num(string.trim(curText));
            if (v != nil and v > 50.0) {
                info.iyySlugFt2 = (iyyUnit == "KG*M2") ? (v * 0.737562) : v;
            }
        } elsif (name == "x" and inCgLoc) {
            var v = num(string.trim(curText));
            if (v != nil) {
                info.cgXIn = (cgUnit == "M") ? (v * 39.3701) : ((cgUnit == "FT") ? (v * 12.0) : v);
            }
        } elsif (name == "z" and inCgLoc) {
            var v = num(string.trim(curText));
            if (v != nil) {
                cgZFt = (cgUnit == "M") ? (v * M_TO_FT) : ((cgUnit == "FT") ? v : (v / 12.0));
            }
        } elsif (name == "z" and inBogeyLoc) {
            var v = num(string.trim(curText));
            if (v != nil) {
                var zft = (bogeyUnit == "M") ? (v * M_TO_FT) : ((bogeyUnit == "FT") ? v : (v / 12.0));
                if (minBogeyZFt == nil or zft < minBogeyZFt) minBogeyZFt = zft;
            }
        } elsif (name == "location") {
            inAerorpLoc = 0;
            inCgLoc     = 0;
            inBogeyLoc  = 0;
        } elsif (name == "mass_balance") {
            inMass = 0;
        } elsif (name == "contact") {
            inBogey = 0;
        } elsif (name == "ground_reactions") {
            inGround = 0;
        }
        curText = "";
    };

    var err = [];
    var res = call(parsexml, [xmlPath, startFn, endFn, dataFn], nil, nil, err);
    if (size(err) == 0 and res != nil) {
        info.parsed = 1;
        if (maxYasimGz > 0.6) {
            info.gearHgtFt = maxYasimGz * M_TO_FT;
        } elsif (minBogeyZFt != nil) {
            var h = (cgZFt != nil) ? math.abs(cgZFt - minBogeyZFt) : math.abs(minBogeyZFt);
            if (h >= 1.8 and h <= 26.0) info.gearHgtFt = h;
        }
    }
    return info;
};

var getEffectiveGearHeight = func(fallbackFt) {
    if (measuredGearHgtFt >= 1.8 and measuredGearHgtFt <= 28.0) return measuredGearHgtFt;
    if (xmlInfo != nil and xmlInfo.gearHgtFt != nil and xmlInfo.gearHgtFt >= 2.0 and xmlInfo.gearHgtFt <= 28.0) {
        return xmlInfo.gearHgtFt;
    }
    var fgH = getprop("/sim/aircraft-agl-height");
    if (fgH != nil and fgH >= 2.0 and fgH <= 28.0) return fgH;
    return fallbackFt;
};

var buildUniversalProfile = func {
    var ac   = getprop("/sim/aircraft") or "";
    var desc = getprop("/sim/description") or "";
    var comb = ac ~ " " ~ desc;

    xmlInfo = parseAircraftXml();

    isHeli = 0;
    var isFixedWing = containsAny(comb, ["f16", "f-16", "f15", "f-15", "f-14", "f14",
                                         "m2000", "mirage", "ja37", "ajs37", "viggen",
                                         "su33", "su-33", "f-35", "f35", "f22", "f-22",
                                         "mig", "f-104", "f104", "f-4", "f4e", "f4j", "jaguar",
                                         "ea-6b", "prowler", "t-45", "t45", "goshawk",
                                         "a-10", "a10", "777", "b-1b", "b1b", "lancer",
                                         "sf260", "sf.260", "yak", "c172", "citation"]);
    var isFighterTag  = 0;
    var isAirlinerTag = 0;
    var tagsNode = props.globals.getNode("/sim/tags");
    if (tagsNode != nil) {
        foreach (var t; tagsNode.getChildren("tag")) {
            var tv = string.lc(t.getValue() or "");
            if (tv == "fighter") { isFighterTag = 1; isFixedWing = 1; }
            if (tv == "airliner" or tv == "transport" or tv == "bomber") { isAirlinerTag = 1; isFixedWing = 1; }
            if (tv == "jet" or tv == "ga" or tv == "piston" or tv == "turboprop") isFixedWing = 1;
            if (tv == "helicopter" or tv == "rotorcraft") isHeli = 1;
        }
    }
    var hasAB = (props.globals.getNode("/engines/engine[0]/afterburner") != nil or xmlInfo.hasReheat) ? 1 : 0;
    if (hasAB) isFixedWing = 1;
    if (!isFixedWing and
        (containsAny(comb, ["uh60", "uh-60", "ch53", "ch-53", "bo105", "ec135",
                            "r44", "r22", "bell", "huey", "helicopter"]) or
         props.globals.getNode("/rotors/main/rpm") != nil)) {
        isHeli = 1;
    }

    var hasFlcsAda   = (props.globals.getNode("/fdm/jsbsim/fcs/fly-by-wire/ada189675") != nil);
    var hasM2kFbw    = (props.globals.getNode("/fdm/jsbsim/fbw/roll/aileron-nul") != nil);
    var hasRollCas   = (props.globals.getNode("/fdm/jsbsim/cas/roll-rate-demand") != nil);
    var hasPitchAuto = (props.globals.getNode("/fdm/jsbsim/sas/pitch-autotrim-enabled") != nil);
    var hasRevProp   = (props.globals.getNode("/controls/engines/engine[0]/reverser-cmd") != nil);
    var hasChuteProp = (props.globals.getNode("/fdm/jsbsim/systems/chute/deploy") != nil or
                        props.globals.getNode("/sim/model/lightning/controls/flight/chute_deployed") != nil);
    var hasSweepProp = (xmlInfo.hasWingSweep or props.globals.getNode("/controls/flight/wing-sweep") != nil);

    var p = nil;

    if (containsAny(comb, ["f16", "f-16"])) {
        var ada = getprop("/fdm/jsbsim/fcs/fly-by-wire/ada189675");
        if (ada == nil) ada = 1;
        p = {
            name: "F-16 FBW", verified: 1, vCruise: 490.0, vInt: 215.0, vApp: 152.0, targetAoA: 11.2,
            gearHgtFt: 7.5, flareAgl: 58.0, retardAgl: 22.0, autoFlaps: 1, fbw: 1, hasRev: 0,
            ailDz: ada ? 0.058 : 0.114, elevDzUp: ada ? 0.056 : 0.045, elevDzDn: ada ? 0.056 : 0.100,
            rollKp: 0.022, rollKd: 0.0055, pitchKp: 0.032, pitchKd: 0.0105,
            maxBank: 30.0, maxPitchUp: 15.0, maxPitchDn: -7.5, aeroBrakeKt: 92.0
        };
    } elsif (containsAny(comb, ["m2000", "mirage"])) {
        p = {
            name: "Mirage 2000", verified: 1, vCruise: 490.0, vInt: 215.0, vApp: 154.0, targetAoA: 14.0,
            gearHgtFt: 7.5, flareAgl: 60.0, retardAgl: 22.0, autoFlaps: 1, fbw: 1, hasRev: 0,
            ailDz: 0.026, ailSqrt: 1, elevDzUp: 0.024, elevDzDn: 0.024,
            rollKp: 0.020, rollKd: 0.0055, pitchKp: 0.068, pitchKd: 0.0200,
            maxBank: 30.0, maxPitchUp: 16.5, maxPitchDn: -7.5, aeroBrakeKt: 95.0
        };
    } elsif (containsAny(comb, ["ja37", "ajs37", "viggen"])) {
        p = {
            name: "Viggen", verified: 1, vCruise: 480.0, vInt: 215.0, vApp: 152.0, targetAoA: 12.0,
            gearHgtFt: 7.5, flareAgl: 56.0, retardAgl: 20.0, autoFlaps: 0, fbw: 0, hasRev: 1,
            rollKp: 0.036, rollKd: 0.0100, pitchKp: 0.058, pitchKd: 0.0200,
            maxBank: 30.0, maxPitchUp: 16.0, maxPitchDn: -7.5, aeroBrakeKt: 88.0
        };
    } elsif (containsAny(comb, ["f15", "f-15"])) {
        p = {
            name: "F-15 Eagle", verified: 1, vCruise: 500.0, vInt: 210.0, vApp: 144.0, targetAoA: 12.2,
            gearHgtFt: 8.0, flareAgl: 56.0, retardAgl: 32.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            ailDz: 0.012, rollKp: 0.020, rollKd: 0.0062, pitchKp: 0.068, pitchKd: 0.0200, thrKp: 0.012,
            maxBank: 28.0, maxPitchUp: 14.5, maxPitchDn: -7.5, aeroBrakeKt: 90.0
        };
    } elsif (containsAny(comb, ["f-14", "f14"])) {
        p = {
            name: "F-14B Tomcat", verified: 1, vCruise: 480.0, vInt: 205.0, vApp: 136.0, targetAoA: 10.5,
            gearHgtFt: 8.2, flareAgl: 58.0, retardAgl: 22.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            rollKp: 0.017, rollKd: 0.0052, pitchKp: 0.022, pitchKd: 0.0135, thrKp: 0.012,
            maxBank: 28.0, maxPitchUp: 13.5, maxPitchDn: -7.5, aeroBrakeKt: 88.0
        };
    } elsif (containsAny(comb, ["f-35", "f35"])) {
        if (xmlInfo.fdm == "jsb" or hasFlcsAda) {
            var ada35 = getprop("/fdm/jsbsim/fcs/fly-by-wire/ada189675");
            if (ada35 == nil) ada35 = 1;
            p = {
                name: "F-35B FLCS", verified: 1, vCruise: 480.0, vInt: 210.0, vApp: 148.0, targetAoA: 11.2,
                gearHgtFt: 6.2, flareAgl: 56.0, retardAgl: 24.0, autoFlaps: 1, fbw: 1, hasRev: 0,
                ailDz: ada35 ? 0.058 : 0.114, elevDzUp: ada35 ? 0.056 : 0.045, elevDzDn: ada35 ? 0.056 : 0.100,
                rollKp: 0.022, rollKd: 0.0055, pitchKp: 0.032, pitchKd: 0.0105,
                maxBank: 28.0, maxPitchUp: 14.5, maxPitchDn: -7.5, aeroBrakeKt: 88.0
            };
        } else {
            p = {
                name: "F-35B YASim", verified: 0, vCruise: 460.0, vInt: 210.0, vApp: 152.0, targetAoA: 6.8,
                gearHgtFt: 6.6, flareAgl: 54.0, retardAgl: 24.0, autoFlaps: 0, fbw: 0, hasRev: 0,
                noAirSpoiler: 1, ctolNozzle: 1,
                rollKp: 0.018, rollKd: 0.0055, pitchKp: 0.028, pitchKd: 0.0105,
                maxBank: 28.0, maxPitchUp: 12.5, maxPitchDn: -6.5, aeroBrakeKt: 88.0
            };
        }
    } elsif (containsAny(comb, ["su33", "su-33", "flanker"])) {
        p = {
            name: "Su-33 Flanker", verified: 0, vCruise: 480.0, vInt: 205.0, vApp: 140.0, targetAoA: 10.2,
            gearHgtFt: 9.7, flareAgl: 56.0, retardAgl: 24.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            noAirSpoiler: 1,
            rollKp: 0.018, rollKd: 0.0055, pitchKp: 0.028, pitchKd: 0.0115, thrKp: 0.012,
            maxBank: 28.0, maxPitchUp: 14.5, maxPitchDn: -7.0, aeroBrakeKt: 86.0
        };
    } elsif (containsAny(comb, ["jaguar"])) {
        p = {
            name: "Jaguar GR1", verified: 0, vCruise: 460.0, vInt: 215.0, vApp: 158.0, targetAoA: 12.0,
            gearHgtFt: 6.5, flareAgl: 56.0, retardAgl: 24.0, autoFlaps: 0, fbw: 1, hasRev: 0,
            hasChute: 1, chuteMaxKt: 165.0,
            rollKp: 0.019, rollKd: 0.0055, pitchKp: 0.052, pitchKd: 0.0150,
            maxBank: 28.0, maxPitchUp: 15.0, maxPitchDn: -7.0, aeroBrakeKt: 92.0
        };
    } elsif (containsAny(comb, ["mig-21", "mig21"])) {
        p = {
            name: "MiG-21bis", verified: 0, vCruise: 490.0, vInt: 235.0, vApp: 176.0, targetAoA: 10.5,
            gearHgtFt: 5.2, flareAgl: 58.0, retardAgl: 24.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            hasChute: 1, chuteMaxKt: 175.0,
            rollKp: 0.018, rollKd: 0.0055, pitchKp: 0.026, pitchKd: 0.0110,
            maxBank: 28.0, maxPitchUp: 14.0, maxPitchDn: -6.5, aeroBrakeKt: 100.0
        };
    } elsif (containsAny(comb, ["a-10", "a10", "warthog"]) or
             (containsAny(comb, ["thunderbolt"]) and !containsAny(comb, ["p-47", "p47"]))) {
        p = {
            name: "A-10 Warthog", verified: 0, vCruise: 310.0, vInt: 170.0, vApp: 122.0, targetAoA: 8.5,
            gearHgtFt: 7.8, flareAgl: 48.0, retardAgl: 20.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            elevSqrt: 1, noAirSpoiler: 1,
            rollKp: 0.019, rollKd: 0.0058, pitchKp: 0.026, pitchKd: 0.0115,
            maxBank: 26.0, maxPitchUp: 12.5, maxPitchDn: -6.5, aeroBrakeKt: 72.0
        };
    } elsif (containsAny(comb, ["ea-6b", "ea6b", "prowler"])) {
        p = {
            name: "EA-6B Prowler", verified: 0, vCruise: 390.0, vInt: 175.0, vApp: 118.0, targetAoA: 6.5,
            gearHgtFt: 7.7, flareAgl: 48.0, retardAgl: 20.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            noAirSpoiler: 1,
            rollKp: 0.019, rollKd: 0.0055, pitchKp: 0.026, pitchKd: 0.0105,
            maxBank: 26.0, maxPitchUp: 12.0, maxPitchDn: -6.5, aeroBrakeKt: 72.0
        };
    } elsif (!containsAny(comb, ["citation", "a-4", "a4"]) and
             containsAny(comb, ["c172", "c172p", "cessna 172", "skyhawk"])) {
        p = {
            name: "Cessna 172", verified: 0, vCruise: 112.0, vInt: 92.0, vApp: 66.0, targetAoA: 6.5,
            gearHgtFt: 4.8, flareAgl: 35.0, retardAgl: 14.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            rollKp: 0.022, rollKd: 0.0062, pitchKp: 0.028, pitchKd: 0.0105,
            maxBank: 24.0, maxPitchUp: 10.5, maxPitchDn: -6.5, aeroBrakeKt: 40.0
        };
    } elsif (!containsAny(comb, ["blackhawk", "seahawk", "skyhawk", "tomahawk", "warhawk", "kittyhawk", "nighthawk"]) and
             containsAny(comb, ["hawk", "t-45", "t45", "goshawk"])) {
        p = {
            name: "Hawk / T-45", verified: 0, vCruise: 390.0, vInt: 170.0, vApp: 108.0, targetAoA: 6.5,
            gearHgtFt: 6.7, flareAgl: 40.0, retardAgl: 28.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            noAirSpoiler: 1,
            rollKp: 0.019, rollKd: 0.0055, pitchKp: 0.042, pitchKd: 0.0130,
            maxBank: 28.0, maxPitchUp: 12.0, maxPitchDn: -7.5, aeroBrakeKt: 68.0
        };
    } elsif (containsAny(comb, ["b-1b", "b1b", "lancer"])) {
        p = {
            name: "B-1B Lancer", verified: 0, vCruise: 460.0, vInt: 230.0, vApp: 175.0, targetAoA: 6.5,
            gearHgtFt: 12.5, flareAgl: 65.0, retardAgl: 30.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            sweepFwd: 1, noAirSpoiler: 1,
            rollKp: 0.018, rollKd: 0.0060, pitchKp: 0.028, pitchKd: 0.0110, thrKp: 0.012,
            maxBank: 22.0, maxPitchUp: 9.5, maxPitchDn: -5.5, aeroBrakeKt: 95.0
        };
    } elsif (containsAny(comb, ["sf260", "sf.260", "sf-260", "pc-9", "pc9"])) {
        p = {
            name: "SF.260 / Sport", verified: 0, vCruise: 175.0, vInt: 120.0, vApp: 82.0, targetAoA: 6.5,
            gearHgtFt: 5.2, flareAgl: 38.0, retardAgl: 16.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            rollKp: 0.020, rollKd: 0.0058, pitchKp: 0.027, pitchKd: 0.0100,
            maxBank: 25.0, maxPitchUp: 11.0, maxPitchDn: -6.5, aeroBrakeKt: 48.0
        };
    } elsif (containsAny(comb, ["yak-18", "yak18"])) {
        p = {
            name: "Yak-18T", verified: 0, vCruise: 145.0, vInt: 112.0, vApp: 78.0, targetAoA: 6.5,
            gearHgtFt: 5.6, flareAgl: 38.0, retardAgl: 15.0, autoFlaps: 0, fbw: 0, hasRev: 0,
            rollKp: 0.021, rollKd: 0.0060, pitchKp: 0.027, pitchKd: 0.0100,
            maxBank: 24.0, maxPitchUp: 10.5, maxPitchDn: -6.5, aeroBrakeKt: 45.0
        };
    } else {
        var estApp = 115.0;
        var estAoA = 8.5;
        var liveWt = getprop("/fdm/jsbsim/inertia/weight-lbs") or getprop("/yasim/gross-weight-lbs");
        if (liveWt == nil or liveWt < 300.0) {
            liveWt = (xmlInfo.emptyWtLbs != nil) ? (xmlInfo.emptyWtLbs * 1.25) : nil;
        }
        var wingArea = xmlInfo.wingAreaFt2;
        if (wingArea == nil or wingArea < 30.0) {
            wingArea = getprop("/fdm/jsbsim/metrics/Sw-sqft");
        }
        if (xmlInfo.appSpd != nil and xmlInfo.appSpd > 30.0) {
            estApp = (xmlInfo.appSpd < 65.0) ? (xmlInfo.appSpd * 1.80) : (xmlInfo.appSpd * 1.12);
        } elsif (wingArea != nil and wingArea > 30.0 and liveWt != nil and liveWt > 300.0) {
            var wingLoad = liveWt / wingArea;
            var clMax    = (isFighterTag and hasAB) ? 1.38 : (isAirlinerTag ? 1.85 : (isFighterTag ? 1.78 : 1.68));
            var vFactor  = (isFighterTag and hasAB) ? 1.30 : (isFighterTag ? 1.18 : 1.26);
            estApp       = math.clamp(vFactor * math.sqrt((295.37 * wingLoad) / clMax), 58.0, 178.0);
            estAoA       = (isFighterTag and hasAB) ? 10.5 : (isFighterTag ? 8.0 : 7.0);
        } elsif (isFighterTag or hasAB) {
            estApp = hasAB ? 148.0 : 128.0;
            estAoA = hasAB ? 10.5 : 8.5;
        } elsif (isAirlinerTag) {
            estApp = 145.0;
            estAoA = 7.5;
        } else {
            var vfe = getprop("/limits/max-flap-extension-speed/speed");
            if (vfe != nil and vfe > 60.0 and vfe < 260.0) {
                estApp = math.clamp(vfe * 0.72, 65.0, 170.0);
            } else {
                estApp = 78.0;
                estAoA = 6.5;
            }
        }
        if (xmlInfo.appAoA != nil and xmlInfo.appAoA >= 2.0 and xmlInfo.appAoA <= 15.0) {
            estAoA = math.clamp(xmlInfo.appAoA + 2.5, 6.0, 13.5);
        }
        var maxPUp = 13.5;
        if (xmlInfo.minStallAoA != nil) {
            maxPUp = math.clamp(xmlInfo.minStallAoA - 2.0, 9.0, 15.5);
        }
        var estInt    = math.clamp(estApp * 1.40, estApp + 28.0, 235.0);
        var vneProp   = getprop("/limits/vne");
        var estCruise = 260.0;
        if (vneProp != nil and vneProp > 120.0 and vneProp < 950.0) {
            estCruise = math.clamp(vneProp * 0.72, estInt + 35.0, 500.0);
        } elsif (hasAB) {
            estCruise = 485.0;
        } elsif (isFighterTag) {
            estCruise = 405.0;
        } elsif (isAirlinerTag) {
            estCruise = 330.0;
        } else {
            estCruise = math.clamp(estApp * 2.15, estInt + 30.0, 270.0);
        }
        var estGear = getEffectiveGearHeight((isAirlinerTag ? 11.5 : ((isFighterTag or hasAB) ? 7.5 : 5.2)));

        p = {
            name: "Auto-Detect (" ~ (xmlInfo.parsed ? string.uc(xmlInfo.fdm) : "Universal") ~ ")",
            verified: 0,
            vCruise: estCruise, vInt: estInt, vApp: estApp, targetAoA: estAoA,
            gearHgtFt: estGear, flareAgl: math.clamp(estGear * 6.5, 36.0, 65.0),
            retardAgl: math.clamp(estGear * 2.8, 14.0, 28.0),
            autoFlaps: (hasFlcsAda or hasM2kFbw) ? 1 : 0,
            fbw: (hasFlcsAda or hasM2kFbw or hasPitchAuto) ? 1 : 0,
            hasRev: hasRevProp ? 1 : (isAirlinerTag ? 1 : 0),
            hasChute: hasChuteProp ? 1 : 0,
            noAirSpoiler: xmlInfo.highDragSpoiler,
            sweepFwd: hasSweepProp ? 1 : 0,
            ctolNozzle: xmlInfo.ctolNozzle,
            elevSqrt: xmlInfo.elevSquare,
            ailSqrt: (xmlInfo.ailSquare or hasM2kFbw) ? 1 : 0,
            rollKp: 0.019, rollKd: 0.0056, pitchKp: 0.028, pitchKd: 0.0108,
            maxBank: (isAirlinerTag ? 24.0 : 28.0), maxPitchUp: maxPUp, maxPitchDn: -6.8,
            aeroBrakeKt: math.clamp(estApp * 0.60, 42.0, 95.0)
        };
        if (hasFlcsAda) {
            var adaU = getprop("/fdm/jsbsim/fcs/fly-by-wire/ada189675");
            p.ailDz    = (adaU == 0) ? 0.114 : 0.058;
            p.elevDzUp = (adaU == 0) ? 0.045 : 0.056;
            p.elevDzDn = (adaU == 0) ? 0.100 : 0.056;
        } elsif (hasM2kFbw) {
            p.ailDz = 0.026; p.elevDzUp = 0.024; p.elevDzDn = 0.024;
        } elsif (hasRollCas) {
            p.ailDz = 0.012;
        }
    }

var applyMassCgAdaptations = func(p) {
    var grossWt = getprop("/fdm/jsbsim/inertia/weight-lbs") or getprop("/yasim/gross-weight-lbs");
    if ((grossWt == nil or grossWt < 300.0) and xmlInfo != nil and xmlInfo.emptyWtLbs != nil) {
        grossWt = xmlInfo.emptyWtLbs * 1.25;
    }
    var emptyWt = (xmlInfo != nil and xmlInfo.emptyWtLbs != nil) ? xmlInfo.emptyWtLbs : nil;

    var cgXIn = getprop("/fdm/jsbsim/inertia/cg-x-in");
    if (cgXIn == nil and xmlInfo != nil) cgXIn = xmlInfo.cgXIn;

    var aerorpXIn = (xmlInfo != nil) ? xmlInfo.aerorpXIn : nil;
    var chordFt   = getprop("/fdm/jsbsim/metrics/cbarw-ft");
    if ((chordFt == nil or chordFt < 0.5) and xmlInfo != nil) chordFt = xmlInfo.chordFt;
    var chordIn   = (chordFt != nil and chordFt > 0.5) ? (chordFt * 12.0) : nil;

    var iyy = getprop("/fdm/jsbsim/inertia/iyy-slug_ft2");
    if ((iyy == nil or iyy < 50.0) and xmlInfo != nil) iyy = xmlInfo.iyySlugFt2;

    var cgMarginMac = nil;
    var noseHeavy   = 0.0;
    if (aerorpXIn != nil and cgXIn != nil and chordIn != nil and chordIn > 10.0) {
        cgMarginMac = (aerorpXIn - cgXIn) / chordIn;
        noseHeavy   = math.clamp((cgMarginMac - 0.025) / 0.12, 0.0, 1.0);
    }

    var pitchInertiaScale = 1.0;
    if (iyy != nil and iyy > 500.0) {
        pitchInertiaScale = math.clamp(math.pow(iyy / 45000.0, 0.22), 0.82, 1.45);
    } elsif (grossWt != nil and grossWt > 500.0) {
        pitchInertiaScale = math.clamp(math.pow(grossWt / 25000.0, 0.20), 0.85, 1.35);
    }

    # Agir yakit/yuk durumunda vApp & vInt guvenli olcekleme (max +/- %10)
    var wtScale = 1.0;
    if (grossWt != nil and emptyWt != nil and emptyWt > 300.0 and grossWt > emptyWt * 0.90) {
        var wtRatio = grossWt / emptyWt;
        wtScale     = math.clamp(math.sqrt(wtRatio / 1.24), 0.94, 1.10);
        if (math.abs(wtScale - 1.0) > 0.025) {
            p.vApp = math.clamp(p.vApp * wtScale, 55.0, 195.0);
            p.vInt = math.max(p.vInt, math.clamp(p.vApp * 1.38, p.vApp + 28.0, 240.0));
        }
    }

    # Burun-agirlik ve eylemsizlik bazli kalkis trimi, pitch kazanci & sonumleme
    p.grossWtLbs        = grossWt;
    p.cgMarginMac       = cgMarginMac;
    p.noseHeavy         = noseHeavy;
    p.pitchInertiaScale = pitchInertiaScale;
    p.pitchDampScale    = math.clamp(0.95 + (pitchInertiaScale - 1.0) * 0.55, 0.90, 1.35);
    p.rotPitchKpBoost   = math.clamp(1.65 + (noseHeavy * 0.75) + (math.max(0.0, pitchInertiaScale - 1.0) * 0.65), 1.50, 2.80);
    p.togaTrim          = p.fbw ? 0.0
                                : math.clamp(-(0.045 + (noseHeavy * 0.14) + (math.max(0.0, pitchInertiaScale - 1.0) * 0.12)), -0.26, -0.04);

    # Yuksek eylemsizlikli & burun agir (FBW olmayan) ucaklarda taban pitchKp hafifce guclendir
    if (!p.fbw and (noseHeavy > 0.25 or pitchInertiaScale > 1.15)) {
        var kpBoost = math.clamp(1.0 + (noseHeavy * 0.22) + (math.max(0.0, pitchInertiaScale - 1.0) * 0.28), 1.0, 1.42);
        p.pitchKp   = p.pitchKp * kpBoost;
        p.pitchKd   = p.pitchKd * math.sqrt(kpBoost);
    }

    var wtStr  = (grossWt != nil) ? sprintf("%.0flbs", grossWt) : "n/a";
    var cgStr  = (cgMarginMac != nil) ? sprintf("%+.1f%%MAC", cgMarginMac * 100.0) : "n/a";
    var iyyStr = (iyy != nil) ? sprintf("%.0f", iyy) : "n/a";
    print(sprintf("autoland: [WEIGHT/CG] %s | wt=%s (x%.2f) cg=%s noseHeavy=%.2f iyy=%s (x%.2f) -> togaTrim=%.2f rotBoost=%.2fx vApp=%.0fkt",
                  p.name, wtStr, wtScale, cgStr, noseHeavy, iyyStr, pitchInertiaScale, p.togaTrim, p.rotPitchKpBoost, p.vApp));
};

var applyUnifiedTaxonomy = func(p) {
    var engCnt = 0;
    for (var ei = 0; ei < 4; ei += 1) {
        if (props.globals.getNode("/engines/engine[" ~ ei ~ "]") != nil) engCnt += 1;
    }
    if (engCnt < 1) engCnt = 1;

    var hasRotor = (props.globals.getNode("/rotors/main/rpm") != nil);
    var hasJetN  = (props.globals.getNode("/engines/engine[0]/n2") != nil or
                    props.globals.getNode("/fdm/jsbsim/propulsion/engine[0]/n2") != nil or
                    props.globals.getNode("/engines/engine[0]/n1") != nil);
    var hasProp  = (props.globals.getNode("/engines/engine[0]/rpm") != nil or
                    props.globals.getNode("/engines/engine[0]/prop-thrust") != nil);

    var cls = "piston";
    if (hasRotor) {
        cls = "heli";
    } elsif (hasJetN and p.vCruise >= 420.0) {
        cls = (p.vApp >= 132.0 and (p.fbw or p.maxPitchUp >= 13.5)) ? "fighter" : "heavy";
    } elsif (hasJetN) {
        cls = (p.vCruise >= 340.0 and p.grossWtLbs != nil and p.grossWtLbs > 45000.0) ? "heavy" : "light_jet";
    } elsif (hasProp and p.vCruise >= 190.0) {
        cls = "turboprop";
    }

    var gNode = props.globals.getNode("/controls/gear/gear-down");
    var fixedGear = (cls == "piston" and p.vCruise < 140.0 and engCnt == 1 and gNode == nil);
    var retractGear = fixedGear ? 0 : 1;

    var flareBase = -75.0;
    var flareMin  = -650.0;
    if (cls == "heli") {
        flareBase = -55.0; flareMin = -420.0;
    } elsif (cls == "piston") {
        flareBase = -65.0; flareMin = -500.0;
    } elsif (cls == "turboprop") {
        flareBase = -75.0; flareMin = -580.0;
    } elsif (cls == "heavy") {
        flareBase = -105.0; flareMin = -720.0;
    } else {
        flareBase = -85.0; flareMin = -650.0;
    }

    p.engineCount = engCnt;
    p.acClass     = cls;
    p.retractGear = retractGear;
    p.flareVsBase = flareBase;
    p.flareVsMin  = flareMin;
};

    p.gearHgtFt = getEffectiveGearHeight(p.gearHgtFt);
    if (xmlInfo.highDragSpoiler and !contains(p, "noAirSpoiler")) p.noAirSpoiler = 1;
    if (hasSweepProp and !contains(p, "sweepFwd")) p.sweepFwd = 1;
    if (xmlInfo.ctolNozzle and !contains(p, "ctolNozzle")) p.ctolNozzle = 1;
    if (hasChuteProp and !contains(p, "hasChute")) p.hasChute = 1;
    if (hasRevProp) p.hasRev = 1;
    applyMassCgAdaptations(p);
    applyUnifiedTaxonomy(p);

    return p;
};

