# ==============================================================================
# autoland/25_aircraft_sysid.nas - Black-Box Online System Identification (SysID)
# - Her ucagin gercek ucus tepkilerini (roll/pitch otoritesi, 10-dilimli gaz-ivme
#   egrisi, spool gecikmesi, inis flare egrisi, yer taksi otoritesi) canli olcer.
# - ~/.fgfs/Export/autoland_sysid/<aircraft>.xml dosyasina kalici kaydeder.
# - Hem manuel ucusta hem otopilotta sessizce ogrenir; ikinci ucusta ilk saniyeden
#   ucagi tanir.
# ==============================================================================

var sysid = {
    acKey:        "",
    loaded:       0,
    dirty:        0,
    samplesRoll:  0,
    samplesPitch: 0,
    samplesThr:   0,
    # Olculen gercek fiziksel tepkiler (referans: normal jet/GA baz degeri)
    rollAuth:     48.0,   # deg/s per 1.0 aileron (150 kt referans hizda)
    pitchAuth:    24.0,   # deg/s per 1.0 elevator (150 kt referans hizda)
    spoolLag:     1.0,    # sn (0.3 = hizli/piston, 3.5 = agir jet spool)
    flareBias:    0.0,    # deg (-2.5 .. +2.5, ziplama/sert inis duzeltmesi)
    taxiBreakThr: 0.18,   # yerden hareket baslatma gazi
    taxiYawAuth:  18.0,   # deg/s per 1.0 rudder (taksi hizinda)
    # 10-dilimli gaz -> enerji-duzeltilmis ivme haritasi (kt/s, 0.0..1.0 arasi)
    thrAcc:       [nil, nil, nil, nil, nil, nil, nil, nil, nil, nil],
    thrCnt:       [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    lastSaveSec:  0.0,
    # Spool gecikmesi olcum durumu
    prevThrCmd:   0.0,
    stepTimeSec:  -1.0,
    stepBaseAcc:  0.0,
    stepDir:      0,
    # Inis ziplama takibi
    tdCount:      0,
    tdMinVs:      0.0,
    tdWasOnGnd:   0
};

var _sanitizeAcKey = func(raw) {
    var s = string.lc(string.trim(raw or "unknown"));
    var out = "";
    for (var i = 0; i < size(s); i += 1) {
        var ch = s[i];
        if ((ch >= `a` and ch <= `z`) or (ch >= `0` and ch <= `9`) or ch == `-` or ch == `_`) {
            out ~= chr(ch);
        } else {
            out ~= "_";
        }
    }
    if (size(out) == 0) out = "unknown";
    return out;
};

var _sysidFilePath = func {
    var fgHome = getprop("/sim/fg-home") or "";
    if (size(fgHome) == 0) return "";
    return fgHome ~ "/Export/sysid_" ~ sysid.acKey ~ ".xml";
};

var sysidLoad = func {
    sysid.acKey = _sanitizeAcKey(getprop("/sim/aircraft") or "unknown");
    var path = _sysidFilePath();
    if (size(path) == 0 or io.stat(path) == nil) {
        sysid.loaded = 0;
        return 0;
    }
    var tmp = props.Node.new();
    var err = [];
    call(io.read_properties, [path, tmp], nil, nil, err);
    if (size(err) > 0) return 0;

    var gNum = func(k, def) {
        var v = tmp.getValue(k);
        return (v != nil and num(v) != nil) ? num(v) : def;
    };
    sysid.rollAuth     = math.clamp(gNum("roll-auth", 48.0), 12.0, 160.0);
    sysid.pitchAuth    = math.clamp(gNum("pitch-auth", 24.0), 6.0, 90.0);
    sysid.spoolLag     = math.clamp(gNum("spool-lag", 1.0), 0.25, 4.5);
    sysid.flareBias    = math.clamp(gNum("flare-bias", 0.0), -2.5, 2.5);
    sysid.taxiBreakThr = math.clamp(gNum("taxi-break-thr", 0.18), 0.06, 0.45);
    sysid.taxiYawAuth  = math.clamp(gNum("taxi-yaw-auth", 18.0), 5.0, 55.0);
    sysid.samplesRoll  = int(gNum("samples-roll", 0));
    sysid.samplesPitch = int(gNum("samples-pitch", 0));
    sysid.samplesThr   = int(gNum("samples-thr", 0));

    for (var i = 0; i < 10; i += 1) {
        var c = int(gNum("thr-cnt-" ~ i, 0));
        var a = tmp.getValue("thr-acc-" ~ i);
        if (c > 0 and a != nil and num(a) != nil) {
            sysid.thrCnt[i] = c;
            sysid.thrAcc[i] = num(a);
        }
    }
    sysid.loaded = 1;
    sysid.dirty  = 0;
    print(sprintf("autoland: [SYSID] profile loaded from disk (%s | rollA=%.1f pitchA=%.1f spool=%.2fs flare=%+.1f° thrN=%d)",
                  sysid.acKey, sysid.rollAuth, sysid.pitchAuth, sysid.spoolLag, sysid.flareBias, sysid.samplesThr));
    return 1;
};

var sysidSave = func(force = 0) {
    if (!force and !sysid.dirty) return 0;
    var path = _sysidFilePath();
    if (size(path) == 0 or size(sysid.acKey) == 0) return 0;
    sysid.lastSaveSec = getprop("/sim/time/elapsed-sec") or 0.0;
    var n = props.Node.new();
    n.setValue("aircraft", sysid.acKey);
    n.setValue("roll-auth", sysid.rollAuth);
    n.setValue("pitch-auth", sysid.pitchAuth);
    n.setValue("spool-lag", sysid.spoolLag);
    n.setValue("flare-bias", sysid.flareBias);
    n.setValue("taxi-break-thr", sysid.taxiBreakThr);
    n.setValue("taxi-yaw-auth", sysid.taxiYawAuth);
    n.setValue("samples-roll", sysid.samplesRoll);
    n.setValue("samples-pitch", sysid.samplesPitch);
    n.setValue("samples-thr", sysid.samplesThr);
    for (var i = 0; i < 10; i += 1) {
        if (sysid.thrCnt[i] > 0 and sysid.thrAcc[i] != nil) {
            n.setValue("thr-cnt-" ~ i, sysid.thrCnt[i]);
            n.setValue("thr-acc-" ~ i, sysid.thrAcc[i]);
        }
    }
    var err = [];
    call(io.write_properties, [path, n], nil, nil, err);
    if (size(err) == 0) {
        sysid.dirty = 0;
        sysid.lastSaveSec = getprop("/sim/time/elapsed-sec") or 0.0;
        return 1;
    }
    return 0;
};

# --- Canli Pasif Gozlemci (Manuel + Otopilot Ucusunda Calisir) ---
var sysidObserve = func(now, simDt, iasKt, vsFpm, iasDot, rollRate, pitchRate, curRoll, curPitch, onGnd) {
    if (prof == nil or onGnd or iasKt < 55.0 or simDt <= 0.005) return;
    if ((getprop("/sim/speed-up") or 1.0) > 1.5 or simDt > 0.12) return;

    # Hiz normalizasyon faktoru (150 kt referans)
    var qScale = math.clamp((150.0 / math.max(iasKt, 60.0)), 0.35, 2.2);

    # 1) Roll otoritesi olcumu (FBW ucaklar hizdan bagimsiz rate komutlar, qScale bozar)
    var ail = getprop("/controls/flight/aileron") or 0.0;
    if (!prof.fbw and math.abs(ail) > 0.08 and math.abs(rollRate) > 2.5 and math.abs(curRoll) < 50.0) {
        if ((ail * rollRate) > 0.0) {
            var obsRollA = math.clamp((math.abs(rollRate) / math.abs(ail)) * qScale, 12.0, 160.0);
            var wR = (sysid.samplesRoll < 20) ? 0.14 : 0.03;
            sysid.rollAuth += (obsRollA - sysid.rollAuth) * wR;
            sysid.samplesRoll += 1;
            sysid.dirty = 1;
        }
    }

    # 2) Pitch otoritesi olcumu (Not: FG'de elevator < 0 => burun yukari, FBW'de atla)
    var elv = getprop("/controls/flight/elevator") or 0.0;
    if (!prof.fbw and math.abs(elv) > 0.06 and math.abs(pitchRate) > 1.2 and math.abs(curPitch) < 25.0 and math.abs(curRoll) < 25.0) {
        if ((-elv * pitchRate) > 0.0) {
            var obsPitchA = math.clamp((math.abs(pitchRate) / math.abs(elv)) * qScale, 6.0, 90.0);
            var wP = (sysid.samplesPitch < 20) ? 0.14 : 0.03;
            sysid.pitchAuth += (obsPitchA - sysid.pitchAuth) * wP;
            sysid.samplesPitch += 1;
            sysid.dirty = 1;
        }
    }

    # 3) 10-dilimli Gaz -> Enerji-Duzeltilmis Ivme Haritasi (%70->%75 patlama cozumu!)
    var thr = getLiveThrottlePos();
    if (thr == nil) thr = 0.0;
    var prevThr = (sysid.prevThrCmd != nil) ? sysid.prevThrCmd : thr;
    var gearDown = isGearExtended();
    var flp = getprop("/controls/flight/flaps") or 0.0;
    # Spesifik enerji ivmesi (kt/s): duz ucus ivmesi + tirmanis enerji esdegeri
    var engAcc = iasDot + (vsFpm * 0.0085);

    if (!gearDown and flp < 0.2 and math.abs(curRoll) < 22.0 and math.abs(thr - prevThr) < 0.015) {
        var bin = math.clamp(int(thr * 10.0), 0, 9);
        if (math.abs(engAcc) < 18.0) {
            if (sysid.thrAcc[bin] == nil) {
                sysid.thrAcc[bin] = engAcc;
                sysid.thrCnt[bin] = 1;
            } else {
                var wT = (sysid.thrCnt[bin] < 15) ? 0.15 : 0.025;
                sysid.thrAcc[bin] += (engAcc - sysid.thrAcc[bin]) * wT;
                sysid.thrCnt[bin] += 1;
            }
            sysid.samplesThr += 1;
            sysid.dirty = 1;
        }
    }

    # 4) Motor spool gecikmesi tespiti (buyuk gaz adimindan tepkiye kadar gecen sure)
    if (math.abs(thr - prevThr) > 0.12 and sysid.stepTimeSec < 0.0) {
        sysid.stepTimeSec = now;
        sysid.stepBaseAcc = engAcc;
        sysid.stepDir     = (thr > prevThr) ? 1 : -1;
    } elsif (sysid.stepTimeSec > 0.0) {
        var dtStep = now - sysid.stepTimeSec;
        if (dtStep > 5.0) {
            sysid.stepTimeSec = -1.0;
        } elsif (((engAcc - sysid.stepBaseAcc) * sysid.stepDir) > 0.75) {
            var obsLag = math.clamp(dtStep, 0.25, 4.5);
            sysid.spoolLag += (obsLag - sysid.spoolLag) * 0.15;
            sysid.stepTimeSec = -1.0;
            sysid.dirty = 1;
        }
    }
    sysid.prevThrCmd = thr;

    if (sysid.dirty and (now - sysid.lastSaveSec) > 30.0) {
        sysidSave(0);
    }
};

# --- Kontrolcu Normalizasyon Yardimcilari ---

# Olculen roll otoritesine gore PID olcegi (Referans = 48 deg/s -> 1.0x)
var sysidGetRollScale = func {
    if (sysid.samplesRoll < 5 and !sysid.loaded) return 1.0;
    return math.clamp(48.0 / math.max(sysid.rollAuth, 14.0), 0.45, 1.85);
};

# Olculen pitch otoritesine gore PID olcegi (Referans = 24 deg/s -> 1.0x)
var sysidGetPitchScale = func {
    if (sysid.samplesPitch < 5 and !sysid.loaded) return 1.0;
    return math.clamp(24.0 / math.max(sysid.pitchAuth, 7.0), 0.45, 1.85);
};

# Yerel gaz egimine & spool gecikmesine gore gaz kazanc olcegi:
# Ornek: F-14'te 0.70->0.80 arasi egim cok dikse kazanci otomatik kisar!
var sysidGetThrGainScale = func(curThr) {
    var lagScale = math.clamp(1.0 / math.sqrt(math.max(sysid.spoolLag, 0.35)), 0.50, 1.25);
    var bin = math.clamp(int(curThr * 10.0), 0, 9);
    var lo = math.max(0, bin - 1);
    var hi = math.min(9, bin + 1);
    if (sysid.thrAcc[lo] != nil and sysid.thrAcc[hi] != nil and hi > lo) {
        # Normal egim ~ 1.2 kt/s per 0.10 throttle => 12 kt/s per 1.0
        var slope = (sysid.thrAcc[hi] - sysid.thrAcc[lo]) / ((hi - lo) * 0.10);
        if (slope > 4.0) {
            var slopeScale = math.clamp(12.0 / slope, 0.35, 1.65);
            return math.clamp(slopeScale * lagScale, 0.35, 1.50);
        }
    }
    return lagScale;
};

# Inis sonrasi ziplama / sert oturus ogrenimi
var sysidRecordTouchdown = func(vsFpm) {
    sysid.tdCount += 1;
    if (vsFpm < sysid.tdMinVs) sysid.tdMinVs = vsFpm;
};

var sysidFinishLanding = func {
    if (sysid.tdCount >= 2) {
        if (sysid.tdMinVs > -320.0) {
            # Yumusak/hizli ziplamada burun kaldirmayi hafifce azalt (sert burun-asagi temasi onle)
            sysid.flareBias = math.clamp(sysid.flareBias - 0.25, -1.0, 2.5);
            sysid.dirty = 1;
            print(sprintf("autoland: [SYSID] soft bounced landing (%d contacts, %.0f fpm) -> flareBias=%+.2f°",
                          sysid.tdCount, sysid.tdMinVs, sysid.flareBias));
        } else {
            print(sprintf("autoland: [SYSID] hard bounce (%d contacts, %.0f fpm) -> flareBias kept %+.2f°",
                          sysid.tdCount, sysid.tdMinVs, sysid.flareBias));
        }
    } elsif (sysid.tdCount == 1 and sysid.tdMinVs < -420.0) {
        # Cok sert oturduysa hafifce daha fazla flare ver
        sysid.flareBias = math.clamp(sysid.flareBias + 0.30, -2.5, 2.5);
        sysid.dirty = 1;
        print(sprintf("autoland: [SYSID] hard landing (%.0f fpm) -> flareBias=%+.2f°",
                      sysid.tdMinVs, sysid.flareBias));
    }
    sysid.tdCount = 0;
    sysid.tdMinVs = 0.0;
    sysidSave(1);
};

# Autotaxi yer fizigi kaydi
var sysidObserveTaxi = func(thr, rud, gsKt, yawRateDeg) {
    if (gsKt > 1.2 and gsKt < 3.5 and thr > 0.05 and thr < 0.45) {
        sysid.taxiBreakThr += (thr - sysid.taxiBreakThr) * 0.08;
        sysid.dirty = 1;
    }
    if (gsKt > 2.5 and gsKt < 12.0 and math.abs(rud) > 0.15 and math.abs(yawRateDeg) > 1.5) {
        if ((rud * yawRateDeg) > 0.0) {
            var obsYaw = math.clamp(math.abs(yawRateDeg) / math.abs(rud), 5.0, 55.0);
            sysid.taxiYawAuth += (obsYaw - sysid.taxiYawAuth) * 0.05;
            sysid.dirty = 1;
        }
    }
};
